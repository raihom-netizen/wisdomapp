"use strict";

/**
 * «Conectar ao meu Mercado Pago» — OAuth OFICIAL do Mercado Pago, sem custo
 * (sem Pluggy/Polp nesta conta). Cada usuário conecta a conta DELE. 29/11/2026.
 *
 * Base: Controle Total `functions/mp_extrato_oauth.js`, adaptado às regras do
 * WisdomApp (pedido do dono):
 *   • a conta Mercado Pago do dono recebe também de OUTROS projetos
 *     (Controle Total, Gestão Yahweh, MoovaUp) → ENTRADAS nunca são lançadas
 *     daqui. As vendas do WisdomApp já entram pelo servidor das vendas; aqui só
 *     CONCILIAMOS (metadata `app/ct_integration = wisdomapp` × outros);
 *   • SAÍDAS (o que a pessoa pagou com o Mercado Pago, `payer.id = ela`) entram
 *     como DESPESA paga, uma vez só (id `mpext_<pagamento>` via create), já na
 *     categoria: regra aprendida do usuário (`settings/config_categorias`) ›
 *     palavras-chave dele › léxico do CT (`lexico_categorias.js`) › «Outros»;
 *   • SALDO REAL (29/11/2026): `/users/{id}/mercadopago_account/balance` dá 403
 *     com o token do usuário; o RELATÓRIO DE LIBERAÇÕES (release_report) dá —
 *     o último BALANCE_AMOUNT do CSV vira `mpExtrato.saldoReal` (ver etapaSaldoReal).
 *     O mesmo CSV traz as SAÍDAS sem pagamento (Pix enviado, saque,
 *     transferência, boleto) → despesa `mprel_<SOURCE_ID>`.
 *
 * Fluxo OAuth (docs: https://www.mercadopago.com.br/developers/pt/docs/security/oauth):
 *   1. `ctMpExtratoConectar` → link `auth.mercadopago.com/authorization` com
 *      `state` (15 min, uso único) em `mp_oauth_states` (sem regra = negado).
 *   2. `mpExtratoRetorno?code&state` → POST /oauth/token (code vale 10 min).
 *      Token (180 dias, renova com refresh_token) em
 *      `users/{uid}/private/mp_extrato_{contaId}` — `private` é negado ao
 *      cliente nas regras.
 *   3. `ctMpExtratoSincronizar` + `mpExtratoRotina` (3×/dia) leem
 *      GET /v1/payments/search.
 *
 * Aplicação: a do DONO já cadastrada no admin (client_id/secret em
 * `loadMpAdminConfigFromDb().owner`). Redirect URL a cadastrar no painel do MP:
 *   https://us-central1-wisdomapp-b9e98.cloudfunctions.net/mpExtratoRetorno
 * (ou outra em `app_config_private/mp_extrato_oauth.redirectUri`).
 *
 * Sócio: a autorização da DIVISÃO (mp_split_oauth.js) é da mesma aplicação e
 * dá token da conta dele — `usarDivisao: true` reaproveita esse token (só
 * leitura, nunca altera o doc da divisão): um consentimento serve aos dois.
 */

const crypto = require("crypto");
const lexico = require("./lexico_categorias");
// «Aprender» igual ao Controle Total (08/12/2026) — só com a chave LIGADA.
// Desligada, esta sincronização grava exatamente o que gravava antes.
const chaveConexoes = require("./conexoes_bancarias_chave");
const aprender = require("./open_finance_aprender");

const MP = "https://api.mercadopago.com";
const DIA = 24 * 3600 * 1000;
const STATES = "mp_oauth_states";
const CONEXOES = "mp_extrato_conexoes";
const PARTNER_OAUTH_DOC = "secure_config/mercado_pago_partner_oauth";
const SPLIT_CFG_DOC = "secure_config/mercado_pago_split";
const APP_FINANCE_URL = "https://wisdomapp-b9e98.web.app/?tab=financeiro";
const JANELA_DIAS = 35;
const WISDOM_MARCAS = new Set(["wisdomapp", "wisdom", "wisdom_app"]);
/** Relatório de liberações (released money) — saldo real + saídas sem /payments. */
const RR = "/v1/account/release_report";
const RR_DIAS = 10;
const RR_COLUNAS = [
  "DATE", "SOURCE_ID", "EXTERNAL_REFERENCE", "RECORD_TYPE", "DESCRIPTION",
  "NET_CREDIT_AMOUNT", "NET_DEBIT_AMOUNT", "GROSS_AMOUNT", "MP_FEE_AMOUNT",
  "BALANCE_AMOUNT", "PAYMENT_METHOD", "PAYMENT_METHOD_TYPE", "TRANSACTION_DATE", "CURRENCY",
];

/** Pagamentos que são das VENDAS (estorno, devolução…), não gasto da pessoa. */
const RE_MOVIMENTO_DE_VENDA = /tarifa|comiss|devolu|estorno|reembols|chargeback|contesta|mediac/;

const num = (v) => (typeof v === "number" ? v : Number(v) || 0);
const dinheiro = (v) => Math.round(num(v) * 100) / 100;

function semAcento(s) {
  return String(s || "").normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase();
}

/** «PIX PADARIA DO ZE 12/11» → «PADARIA DO ZE» (chave da regra aprendida). */
function chaveComerciante(desc) {
  let t = semAcento(desc).toUpperCase();
  t = t.replace(/\bMERCADO ?PAGO\b/g, " ");
  t = t.replace(/\b(PIX|TED|DOC|PAGAMENTO|PAGTO|PGTO|COMPRA|DEBITO|QR ?CODE|QR|TRANSFERENCIA|ENVIADO|ENVIADA|PARA|EM|DE|NO|NA)\b/g, " ");
  t = t.replace(/[0-9][0-9/:.\-*]*/g, " ").replace(/[^A-Z ]/g, " ").replace(/\s+/g, " ").trim();
  return t.slice(0, 60);
}

/** Igual a `isMercadoPagoPaymentFromControleTotalApp` (index.js): marcas da metadata. */
function origemDoPagamento(p) {
  const m = (p && p.metadata) || {};
  const marcas = [m.app, m.ct_integration, m.appId, m.app_id, m.integration]
    .map((v) => String(v || "").trim().toLowerCase()).filter(Boolean);
  if (marcas.length && marcas.every((x) => WISDOM_MARCAS.has(x))) return "wisdom";
  if (/wisdom/.test(semAcento(p && (p.description || p.external_reference)))) return "wisdom";
  return "outros";
}

