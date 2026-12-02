/**
 * Divisão automática (split / marketplace) dos pagamentos do Mercado Pago — 29/11/2026.
 *
 * Como o Mercado Pago faz (documentação oficial, conferida em 29/11/2026):
 *   https://www.mercadopago.com.br/developers/pt/docs/split-payments/integration-configuration/integrate-marketplace
 *   https://www.mercadopago.com.br/developers/pt/docs/security/oauth/creation
 *   https://www.mercadopago.com.br/developers/pt/docs/security/oauth/renewal
 *   - O pagamento é criado com o ACCESS TOKEN DO VENDEDOR obtido por OAuth da
 *     aplicação do marketplace (aqui: vendedor = sócio Johnathan Tarley;
 *     marketplace = aplicação do dono, Raihom).
 *   - Checkout Pro → `marketplace_fee` na preferência; Checkout Transparente
 *     (PIX) → `application_fee` em /v1/payments.
 *   - A tarifa do Mercado Pago é descontada do VENDEDOR. Logo:
 *       dono  recebe  fee_app
 *       sócio recebe  bruto − tarifa_MP − fee_app
 *     Para o LÍQUIDO ficar meio a meio: fee_app ≈ (bruto − tarifa_MP) × 50%.
 *   - Token OAuth vale 180 dias; renova com `grant_type=refresh_token`
 *     (o refresh_token também é trocado a cada renovação → gravar o novo).
 *
 * Segurança: tokens e segredos ficam SÓ em `secure_config/*` (regra nega ao
 * cliente) e nunca vão para log, retorno de callable ou relatório.
 * Coleções novas `mp_split_ledger` e `mp_split_alerts` não têm regra → negadas
 * ao cliente; o painel lê pela callable `ctMpSplitStatus` (só master).
 */
const crypto = require("crypto");
const admin = require("firebase-admin");
const { onCall, onRequest, HttpsError } = require("firebase-functions/v2/https");
const { onSchedule } = require("firebase-functions/v2/scheduler");
const { requireMaster, isMasterToken } = require("./admin_auth");

const SPLIT_CFG_DOC = "secure_config/mercado_pago_split";
const PARTNER_OAUTH_DOC = "secure_config/mercado_pago_partner_oauth";
const OAUTH_STATE_DOC = "secure_config/mercado_pago_partner_oauth_state";
const LEDGER_COL = "mp_split_ledger";
const ALERTS_COL = "mp_split_alerts";

const MP_OAUTH_TOKEN_URL = "https://api.mercadopago.com/oauth/token";
const MP_AUTHORIZATION_URL = "https://auth.mercadopago.com.br/authorization";
const MP_PARTNER_OAUTH_CALLBACK_URL =
  "https://us-central1-wisdomapp-b9e98.cloudfunctions.net/mpPartnerOAuthCallback";

/** Renovar quando faltar menos que isto para expirar (token dura 180 dias). */
const REFRESH_BEFORE_MS = 20 * 24 * 60 * 60 * 1000;
/** Link de autorização vale 7 dias (o `code` do MP em si expira em 10 min). */
const APP_FINANCE_URL = "https://wisdomapp-b9e98.web.app/?tab=financeiro";
const OAUTH_STATE_TTL_MS = 7 * 24 * 60 * 60 * 1000;

/**
 * Aviso de conexão do sócio (29/11/2026): ao concluir, liga a divisão e manda
 * push ao dono (a Isabelle recebe junto, como no aviso de venda) e ao sócio.
 */
const OWNER_EMAIL = "raihom@gmail.com";
const OWNER_UID_FALLBACK = "oIOQPvQ5rnSD5TIIYbAJrmye1ox1";
const OWNER_SHARED_EMAILS = Object.freeze(["isabelle.krdoso@gmail.com"]);
const PARTNER_APELIDO = "Tarley";
const NOTIF_TYPE_CONNECTED = "mp_partner_connected";
const NOTIF_TYPE_FAILED = "mp_partner_connect_failed";
const NOTIF_TYPE_DISCONNECTED = "mp_partner_disconnected";
const NOTIF_TYPE_SPLIT_FAILED = "mp_split_failed";
const NOTIF_TYPE_EXPIRING = "mp_partner_expiring";
const EVENTS_COL = "mp_split_events";

/**
 * Tarifas ESTIMADAS (editáveis no admin). Padrões: PIX 0,99%; cartão 4,98%
 * (recebimento na hora). Se o dono trocar o prazo de recebimento na conta do
 * sócio (14/30 dias), ajustar aqui — o real vem do webhook (`fee_details`).
 */
const DEFAULT_SPLIT_CFG = Object.freeze({
  enabled: false,
  ownerNetPercent: 50,
  feePixPercent: 0.99,
  feeCardUpfrontPercent: 4.98,
  feeCardInstallmentsPercent: 4.98,
  feeFixedAmount: 0,
});

const mpHeaders = (accessToken) => ({
  Authorization: `Bearer ${accessToken}`,
  "Content-Type": "application/json",
});

function num(v, fallback = 0) {
  // Vazio/ausente = fallback (antes virava 0 e `pct(undefined, 50)` dava 0%).
  if (v == null || (typeof v === "string" && v.trim() === "")) return fallback;
  const n = typeof v === "number" ? v : Number(String(v ?? "").replace(",", "."));
  return Number.isFinite(n) ? n : fallback;
}
function money(v) {
  return Math.round((num(v, 0) + Number.EPSILON) * 100) / 100;
}
function pct(v, fallback, max = 100) {
  const n = num(v, fallback);
  if (n < 0) return 0;
  if (n > max) return max;
  return n;
}
function sha256(s) {
  return crypto.createHash("sha256").update(String(s)).digest("hex");
}
function tsToMs(v) {
  if (!v) return 0;
  if (typeof v.toMillis === "function") return v.toMillis();
  if (typeof v === "number") return v;
  const d = new Date(v);
  return Number.isNaN(d.getTime()) ? 0 : d.getTime();
}
function escapeHtml(s) {
  return String(s ?? "")
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
}
/** Metadata do MP volta em snake_case — lê as duas formas. */
function metaGet(meta, ...keys) {
  for (const k of keys) {
    if (meta && meta[k] != null && meta[k] !== "") return meta[k];
  }
  return null;
}
function metaBool(meta, ...keys) {
  const v = metaGet(meta, ...keys);
  return v === true || String(v || "").toLowerCase() === "true";
}

function normalizeSplitCfg(raw) {
  const r = raw || {};
  return {
    enabled: r.enabled === true,
    ownerNetPercent: pct(r.ownerNetPercent, DEFAULT_SPLIT_CFG.ownerNetPercent),
    feePixPercent: pct(r.feePixPercent, DEFAULT_SPLIT_CFG.feePixPercent, 30),
    feeCardUpfrontPercent: pct(r.feeCardUpfrontPercent, DEFAULT_SPLIT_CFG.feeCardUpfrontPercent, 30),
    feeCardInstallmentsPercent: pct(
      r.feeCardInstallmentsPercent,
      DEFAULT_SPLIT_CFG.feeCardInstallmentsPercent,
      30,
    ),
    feeFixedAmount: Math.max(0, money(r.feeFixedAmount ?? DEFAULT_SPLIT_CFG.feeFixedAmount)),
    // Usuário do sócio NO WISDOMAPP (29/11/2026): recebe o lançamento da venda
    // no Financeiro dele e pode gerar o próprio link de autorização.
    partnerAppEmail: String(r.partnerAppEmail || "").trim().toLowerCase(),
    partnerAppUid: String(r.partnerAppUid || "").trim(),
  };
}

/**
 * Estima a divisão para o LÍQUIDO ficar na proporção configurada.
 * method: "pix" | "card_upfront" | "card_installments".
 */
