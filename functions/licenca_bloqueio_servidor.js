/**
 * Bloqueio do plano PELO SERVIDOR (dono, 18/12/2026 — «não depender da data
 * do celular»).
 *
 * Todo dia (00h15, fuso de São Paulo) o servidor confere quem é pago e já
 * passou do fim do acesso — MESMA regra do app (`UserProfile`): vencimento +
 * 3 dias de carência, contados em dias civis de São Paulo pela HORA DO
 * SERVIDOR — e grava `planStatus: "vencido"` + `bloqueadoPeloServidorEm`. O
 * app já respeita `planStatus != "active"` (tela de bloqueio), então trocar a
 * data do celular não libera mais nada.
 *
 * NUNCA bloqueia: admin/master/editor de conteúdo, e-mails do dono, plano
 * grátis, sub-login (segue o titular), convênio (ASSEGO/parceria), quem o
 * master isentou (`isentoBloqueioServidor: true`), teste de novo usuário
 * (30 dias do cadastro), PIX/checkout aguardando confirmação, vencimento
 * futuro. Já bloqueado/cancelado por outro motivo (bloqueio manual): não
 * mexe. Dado faltando (pago sem vencimento legível): não mexe e alerta.
 *
 * Desbloqueio: o pagamento aprovado (`processMpPayment`), a compra da Apple
 * verificada e a «Editar vencimento» do master voltam `planStatus: active` e
 * apagam `bloqueadoPeloServidorEm` na hora.
 *
 * Estreia segura: `config/licenca_bloqueio_servidor` { modo: "ensaio" |
 * "ativo" } — padrão «ensaio» (só lista em `licenca_bloqueio_execucoes/{dia}`
 * e no log, não grava nada no usuário). Freio: se for bloquear mais de 20%
 * dos pagos num dia, PARA e alerta o master (`alertas_pagamento`).
 */
"use strict";

const P = require("./licenca_renovacao_puro");

const EMAILS_MASTER = new Set(["raihom@gmail.com", "isabelle.krdoso@gmail.com"]);
const DIAS_TESTE_NOVO_USUARIO = 30; // `UserProfile.newUserTrialDays`
const FREIO_FRACAO = 0.2;
const PROCESSAMENTO_MS = 24 * 3600 * 1000;

function data(v) {
  if (!v) return null;
  if (v instanceof Date) return Number.isNaN(v.getTime()) ? null : v;
  if (typeof v.toDate === "function") {
    try {
      return v.toDate();
    } catch (_) {
      return null;
    }
  }
  if (typeof v === "string" || typeof v === "number") {
    const d = new Date(v);
    return Number.isNaN(d.getTime()) ? null : d;
  }
  if (typeof v.seconds === "number") return new Date(v.seconds * 1000);
  return null;
}

/**
 * Decide o que fazer com UM usuário.
 * @param {object} u  dados de `users/{uid}`
 * @param {Date} agora hora do servidor
 * @param {object} [extra] { pagamentoPendenteEm: Date|null }
 * @returns {{acao: "bloquear"|"nada"|"alertar", motivo: string}}
 */
function decidirBloqueio(u, agora, extra = {}) {
  const d = u || {};
  const role = String(d.role || "").trim().toLowerCase();
  if (role === "admin" || role === "master" || role === "editor_conteudo") return { acao: "nada", motivo: "admin" };
  if (EMAILS_MASTER.has(String(d.email || "").trim().toLowerCase())) return { acao: "nada", motivo: "master" };
  const plan = String(d.plan || "").trim().toLowerCase();
  if (!plan || plan === "free") return { acao: "nada", motivo: "gratuito" };
  if (plan === "delegate" || String(d.principalUid || d.linkedPrincipalUid || "").trim()) {
    return { acao: "nada", motivo: "sub_login" };
  }
  if (plan === "premium_assego" || String(d.partnershipId || "").trim()) return { acao: "nada", motivo: "convenio" };
  if (d.isentoBloqueioServidor === true) return { acao: "nada", motivo: "liberacao_manual" };
  const status = String(d.planStatus || "active").trim().toLowerCase();
  if (status !== "active" && status !== "ativo") return { acao: "nada", motivo: "ja_bloqueado" };
  const criado = data(d.createdAt);
  if (criado && agora.getTime() - criado.getTime() < DIAS_TESTE_NOVO_USUARIO * 86400000) {
    return { acao: "nada", motivo: "teste_novo_usuario" };
  }
  const pend = extra.pagamentoPendenteEm;
  if (pend && agora.getTime() - pend.getTime() < PROCESSAMENTO_MS) return { acao: "nada", motivo: "pagamento_em_processamento" };
  const venc = data(d.licenseExpiresAt);
  if (!venc) return { acao: "alertar", motivo: "sem_vencimento" };
  const sit = P.situacaoLicenca(venc, agora);
  if (sit === "bloqueada") return { acao: "bloquear", motivo: "carencia_terminou" };
  return { acao: "nada", motivo: sit === "carencia" ? "carencia" : "em_dia" };
}

/** Freio: bloquear mais de 20% dos pagos num dia = algo errado. */
function freioAcionado(qtdBloquear, qtdPagos, fracao = FREIO_FRACAO) {
  if (qtdBloquear <= 0) return false;
  if (!(qtdPagos > 0)) return true;
  return qtdBloquear / qtdPagos > fracao;
}