module.exports = function criarMpExtrato(deps) {
  const {
    admin, functions, onCall, onRequest, onSchedule,
    loadMpAdminConfigFromDb, ensureUserCustomCategoryIfNeeded,
  } = deps;
  const HttpsError = functions.https.HttpsError;
  const db = () => admin.firestore();
  const FieldValue = admin.firestore.FieldValue;
  const Timestamp = admin.firestore.Timestamp;

  const refToken = (uid, contaId) => db().doc(`users/${uid}/private/mp_extrato_${contaId}`);
  const refConta = (uid, contaId) => db().doc(`users/${uid}/finance_accounts/${contaId}`);
  const refRegistro = (uid, contaId) => db().doc(`${CONEXOES}/${uid}__${contaId}`);

  /** 00:00 de hoje em Brasília (UTC−3, sem horário de verão desde 2019): importa os gastos do dia da conexão. */
  function inicioDoDiaBrasilia() {
    const ymd = new Intl.DateTimeFormat("en-CA", { timeZone: "America/Sao_Paulo" }).format(new Date());
    return Timestamp.fromDate(new Date(`${ymd}T00:00:00-03:00`));
  }

  function retornoPadrao() {
    const p = process.env.GCLOUD_PROJECT || process.env.GCP_PROJECT || "wisdomapp-b9e98";
    return `https://us-central1-${p}.cloudfunctions.net/mpExtratoRetorno`;
  }

  async function config() {
    const [cfg, priv] = await Promise.all([
      loadMpAdminConfigFromDb(),
      db().doc("app_config_private/mp_extrato_oauth").get().catch(() => null),
    ]);
    const p = priv && priv.exists ? priv.data() || {} : {};
    return {
      clientId: String((cfg.owner && cfg.owner.clientId) || "").trim(),
      clientSecret: String((cfg.owner && cfg.owner.clientSecret) || "").trim(),
      redirectUri: String(p.redirectUri || "").trim() || retornoPadrao(),
    };
  }

  const esperar = (ms) => new Promise((ok) => setTimeout(ok, ms));

  /**
   * fetch com prazo (20 s) e nova tentativa em 429 / 5xx / rede (até 4×,
   * espera 1 s, 2 s, 4 s ou o `Retry-After`). Erro sai com `.status` e
   * `.codigo` (ex.: `invalid_grant`) — o usuário só vê mensagem amigável.
   */
  async function mpFetch(url, opcoes) {
    let ultimo;
    for (let tentativa = 0; tentativa < 4; tentativa++) {
      const ctrl = new AbortController();
      const prazo = setTimeout(() => ctrl.abort(), 20000);
      try {
        const { texto, ...resto } = opcoes || {};
        const r = await fetch(url, { ...resto, signal: ctrl.signal });
        const corpo = await r.text().catch(() => "");
        let j = {};
        try {
          j = corpo ? JSON.parse(corpo) : {};
        } catch (_) {
          j = {};
        }
        if (r.ok) return texto ? corpo : j;
        const e = new Error(`MP ${r.status}: ${j.message || j.error || "falha"}`);
        e.status = r.status;
        e.codigo = String(j.error || j.code || "");
        if (r.status !== 429 && r.status < 500) throw e;
        ultimo = e;
        const ra = Number(r.headers.get("retry-after"));
        if (tentativa < 3) await esperar(Number.isFinite(ra) && ra > 0 ? Math.min(ra, 10) * 1000 : 1000 * 2 ** tentativa);
      } catch (e) {
        if (e.status && e.status !== 429 && e.status < 500) throw e;
        ultimo = e;
        if (tentativa < 3) await esperar(1000 * 2 ** tentativa);
      } finally {
        clearTimeout(prazo);
      }
    }
    throw ultimo || new Error("MP sem resposta");
  }

  /** POST /oauth/token — JSON, como no exemplo oficial (docs › OAuth › creation/renewal). */
  const postToken = (corpo) => mpFetch(`${MP}/oauth/token`, {
    method: "POST",
    headers: { "Content-Type": "application/json", Accept: "application/json" },
    body: JSON.stringify(corpo),
  });

  const getMp = (caminho, token) => mpFetch(`${MP}${caminho}`, {
    headers: { Authorization: `Bearer ${token}`, Accept: "application/json" },
  });

  /** Alerta técnico para o admin (o usuário nunca vê código). */
  async function alertar(codigo, detalhe, extra = {}) {
    try {
      const dia = new Date().toISOString().slice(0, 10);
      await db().collection("mp_extrato_alertas").doc(`${dia}_${codigo}`).set({
        codigo, detalhe: String(detalhe || "").slice(0, 300), dia, ...extra,
        vezes: FieldValue.increment(1), ultimaEm: FieldValue.serverTimestamp(),
      }, { merge: true });
    } catch (_) {}
    console.warn(`[mp_extrato] ${codigo}:`, detalhe);
  }

  function exigirLogin(req) {
    const uid = req.auth && req.auth.uid;
    if (!uid) throw new HttpsError("unauthenticated", "Entre na sua conta.");
    return uid;
  }

  /**
   * Dono dos dados. Sub-login (quem usa o Financeiro do titular) manda
   * `titularUid` e age NO TITULAR — a mesma conexão, nunca uma segunda.
   * Mesma regra de `isDelegateFor` (firestore.rules).
   */
  async function titular(req) {
    const uid = exigirLogin(req);
    const pedido = String((req.data && req.data.titularUid) || "").trim();
    if (!pedido || pedido === uid) return { uid, delegado: false, quem: uid };
    if (pedido.includes("/")) throw new HttpsError("invalid-argument", "Titular inválido.");
    const email = String(req.auth.token?.email || "").trim().toLowerCase();
    if (!email || req.auth.token?.email_verified !== true) {
      throw new HttpsError("permission-denied", "Confirme o seu e-mail para usar o Financeiro do titular.");
    }
    const [idx, dono] = await Promise.all([
      db().doc(`delegate_email_index/${email}`).get(),
      db().doc(`users/${pedido}`).get(),
    ]);
    const i = idx.exists ? idx.data() || {} : {};
    const d = dono.exists ? dono.data() || {} : {};
    const lista = Array.isArray(d.authorizedDelegateEmails) ? d.authorizedDelegateEmails.map((x) => String(x).toLowerCase()) : [];
    const listado = lista.includes(email) || String(d.authorizedDelegateEmail || "").toLowerCase() === email;
    if (i.active !== true || String(i.principalUid || "") !== pedido || !listado) {
      throw new HttpsError("permission-denied", "Você não tem acesso ao Financeiro deste titular.");
    }
    return { uid: pedido, delegado: true, quem: uid };
  }

  function idValido(contaId) {
    const c = String(contaId || "").trim();
    if (!c || c.length > 120 || c.includes("/")) throw new HttpsError("invalid-argument", "Conta inválida.");
    return c;
  }

  const ehContaMp = (d) => String(d.presetId || "") === "mercadopago" ||
    semAcento(d.nickname || "").includes("mercado pago");

  /** Conta «Mercado Pago» do usuário; cria quando ainda não existe. */
  async function contaMercadoPago(uid, contaId, { criar = false } = {}) {
    if (contaId) {
      const id = idValido(contaId);
      const s = await refConta(uid, id).get();
      if (!s.exists) throw new HttpsError("not-found", "Conta não encontrada no Financeiro.");
      if (!ehContaMp(s.data() || {})) throw new HttpsError("failed-precondition", "Esta conta não é a do Mercado Pago.");
      return id;
    }
    const q = await db().collection(`users/${uid}/finance_accounts`).where("presetId", "==", "mercadopago").limit(1).get();
    if (!q.empty) return q.docs[0].id;
    if (!criar) return null;
    const ref = db().collection(`users/${uid}/finance_accounts`).doc();
    await ref.set({
      presetId: "mercadopago",
      productType: "checking",
      nickname: "Mercado Pago",
      sortOrder: 999,
      bankCompeCode: "323",
      criadaPor: "mp_extrato",
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
    return ref.id;
  }

  let idDonoCache = null;
  /** user_id da conta Mercado Pago do DONO (access token da aplicação no admin). */
  async function mpUserIdDoDono() {
    if (idDonoCache && Date.now() < idDonoCache.ate) return idDonoCache.id;
    try {
      const cfg = await loadMpAdminConfigFromDb();
      const tk = String((cfg.owner && cfg.owner.accessToken) || "").trim();
      const id = tk ? String((await getMp("/users/me", tk)).id || "") : "";
      idDonoCache = { id, ate: Date.now() + 6 * 3600 * 1000 };
      return id;
    } catch (_) {
      return "";
    }
  }

  async function uidEhSocio(uid) {
    const s = await db().doc(SPLIT_CFG_DOC).get();
    return !!s.exists && String((s.data() || {}).partnerAppUid || "").trim() === uid;
  }

  /** O usuário é o sócio cadastrado na divisão? (mesma regra de mp_split_oauth.js) */
  async function ehSocioDaDivisao(req) {
    const s = await db().doc(SPLIT_CFG_DOC).get();
    const c = s.exists ? s.data() || {} : {};
    const uidCfg = String(c.partnerAppUid || "").trim();
    const emailCfg = String(c.partnerAppEmail || "").trim().toLowerCase();
    const email = String(req.auth.token?.email || "").trim().toLowerCase();
    const verificado = req.auth.token?.email_verified === true;
    return !!uidCfg && uidCfg === req.auth.uid && (!emailCfg || (emailCfg === email && verificado));
  }

  async function tokenDaDivisao() {
    const s = await db().doc(PARTNER_OAUTH_DOC).get();
    const p = s.exists ? s.data() || {} : {};
    const vence = p.expiresAt && p.expiresAt.toMillis ? p.expiresAt.toMillis() : 0;
    if (!p.access_token || p.disconnected === true || p.authRevoked === true || (vence && vence < Date.now())) return null;
    return { token: String(p.access_token), mpUserId: String(p.user_id || "") };
  }

  async function tokenValido(uid, contaId) {
    const reg = await refRegistro(uid, contaId).get();
    if (reg.exists && (reg.data() || {}).fonte === "divisao") return tokenDaDivisao();
    const ref = refToken(uid, contaId);
    const s = await ref.get();
    if (!s.exists) return null;
    const d = s.data() || {};
    const vence = d.expiraEm && d.expiraEm.toMillis ? d.expiraEm.toMillis() : 0;
    // Renova 20 dias antes dos 180 (docs › OAuth › renewal). O refresh_token
    // GIRA a cada renovação: trava (lease de 60 s) para duas execuções ao
    // mesmo tempo não gastarem o mesmo refresh_token.
    if (!(vence && vence - Date.now() < 20 * DIA && d.refreshToken)) {
      if (vence && vence < Date.now()) return null;
      return { token: d.accessToken, mpUserId: d.mpUserId };
    }
    const peguei = await db().runTransaction(async (t) => {
      const x = await t.get(ref);
      const l = x.exists && x.data().renovandoAte ? x.data().renovandoAte.toMillis() : 0;
      if (l > Date.now()) return false;
      t.set(ref, { renovandoAte: Timestamp.fromMillis(Date.now() + 60000) }, { merge: true });
      return true;
    });
    if (!peguei) {
      await esperar(3000);
      const x = (await ref.get()).data() || {};
      return x.accessToken ? { token: x.accessToken, mpUserId: x.mpUserId } : null;
    }
    try {
      const cfg = await config();
      const tk = await postToken({
        client_id: cfg.clientId,
        client_secret: cfg.clientSecret,
        grant_type: "refresh_token",
        refresh_token: d.refreshToken,
      });
      if (!tk.access_token) throw new Error("renovação sem access_token");
      await ref.set({
        accessToken: tk.access_token,
        refreshToken: String(tk.refresh_token || d.refreshToken),
        expiraEm: Timestamp.fromMillis(Date.now() + num(tk.expires_in || 15552000) * 1000),
        renovadoEm: FieldValue.serverTimestamp(),
        renovandoAte: FieldValue.delete(),
      }, { merge: true });
      return { token: tk.access_token, mpUserId: d.mpUserId };
    } catch (e) {
      await ref.set({ renovandoAte: FieldValue.delete() }, { merge: true }).catch(() => {});
      if (e.codigo === "invalid_grant" || e.status === 400 || e.status === 401) {
        // Autorização revogada/vencida: só um novo consentimento resolve.
        await alertar("refresh_invalid_grant", e.message, { uid, contaId });
        await ref.delete().catch(() => {});
        return null;
      }
      await alertar("refresh_falhou", e.message, { uid, contaId });
      // Ainda dentro do prazo: segue com o token atual e tenta de novo depois.
      return vence > Date.now() ? { token: d.accessToken, mpUserId: d.mpUserId } : null;
    }
  }

  async function buscarPagamentos(token, filtro, dias) {
    const fim = new Date();
    const ini = new Date(Date.now() - dias * DIA);
    const out = [];
    for (let offset = 0; offset < 1000; offset += 100) {
      const q = new URLSearchParams({
        sort: "date_created", criteria: "desc", range: "date_created",
        begin_date: ini.toISOString(), end_date: fim.toISOString(), limit: "100", offset: String(offset), ...filtro,
      });
      const j = await getMp(`/v1/payments/search?${q.toString()}`, token);
      const r = Array.isArray(j.results) ? j.results : [];
      out.push(...r);
      if (r.length < 100) break;
    }
    return out;
  }

  async function regrasDoUsuario(uid) {
    try {
      const s = await db().doc(`users/${uid}/settings/config_categorias`).get();
      const d = s.exists ? s.data() || {} : {};
      const learned = (Array.isArray(d.learned) ? d.learned : [])
        .map((x) => ({ frag: semAcento(x && x.fragment).toUpperCase().trim(), cat: String((x && x.category) || "").trim() }))
        .filter((x) => x.frag.length >= 3 && x.cat);
      const kw = [];
      if (d.keywordToCategory && typeof d.keywordToCategory === "object") {
        for (const [k, v] of Object.entries(d.keywordToCategory)) {
          const kk = semAcento(k).toUpperCase().trim();
          if (kk.length >= 3 && v) kw.push({ frag: kk, cat: String(v).trim() });
        }
      }
      return { learned, kw };
    } catch (_) {
      return { learned: [], kw: [] };
    }
  }

  function categorizar(desc, regras) {
    const up = semAcento(desc).toUpperCase();
    // A regra mais NOVA vence (o app só acrescenta com arrayUnion).
    for (let i = regras.learned.length - 1; i >= 0; i--) {
      if (up.includes(regras.learned[i].frag)) return { cat: regras.learned[i].cat, origem: "regra" };
    }
    for (const r of regras.kw) if (up.includes(r.frag)) return { cat: r.cat, origem: "palavra" };
    const hit = lexico.classificar(desc, { direcao: "expense" });
    if (hit && hit.category && hit.type === "expense") return { cat: hit.category, origem: "lexico" };
    return { cat: "Outros", origem: "padrao" };
  }

  /**
   * Chave LIGADA (conexoes_bancarias_chave.js): decisor do «aprender» (regra por
   * CPF/nome › categorizar de sempre; cliente/fornecedor aprendido; contraparte).
   * Desligada: null — nada muda.
   */
  async function decisorSeLigado(uid, regras) {
    if (!chaveConexoes.ligadas()) return null;
    try {
      return await aprender.criarDecisor(db(), uid, {
        categorizarPadrao: (desc, credito) => {
          if (!credito) return categorizar(desc, regras);
          const hit = lexico.classificar(desc, { direcao: "income" });
          if (hit && hit.category && hit.type === "income") return { cat: hit.category, origem: "lexico" };
          return { cat: "Outros", origem: "padrao" };
        },
      });
    } catch (e) {
      console.warn("[mp_extrato] decisor:", (e && e.message) || e);
      return null;
    }
  }

  /** Campos do «aprender» para um pagamento do MP ({} com a chave desligada). */
  async function camposAprendidos(decisor, p, desc, credito) {
    if (!decisor) return {};
    try {
      const cp = aprender.contraparteDoPagamento(p, credito);
      const f = await decisor.decidir({
        descricao: aprender.descricaoSemMp(desc),
        credito,
        contraparteNome: cp.nome,
        doc: cp.doc,
        docTipo: cp.tipo,
        forma: aprender.formaDoPagamento(p),
      });
      if (cp.banco) f.contraparteBanco = cp.banco.slice(0, 80);
      f.descriptionOriginal = aprender.descricaoSemMp(desc).slice(0, 140);
      return f;
    } catch (e) {
      console.warn("[mp_extrato] aprender:", (e && e.message) || e);
      return {};
    }
  }

  function descricaoDoPagamento(p) {
    const itens = p.additional_info && Array.isArray(p.additional_info.items) ? p.additional_info.items : [];
    const loja = String((p.collector && (p.collector.nickname || p.collector.first_name)) || p.statement_descriptor || "").trim();
    const d = String(p.description || (itens[0] && itens[0].title) || "").trim();
    return [d, loja].filter(Boolean).join(" · ") || "Pagamento Mercado Pago";
  }

  // ── Relatório de LIBERAÇÕES (saldo real) ─────────────────────────────────
  // Docs: https://www.mercadopago.com.br/developers/pt/docs/checkout-api/additional-content/reports/released-money/api
  // e …/released-money/report-fields. Fluxo: config (POST/GET/PUT
  // /v1/account/release_report/config) → POST /v1/account/release_report
  // {begin_date,end_date em ISO UTC} (202, assíncrono) → GET …/list até o item
  // ficar «processed» → GET …/release_report/{file_name} (CSV). BALANCE_AMOUNT =
  // saldo total que sobra logo depois de cada movimento. Medido 29/11/2026 com
  // o token OAuth do dono: …/list 200, …/config 404 (config_not_found_for_user),
  // /users/{id}/mercadopago_account/balance 403 (não serve).
  const enviarMp = (metodo, caminho, token, corpo) => mpFetch(`${MP}${caminho}`, {
    method: metodo,
    headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json", Accept: "application/json" },
    body: corpo === undefined ? undefined : JSON.stringify(corpo),
  });

  const baixarMp = (caminho, token) => mpFetch(`${MP}${caminho}`, {
    headers: { Authorization: `Bearer ${token}`, Accept: "text/csv, text/plain, */*" },
    texto: true,
  });

  /** Sem agendamento (nunca chamamos POST …/schedule) e sem e-mail ao usuário. */
  async function garantirConfigRelatorio(token, mpUserId) {
    let cfg = null;
    try {
      cfg = await getMp(`${RR}/config`, token);
    } catch (e) {
      if (e.status !== 404) throw e;
    }
    if (cfg && Array.isArray(cfg.columns)) {
      const tem = new Set(cfg.columns.map((c) => String((c && c.key) || "").toUpperCase()));
      const faltam = RR_COLUNAS.filter((k) => !tem.has(k));
      if (!faltam.length) return cfg;
      // Config que a pessoa já tinha: só ACRESCENTA as colunas que faltam,
      // mantém prefixo, fuso, e-mails e frequência dela (PUT = mesmo corpo do POST).
      const corpo = { columns: [...cfg.columns.map((c) => ({ key: c.key })), ...faltam.map((key) => ({ key }))] };
      for (const k of ["file_name_prefix", "include_withdrawal_at_end", "execute_after_withdrawal", "display_timezone",
        "notification_email_list", "frequency", "separator", "report_translation", "check_available_balance", "compensate_detail"]) {
        if (cfg[k] !== undefined && cfg[k] !== null) corpo[k] = cfg[k];
      }
      try {
        return await enviarMp("PUT", `${RR}/config`, token, corpo);
      } catch (e) {
        await alertar("release_config_put", e.message);
        return cfg; // segue com as colunas que existem
      }
    }
    const base = {
      file_name_prefix: `wisdomapp-saldo-${String(mpUserId || "conta").replace(/[^0-9A-Za-z]/g, "").slice(0, 30) || "conta"}`,
      include_withdrawal_at_end: false,
      execute_after_withdrawal: false,
      display_timezone: "GMT-03", // formato da doc («GMT-04»); Brasília sem horário de verão
      frequency: { hour: 0, type: "monthly", value: 1 }, // exigido no corpo; o agendamento fica DESLIGADO
      columns: RR_COLUNAS.map((key) => ({ key })),
    };
    try {
      return await enviarMp("POST", `${RR}/config`, token, { ...base, notification_email_list: [] });
    } catch (e) {
      if (e.status !== 400) throw e;
      // Alguns perfis recusam a lista vazia: sem o campo também não manda e-mail.
      return await enviarMp("POST", `${RR}/config`, token, base);
    }
  }

  /** CSV com aspas; separador detectado na 1.ª linha (padrão da doc: vírgula). */
  function lerCsv(texto) {
    const t = String(texto || "").replace(/^﻿/, "");
    const primeira = t.split(/\r?\n/, 1)[0] || "";
    const sep = [";", ",", "\t"].map((x) => [x, primeira.split(x).length]).sort((a, b) => b[1] - a[1])[0][0];
    const linhas = [];
    let campo = "";
    let linha = [];
    let aspas = false;
    for (let i = 0; i < t.length; i++) {
      const c = t[i];
      if (aspas) {
        if (c === "\"") {
          if (t[i + 1] === "\"") {
            campo += "\"";
            i++;
          } else aspas = false;
        } else campo += c;
      } else if (c === "\"") aspas = true;
      else if (c === sep) {
        linha.push(campo);
        campo = "";
      } else if (c === "\n" || c === "\r") {
        if (c === "\r" && t[i + 1] === "\n") i++;
        linha.push(campo);
        campo = "";
        if (linha.some((x) => x.trim() !== "")) linhas.push(linha);
        linha = [];
      } else campo += c;
    }
    linha.push(campo);
    if (linha.some((x) => x.trim() !== "")) linhas.push(linha);
    return linhas;
  }

  /** «1234.56», «-1.234,56», «1,234.56», «R$ 10,00» → número; vazio → null. */
  function numCsv(v) {
    let s = String(v === undefined || v === null ? "" : v).trim().replace(/R\$|\s/g, "");
    if (!s) return null;
    if (/,\d{1,2}$/.test(s)) s = s.replace(/\./g, "").replace(",", ".");
    else s = s.replace(/,/g, "");
    const n = Number(s);
    return Number.isFinite(n) ? n : null;
  }

  /** `yyyy-MM-dd'T'HH:mm:ssZ` (doc) — aceita «-0300», «-03:00», «Z» ou sem fuso (= Brasília). */
  function dataCsv(v) {
    let s = String(v || "").trim();
    if (!s) return null;
    s = s.replace(/([+-]\d{2})(\d{2})$/, "$1:$2");
    if (/^\d{4}-\d{2}-\d{2}$/.test(s)) s += "T00:00:00-03:00";
    else if (/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(:\d{2}(\.\d+)?)?$/.test(s)) s += "-03:00";
    const d = new Date(s);
    return Number.isFinite(d.getTime()) ? d : null;
  }

  /** Linhas do CSV como objetos {DATE, SOURCE_ID, …}. Cabeçalho traduzido → usa a ordem das colunas da config. */
  function linhasDoRelatorio(texto, colunasCfg) {
    const brutas = lerCsv(texto);
    if (!brutas.length) return [];
    const cab = brutas[0].map((h) => semAcento(h).toUpperCase().trim().replace(/[^A-Z0-9]+/g, "_").replace(/^_|_$/g, ""));
    const reconhece = cab.filter((h) => RR_COLUNAS.includes(h)).length >= 3;
    const nomes = reconhece ? cab : (colunasCfg.length === cab.length ? colunasCfg : null);
    if (!nomes) return [];
    return brutas.slice(1).map((l) => {
      const o = {};
      nomes.forEach((k, i) => {
        o[k] = String(l[i] === undefined ? "" : l[i]).trim();
      });
      return o;
    });
  }

  /**
   * Saldo DISPONÍVEL no fim do período: último BALANCE_AMOUNT preenchido (o CSV
   * vem em ordem cronológica). Sem a coluna: saldo inicial + créditos − débitos.
   */
  function saldoDoRelatorio(linhas) {
    const uteis = linhas.filter((l) => semAcento(l.RECORD_TYPE) !== "total");
    let ultimo = null;
    for (const l of uteis) {
      const b = numCsv(l.BALANCE_AMOUNT);
      if (b !== null) ultimo = { valor: b, quando: dataCsv(l.DATE) };
    }
    if (!ultimo) {
      const tot = linhas.find((l) => semAcento(l.RECORD_TYPE) === "total" && numCsv(l.BALANCE_AMOUNT) !== null);
      if (tot) ultimo = { valor: numCsv(tot.BALANCE_AMOUNT), quando: dataCsv(tot.DATE) };
    }
    if (!ultimo) {
      const ini = uteis.find((l) => semAcento(l.RECORD_TYPE) === "initial_available_balance");
      if (!ini) return null;
      let v = (numCsv(ini.NET_CREDIT_AMOUNT) || 0) - (numCsv(ini.NET_DEBIT_AMOUNT) || 0);
      let quando = dataCsv(ini.DATE);
      for (const l of uteis) {
        if (l === ini || semAcento(l.RECORD_TYPE) === "available_balance") continue;
        v += (numCsv(l.NET_CREDIT_AMOUNT) || 0) - (numCsv(l.NET_DEBIT_AMOUNT) || 0);
        quando = dataCsv(l.DATE) || quando;
      }
      ultimo = { valor: v, quando };
    }
    return { valor: dinheiro(ultimo.valor), quando: ultimo.quando };
  }

  /**
   * «Saldo inicial» automático ao conectar (dono, 29/11/2026): um lançamento só
   * (`mp_saldo_inicial`, create — nunca reescreve), datado 1 s antes do início da
   * importação, = saldo do Mercado Pago naquele instante (relatório de
   * liberações) − o que o app já tinha nesta conta antes dele. Daí em diante as
   * saídas importadas e as vendas fazem o saldo do app acompanhar o real.
   */
  async function lancarSaldoInicial(uid, contaId, linhas, desde) {
    const col = db().collection(`users/${uid}/transactions`);
    // Um por BANCO (dá para ter mais de uma conta Mercado Pago — ex.: a da Isabelle);
    // a conta original das vendas mantém o id antigo para não duplicar.
    const idIni = contaId === "mercadopago_vendas" ? "mp_saldo_inicial" : `mp_saldo_inicial_${contaId}`;
    const ref = col.doc(idIni);
    if ((await ref.get()).exists) return;
    const corte = desde instanceof Date ? desde.getTime() : Date.parse(desde) || Date.now();
    const antes = linhas.filter((l) => {
      const d = dataCsv(l.DATE);
      return d && d.getTime() < corte;
    });
    let base = saldoDoRelatorio(antes);
    if (!base) {
      const ini = linhas.find((l) => semAcento(l.RECORD_TYPE) === "initial_available_balance");
      if (ini) base = { valor: dinheiro(numCsv(ini.BALANCE_AMOUNT) ?? ((numCsv(ini.NET_CREDIT_AMOUNT) || 0) - (numCsv(ini.NET_DEBIT_AMOUNT) || 0))) };
    }
    if (!base) return;
    const tx = await col.where("financeAccountId", "==", contaId).get();
    let app = 0;
    for (const d of tx.docs) {
      const x = d.data() || {};
      if (d.id === idIni || String(x.status || "") !== "paid") continue;
      const dt = x.effectiveDate || x.date;
      const ms = dt && typeof dt.toMillis === "function" ? dt.toMillis() : 0;
      if (ms && ms >= corte) continue;
      const v = num(x.amount);
      app += x.type === "income" ? v : x.type === "expense" ? -v : 0;
    }
    const dif = dinheiro(base.valor - app);
    if (Math.abs(dif) < 0.01) return;
    const ts = Timestamp.fromMillis(corte - 1000);
    await ref.create({
      type: dif > 0 ? "income" : "expense",
      amount: Math.abs(dif),
      category: "Saldo inicial",
      description: `Saldo inicial do Mercado Pago na conexão (${dinheiro(base.valor).toFixed(2).replace(".", ",")} no Mercado Pago)`,
      status: "paid",
      date: ts, paidAt: ts, effectiveDate: ts,
      recurrence: "none",
      installmentCount: 1,
      installmentIndex: 1,
      addToCalendar: false,
      hideFromCalendar: true,
      financeAccountId: contaId,
      source: "mercadopago_extrato",
      origemMp: "saldo_inicial",
      ajusteDeSaldo: true,
      importadoAutomatico: true,
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
  }

  /** DESCRIPTION do relatório → texto da despesa (só SAÍDAS de dinheiro da pessoa). */
  function rotuloSaida(desc) {
    const d = semAcento(desc).replace(/[^a-z_]/g, "");
    if (/^(withdraw|withdrawal|cash_out|cashout)/.test(d)) return "Saque Mercado Pago";
    if (/^payout/.test(d)) return "Pix/saque enviado pelo Mercado Pago";
    if (/^pix/.test(d)) return "Pix enviado pelo Mercado Pago";
    if (/(bill|boleto)/.test(d)) return "Pagamento de boleto pelo Mercado Pago";
    if (/transfer/.test(d)) return "Transferência enviada pelo Mercado Pago";
    if (/^payment$/.test(d)) return "Pagamento com saldo Mercado Pago";
    return null;
  }

  function idRelatorio(l, vistos) {
    const h = crypto.createHash("sha1").update(`${l.DATE}|${l.DESCRIPTION}|${l.NET_DEBIT_AMOUNT}|${l.SOURCE_ID}`).digest("hex");
    const src = String(l.SOURCE_ID || "").replace(/[^0-9A-Za-z_-]/g, "").slice(0, 60);
    let id = `mprel_${src || h.slice(0, 20)}`;
    if (vistos.has(id)) id = `${id}_${h.slice(0, 8)}`;
    vistos.add(id);
    return id;
  }

  /**
   * SAÍDAS que o /payments/search não mostra (Pix enviado, saque, transferência,
   * boleto) → DESPESA paga `mprel_<SOURCE_ID>`, uma vez (create), só a partir
   * do dia da conexão. Entradas NUNCA (regra do projeto). [idsPagamentos]:
   * todos os pagamentos vistos no /payments/search (vendas e pagos) — esses
   * já são tratados lá; sem a lista (2.ª volta da rotina) os «payment» ficam de fora.
   */
  async function importarSaidasDoRelatorio(uid, contaId, linhas, importarDesde, idsPagamentos) {
    const col = db().collection(`users/${uid}/transactions`);
    const regras = await regrasDoUsuario(uid);
    const vistos = new Set();
    const cands = [];
    for (const l of linhas) {
      const tipo = semAcento(l.RECORD_TYPE);
      if (tipo === "total" || tipo === "initial_available_balance") continue;
      const valor = dinheiro(numCsv(l.NET_DEBIT_AMOUNT) || 0);
      if (!(valor > 0) || (numCsv(l.NET_CREDIT_AMOUNT) || 0) > 0) continue;
      if (RE_MOVIMENTO_DE_VENDA.test(semAcento(l.DESCRIPTION))) continue;
      const rotulo = rotuloSaida(l.DESCRIPTION);
      if (!rotulo) continue;
      const src = String(l.SOURCE_ID || "").trim();
      if (/payment/.test(semAcento(l.DESCRIPTION)) && !/payout|bill/.test(semAcento(l.DESCRIPTION))) {
        if (!idsPagamentos || !src || idsPagamentos.has(src)) continue;
      }
      const quando = dataCsv(l.DATE);
      if (!quando || quando < importarDesde) continue;
      cands.push({ l, valor, quando, rotulo, src, id: idRelatorio(l, vistos) });
    }
    if (!cands.length) return { novos: 0, recentes: [] };

    // Não duplicar com o que já entrou por outro caminho (mpext_/mp_/mpPaymentId).
    const ja = new Set();
    const srcs = [...new Set(cands.map((c) => c.src).filter(Boolean))];
    for (let i = 0; i < srcs.length; i += 100) {
      const parte = srcs.slice(i, i + 100);
      const refs = parte.flatMap((s) => [col.doc(`mpext_${s}`), col.doc(`mp_${s}`)]);
      const snaps = await db().getAll(...refs).catch(() => []);
      snaps.forEach((s) => {
        if (s.exists) ja.add(s.id.replace(/^mpext_|^mp_/, ""));
      });
    }
    for (let i = 0; i < srcs.length; i += 30) {
      const q = await col.where("mpPaymentId", "in", srcs.slice(i, i + 30)).select("mpPaymentId").get().catch(() => null);
      if (q) q.docs.forEach((d) => ja.add(String((d.data() || {}).mpPaymentId)));
    }

    let novos = 0;
    const categorias = new Set();
    const recentes = [];
    for (const c of cands) {
      if (c.src && ja.has(c.src)) continue;
      const ref = String(c.l.EXTERNAL_REFERENCE || "").trim();
      const desc = (ref && !/^\d+$/.test(ref) ? `${c.rotulo} · ${ref}` : c.rotulo).slice(0, 140);
      const { cat, origem } = categorizar(desc, regras);
      const ts = Timestamp.fromDate(c.quando);
      recentes.push({ ms: c.quando.getTime(), valor: c.valor, descricao: desc.slice(0, 80), tipo: "saida", origem: "liberacoes" });
      try {
        await col.doc(c.id).create({
          type: "expense",
          amount: c.valor,
          category: cat,
          description: desc,
          status: "paid",
          date: ts, paidAt: ts, effectiveDate: ts,
          recurrence: "none",
          installmentCount: 1,
          installmentIndex: 1,
          addToCalendar: false,
          hideFromCalendar: false,
          financeAccountId: contaId,
          source: "mercadopago_extrato",
          origemMp: "release_report",
          mpReleaseSourceId: c.src || null,
          mpReleaseDescricao: String(c.l.DESCRIPTION || "").slice(0, 60),
          formaPagamento: String(c.l.PAYMENT_METHOD || c.l.PAYMENT_METHOD_TYPE || ""),
          merchantKey: chaveComerciante(desc),
          categoriaOrigem: origem,
          importadoAutomatico: true,
          createdAt: FieldValue.serverTimestamp(),
          updatedAt: FieldValue.serverTimestamp(),
        });
        novos++;
        categorias.add(cat);
      } catch (_) {
        // já existe — nunca reescreve (a pessoa pode ter mudado a categoria)
      }
    }
    for (const c of categorias) {
      try {
        await ensureUserCustomCategoryIfNeeded(uid, "expense", c);
      } catch (_) {}
    }
    return { novos, recentes };
  }

  function itensDaLista(j) {
    if (Array.isArray(j)) return j;
    if (j && Array.isArray(j.results)) return j.results;
    if (j && Array.isArray(j.data)) return j.data;
    return [];
  }

  /** O item do /list que é o NOSSO pedido (mesmo begin/end, ±2 s). */
  function acharPedido(lista, ped) {
    // O MP arredonda o período para dias inteiros no fuso da config (medido
    // 29/11/2026: pedido 20:49 → begin 28/11 03:00Z, end 30/11 02:59:59Z), então
    // não dá para casar begin/end exatos. Critério: item MANUAL criado a partir
    // do pedido (−2 min) cujo período cobre o fim pedido; o mais novo.
    const e = Date.parse(ped.endIso);
    const desde = num(ped.pedidoEmMs) - 2 * 60 * 1000;
    const criado = (it) => Date.parse(it.date_created || it.generation_date || "") || 0;
    const cands = lista.filter((it) => {
      if (!it || !it.file_name) return false;
      if (String(it.created_from || "manual").toLowerCase() !== "manual") return false;
      if (criado(it) && criado(it) < desde) return false;
      const ib = Date.parse(it.begin_date);
      const ie = Date.parse(it.end_date);
      if (Number.isFinite(e) && Number.isFinite(ie) && Number.isFinite(ib)) {
        return ib <= e && ie >= e - 36 * 3600 * 1000;
      }
      return true;
    });
    return cands.sort((x, y) => criado(y) - criado(x))[0] || null;
  }

  const RR_PRONTO = /^(processed|ready|done|finished|completed|generated|available|enabled)$/;
  const RR_FALHOU = /error|fail|deleted|cancel|expired/;

  /**
   * Gera (ou retoma) o relatório de liberações, espera até [esperarMs] e grava
   * `mpExtrato.saldoReal` = {status: ok|gerando|indisponivel, valor, em, fonte}.
   * Se não ficou pronto, a pendência fica em `mp_extrato_conexoes` e a próxima
   * sincronização/rotina termina. Nunca derruba a sincronização dos pagamentos.
   */
  async function etapaSaldoReal(uid, contaId, t, { esperarMs = 0, importarDesde, idsPagamentos = null } = {}) {
    const refReg = refRegistro(uid, contaId);
    const gravar = (saldoReal, extra = {}) => refConta(uid, contaId).set({
      mpExtrato: { saldoReal: { fonte: "release_report", ...saldoReal, verificadoEm: FieldValue.serverTimestamp() }, ...extra },
    }, { merge: true });
    // Prazo TOTAL da etapa (config + pedido + /list), contado desde já.
    const limite = Date.now() + Math.max(0, esperarMs);
    try {
      const reg = (await refReg.get()).data() || {};
      let ped = reg.relatorioLiberacoes && reg.relatorioLiberacoes.beginIso ? reg.relatorioLiberacoes : null;
      if (ped && Date.now() - num(ped.pedidoEmMs) > 45 * 60 * 1000) ped = null; // velho: pede outro
      // «Sincronizar» seguido: um relatório a cada 5 min no máximo.
      if (!ped && num(reg.relatorioUltimoOkMs) > Date.now() - 5 * 60 * 1000) return { status: "recente", novos: 0, recentes: [] };

      const cfg = await garantirConfigRelatorio(t.token, t.mpUserId);
      const colunasCfg = (cfg && Array.isArray(cfg.columns) ? cfg.columns : []).map((c) => String((c && c.key) || "").toUpperCase());

      if (!ped) {
        const agora = Date.now() - 60 * 1000;
        const desde = importarDesde ? importarDesde.getTime() - DIA : agora - 2 * DIA;
        const ini = Math.min(agora - DIA, Math.max(agora - RR_DIAS * DIA, desde));
        const iso = (ms) => new Date(Math.floor(ms / 1000) * 1000).toISOString().replace(/\.\d{3}Z$/, "Z");
        ped = { beginIso: iso(ini), endIso: iso(agora), pedidoEmMs: Date.now() };
        try {
          await enviarMp("POST", RR, t.token, { begin_date: ped.beginIso, end_date: ped.endIso });
        } catch (e) {
          if (e.status !== 409) throw e; // 409 = já está gerando o mesmo período
        }
        await refReg.set({ relatorioLiberacoes: ped }, { merge: true });
      }

      let espera = 2000;
      let item = null;
      for (;;) {
        item = acharPedido(itensDaLista(await getMp(`${RR}/list`, t.token)), ped);
        const st = semAcento(item && item.status);
        if (item && item.file_name && (!st || RR_PRONTO.test(st))) break;
        if (item && RR_FALHOU.test(st)) {
          await refReg.set({ relatorioLiberacoes: FieldValue.delete() }, { merge: true });
          await alertar("release_report_falhou", `status ${st}`, { uid, contaId });
          await gravar({ status: "indisponivel", motivo: "relatorio_falhou" });
          return { status: "indisponivel", novos: 0, recentes: [] };
        }
        if (Date.now() + espera > limite) {
          await gravar({ status: "gerando", pedidoEm: Timestamp.fromMillis(num(ped.pedidoEmMs)) });
          return { status: "gerando", novos: 0, recentes: [] };
        }
        await esperar(espera);
        espera = Math.min(espera * 2, 10000);
      }

      const csv = await baixarMp(`${RR}/${encodeURIComponent(String(item.file_name))}`, t.token);
      const linhas = linhasDoRelatorio(csv, colunasCfg);
      const saldo = saldoDoRelatorio(linhas);
      await refReg.set({ relatorioLiberacoes: FieldValue.delete(), relatorioUltimoOkMs: Date.now() }, { merge: true });
      if (!saldo) {
        await alertar("release_report_sem_saldo", `linhas ${linhas.length}`, { uid, contaId });
        await gravar({ status: "indisponivel", motivo: linhas.length ? "sem_coluna_saldo" : "sem_movimentos" });
        return { status: "indisponivel", novos: 0, recentes: [] };
      }
      const fimMs = Date.parse(ped.endIso);
      await gravar({
        status: "ok",
        valor: saldo.valor,
        em: Timestamp.fromMillis(Number.isFinite(fimMs) ? fimMs : Date.now()),
        ultimoMovimentoEm: saldo.quando ? Timestamp.fromDate(saldo.quando) : null,
        pedidoEm: FieldValue.delete(),
        motivo: FieldValue.delete(),
      }, { saldoDisponivel: true });
      await lancarSaldoInicial(uid, contaId, linhas, importarDesde || new Date())
        .catch(async (e) => alertar("saldo_inicial_falhou", e && e.message, { uid, contaId }));
      const imp = await importarSaidasDoRelatorio(uid, contaId, linhas, importarDesde || new Date(), idsPagamentos)
        .catch(async (e) => {
          await alertar("release_import_falhou", e && e.message, { uid, contaId });
          return { novos: 0, recentes: [] };
        });
      return { status: "ok", valor: saldo.valor, ...imp };
    } catch (e) {
      await alertar(`release_report_${e.status || "erro"}`, e && e.message, { uid, contaId });
      // 429/5xx/rede: mantém o último valor e a pendência; tenta na próxima.
      const temporario = !e.status || e.status === 429 || e.status >= 500;
      await gravar(temporario ? { status: "gerando" } : { status: "indisponivel", motivo: `http_${e.status}` }).catch(() => {});
      return { status: temporario ? "gerando" : "indisponivel", novos: 0, recentes: [] };
    }
  }

  async function sincronizar(uid, contaId, { esperarSaldoMs = 0 } = {}) {
    const t = await tokenValido(uid, contaId);
    if (!t || !t.token) {
      await refConta(uid, contaId).set({
        mpExtrato: { status: "reconectar", erro: "A autorização do Mercado Pago terminou. Toque em «Reconectar» para continuar.", sincronizadoEm: FieldValue.serverTimestamp() },
      }, { merge: true });
      return { ok: false, motivo: "desconectado" };
    }
    const reg = await refRegistro(uid, contaId).get();
    const regD = reg.exists ? reg.data() || {} : {};
    const importarDesde = regD.importarDesde && regD.importarDesde.toDate ? regD.importarDesde.toDate() : new Date();

    let recebidos = [];
    let feitos = [];
    let erroFeitos = null;
    try {
      recebidos = await buscarPagamentos(t.token, {}, JANELA_DIAS);
      if (t.mpUserId) {
        feitos = await buscarPagamentos(t.token, { "payer.id": t.mpUserId }, JANELA_DIAS).catch((e) => {
          erroFeitos = String(e.message || e).slice(0, 120);
          return [];
        });
      }
    } catch (e) {
      if (e.status === 401 || e.status === 403) {
        await alertar("token_recusado", e.message, { uid, contaId });
        await refToken(uid, contaId).delete().catch(() => {});
        await refConta(uid, contaId).set({
          mpExtrato: { status: "reconectar", erro: "A autorização do Mercado Pago expirou — toque em «Reconectar».", sincronizadoEm: FieldValue.serverTimestamp() },
        }, { merge: true });
        return { ok: false, motivo: "expirou" };
      }
      throw e;
    }

    const col = db().collection(`users/${uid}/transactions`);
    const conc = { desdeMs: Date.now() - JANELA_DIAS * DIA, entradasWisdom: 0, qtdWisdom: 0, entradasOutras: 0, qtdOutras: 0, saidas: 0, qtdSaidas: 0 };
    const recentes = [];
    const meuId = String(t.mpUserId || "");

    // Chave LIGADA: Mercado Pago do USUÁRIO completo — as ENTRADAS também viram
    // receita (com contraparte), MENOS na conta do dono e na do sócio (recebem
    // de outros projetos; as vendas do WisdomApp entram pelo servidor das vendas).
    const ligada = chaveConexoes.ligadas();
    const idDono = ligada ? await mpUserIdDoDono() : "";
    const importaEntradas = ligada && regD.fonte !== "divisao" && !!meuId && meuId !== idDono;
    const entradasCands = [];

    for (const p of recebidos) {
      if (String(p.status) !== "approved") continue;
      if (meuId && p.payer && String(p.payer.id) === meuId) continue; // é pagamento feito, não recebido
      const liquido = dinheiro((p.transaction_details && p.transaction_details.net_received_amount) || p.transaction_amount);
      if (!(liquido > 0)) continue;
      const origem = origemDoPagamento(p);
      if (origem === "wisdom") {
        conc.entradasWisdom += liquido; conc.qtdWisdom++;
      } else {
        conc.entradasOutras += liquido; conc.qtdOutras++;
      }
      recentes.push({ ms: new Date(p.date_approved || p.date_created).getTime(), valor: liquido, descricao: descricaoDoPagamento(p).slice(0, 80), tipo: "entrada", origem });
      if (importaEntradas && origem !== "wisdom") {
        const quandoE = new Date(p.date_approved || p.date_created);
        if (quandoE >= importarDesde) entradasCands.push({ p, valor: liquido, quando: quandoE, desc: descricaoDoPagamento(p) });
      }
    }

    // Saídas: despesas novas (a partir do dia da conexão), sem duplicar.
    const regras = await regrasDoUsuario(uid);
    const decisor = await decisorSeLigado(uid, regras);
    const candidatos = [];
    for (const p of feitos) {
      if (String(p.status) !== "approved") continue;
      const valor = dinheiro(p.transaction_amount);
      if (!(valor > 0)) continue;
      const quando = new Date(p.date_approved || p.date_created);
      const desc = descricaoDoPagamento(p);
      if (RE_MOVIMENTO_DE_VENDA.test(semAcento(desc))) continue;
      conc.saidas += valor; conc.qtdSaidas++;
      recentes.push({ ms: quando.getTime(), valor, descricao: desc.slice(0, 80), tipo: "saida", origem: "despesa" });
      if (quando >= importarDesde) candidatos.push({ p, valor, quando, desc });
    }
    for (const k of ["entradasWisdom", "entradasOutras", "saidas"]) conc[k] = dinheiro(conc[k]);

    // Já lançado por outro caminho (cobrança do app com `mpPaymentId`)?
    const jaTem = new Set();
    const ids = [...candidatos, ...entradasCands].map((c) => String(c.p.id));
    for (let i = 0; i < ids.length; i += 30) {
      const parte = ids.slice(i, i + 30);
      const q = await col.where("mpPaymentId", "in", parte).select("mpPaymentId").get().catch(() => null);
      if (q) q.docs.forEach((d) => jaTem.add(String((d.data() || {}).mpPaymentId)));
    }
    let novos = 0;
    const categorias = new Set();
    for (const c of candidatos) {
      const id = String(c.p.id);
      if (jaTem.has(id)) continue;
      const { cat, origem } = categorizar(c.desc, regras);
      const ts = Timestamp.fromDate(c.quando);
      // Chave desligada: {} (igual a antes). Ligada: regra/parceiro/contraparte.
      const extra = await camposAprendidos(decisor, c.p, c.desc, false);
      const catFinal = extra.category || cat;
      try {
        await col.doc(`mpext_${id}`).create({
          type: "expense",
          amount: c.valor,
          category: cat,
          description: c.desc.slice(0, 140),
          status: "paid",
          date: ts, paidAt: ts, effectiveDate: ts,
          recurrence: "none",
          installmentCount: 1,
          installmentIndex: 1,
          addToCalendar: false,
          hideFromCalendar: false,
          financeAccountId: contaId,
          source: "mercadopago_extrato",
          mpPaymentId: id,
          formaPagamento: String(c.p.payment_type_id || ""),
          merchantKey: chaveComerciante(c.desc),
          categoriaOrigem: origem,
          importadoAutomatico: true,
          ...extra,
          createdAt: FieldValue.serverTimestamp(),
          updatedAt: FieldValue.serverTimestamp(),
        });
        novos++;
        categorias.add(catFinal);
      } catch (_) {
        // já existe (create falha) — nunca reescreve: a pessoa pode ter mudado a categoria
      }
    }
    for (const c of categorias) {
      try {
        await ensureUserCustomCategoryIfNeeded(uid, "expense", c);
      } catch (_) {}
    }

    // Entradas (só com a chave LIGADA e fora da conta do dono/sócio): receita
    // paga `mpext_<pagamento>`, uma vez (create), com contraparte e o que aprendeu.
    const categoriasReceita = new Set();
    for (const c of entradasCands) {
      const id = String(c.p.id);
      if (jaTem.has(id)) continue;
      const extra = await camposAprendidos(decisor, c.p, c.desc, true);
      const cat = extra.category || "Outros";
      const ts = Timestamp.fromDate(c.quando);
      try {
        await col.doc(`mpext_${id}`).create({
          type: "income",
          amount: c.valor,
          category: cat,
          description: c.desc.slice(0, 140),
          status: "paid",
          date: ts, paidAt: ts, effectiveDate: ts,
          recurrence: "none",
          installmentCount: 1,
          installmentIndex: 1,
          addToCalendar: false,
          hideFromCalendar: false,
          financeAccountId: contaId,
          source: "mercadopago_extrato",
          mpPaymentId: id,
          merchantKey: chaveComerciante(c.desc),
          categoriaOrigem: "padrao",
          importadoAutomatico: true,
          ...extra,
          createdAt: FieldValue.serverTimestamp(),
          updatedAt: FieldValue.serverTimestamp(),
        });
        novos++;
        categoriasReceita.add(cat);
      } catch (_) {
        // já existe — nunca reescreve
      }
    }
    for (const c of categoriasReceita) {
      try {
        await ensureUserCustomCategoryIfNeeded(uid, "income", c);
      } catch (_) {}
    }

    // Saldo real + saídas do relatório de liberações (nunca derruba a sync).
    const idsPagamentos = new Set([...recebidos, ...feitos].map((p) => String(p && p.id)).filter(Boolean));
    const etapa = etapaSaldoReal(uid, contaId, t, { esperarMs: esperarSaldoMs, importarDesde, idsPagamentos });
    // Teto duro para a resposta da callable: se o Mercado Pago pendurar (novas
    // tentativas do mpFetch), responde «gerando» — a pendência já ficou gravada.
    const rel = esperarSaldoMs > 0
      ? await Promise.race([etapa, esperar(esperarSaldoMs + 8000).then(() => ({ status: "gerando", novos: 0, recentes: [], estourou: true }))])
      : await etapa;
    if (rel.estourou) {
      await refConta(uid, contaId).set({ mpExtrato: { saldoReal: { status: "gerando", fonte: "release_report" } } }, { merge: true }).catch(() => {});
    }
    novos += rel.novos || 0;
    recentes.push(...(rel.recentes || []));

    recentes.sort((a, b) => b.ms - a.ms);
    await refConta(uid, contaId).set({
      mpExtrato: {
        status: "conectado",
        fonte: regD.fonte || "oauth",
        nome: regD.nome || "",
        email: regD.email || "",
        conectadoEm: regD.desde || null,
        sincronizadoEm: FieldValue.serverTimestamp(),
        importarDesdeMs: importarDesde.getTime(),
        novosUltima: novos,
        conciliacao: conc,
        movimentosRecentes: recentes.slice(0, 40),
        erro: erroFeitos ? `Os pagamentos FEITOS não vieram agora (${erroFeitos}).` : null,
      },
    }, { merge: true });
    await refRegistro(uid, contaId).set({ ultimaSyncEm: FieldValue.serverTimestamp() }, { merge: true });
    return { ok: true, recebidos: recebidos.length, feitos: feitos.length, novos, conciliacao: conc, saldoReal: rel.status, saldoRealValor: rel.valor === undefined ? null : rel.valor };
  }

  // ── 1) Conectar ─────────────────────────────────────────────────────────
  const ctMpExtratoConectar = onCall({ region: "us-central1", timeoutSeconds: 120 }, async (req) => {
    const { uid, delegado, quem } = await titular(req);
    const contaId = await contaMercadoPago(uid, req.data && req.data.contaId);

    if (req.data && req.data.usarDivisao === true) {
      if (delegado || !(await ehSocioDaDivisao(req))) throw new HttpsError("permission-denied", "Só o sócio da divisão usa esta opção.");
      if (!(await tokenDaDivisao())) {
        throw new HttpsError("failed-precondition", "A divisão automática ainda não foi autorizada. Autorize primeiro.");
      }
      const id = contaId || (await contaMercadoPago(uid, null, { criar: true }));
      const reg = await refRegistro(uid, id).get();
      await refRegistro(uid, id).set({
        uid, contaId: id, fonte: "divisao", desde: FieldValue.serverTimestamp(),
        importarDesde: reg.exists && reg.data().importarDesde ? reg.data().importarDesde : inicioDoDiaBrasilia(),
      }, { merge: true });
      const r = await sincronizar(uid, id, { esperarSaldoMs: 15000 });
      return { ok: true, conectado: true, contaId: id, ...r };
    }

    const cfg = await config();
    if (!cfg.clientId || !cfg.clientSecret) {
      throw new HttpsError("failed-precondition",
        "A aplicação do Mercado Pago ainda não está configurada (Admin › Mercado Pago: Client ID e Client Secret).");
    }
    const state = crypto.randomBytes(24).toString("hex");
    await db().doc(`${STATES}/${state}`).set({
      uid,
      conectadoPor: quem,
      contaId: contaId || null,
      tipo: "mp_extrato",
      criadoEm: FieldValue.serverTimestamp(),
      expiraEm: Timestamp.fromMillis(Date.now() + 15 * 60 * 1000),
    });
    const url = "https://auth.mercadopago.com/authorization?" + new URLSearchParams({
      client_id: cfg.clientId,
      response_type: "code",
      platform_id: "mp",
      state,
      redirect_uri: cfg.redirectUri,
    }).toString();
    return { ok: true, url, contaId, expiresAtMs: Date.now() + 15 * 60 * 1000 };
  });

  function paginaRetorno(ok, texto, tituloForcado) {
    const cor = ok ? "#16A34A" : "#DC2626";
    const esc = (s) => String(s || "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", "\"": "&quot;", "'": "&#39;" }[c]));
    return `<!doctype html><html lang="pt-BR"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>Mercado Pago · WISDOMAPP</title></head>
<body style="font-family:system-ui,sans-serif;background:linear-gradient(135deg,#009EE3,#0568D4);display:flex;min-height:100vh;align-items:center;justify-content:center;margin:0">
<div style="background:#fff;border-radius:20px;padding:28px;max-width:420px;margin:16px;text-align:center;box-shadow:0 8px 30px rgba(0,0,0,.18)">
<div style="font-size:48px">${ok ? "✅" : "⚠️"}</div>
<h2 style="color:${cor};margin:8px 0">${esc(tituloForcado || (ok ? "Mercado Pago conectado" : "Não foi possível conectar"))}</h2>
<p style="color:#334155;line-height:1.5">${esc(texto)}</p>
<a href="${APP_FINANCE_URL}" style="display:inline-block;margin-top:12px;background:${cor};color:#fff;padding:12px 22px;border-radius:14px;text-decoration:none;font-weight:800">Voltar ao WisdomApp</a>
</div></body></html>`;
  }

  // ── 2) Retorno do login ─────────────────────────────────────────────────
  const mpExtratoRetorno = onRequest({ region: "us-central1", timeoutSeconds: 120 }, async (req, res) => {
    const code = String(req.query.code || "");
    const state = String(req.query.state || "");
    const enviar = (ok, t, titulo) => res.status(200).set("Content-Type", "text/html; charset=utf-8").set("Cache-Control", "no-store").send(paginaRetorno(ok, t, titulo));
    const erroMp = String(req.query.error || "");
    if (!/^[a-f0-9]{48}$/.test(state)) return enviar(false, "Este link não é válido. Abra o WisdomApp e toque em «Conectar ao Mercado Pago» de novo.");
    // Transação: o state vale UMA vez (dois toques no retorno não trocam o code duas vezes).
    const refState = db().doc(`${STATES}/${state}`);
    const st = await db().runTransaction(async (t) => {
      const x = await t.get(refState);
      if (!x.exists) return null;
      t.delete(refState);
      return x.data() || {};
    }).catch(() => null);
    if (!st) return enviar(false, "Este link já foi usado ou expirou. Abra o WisdomApp e toque em «Conectar ao Mercado Pago» de novo.");
    const { uid, contaId: contaState, expiraEm, tipo, conectadoPor } = st;
    if (erroMp) {
      // ex.: error=access_denied — a pessoa tocou em «Cancelar» no Mercado Pago.
      await alertar(`retorno_${erroMp.replace(/[^a-z_]/gi, "").slice(0, 40)}`, String(req.query.error_description || ""), { uid });
      return enviar(false, erroMp === "access_denied"
        ? "Você cancelou a autorização no Mercado Pago. Nada foi conectado. Quando quiser, toque em «Conectar ao Mercado Pago» de novo."
        : "O Mercado Pago não concluiu a autorização. Tente de novo pelo app.", erroMp === "access_denied" ? "Autorização cancelada" : null);
    }
    if (!code || tipo !== "mp_extrato" || !uid || (expiraEm && expiraEm.toMillis() < Date.now())) {
      return enviar(false, "O link expirou (vale 15 minutos). Abra o WisdomApp e toque em «Conectar ao Mercado Pago» de novo.");
    }
    try {
      const cfg = await config();
      let tk;
      try {
        tk = await postToken({
          client_id: cfg.clientId,
          client_secret: cfg.clientSecret,
          grant_type: "authorization_code",
          code,
          redirect_uri: cfg.redirectUri,
          test_token: false,
        });
      } catch (e) {
        await alertar("troca_code_falhou", e.message, { uid, redirectUri: cfg.redirectUri });
        return enviar(false, "O Mercado Pago não confirmou a autorização (o código vale 10 minutos). Tente de novo pelo app e conclua na hora.");
      }
      const token = String(tk.access_token || "");
      if (!token) throw new Error("sem token");
      const eu = await getMp("/users/me", token).catch(() => ({}));
      const mpUserId = String(tk.user_id || eu.id || "");
      const nome = [eu.first_name, eu.last_name].filter(Boolean).join(" ") || eu.nickname || "";
      // O sócio NÃO pode conectar a mesma conta Mercado Pago do dono.
      if (await uidEhSocio(uid)) {
        const idDono = await mpUserIdDoDono();
        if (idDono && mpUserId && idDono === mpUserId) {
          await alertar("socio_conta_do_dono", `uid ${uid} entrou com a conta MP do dono`, { uid });
          return enviar(false, "Você entrou na conta Mercado Pago do DONO. Saia do Mercado Pago, entre na SUA conta e tente de novo.", "Conta errada");
        }
      }
      // Conta «Mercado Pago» do Financeiro: a que pediu, a que já existe ou uma nova.
      const contaId = contaState || (await contaMercadoPago(uid, null, { criar: true }));
      if (!tk.refresh_token) {
        // Sem offline_access na aplicação não há renovação — conecta, mas avisa o admin.
        await alertar("sem_refresh_token", "aplicação sem o scope offline_access?", { uid });
      }
      await refToken(uid, contaId).set({
        tipo: "mp_extrato",
        accessToken: token,
        refreshToken: String(tk.refresh_token || ""),
        scope: String(tk.scope || ""),
        liveMode: tk.live_mode === true,
        expiraEm: Timestamp.fromMillis(Date.now() + num(tk.expires_in || 15552000) * 1000),
        mpUserId,
        conectadoPor: conectadoPor || uid,
        atualizadoEm: FieldValue.serverTimestamp(),
      });
      const reg = await refRegistro(uid, contaId).get();
      await refRegistro(uid, contaId).set({
        uid, contaId, fonte: "oauth", nome, email: String(eu.email || ""),
        desde: FieldValue.serverTimestamp(),
        importarDesde: reg.exists && reg.data().importarDesde ? reg.data().importarDesde : inicioDoDiaBrasilia(),
      }, { merge: true });
      // Espera curta pelo relatório (a página de retorno não pode demorar);
      // se não ficar pronto, o «Sincronizar» do app ou a rotina terminam.
      await sincronizar(uid, contaId, { esperarSaldoMs: 15000 }).catch((e) => console.warn("[mp_extrato] 1ª sync:", e && e.message));
      return enviar(true, `Conta ${nome ? `de ${nome} ` : ""}ligada. Volte ao app: o card do Mercado Pago já mostra os pagamentos.`);
    } catch (e) {
      await alertar("retorno_erro", e && e.message, { uid });
      return enviar(false, "Não conseguimos terminar a conexão agora. Tente de novo pelo app em alguns minutos.");
    }
  });

  // ── 3) Sincronizar / desconectar ───────────────────────────────────────
  const ctMpExtratoSincronizar = onCall({ region: "us-central1", timeoutSeconds: 120 }, async (req) => {
    const { uid } = await titular(req);
    const contaId = await contaMercadoPago(uid, req.data && req.data.contaId);
    if (!contaId) throw new HttpsError("failed-precondition", "Conecte o Mercado Pago primeiro.");
    try {
      // Resposta RÁPIDA (rede móvel): pagamentos + pede/checa o relatório por
      // ~15 s. Não ficou pronto → `saldoReal.status = gerando`; quem termina é
      // `mpExtratoSaldoPendente` (a cada 10 min) e o app vê sozinho (snapshot).
      return await sincronizar(uid, contaId, { esperarSaldoMs: 15000 });
    } catch (e) {
      console.error("[mp_extrato] sync:", e && e.message);
      throw new HttpsError("unavailable", "O Mercado Pago não respondeu agora. Tente de novo em instantes.");
    }
  });

  const ctMpExtratoDesconectar = onCall({ region: "us-central1" }, async (req) => {
    const { uid } = await titular(req);
    const contaId = await contaMercadoPago(uid, req.data && req.data.contaId);
    if (!contaId) return { ok: true };
    // Só apaga a conexão do EXTRATO. A divisão automática (doc do sócio) não
    // é tocada aqui — o app pergunta à parte, com confirmação explícita.
    await Promise.all([
      refToken(uid, contaId).delete().catch(() => {}),
      refRegistro(uid, contaId).delete().catch(() => {}),
      refConta(uid, contaId).set({ mpExtrato: FieldValue.delete(), mpExtratoDesconectadoEm: FieldValue.serverTimestamp() }, { merge: true }),
    ]);
    return { ok: true, message: "Mercado Pago desconectado. As despesas já lançadas continuam no Financeiro." };
  });

  /** Termina relatórios pendentes (só contas com `relatorioLiberacoes`) até [prazoMs]. */
  async function concluirPendentes(inicio, prazoMs, esperarCadaMs) {
    const q = await db().collection(CONEXOES).where("relatorioLiberacoes.pedidoEmMs", ">", 0).limit(200).get();
    for (const d of q.docs) {
      const resta = prazoMs - (Date.now() - inicio);
      if (resta < 20000) break;
      const reg = d.data() || {};
      const { uid, contaId } = reg;
      if (!uid || !contaId) continue;
      try {
        const t = await tokenValido(uid, contaId);
        if (!t || !t.token) continue;
        const importarDesde = reg.importarDesde && reg.importarDesde.toDate ? reg.importarDesde.toDate() : new Date();
        await etapaSaldoReal(uid, contaId, t, { esperarMs: Math.min(esperarCadaMs, resta - 15000), importarDesde });
      } catch (e) {
        console.warn("[mp_extrato] saldo pendente", d.id, e && e.message);
      }
    }
    return q.size;
  }

  // ── 4b) A cada 10 min: SÓ contas com relatório pendente (barato: sem pendência = 1 consulta) ──
  const mpExtratoSaldoPendente = onSchedule(
    { schedule: "every 10 minutes", timeZone: "America/Sao_Paulo", region: "us-central1", timeoutSeconds: 300 },
    async () => {
      const inicio = Date.now();
      await concluirPendentes(inicio, 270000, 20000);
    },
  );

  // ── 4) Rotina 3×/dia ────────────────────────────────────────────────────
  const mpExtratoRotina = onSchedule(
    { schedule: "30 6,13,20 * * *", timeZone: "America/Sao_Paulo", region: "us-central1", timeoutSeconds: 540 },
    async () => {
      const inicio = Date.now();
      const q = await db().collection(CONEXOES).get();
      // 1.ª volta: pagamentos + PEDE o relatório de cada conta (sem esperar).
      for (const d of q.docs) {
        const { uid, contaId } = d.data() || {};
        if (!uid || !contaId) continue;
        await sincronizar(uid, contaId).catch((e) => console.warn("[mp_extrato] rotina", d.id, e && e.message));
      }
      // 2.ª volta: termina os relatórios pendentes dentro do prazo da função.
      // (o que sobrar, `mpExtratoSaldoPendente` termina em até 10 min)
      for (let volta = 0; volta < 3 && Date.now() - inicio < 400000; volta++) {
        await esperar(30000);
        if (!(await concluirPendentes(inicio, 440000, 30000))) break;
      }
      // states vencidos
      try {
        const velhos = await db().collection(STATES).where("expiraEm", "<", Timestamp.fromMillis(Date.now() - DIA)).limit(200).get();
        const b = db().batch();
        velhos.docs.forEach((v) => b.delete(v.ref));
        if (!velhos.empty) await b.commit();
      } catch (_) {}
    },
  );

  return {
    exports: { ctMpExtratoConectar, mpExtratoRetorno, ctMpExtratoSincronizar, ctMpExtratoDesconectar, mpExtratoRotina, mpExtratoSaldoPendente },
    // Mesma regra de titular/sub-login para a callable do «aprender» (index.js).
    titular,
    _teste: { chaveComerciante, origemDoPagamento, categorizar, lerCsv, numCsv, dataCsv, linhasDoRelatorio, saldoDoRelatorio, rotuloSaida },
  };
};