function computeNetSplit(gross, method, cfgIn) {
  const cfg = normalizeSplitCfg(cfgIn);
  const g = money(gross);
  const ratePercent =
    method === "pix"
      ? cfg.feePixPercent
      : method === "card_installments"
        ? cfg.feeCardInstallmentsPercent
        : cfg.feeCardUpfrontPercent;
  const estFee = money((g * ratePercent) / 100 + cfg.feeFixedAmount);
  const netEst = money(Math.max(g - estFee, 0));
  let ownerFee = money((netEst * cfg.ownerNetPercent) / 100);
  // Nunca deixar o sócio com zero/negativo nem o fee maior que o bruto.
  if (ownerFee > money(netEst - 0.01)) ownerFee = money(Math.max(netEst - 0.01, 0));
  if (ownerFee < 0) ownerFee = 0;
  const partnerNetEst = money(netEst - ownerFee);
  return {
    gross: g,
    method,
    ratePercent,
    estFee,
    netEst,
    ownerNetPercent: cfg.ownerNetPercent,
    marketplaceFee: ownerFee,
    ownerNetEst: ownerFee,
    partnerNetEst,
  };
}

/** Tarifa real do MP (sem a comissão do marketplace e sem o que o comprador pagou). */
function realFeesFromPayment(payment) {
  const fees = Array.isArray(payment?.fee_details) ? payment.fee_details : [];
  let mpFee = 0;
  let appFee = 0;
  for (const f of fees) {
    const type = String(f?.type || "").toLowerCase();
    const payer = String(f?.fee_payer || "").toLowerCase();
    const amount = num(f?.amount, 0);
    if (type === "application_fee") appFee += amount;
    else if (payer !== "payer") mpFee += amount;
  }
  return { mpFee: money(mpFee), appFee: money(appFee), hasFeeDetails: fees.length > 0 };
}

/**
 * Valores para relatório/acerto de UM pagamento (estimado na criação, real no webhook).
 * account: "partner" (criado com o token OAuth do sócio) | "owner".
 */
function buildLedgerFromPayment(payment, account, cfgIn) {
  const cfg = normalizeSplitCfg(cfgIn);
  const meta = payment?.metadata && typeof payment.metadata === "object" ? payment.metadata : {};
  const gross = money(payment?.transaction_amount || 0);
  const { mpFee, appFee, hasFeeDetails } = realFeesFromPayment(payment);
  // metaGet devolve null quando falta e num(null) daria 0 (dono com 0%): trata como ausente.
  const ownerPctRaw = metaGet(meta, "split_owner_net_percent", "splitOwnerNetPercent");
  const ownerPctMeta = ownerPctRaw == null ? NaN : num(ownerPctRaw, NaN);
  const ownerPctTarget = Number.isFinite(ownerPctMeta) ? pct(ownerPctMeta, 50) : cfg.ownerNetPercent;
  const netTotal = money(Math.max(gross - mpFee, 0));
  let ownerNet;
  let partnerNet;
  if (account === "partner") {
    const fee = appFee > 0
      ? appFee
      : money(num(payment?.application_fee ?? payment?.marketplace_fee ??
        metaGet(meta, "split_owner_fee", "splitOwnerFee"), 0));
    ownerNet = fee;
    partnerNet = money(gross - mpFee - fee);
  } else {
    ownerNet = netTotal;
    partnerNet = 0;
  }
  const partnerTarget = money((netTotal * (100 - ownerPctTarget)) / 100);
  return {
    account,
    gross,
    mpFeeReal: hasFeeDetails ? mpFee : null,
    netTotalReal: hasFeeDetails ? netTotal : null,
    ownerNetReal: hasFeeDetails ? ownerNet : null,
    partnerNetReal: hasFeeDetails ? partnerNet : null,
    netReceivedAmountMp: payment?.transaction_details?.net_received_amount ?? payment?.net_received_amount ?? null,
    ownerNetPercentTarget: ownerPctTarget,
    // > 0: o dono deve repassar isto ao sócio; < 0: o sócio deve ao dono.
    acertoDonoDeveAoSocio: hasFeeDetails ? money(partnerTarget - partnerNet) : null,
    paymentMethodId: payment?.payment_method_id || null,
    paymentTypeId: payment?.payment_type_id || null,
    installments: payment?.installments ?? null,
    status: payment?.status || null,
  };
}