function lerModo(doc) {
  return String((doc || {}).modo || "").trim().toLowerCase() === "ativo" ? "ativo" : "ensaio";
}

/** Campos que DESBLOQUEIAM (pagamento aprovado / liberação do master). */
function camposDesbloqueio(FieldValue) {
  return { planStatus: "active", bloqueadoPeloServidorEm: FieldValue.delete(), bloqueioServidor: FieldValue.delete() };
}

/**
 * Execução diária. `deps` = { admin, agora? }.
 * Lê só quem venceu há mais de 3 dias (consulta por `licenseExpiresAt`).
 */
async function executarBloqueioServidor(deps) {
  const { admin } = deps;
  const db = admin.firestore();
  const agora = deps.agora || new Date();
  const dia = agora.toLocaleDateString("en-CA", { timeZone: "America/Sao_Paulo" });
  const cfg = await db.doc("config/licenca_bloqueio_servidor").get().catch(() => null);
  const modo = lerModo(cfg && cfg.exists ? cfg.data() : null);

  // Venceu há mais de 3 dias (folga de 1 dia: a decisão fina é a pura).
  const corte = new Date(agora.getTime() - (P.CARENCIA_DIAS + 1) * 86400000 + 86400000);
  const snap = await db.collection("users")
    .where("licenseExpiresAt", "<", admin.firestore.Timestamp.fromDate(corte))
    .get();
  // Pagos = vencimento no último ano ou no futuro (base do freio).
  const umAno = new Date(agora.getTime() - 365 * 86400000);
  const pagosAgg = await db.collection("users")
    .where("licenseExpiresAt", ">=", admin.firestore.Timestamp.fromDate(umAno))
    .count().get();
  const qtdPagos = pagosAgg.data().count || 0;

  const bloquear = [];
  const alertar = [];
  for (const doc of snap.docs) {
    const u = doc.data() || {};
    let pendEm = null;
    if (String(u.planStatus || "active").toLowerCase() === "active") {
      try {
        const p = await doc.ref.collection("pending_payment").doc("current").get();
        if (p.exists) pendEm = data((p.data() || {}).createdAt) || agora;
      } catch (_) {}
    }
    const r = decidirBloqueio(u, agora, { pagamentoPendenteEm: pendEm });
    if (r.acao === "bloquear") bloquear.push({ uid: doc.id, venc: data(u.licenseExpiresAt) });
    else if (r.acao === "alertar") alertar.push({ uid: doc.id, motivo: r.motivo });
  }

  const freio = freioAcionado(bloquear.length, qtdPagos);
  const registro = {
    dia,
    modo,
    qtdPagos,
    qtdBloquear: bloquear.length,
    uids: bloquear.slice(0, 500).map((b) => b.uid),
    alertar: alertar.slice(0, 200),
    freio,
    em: admin.firestore.FieldValue.serverTimestamp(),
  };
  await db.collection("licenca_bloqueio_execucoes").doc(dia).set(registro, { merge: true });
  if (alertar.length) {
    await db.collection("alertas_pagamento").doc(`bloqueio_dados_${dia}`).set(
      { tipo: "bloqueio_dados_faltando", dia, itens: alertar.slice(0, 200), resolvido: false, createdAt: admin.firestore.FieldValue.serverTimestamp() },
      { merge: true },
    );
  }
  if (freio) {
    await db.collection("alertas_pagamento").doc(`bloqueio_freio_${dia}`).set(
      { tipo: "bloqueio_freio", dia, qtdBloquear: bloquear.length, qtdPagos, resolvido: false, createdAt: admin.firestore.FieldValue.serverTimestamp() },
      { merge: true },
    );
    console.error(`[bloqueioServidor] FREIO: ${bloquear.length} de ${qtdPagos} pagos — nada gravado.`);
    return { modo, freio: true, bloqueados: 0, candidatos: bloquear.length, qtdPagos };
  }
  if (modo !== "ativo") {
    console.log(`[bloqueioServidor] ENSAIO: bloquearia ${bloquear.length} (pagos=${qtdPagos}).`);
    return { modo, freio: false, bloqueados: 0, candidatos: bloquear.length, qtdPagos };
  }
  let feitos = 0;
  for (const b of bloquear) {
    const ref = db.doc(`users/${b.uid}`);
    // Transação: confere de novo (pagou no meio do caminho = não bloqueia).
    const ok = await db.runTransaction(async (tx) => {
      const s = await tx.get(ref);
      const r = decidirBloqueio(s.data() || {}, deps.agora || new Date());
      if (r.acao !== "bloquear") return false;
      tx.update(ref, {
        planStatus: "vencido",
        bloqueadoPeloServidorEm: admin.firestore.FieldValue.serverTimestamp(),
        bloqueioServidor: { motivo: "carencia_terminou", vencimento: s.get("licenseExpiresAt") || null, dia },
      });
      return true;
    }).catch((e) => {
      console.warn(`[bloqueioServidor] ${b.uid}:`, (e && e.message) || e);
      return false;
    });
    if (ok) feitos += 1;
  }
  console.log(`[bloqueioServidor] ATIVO: bloqueados ${feitos} de ${bloquear.length} (pagos=${qtdPagos}).`);
  return { modo, freio: false, bloqueados: feitos, candidatos: bloquear.length, qtdPagos };
}

module.exports = {
  decidirBloqueio,
  freioAcionado,
  lerModo,
  camposDesbloqueio,
  executarBloqueioServidor,
  FREIO_FRACAO,
};
