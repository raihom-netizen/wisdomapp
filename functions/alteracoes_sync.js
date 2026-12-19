"use strict";

/**
 * Sincronização automática entre aparelhos (dono, 07/12/2026 — mesmo modelo
 * do Gestão Yahweh e do Controle Total): «qualquer alteração (incluir,
 * editar, remover, excluir, bloquear, liberar) feita num aparelho tem que
 * aparecer sozinha em todos os outros — web, Android, iOS — em todos os
 * módulos, com custo quase zero».
 *
 * Como funciona:
 *  - UM gatilho em `users/{uid}/{colecao}/{docId}` deixa um registo em
 *    `sync_alteracoes/{uid}/itens/{colecao}__{docId}` — UM por documento,
 *    regravado a cada mudança (o tamanho fica limitado ao número de
 *    documentos). Vale para tudo que grava: app, web, Open Finance, Mercado
 *    Pago, lotes do servidor, sub-login (e-mail autorizado).
 *  - O registo fica FORA de `users/{uid}/…` de propósito: gravá-lo não
 *    dispara este mesmo gatilho de novo (metade das execuções).
 *  - Coleções internas sem tela (filas, contadores, logs, tokens, caches) não
 *    geram registo: cada uma viraria 1 escrita aqui + 1 leitura em cada
 *    aparelho, sem nada para mostrar.
 *  - `transactions` NÃO passa por aqui: quem registra é o
 *    `financeMonthBucketsOnTransactionWrite`, DEPOIS de somar os buckets —
 *    assim o saldo que a tela relê já vem com o lançamento.
 *
 * O app (`AlteracoesSyncService`) escuta só o registo mais novo (1 leitura
 * por alteração real; parado = 0) e lê só os registos novos (`emMs > visto`).
 */
const admin = require("firebase-admin");
const { onDocumentWritten } = require("firebase-functions/v2/firestore");

/** Coleções de `users/{uid}` que não geram registo (sem tela, ruído). */
const IGNORAR = new Set([
  // O próprio registo / contadores regravados o tempo todo pelo servidor.
  "alteracoes",
  "finance_stats",
  "finance_month_buckets",
  "finance_account_month_buckets",
  "migration_meta",
  // Filas e entregas de avisos (push, e-mail).
  "notifications",
  "agendaAlerts",
  // Tokens, segredos, pagamentos internos.
  "deviceTokens",
  "fcmTokens",
  "private",
  "entitlement_payments",
  "pending_payment",
  // Uso, auditoria, logs e caches do servidor.
  "insights_cache",
  "course_progress",
  "sync",
  "cache",
  "_cache",
  "logs",
]);

/**
 * Coleções cujo registo sai de OUTRO gatilho (não do central): `transactions`
 * é registrado pelo `financeMonthBucketsOnTransactionWrite`, depois do saldo.
 */
const REGISTRA_EM_OUTRO_GATILHO = new Set(["transactions"]);

/** Documentos de `settings` que são estado interno (contadores, flags…). */
const SETTINGS_IGNORAR = new Set([
  "goias_rates_recalc",
  "weekly_summary",
  "tokens",
  "keys",
  "play_store",
]);

/** Esta gravação gera registo? (puro — testado em teste_alteracoes_sync.js) */
function deveRegistrar(colecao, docId) {
  const c = String(colecao || "");
  const d = String(docId || "");
  if (!c || !d) return false;
  if (IGNORAR.has(c)) return false;
  if (c === "settings") {
    if (SETTINGS_IGNORAR.has(d)) return false;
    if (d.startsWith("email_uso_")) return false;
  }
  return true;
}

/** Id do registo: um por documento (`colecao__docId`). */
function idRegistro(colecao, docId) {
  return `${colecao}__${docId}`.replace(/\//g, "_").slice(0, 1400);
}

/** criado | editado | excluido, a partir do antes/depois do gatilho. */
function tipoDaMudanca(antesExiste, depoisExiste) {
  if (!depoisExiste) return "excluido";
  if (!antesExiste) return "criado";
  return "editado";
}

/**
 * Grava o registo da alteração. Nunca lança: perder um registo só atrasa a
 * tela até a próxima mudança — não pode derrubar o gatilho de quem chamou.
 */
async function registrarAlteracao(uid, colecao, docId, tipo, db) {
  const u = String(uid || "").trim();
  if (!u || !deveRegistrar(colecao, docId)) return false;
  const firestore = db || admin.firestore();
  try {
    await firestore.doc(`sync_alteracoes/${u}/itens/${idRegistro(colecao, docId)}`).set({
      colecao: String(colecao),
      docId: String(docId),
      tipo,
      path: `users/${u}/${colecao}/${docId}`,
      emMs: Date.now(),
      em: admin.firestore.FieldValue.serverTimestamp(),
    });
    return true;
  } catch (e) {
    console.warn("alteracoes.registrar", u, colecao, docId, e?.message || e);
    return false;
  }
}

/** O gatilho central cuida desta gravação? (exclui as de outro gatilho) */
function gatilhoCentralRegistra(colecao, docId) {
  if (REGISTRA_EM_OUTRO_GATILHO.has(String(colecao || ""))) return false;
  return deveRegistrar(colecao, docId);
}

/** O gatilho central (um só para todas as coleções do usuário). */
const alteracoesOnUserSubdocWrite = onDocumentWritten(
  {
    document: "users/{uid}/{colecao}/{docId}",
    region: "us-central1",
    memory: "256MiB",
    timeoutSeconds: 30,
  },
  async (event) => {
    const { uid, colecao, docId } = event.params;
    // Sai antes de qualquer leitura: coleção interna não custa nada além da
    // execução.
    if (!gatilhoCentralRegistra(colecao, docId)) return;
    const antes = event.data?.before?.exists === true;
    const depois = event.data?.after?.exists === true;
    await registrarAlteracao(uid, colecao, docId, tipoDaMudanca(antes, depois));
  },
);

/**
 * Depósitos dos Objetivos ficam um nível abaixo
 * (`users/{uid}/goals/{goalId}/contributions/{id}`) — o gatilho central não
 * os vê. O registo sai em nome do objetivo-pai (`goals__{goalId}`, editado):
 * a tela do objetivo relê o que precisa.
 */
const alteracoesOnGoalContributionWrite = onDocumentWritten(
  {
    document: "users/{uid}/goals/{goalId}/contributions/{contribId}",
    region: "us-central1",
    memory: "256MiB",
    timeoutSeconds: 30,
  },
  async (event) => {
    const { uid, goalId } = event.params;
    await registrarAlteracao(uid, "goals", goalId, "editado");
  },
);

module.exports = {
  alteracoesOnGoalContributionWrite,
  IGNORAR,
  SETTINGS_IGNORAR,
  REGISTRA_EM_OUTRO_GATILHO,
  deveRegistrar,
  gatilhoCentralRegistra,
  idRegistro,
  tipoDaMudanca,
  registrarAlteracao,
  alteracoesOnUserSubdocWrite,
};