function createMpSplit({ loadMpAdminConfigFromDb }) {
  const db = () => admin.firestore();

  async function loadSplitCfg() {
    const snap = await db().doc(SPLIT_CFG_DOC).get();
    return normalizeSplitCfg(snap.exists ? snap.data() : {});
  }

  async function raiseAlert(code, message, extra = {}) {
    try {
      // Um doc por código e dia: não lota a coleção num dia de muitos pagamentos.
      const day = new Date().toISOString().slice(0, 10);
      const ref = db().collection(ALERTS_COL).doc(`${day}_${code}`);
      await ref.set(
        {
          code,
          message,
          day,
          count: admin.firestore.FieldValue.increment(1),
          lastAt: admin.firestore.FieldValue.serverTimestamp(),
          ...extra,
        },
        { merge: true },
      );
    } catch (e) {
      console.warn("mpSplit raiseAlert:", e?.message || e);
    }
  }

  async function ownerAppCredentials() {
    const cfg = await loadMpAdminConfigFromDb();
    return {
      clientId: (cfg.owner.clientId || "").toString().trim(),
      clientSecret: (cfg.owner.clientSecret || "").toString().trim(),
      ownerAccessToken: (cfg.owner.accessToken || "").toString().trim(),
    };
  }

  async function postOAuthToken(body) {
    const res = await fetch(MP_OAUTH_TOKEN_URL, {
      method: "POST",
      headers: { "Content-Type": "application/json", Accept: "application/json" },
      body: JSON.stringify(body),
    });
    const text = await res.text();
    let j = {};
    try {
      j = JSON.parse(text);
    } catch (_) {}
    if (!res.ok || !j.access_token) {
      // Só o código/mensagem do MP — nunca o corpo enviado (tem o client_secret).
      const msg = (j && (j.message || j.error)) || `HTTP ${res.status}`;
      const err = new Error(`oauth_token: ${String(msg).slice(0, 160)}`);
      err.httpStatus = res.status;
      throw err;
    }
    return j;
  }

  function tokenDocFromResponse(j, extra = {}) {
    const expiresInSec = num(j.expires_in, 15552000);
    return {
      access_token: String(j.access_token),
      refresh_token: String(j.refresh_token || ""),
      user_id: String(j.user_id || ""),
      public_key: String(j.public_key || ""),
      scope: String(j.scope || ""),
      live_mode: j.live_mode === true,
      expires_in: expiresInSec,
      expiresAt: admin.firestore.Timestamp.fromMillis(Date.now() + expiresInSec * 1000),
      lastError: null,
      ...extra,
    };
  }

  /** Renova o token do sócio (com trava para duas instâncias não gastarem o mesmo refresh_token). */
  async function refreshPartnerToken({ force = false } = {}) {
    const ref = db().doc(PARTNER_OAUTH_DOC);
    const lockUntil = Date.now() + 60 * 1000;
    const got = await db().runTransaction(async (tx) => {
      const snap = await tx.get(ref);
      if (!snap.exists) return null;
      const d = snap.data() || {};
      if (!d.refresh_token) return null;
      if (tsToMs(d.refreshLockUntil) > Date.now()) return null;
      const expMs = tsToMs(d.expiresAt);
      if (!force && expMs - Date.now() > REFRESH_BEFORE_MS) return null;
      tx.set(ref, { refreshLockUntil: admin.firestore.Timestamp.fromMillis(lockUntil) }, { merge: true });
      return d;
    });
    if (!got) return { refreshed: false };
    try {
      const creds = await ownerAppCredentials();
      if (!creds.clientId || !creds.clientSecret) {
        throw new Error("Client ID/Client Secret da aplicação do dono não configurados.");
      }
      const j = await postOAuthToken({
        client_id: creds.clientId,
        client_secret: creds.clientSecret,
        grant_type: "refresh_token",
        refresh_token: got.refresh_token,
      });
      await ref.set(
        tokenDocFromResponse(j, {
          lastRefreshAt: admin.firestore.FieldValue.serverTimestamp(),
          refreshLockUntil: null,
        }),
        { merge: true },
      );
      return { refreshed: true };
    } catch (e) {
      const msg = (e?.message || String(e)).slice(0, 200);
      console.error("mpSplit refreshPartnerToken falhou:", msg);
      await ref.set({ lastError: msg, lastErrorAt: admin.firestore.FieldValue.serverTimestamp(), refreshLockUntil: null }, { merge: true });
      await raiseAlert("partner_token_refresh_failed", `Falha ao renovar o token do sócio: ${msg}`);
      // invalid_grant / 400 / 401 = autorização revogada ou vencida: só um novo
      // consentimento resolve → divisão pausada (cobra só na conta do dono).
      const revogada = /invalid_grant|invalid_token|unauthorized/i.test(msg) || [400, 401].includes(e?.httpStatus);
      if (revogada) {
        await ref.set({ authRevoked: true, authRevokedAt: admin.firestore.FieldValue.serverTimestamp() }, { merge: true });
        await avisarDesconexao(tsToMs(got.expiresAt) <= Date.now() ? "expirou" : "revogada");
      } else {
        await avisarDesconexao("renovacao_falhou", "vou tentar de novo amanhã");
      }
      return { refreshed: false, error: msg };
    }
  }

  /** Token OAuth válido do sócio, ou null (não conectado / expirado). */
  async function getPartnerAccess() {
    let snap = await db().doc(PARTNER_OAUTH_DOC).get();
    if (!snap.exists || !snap.data()?.access_token) return null;
    let d = snap.data();
    if (d.disconnected === true || d.authRevoked === true) return null;
    if (tsToMs(d.expiresAt) - Date.now() < REFRESH_BEFORE_MS) {
      const r = await refreshPartnerToken();
      if (r.refreshed) {
        snap = await db().doc(PARTNER_OAUTH_DOC).get();
        d = snap.data() || d;
      }
    }
    if (tsToMs(d.expiresAt) <= Date.now() + 60 * 1000) return null;
    return {
      accessToken: String(d.access_token),
      userId: String(d.user_id || ""),
      publicKey: String(d.public_key || ""),
    };
  }

  /**
   * Decide como cobrar. Nunca lança: se algo falhar, cobra só na conta do dono.
   * Retorno: { use, accessToken?, calc?, metadata, reason? }
   */
  async function resolveSplitForCreation(gross, method) {
    try {
      const cfg = await loadSplitCfg();
      if (!cfg.enabled) return { use: false, reason: "disabled", metadata: {} };
      const fallbackMeta = {
        split_fallback: true,
        split_account: "owner",
        split_owner_net_percent: cfg.ownerNetPercent,
        split_fallback_reason: "partner_not_connected",
      };
      const partner = await getPartnerAccess();
      if (!partner) {
        await raiseAlert(
          "partner_not_connected",
          "Divisão ligada, mas a conta Mercado Pago do sócio não está conectada (ou o token expirou). Pagamento cobrado só na conta do dono.",
        );
        return { use: false, reason: "partner_not_connected", metadata: fallbackMeta };
      }
      const calc = computeNetSplit(gross, method, cfg);
      if (!(calc.marketplaceFee > 0) || !(calc.partnerNetEst > 0)) {
        return { use: false, reason: "amount_too_low", metadata: { ...fallbackMeta, split_fallback_reason: "amount_too_low" } };
      }
      return {
        use: true,
        accessToken: partner.accessToken,
        partnerUserId: partner.userId,
        calc,
        metadata: {
          split_enabled: true,
          split_account: "partner",
          split_mode: "oauth_net",
          split_method: method,
          split_owner_net_percent: cfg.ownerNetPercent,
          split_owner_fee: calc.marketplaceFee,
          split_fee_rate_percent: calc.ratePercent,
          split_fee_estimate: calc.estFee,
          split_owner_net_estimate: calc.ownerNetEst,
          split_partner_net_estimate: calc.partnerNetEst,
          split_partner_user_id: partner.userId,
        },
        // Plano B quando o MP recusa a cobrança com o token do sócio.
        fallbackMetadata: { ...fallbackMeta, split_fallback_reason: "partner_refused" },
      };
    } catch (e) {
      console.error("mpSplit resolveSplitForCreation:", e?.message || e);
      await raiseAlert("split_resolve_error", `Erro ao preparar a divisão: ${(e?.message || e).toString().slice(0, 160)}`);
      return { use: false, reason: "error", metadata: { split_fallback: true, split_account: "owner", split_fallback_reason: "error" } };
    }
  }

  /** Grava a estimativa na hora de gerar o PIX (o real entra no webhook). */
  async function recordCreationEstimate(paymentId, plan, extra = {}) {
    if (!paymentId) return;
    try {
      await db().collection(LEDGER_COL).doc(String(paymentId)).set(
        {
          paymentId: String(paymentId),
          account: plan.use ? "partner" : "owner",
          splitFallback: !plan.use,
          fallbackReason: plan.use ? null : plan.reason || null,
          estimate: plan.calc || null,
          createdAt: admin.firestore.FieldValue.serverTimestamp(),
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
          ...extra,
        },
        { merge: true },
      );
    } catch (e) {
      console.warn("mpSplit recordCreationEstimate:", e?.message || e);
    }
  }

  /** No webhook/sync: grava o real (fee_details / net_received_amount). */
  async function recordLedgerFromPayment(payment, accountHint) {
    if (!payment?.id) return;
    const meta = payment.metadata && typeof payment.metadata === "object" ? payment.metadata : {};
    const account = accountHint ||
      (String(metaGet(meta, "split_account", "splitAccount") || "") === "partner" ? "partner" : "owner");
    const isFallback = metaBool(meta, "split_fallback", "splitFallback");
    if (account !== "partner" && !isFallback) return; // pagamento comum do dono, sem divisão
    try {
      const cfg = await loadSplitCfg();
      const real = buildLedgerFromPayment(payment, account, cfg);
      const ledgerRef = db().collection(LEDGER_COL).doc(String(payment.id));
      await ledgerRef.set(
        {
          paymentId: String(payment.id),
          splitFallback: account !== "partner",
          uid: (metaGet(meta, "uid", "user_id", "firebase_uid") || payment.external_reference || "").toString() || null,
          planCode: (metaGet(meta, "plan_code", "planCode") || "").toString() || null,
          dateApproved: payment.date_approved || null,
          ...real,
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        },
        { merge: true },
      );
      if (account !== "partner" && payment.status === "approved") {
        await avisarVendaSemDivisao(payment, cfg, real, ledgerRef);
      }
    } catch (e) {
      console.warn("mpSplit recordLedgerFromPayment:", e?.message || e);
    }
  }

  async function ledgerAccountHint(paymentId) {
    try {
      const s = await db().collection(LEDGER_COL).doc(String(paymentId)).get();
      return s.exists ? (s.data()?.account || null) : null;
    } catch (_) {
      return null;
    }
  }

  /**
   * GET /v1/payments/{id} com o token certo: tenta a conta indicada (ledger)
   * e depois a outra. Pagamento criado pelo token do sócio pertence à conta
   * dele — o token do dono pode não enxergar.
   */
  async function fetchPaymentAnyAccount(paymentId, ownerAccessToken) {
    const id = String(paymentId || "").trim();
    const hint = await ledgerAccountHint(id);
    let partner = null;
    const tokenFor = async (acc) => {
      if (acc === "owner") return ownerAccessToken || null;
      if (!partner) partner = await getPartnerAccess();
      return partner?.accessToken || null;
    };
    const order = hint === "partner" ? ["partner", "owner"] : ["owner", "partner"];
    let last = { ok: false, status: 0, errText: "Mercado Pago não configurado." };
    for (const acc of order) {
      const tok = await tokenFor(acc);
      if (!tok) continue;
      const res = await fetch(`https://api.mercadopago.com/v1/payments/${encodeURIComponent(id)}`, {
        headers: mpHeaders(tok),
      });
      if (res.ok) {
        const payment = await res.json();
        return { ok: true, payment, account: acc };
      }
      last = { ok: false, status: res.status, errText: (await res.text()).slice(0, 300) };
      // Só tenta a outra conta quando a resposta é «não é seu / não existe».
      if (![400, 401, 403, 404].includes(res.status)) break;
    }
    return last;
  }

  // ------------------------------------------- aviso de conexão do sócio (29/11/2026)

  function dataBrasilia(ms) {
    if (!ms) return "";
    return new Intl.DateTimeFormat("pt-BR", {
      timeZone: "America/Sao_Paulo",
      day: "2-digit",
      month: "2-digit",
      year: "numeric",
    }).format(new Date(ms));
  }

  function rotuloPercentual(ownerPct) {
    const o = Math.round(num(ownerPct, 50) * 100) / 100;
    const p = Math.round((100 - o) * 100) / 100;
    return `${String(o).replace(".", ",")}/${String(p).replace(".", ",")}`;
  }

  async function uidByEmail(email) {
    try {
      const u = await admin.auth().getUserByEmail(email);
      return u?.uid || null;
    } catch (_) {
      return null;
    }
  }

  /**
   * Destinatários do aviso ao dono: o dono e a Isabelle — mesma regra do aviso
   * de venda (`mp_sale_finance.js`): se ela é sub-login ativo do dono, o push
   * do dono já chega no aparelho dela (não manda em dobro).
   */
  async function destinatariosDono() {
    const ownerId = (await uidByEmail(OWNER_EMAIL)) || OWNER_UID_FALLBACK;
    const out = [ownerId];
    for (const email of OWNER_SHARED_EMAILS) {
      try {
        const s = await db().collection("delegate_email_index").doc(email).get();
        const d = s.exists ? s.data() || {} : {};
        if (d.active === true && String(d.principalUid || "") === ownerId) continue;
      } catch (_) {}
      const uid = await uidByEmail(email);
      if (uid && !out.includes(uid)) out.push(uid);
    }
    return out;
  }

  /**
   * Cria o aviso como MENSAGEM do Raio ⚡ (caixa de entrada) + push que abre o
   * chat na mensagem (`raio_mensagens.js`; o gatilho `pushOnNotificationCreate`
   * manda o FCM). O cartão traz o botão do módulo: dono/Isabelle (`target:
   * admin`) → «Abrir Admin › Mercado Pago»; sócio → «Abrir Financeiro».
   * Id fixo + `create` = idempotente.
   */
  async function criarAviso(uid, id, title, body, data) {
    if (!uid) return false;
    try {
      const { raioEnviarMensagem } = require("./raio_mensagens");
      const paraAdmin = String((data && data.target) || "") === "admin";
      const r = await raioEnviarMensagem(
        uid,
        {
          id,
          titulo: title,
          corpo: body,
          tipo: String((data && data.type) || "mp_partner"),
          acao: paraAdmin
            ? { rota: "admin_mercadopago", rotulo: "Abrir Admin › Mercado Pago" }
            : { rota: "financeiro", rotulo: "Abrir Financeiro" },
        },
        {
          notificacao: {
            id,
            title,
            body,
            data: { channelKind: "financeiro", category: "financeiro", ...data },
          },
        },
      );
      return r.criada;
    } catch (e) {
      console.warn("mpSplit criarAviso:", (e?.message || e).toString().slice(0, 160));
      return false;
    }
  }

  /** Falha na conexão do sócio → aviso ao dono com o motivo (um por tentativa/motivo). */
  async function avisarFalhaConexao(stateHash, codigo, motivo) {
    try {
      const chave = `${String(stateHash || "").slice(0, 16) || Date.now()}_${codigo}`;
      const corpo = [
        `Motivo: ${motivo}`,
        "A divisão automática NÃO foi alterada.",
        "Peça para ele gerar um novo link no app (Financeiro › conta Mercado Pago) e concluir na hora, entrando na conta Mercado Pago DELE.",
      ].join("\n");
      for (const uid of await destinatariosDono()) {
        await criarAviso(uid, `${NOTIF_TYPE_FAILED}_${chave}`, `⚠️ ${PARTNER_APELIDO} não conseguiu conectar o Mercado Pago`, corpo, {
          type: NOTIF_TYPE_FAILED,
          target: "admin",
          motivo: codigo,
        });
      }
    } catch (e) {
      console.warn("mpSplit avisarFalhaConexao:", (e?.message || e).toString().slice(0, 160));
    }
    await registrarEvento("conexao_falhou", `Tentativa de conexão falhou: ${motivo}`, "⚠️");
  }

  /**
   * Histórico curto para o Raio («status da divisão»): conectou, desconectou,
   * falhas, vendas sem divisão. Coleção sem regra = negada ao cliente.
   */
  async function registrarEvento(tipo, texto, emoji) {
    try {
      await db().collection(EVENTS_COL).add({
        tipo,
        texto: String(texto || "").slice(0, 240),
        emoji: emoji || "•",
        at: admin.firestore.FieldValue.serverTimestamp(),
      });
    } catch (e) {
      console.warn("mpSplit registrarEvento:", (e?.message || e).toString().slice(0, 160));
    }
  }

  /** Aviso ao dono (+ Isabelle) com id fixo → nunca repete o mesmo aviso. */
  async function avisarDono(tipo, chave, titulo, linhas, extra = {}) {
    let algum = false;
    try {
      for (const uid of await destinatariosDono()) {
        const ok = await criarAviso(uid, `${tipo}_${chave}`, titulo, linhas.filter(Boolean).join("\n"), {
          type: tipo,
          target: "admin",
          ...extra,
        });
        algum = algum || ok;
      }
    } catch (e) {
      console.warn("mpSplit avisarDono:", (e?.message || e).toString().slice(0, 160));
    }
    return algum;
  }

  /**
   * Sócio DESCONECTADO (pelo app, autorização expirada ou revogada pelo MP).
   * motivo: "app" | "expirou" | "revogada" | "renovacao_falhou".
   * Idempotente por conexão + motivo.
   */
  async function avisarDesconexao(motivo, detalhe = "") {
    try {
      const tokenRef = db().doc(PARTNER_OAUTH_DOC);
      const p = (await tokenRef.get()).data() || {};
      const conexao = String(p.connectionId || tsToMs(p.connectedAt) || "sem");
      const cfg = await loadSplitCfg();
      const textoMotivo = {
        app: "desconectado pelo app",
        expirou: "a autorização de 180 dias expirou",
        revogada: "o Mercado Pago revogou a autorização (ele pode ter removido o acesso na conta dele)",
        renovacao_falhou: "a renovação automática da autorização falhou",
      }[motivo] || motivo;
      await tokenRef.set({ disconnectReason: textoMotivo, disconnectReasonCode: motivo }, { merge: true });
      const novo = await avisarDono(
        NOTIF_TYPE_DISCONNECTED,
        `${conexao}_${motivo}`,
        `⚠️ ${PARTNER_APELIDO} desconectou o Mercado Pago`,
        [
          cfg.enabled
            ? "A divisão automática está PAUSADA — as próximas vendas caem inteiras na sua conta até ele reconectar"
            : "A divisão automática já estava desligada — as vendas caem inteiras na sua conta",
          `Motivo: ${textoMotivo}${detalhe ? ` (${detalhe})` : ""}`,
          "Para voltar: ele gera um novo link no app (Financeiro › conta Mercado Pago) e autoriza na conta Mercado Pago DELE",
        ],
        { motivo },
      );
      if (novo) await registrarEvento("desconectou", `Desconectado: ${textoMotivo}`, "🔌");
    } catch (e) {
      console.warn("mpSplit avisarDesconexao:", (e?.message || e).toString().slice(0, 160));
    }
  }

  /** 15 e 3 dias antes de vencer (se a renovação automática não aconteceu) e no vencimento. */
  async function conferirVencimentoSocio() {
    const p = (await db().doc(PARTNER_OAUTH_DOC).get()).data() || {};
    if (!p.access_token || p.disconnected === true || p.authRevoked === true) return;
    const exp = tsToMs(p.expiresAt);
    if (!exp) return;
    const faltaMs = exp - Date.now();
    if (faltaMs <= 0) {
      await avisarDesconexao("expirou");
      return;
    }
    const dias = Math.ceil(faltaMs / 86400000);
    const marco = dias <= 3 ? 3 : dias <= 15 ? 15 : 0;
    if (!marco) return;
    const novo = await avisarDono(
      NOTIF_TYPE_EXPIRING,
      `${exp}_${marco}`,
      `⏳ Autorização do ${PARTNER_APELIDO} vence em ${dias} dia(s)`,
      [
        `A autorização do Mercado Pago do sócio vence em ${dataBrasilia(exp)} e a renovação automática não aconteceu`,
        p.lastError ? "Última tentativa de renovar falhou" : "",
        "Para não pausar a divisão: peça para ele gerar um novo link no app (Financeiro › conta Mercado Pago) e autorizar de novo",
      ],
      { marco: String(marco) },
    );
    if (novo) await registrarEvento("vencendo", `Autorização vence em ${dataBrasilia(exp)} (${dias} dia(s))`, "⏳");
  }

  const MOTIVO_SEM_DIVISAO = Object.freeze({
    partner_not_connected: "a conta do sócio não estava conectada (ou a autorização expirou)",
    partner_refused: "o Mercado Pago recusou a cobrança com a conta do sócio",
    partner_failed: "o Mercado Pago recusou a cobrança com a conta do sócio",
    amount_too_low: "valor baixo demais para dividir",
    error: "erro ao preparar a divisão",
  });

  /** Venda APROVADA que caiu inteira na conta do dono (plano B) → aviso + linha a acertar. */
  async function avisarVendaSemDivisao(payment, cfg, real, ledgerRef) {
    try {
      const meta = payment?.metadata && typeof payment.metadata === "object" ? payment.metadata : {};
      const led = (await ledgerRef.get()).data() || {};
      if (led.semDivisaoAvisadoEm) return;
      const motivoCod = String(metaGet(meta, "split_fallback_reason", "splitFallbackReason") || led.fallbackReason || "partner_not_connected");
      const gross = money(payment.transaction_amount || 0);
      const method = String(payment.payment_method_id || "") === "pix"
        ? "pix"
        : num(payment.installments, 1) > 1 ? "card_installments" : "card_upfront";
      const net = real.netTotalReal != null ? real.netTotalReal : computeNetSplit(gross, method, cfg).netEst;
      const ownerPct = real.ownerNetPercentTarget ?? cfg.ownerNetPercent;
      const parteSocio = money((net * (100 - ownerPct)) / 100);
      let cliente = "";
      const uid = String(metaGet(meta, "uid", "user_id", "firebase_uid") || payment.external_reference || "");
      if (uid && !uid.includes("/")) {
        try {
          const u = (await db().doc(`users/${uid}`).get()).data() || {};
          cliente = String(u.name || u.displayName || "").trim();
        } catch (_) {}
      }
      if (!cliente) {
        const py = payment.payer || {};
        cliente = [py.first_name, py.last_name].filter(Boolean).join(" ").trim() || String(py.email || "").trim() || "cliente";
      }
      const brl = (v) => `R$ ${money(v).toFixed(2).replace(".", ",")}`;
      await ledgerRef.set(
        {
          semDivisaoAvisadoEm: admin.firestore.FieldValue.serverTimestamp(),
          partnerShareEstimate: parteSocio,
          fallbackReason: motivoCod,
          clienteNome: cliente.slice(0, 80),
        },
        { merge: true },
      );
      await avisarDono(
        NOTIF_TYPE_SPLIT_FAILED,
        String(payment.id),
        "⚠️ Venda sem divisão",
        [
          `${brl(gross)} do cliente ${cliente} caiu inteira na sua conta`,
          `Parte do ${PARTNER_APELIDO}: ${brl(parteSocio)} (acerto manual)`,
          `Motivo: ${MOTIVO_SEM_DIVISAO[motivoCod] || motivoCod}`,
        ],
        { paymentId: String(payment.id), motivo: motivoCod },
      );
      await registrarEvento("venda_sem_divisao", `Venda ${brl(gross)} (${cliente}) sem divisão — parte do sócio ${brl(parteSocio)}`, "🧾");
    } catch (e) {
      console.warn("mpSplit avisarVendaSemDivisao:", (e?.message || e).toString().slice(0, 160));
    }
  }

  /**
   * Depois que o token do sócio foi gravado: liga a divisão (salvo se o dono a
   * desligou à mão DEPOIS da conexão anterior), grava quem/quando e avisa todos.
   * Idempotente por `connectionId` (transação no doc do token + `create` do aviso).
   */
  async function aposConexaoSocio({ j, st, prevConnectedAtMs, connectionId }) {
    const cfgRef = db().doc(SPLIT_CFG_DOC);
    const raw = (await cfgRef.get()).data() || {};
    const cfg = normalizeSplitCfg(raw);
    const desligadaMs = tsToMs(raw.desligadaManualmenteEm);
    let divisao = "ja_ligada";
    if (!cfg.enabled) {
      divisao = desligadaMs && prevConnectedAtMs && desligadaMs > prevConnectedAtMs
        ? "mantida_desligada"
        : "ligada_agora";
    }
    const cfgPatch = {
      ultimaConexaoSocioEm: admin.firestore.FieldValue.serverTimestamp(),
      ultimaConexaoSocioId: connectionId,
    };
    if (divisao === "ligada_agora") {
      Object.assign(cfgPatch, {
        enabled: true,
        ligadaAutomaticamenteEm: admin.firestore.FieldValue.serverTimestamp(),
        ligadaAutomaticamentePor: {
          uid: String(st.createdByUid || cfg.partnerAppUid || ""),
          papel: String(st.createdByRole || "partner"),
          email: cfg.partnerAppEmail || null,
          motivo: "conexao_do_socio_no_mercado_pago",
          connectionId,
        },
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });
    }
    await cfgRef.set(cfgPatch, { merge: true });

    // Nome/e-mail da conta MP do sócio (para o aviso) — nunca o token.
    let contaNome = "";
    let contaEmail = "";
    try {
      const me = await fetch("https://api.mercadopago.com/users/me", { headers: mpHeaders(String(j.access_token)) });
      if (me.ok) {
        const u = await me.json();
        contaNome = [u.first_name, u.last_name].filter(Boolean).join(" ").trim() || String(u.nickname || "");
        contaEmail = String(u.email || "");
      }
    } catch (_) {}
    const expiresAtMs = Date.now() + num(j.expires_in, 15552000) * 1000;

    const tokenRef = db().doc(PARTNER_OAUTH_DOC);
    const primeira = await db().runTransaction(async (tx) => {
      const s = await tx.get(tokenRef);
      const d = s.exists ? s.data() || {} : {};
      if (d.notifiedConnectionId === connectionId) return false;
      tx.set(
        tokenRef,
        {
          notifiedConnectionId: connectionId,
          notifiedAt: admin.firestore.FieldValue.serverTimestamp(),
          partnerMpNome: contaNome || null,
          partnerMpEmail: contaEmail || null,
          divisaoAoConectar: divisao,
        },
        { merge: true },
      );
      return true;
    });
    if (!primeira) return { divisao, notified: false };

    const conta = [contaNome, contaEmail ? `(${contaEmail})` : ""].filter(Boolean).join(" ") || "conta conectada";
    const linhaDivisao = divisao === "mantida_desligada"
      ? `Divisão automática DESLIGADA ⚠️ — você desligou em ${dataBrasilia(desligadaMs)}; ligue em Admin › Mercado Pago`
      : `Divisão automática ${rotuloPercentual(cfg.ownerNetPercent)} ATIVA ✅`;
    const linhaFim = divisao === "mantida_desligada"
      ? "Ligando a divisão, cada venda cai metade líquida para cada um"
      : "Tudo pronto para vender — cada venda cai metade líquida para cada um";
    const corpoDono = [
      linhaDivisao,
      `Conta MP do sócio: ${conta}`,
      `Autorização válida até ${dataBrasilia(expiresAtMs)}`,
      linhaFim,
    ].join("\n");
    const dados = { type: NOTIF_TYPE_CONNECTED, connectionId, divisao };
    for (const uid of await destinatariosDono()) {
      await criarAviso(uid, `${NOTIF_TYPE_CONNECTED}_${connectionId}`, `🤝 ${PARTNER_APELIDO} conectou o Mercado Pago`, corpoDono, {
        ...dados,
        target: "admin",
      });
    }
    const socioUid = cfg.partnerAppUid || (st.createdByRole === "partner" ? String(st.createdByUid || "") : "");
    if (socioUid) {
      await criarAviso(
        socioUid,
        `${NOTIF_TYPE_CONNECTED}_${connectionId}`,
        "✅ Conexão concluída",
        [
          "Sua metade das vendas cai automaticamente na sua conta Mercado Pago.",
          `Autorização válida até ${dataBrasilia(expiresAtMs)}.`,
        ].join("\n"),
        { ...dados, target: "financeiro" },
      );
    }
    await registrarEvento(
      "conectou",
      `Conectou o Mercado Pago${contaNome ? ` (${contaNome})` : ""} — divisão ${divisao === "mantida_desligada" ? "DESLIGADA" : "ATIVA"}`,
      "🤝",
    );
    return { divisao, notified: true };
  }

  // ---------------------------------------------------------------- callables

  /**
   * Master OU o próprio sócio (usuário cujo e-mail está em «E-mail do usuário
   * do sócio no WisdomApp», com e-mail verificado). Devolve "master" | "partner".
   */
  async function requireMasterOrPartnerSelf(req) {
    if (!req.auth) throw new HttpsError("unauthenticated", "Faça login.");
    if (isMasterToken(req.auth.token)) return "master";
    const cfg = await loadSplitCfg();
    const email = String(req.auth.token?.email || "").trim().toLowerCase();
    const verified = req.auth.token?.email_verified === true;
    const uidOk = !!cfg.partnerAppUid && cfg.partnerAppUid === req.auth.uid;
    const emailOk = !!cfg.partnerAppEmail && cfg.partnerAppEmail === email && verified;
    if (uidOk && (emailOk || !cfg.partnerAppEmail)) return "partner";
    throw new HttpsError("permission-denied", "Só o administrador ou o sócio cadastrado na divisão podem fazer isto.");
  }

  const ctMpPartnerOAuthLink = onCall({ region: "us-central1" }, async (req) => {
    const role = await requireMasterOrPartnerSelf(req);
    const creds = await ownerAppCredentials();
    if (!creds.clientId || !creds.clientSecret) {
      throw new HttpsError(
        "failed-precondition",
        "Cadastre antes o Client ID e o Client Secret da aplicação do dono (aba Mercado Pago › Raihom).",
      );
    }
    const state = crypto.randomBytes(24).toString("hex");
    const expiresAt = Date.now() + OAUTH_STATE_TTL_MS;
    await db().doc(OAUTH_STATE_DOC).set({
      stateHash: sha256(state),
      expiresAt: admin.firestore.Timestamp.fromMillis(expiresAt),
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
      createdByUid: req.auth.uid,
      createdByRole: role,
      used: false,
    });
    const params = new URLSearchParams({
      client_id: creds.clientId,
      response_type: "code",
      platform_id: "mp",
      state,
      redirect_uri: MP_PARTNER_OAUTH_CALLBACK_URL,
    });
    return {
      ok: true,
      url: `${MP_AUTHORIZATION_URL}?${params.toString()}`,
      redirectUri: MP_PARTNER_OAUTH_CALLBACK_URL,
      expiresAtMs: expiresAt,
    };
  });

  const mpPartnerOAuthCallback = onRequest({ region: "us-central1" }, async (req, res) => {
    // Página de retorno (29/11/2026): cartão bonito + botão para voltar ao app
    // já no Financeiro (o web lê `?tab=financeiro`).
    const page = (ok, title, body) => {
      const cor = ok ? "#047857" : "#b91c1c";
      const fundo = ok ? "linear-gradient(135deg,#ecfdf5,#d1fae5)" : "linear-gradient(135deg,#fef2f2,#fee2e2)";
      return res
        .status(ok ? 200 : 400)
        .set("Content-Type", "text/html; charset=utf-8")
        .set("Cache-Control", "no-store")
        .send(
          `<!doctype html><html lang="pt-BR"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>WISDOMAPP · Mercado Pago</title></head>` +
          `<body style="font-family:system-ui,-apple-system,Segoe UI,Roboto,sans-serif;background:${fundo};margin:0;min-height:100vh;padding:16px;box-sizing:border-box">` +
          `<div style="max-width:520px;margin:48px auto;background:#fff;border-radius:22px;overflow:hidden;box-shadow:0 10px 30px rgba(0,0,0,.10)">` +
          `<div style="background:linear-gradient(135deg,#009EE3,#0568D4);color:#fff;padding:18px 22px;font-weight:800;font-size:17px">💳 Mercado Pago · Divisão automática</div>` +
          `<div style="padding:22px">` +
          `<div style="font-size:44px;line-height:1">${ok ? "✅" : "⚠️"}</div>` +
          `<h2 style="margin:10px 0 8px;color:${cor};font-size:22px">${escapeHtml(title)}</h2>` +
          `<p style="color:#334155;line-height:1.55;margin:0 0 18px">${escapeHtml(body)}</p>` +
          `<a href="${APP_FINANCE_URL}" style="display:block;text-align:center;background:${ok ? "#059669" : "#0568D4"};color:#fff;text-decoration:none;font-weight:800;padding:14px 18px;border-radius:14px">Abrir o WisdomApp no Financeiro</a>` +
          `<p style="color:#64748b;font-size:12.5px;margin:12px 0 0;text-align:center">Pode fechar esta página se preferir.</p>` +
          `</div></div></body></html>`,
        );
    };
    // Só avisa o dono de FALHA quando o `state` confere (link verdadeiro, ainda
    // não usado) — recarregar a página de sucesso («já usado») não avisa nada.
    let stateHashOk = "";
    try {
      const code = (req.query.code || "").toString().trim();
      const state = (req.query.state || "").toString().trim();
      const errParam = (req.query.error || "").toString().trim();
      const stateRef = db().doc(OAUTH_STATE_DOC);
      const stSnap = state ? await stateRef.get() : null;
      const st = stSnap && stSnap.exists ? stSnap.data() || {} : {};
      let stateOk = false;
      if (state) {
        const a = Buffer.from(sha256(state));
        const b = Buffer.from(String(st.stateHash || ""));
        stateOk = b.length === a.length && crypto.timingSafeEqual(a, b);
      }
      const stateVivo = stateOk && st.used !== true && tsToMs(st.expiresAt) >= Date.now();
      if (stateVivo) stateHashOk = String(st.stateHash || "");
      if (errParam) {
        if (stateVivo) {
          await stateRef.set({ used: true, usedAt: admin.firestore.FieldValue.serverTimestamp() }, { merge: true });
          await avisarFalhaConexao(
            stateHashOk,
            "recusada",
            errParam === "access_denied"
              ? "ele tocou em «Cancelar»/«Recusar» no Mercado Pago."
              : "o Mercado Pago não concluiu a autorização.",
          );
        }
        return page(false, "Autorização não concluída", "O Mercado Pago não autorizou a conexão. Gere um novo link no app (Financeiro › conta Mercado Pago).");
      }
      if (!code || !state) {
        return page(false, "Link inválido", "Faltam dados na resposta do Mercado Pago. Gere um novo link no app (Financeiro › conta Mercado Pago).");
      }
      if (!stateVivo) {
        return page(false, "Link expirado ou já usado", "Por segurança este link não vale mais. Gere um novo link no app (Financeiro › conta Mercado Pago).");
      }
      // Marca como usado ANTES da troca (o code só vale uma vez).
      await stateRef.set({ used: true, usedAt: admin.firestore.FieldValue.serverTimestamp() }, { merge: true });

      const creds = await ownerAppCredentials();
      const j = await postOAuthToken({
        client_id: creds.clientId,
        client_secret: creds.clientSecret,
        code,
        grant_type: "authorization_code",
        redirect_uri: MP_PARTNER_OAUTH_CALLBACK_URL,
        test_token: false,
      });

      // Não aceitar a conta do próprio dono (ex.: navegador logado no MP do Raihom).
      let ownerUserId = "";
      if (creds.ownerAccessToken) {
        try {
          const me = await fetch("https://api.mercadopago.com/users/me", { headers: mpHeaders(creds.ownerAccessToken) });
          if (me.ok) ownerUserId = String((await me.json()).id || "");
        } catch (_) {}
      }
      if (ownerUserId && String(j.user_id || "") === ownerUserId) {
        await raiseAlert("partner_oauth_same_as_owner", "A autorização foi feita com a conta do DONO, não a do sócio. Gere um novo link e peça ao sócio para entrar com a conta dele.");
        await avisarFalhaConexao(
          stateHashOk,
          "conta_do_dono",
          "a autorização foi feita com a SUA conta Mercado Pago (a do dono), não a dele — o navegador estava logado no seu Mercado Pago.",
        );
        return page(false, "Conta errada", "Esta autorização foi feita com a conta Mercado Pago do dono. Saia do Mercado Pago neste navegador, entre com a SUA conta e gere um novo link no app.");
      }

      // Conexão anterior (para a regra «não religar se o dono desligou depois dela»).
      const prevSnap = await db().doc(PARTNER_OAUTH_DOC).get();
      const prevConnectedAtMs = tsToMs(prevSnap.exists ? (prevSnap.data() || {}).connectedAt : null);
      const connectionId = String(Date.now());

      await db().doc(PARTNER_OAUTH_DOC).set(
        tokenDocFromResponse(j, {
          connectedAt: admin.firestore.FieldValue.serverTimestamp(),
          connectionId,
          lastRefreshAt: admin.firestore.FieldValue.serverTimestamp(),
          ownerUserId: ownerUserId || null,
          disconnected: false,
          authRevoked: false,
          disconnectReason: null,
          disconnectReasonCode: null,
          refreshLockUntil: null,
        }),
        { merge: true },
      );
      console.log("mpPartnerOAuthCallback: sócio conectado (user_id gravado no servidor).");

      // Liga a divisão + avisos. Falha aqui NÃO desfaz a conexão (já gravada).
      let pos = { divisao: "" };
      try {
        pos = await aposConexaoSocio({ j, st, prevConnectedAtMs, connectionId });
      } catch (e) {
        console.error("mpPartnerOAuthCallback aposConexaoSocio:", (e?.message || String(e)).slice(0, 200));
        await raiseAlert("partner_connected_post_failed", `Sócio conectado, mas falhou ligar a divisão/avisar: ${(e?.message || e).toString().slice(0, 160)}`);
      }
      const extra = pos.divisao === "mantida_desligada"
        ? " O dono ainda precisa ligar a divisão no painel."
        : " A divisão automática já está ATIVA — tudo pronto para vender.";
      return page(true, "Conta conectada!", "Sua conta Mercado Pago foi conectada ao WISDOMAPP. A partir de agora sua metade das vendas cai direto na sua conta e aparece no seu Financeiro, na conta «Mercado Pago»." + extra);
    } catch (e) {
      console.error("mpPartnerOAuthCallback:", (e?.message || String(e)).slice(0, 200));
      await raiseAlert("partner_oauth_exchange_failed", `Falha ao conectar a conta do sócio: ${(e?.message || e).toString().slice(0, 160)}`);
      if (stateHashOk) {
        await avisarFalhaConexao(
          stateHashOk,
          "erro",
          "o Mercado Pago recusou a troca do código (o link do Mercado Pago vale só 10 minutos depois de aberto) ou houve um erro de rede.",
        );
      }
      return page(false, "Não foi possível conectar", "O Mercado Pago recusou a troca do código (pode ter passado de 10 minutos). Gere um novo link no app (Financeiro › conta Mercado Pago) e conclua na hora.");
    }
  });

  /** Status simples (sem tokens) — para o card da conta «Mercado Pago» no Financeiro. */
  const ctMpPartnerSplitStatus = onCall({ region: "us-central1" }, async (req) => {
    const role = await requireMasterOrPartnerSelf(req);
    const [cfgSnap, partnerSnap, ledgerSnap, eventsSnap] = await Promise.all([
      db().doc(SPLIT_CFG_DOC).get(),
      db().doc(PARTNER_OAUTH_DOC).get(),
      // Leve: só as últimas 25 linhas (ordem por campo único, sem índice novo).
      db().collection(LEDGER_COL).orderBy("updatedAt", "desc").limit(25).get().catch(() => null),
      db().collection(EVENTS_COL).orderBy("at", "desc").limit(8).get().catch(() => null),
    ]);
    const cfgRaw = cfgSnap.exists ? cfgSnap.data() || {} : {};
    const cfg = normalizeSplitCfg(cfgRaw);
    const p = partnerSnap.exists ? partnerSnap.data() || {} : {};
    const expiresAtMs = tsToMs(p.expiresAt);
    const connected = !!p.access_token && p.disconnected !== true && p.authRevoked !== true && expiresAtMs > Date.now();
    // Última venda DIVIDIDA de verdade (cobrada na conta do sócio e aprovada).
    let lastSplitSale = null;
    // Vendas que caíram inteiras no dono (plano B) nos últimos 30 dias e ainda
    // sem `acertadoEm` — o Raio mostra como «a acertar».
    const pendingUnsplit = { count: 0, partnerShare: 0 };
    const limite30 = Date.now() - 30 * 86400000;
    for (const doc of ledgerSnap?.docs || []) {
      const l = doc.data() || {};
      if (l.splitFallback === true && l.status === "approved" && !l.acertadoEm &&
          (tsToMs(l.updatedAt) || 0) >= limite30) {
        pendingUnsplit.count++;
        pendingUnsplit.partnerShare = money(pendingUnsplit.partnerShare + num(l.partnerShareEstimate, 0));
      }
    }
    for (const doc of ledgerSnap?.docs || []) {
      const l = doc.data() || {};
      if (l.account !== "partner" || l.status !== "approved") continue;
      const est = l.estimate || {};
      lastSplitSale = {
        gross: l.gross ?? est.gross ?? null,
        mpFee: l.mpFeeReal ?? est.estFee ?? null,
        ownerNet: l.ownerNetReal ?? est.ownerNetEst ?? null,
        partnerNet: l.partnerNetReal ?? est.partnerNetEst ?? null,
        method: l.paymentMethodId || est.method || null,
        real: l.mpFeeReal != null,
        atMs: Date.parse(l.dateApproved || "") || tsToMs(l.updatedAt) || null,
      };
      break;
    }
    return {
      // Para o Raio ⚡ (cartão de status) e o destaque «conectou nas últimas 48 h».
      feePixPercent: cfg.feePixPercent,
      feeCardUpfrontPercent: cfg.feeCardUpfrontPercent,
      feeCardInstallmentsPercent: cfg.feeCardInstallmentsPercent,
      feeFixedAmount: cfg.feeFixedAmount,
      partnerMpNome: p.partnerMpNome || null,
      partnerMpEmail: p.partnerMpEmail || null,
      connectionId: p.connectionId || null,
      ligadaAutomaticamenteEmMs: tsToMs(cfgRaw.ligadaAutomaticamenteEm) || null,
      desligadaManualmenteEmMs: tsToMs(cfgRaw.desligadaManualmenteEm) || null,
      lastSplitSale,
      pendingUnsplit,
      disconnectReason: connected ? null : (p.disconnectReason || null),
      // Só dono/Isabelle veem o histórico (o sócio vê o próprio status).
      events: role === "master"
        ? (eventsSnap?.docs || []).map((doc) => {
          const e = doc.data() || {};
          return { tipo: e.tipo || "", texto: e.texto || "", emoji: e.emoji || "•", atMs: tsToMs(e.at) || null };
        })
        : [],
      ok: true,
      role,
      enabled: cfg.enabled === true,
      ownerNetPercent: cfg.ownerNetPercent,
      connected,
      liveMode: p.live_mode === true,
      connectedAtMs: tsToMs(p.connectedAt),
      lastRefreshAtMs: tsToMs(p.lastRefreshAt),
      expiresAtMs: expiresAtMs || null,
      daysLeft: expiresAtMs ? Math.max(0, Math.floor((expiresAtMs - Date.now()) / 86400000)) : null,
      disconnected: p.disconnected === true,
      hasError: !!p.lastError,
    };
  });

  const ctMpPartnerDisconnect = onCall({ region: "us-central1" }, async (req) => {
    await requireMaster(req);
    await db().doc(PARTNER_OAUTH_DOC).set(
      {
        access_token: admin.firestore.FieldValue.delete(),
        refresh_token: admin.firestore.FieldValue.delete(),
        disconnected: true,
        disconnectedAt: admin.firestore.FieldValue.serverTimestamp(),
        disconnectedByUid: req.auth.uid,
      },
      { merge: true },
    );
    await avisarDesconexao("app");
    return { ok: true, message: "Conta do sócio desconectada. Novos pagamentos caem só na conta do dono." };
  });

  const ctMpSplitSaveConfig = onCall({ region: "us-central1" }, async (req) => {
    await requireMaster(req);
    const d = req.data || {};
    const cfg = normalizeSplitCfg({
      enabled: d.enabled === true,
      ownerNetPercent: d.ownerNetPercent,
      feePixPercent: d.feePixPercent,
      feeCardUpfrontPercent: d.feeCardUpfrontPercent,
      feeCardInstallmentsPercent: d.feeCardInstallmentsPercent,
      feeFixedAmount: d.feeFixedAmount,
    });
    // Campos do usuário do sócio: só mexe quando o app manda (versão antiga não apaga).
    const { partnerAppEmail: _e, partnerAppUid: _u, ...feeCfg } = cfg;
    const patch = { ...feeCfg, updatedAt: admin.firestore.FieldValue.serverTimestamp(), updatedByUid: req.auth.uid };
    if (d.partnerAppEmail !== undefined && d.partnerAppEmail !== null) {
      const email = String(d.partnerAppEmail || "").trim().toLowerCase();
      if (!email) {
        patch.partnerAppEmail = "";
        patch.partnerAppUid = "";
      } else {
        if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) {
          throw new HttpsError("invalid-argument", "E-mail do usuário do sócio inválido.");
        }
        let user = null;
        try {
          user = await admin.auth().getUserByEmail(email);
        } catch (_) {}
        if (!user?.uid) {
          throw new HttpsError("not-found", `Nenhum usuário do WisdomApp com o e-mail ${email}. Peça ao sócio para criar a conta no app primeiro.`);
        }
        patch.partnerAppEmail = email;
        patch.partnerAppUid = user.uid;
      }
    }
    // «Dividir automaticamente» desligado À MÃO (29/11/2026): a reconexão do
    // sócio não religa por cima da decisão do dono. Religou à mão = esquece.
    const antes = await loadSplitCfg();
    if (antes.enabled === true && feeCfg.enabled !== true) {
      patch.desligadaManualmenteEm = admin.firestore.FieldValue.serverTimestamp();
      patch.desligadaManualmentePorUid = req.auth.uid;
    } else if (antes.enabled !== true && feeCfg.enabled === true) {
      patch.desligadaManualmenteEm = admin.firestore.FieldValue.delete();
      patch.desligadaManualmentePorUid = admin.firestore.FieldValue.delete();
      patch.ligadaManualmenteEm = admin.firestore.FieldValue.serverTimestamp();
    }
    await db().doc(SPLIT_CFG_DOC).set(patch, { merge: true });
    const saved = await loadSplitCfg();
    return { ok: true, config: saved };
  });

  const ctMpSplitStatus = onCall({ region: "us-central1" }, async (req) => {
    await requireMaster(req);
    const [cfg, partnerSnap, creds, alertsSnap, ledgerSnap] = await Promise.all([
      loadSplitCfg(),
      db().doc(PARTNER_OAUTH_DOC).get(),
      ownerAppCredentials(),
      db().collection(ALERTS_COL).orderBy("lastAt", "desc").limit(10).get().catch(() => null),
      db().collection(LEDGER_COL).orderBy("updatedAt", "desc").limit(40).get().catch(() => null),
    ]);
    const p = partnerSnap.exists ? partnerSnap.data() || {} : {};
    const connected = !!p.access_token && p.disconnected !== true && p.authRevoked !== true && tsToMs(p.expiresAt) > Date.now();
    const alerts = (alertsSnap?.docs || []).map((doc) => {
      const a = doc.data() || {};
      return { code: a.code || "", message: a.message || "", day: a.day || "", count: a.count || 1, lastAtMs: tsToMs(a.lastAt) };
    });
    const totals = { gross: 0, mpFee: 0, ownerNet: 0, partnerNet: 0, acerto: 0, count: 0 };
    const ledger = (ledgerSnap?.docs || []).map((doc) => {
      const l = doc.data() || {};
      const est = l.estimate || {};
      const row = {
        paymentId: doc.id,
        account: l.account || "owner",
        splitFallback: l.splitFallback === true,
        status: l.status || null,
        method: l.paymentMethodId || est.method || null,
        gross: l.gross ?? est.gross ?? null,
        mpFee: l.mpFeeReal ?? est.estFee ?? null,
        ownerNet: l.ownerNetReal ?? est.ownerNetEst ?? null,
        partnerNet: l.partnerNetReal ?? est.partnerNetEst ?? null,
        acerto: l.acertoDonoDeveAoSocio ?? null,
        real: l.mpFeeReal != null,
        createdAtMs: tsToMs(l.createdAt) || tsToMs(l.updatedAt),
      };
      if (row.status === "approved" && row.real) {
        totals.count++;
        totals.gross = money(totals.gross + num(row.gross));
        totals.mpFee = money(totals.mpFee + num(row.mpFee));
        totals.ownerNet = money(totals.ownerNet + num(row.ownerNet));
        totals.partnerNet = money(totals.partnerNet + num(row.partnerNet));
        totals.acerto = money(totals.acerto + num(row.acerto));
      }
      return row;
    });
    return {
      ok: true,
      config: cfg,
      redirectUri: MP_PARTNER_OAUTH_CALLBACK_URL,
      ownerAppReady: !!creds.clientId && !!creds.clientSecret,
      partner: {
        connected,
        userId: p.user_id || null,
        liveMode: p.live_mode === true,
        connectedAtMs: tsToMs(p.connectedAt),
        lastRefreshAtMs: tsToMs(p.lastRefreshAt),
        expiresAtMs: tsToMs(p.expiresAt),
        lastError: p.lastError || null,
        disconnected: p.disconnected === true,
      },
      alerts,
      ledger,
      totals,
    };
  });

  const mpPartnerOAuthRefreshScheduled = onSchedule(
    { schedule: "every 24 hours", region: "us-central1" },
    async () => {
      try {
        await refreshPartnerToken();
      } catch (e) {
        console.error("mpPartnerOAuthRefreshScheduled:", e?.message || e);
      }
      // Aviso de vencimento (15 e 3 dias) / expirado, se a renovação não aconteceu.
      try {
        await conferirVencimentoSocio();
      } catch (e) {
        console.error("mpPartnerOAuthRefreshScheduled vencimento:", e?.message || e);
      }
    },
  );

  return {
    loadSplitCfg,
    resolveSplitForCreation,
    recordCreationEstimate,
    recordLedgerFromPayment,
    fetchPaymentAnyAccount,
    getPartnerAccess,
    raiseAlert,
    exports: {
      ctMpPartnerOAuthLink,
      mpPartnerOAuthCallback,
      ctMpPartnerDisconnect,
      ctMpSplitSaveConfig,
      ctMpSplitStatus,
      ctMpPartnerSplitStatus,
      mpPartnerOAuthRefreshScheduled,
    },
  };
}

module.exports = {
  createMpSplit,
  computeNetSplit,
  buildLedgerFromPayment,
  realFeesFromPayment,
  normalizeSplitCfg,
  MP_PARTNER_OAUTH_CALLBACK_URL,
  DEFAULT_SPLIT_CFG,
};
