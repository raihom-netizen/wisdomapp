/**
 * Venda aprovada no Mercado Pago → lançamento AUTOMÁTICO no Financeiro (29/11/2026).
 *
 * Para cada assinatura paga do WISDOMAPP (licença mensal/anual, PIX ou cartão):
 *   - DONO (raihom@gmail.com; a Isabelle usa o MESMO financeiro pelo
 *     compartilhamento de dados — grava só no titular): conta «Mercado Pago»
 *     criada se não existir + RECEITA paga com o LÍQUIDO do dono.
 *   - SÓCIO (Tarley; uid configurado no cartão da divisão): o mesmo com o
 *     líquido DELE, só quando a divisão automática foi aplicada.
 *   - Push «💰 Nova venda» para dono (chega também no aparelho da Isabelle) e sócio.
 *   - Estorno/chargeback: despesa de estorno na mesma conta + receita marcada.
 *
 * Idempotência: transação `mp_<paymentId>` (estorno `mp_<paymentId>_estorno`),
 * notificação `mp_sale_<paymentId>` (create → o push sai uma vez só) e o
 * controle `mp_sale_posts/{paymentId}` (sem regra → negado ao cliente).
 *
 * Saldo: o app calcula o saldo de conta manual SOMANDO os lançamentos pagos
 * (`financeAccountId` + status `paid`); os agregados mensais são mantidos pelo
 * gatilho `financeMonthBucketsOnTransactionWrite`. Por isso NÃO se grava
 * `balance` na conta (só conta do Open Finance tem saldo do banco).
 *
 * Origem (a conta MP do dono recebe de OUTROS projetos): só lança o que é
 * COMPROVADAMENTE do WISDOMAPP — ver `checkWisdomOrigin`.
 *
 * Nunca lança exceção para quem chama: falha vira alerta em `mp_split_alerts`.
 */
const admin = require("firebase-admin");
const { buildLedgerFromPayment, computeNetSplit } = require("./mp_split_oauth");
const { raioEnviarMensagem } = require("./raio_mensagens");

const OWNER_EMAIL = "raihom@gmail.com";
const OWNER_SHARED_EMAILS = Object.freeze(["isabelle.krdoso@gmail.com"]);
const POSTS_COL = "mp_sale_posts";
const MP_PRESET_ID = "mercadopago";
const MP_ACCOUNT_DOC_ID = "mercadopago_vendas";
const CATEGORY_MONTHLY = "Licença mensal";
const CATEGORY_ANNUAL = "Licença anual";
const CATEGORY_REFUND = "Estorno de licença";
const WISDOM_MARKERS = new Set(["wisdomapp", "wisdom", "wisdom_app"]);
/** Vendas aprovadas antes disto não são lançadas (evita despejar o histórico no 1.º sync). */
const SALE_POSTING_SINCE_MS = Date.parse("2026-11-29T00:00:00-03:00");
const REFUND_STATUSES = new Set(["refunded", "charged_back"]);

function money(v) {
  const n = Number(v);
  return Number.isFinite(n) ? Math.round(n * 100) / 100 : 0;
}

function low(v) {
  return (v == null ? "" : String(v)).trim().toLowerCase();
}

function brl(v) {
  try {
    return new Intl.NumberFormat("pt-BR", { style: "currency", currency: "BRL" }).format(money(v));
  } catch (_) {
    return `R$ ${money(v).toFixed(2).replace(".", ",")}`;
  }
}

function dataHoraBr(date) {
  try {
    return new Intl.DateTimeFormat("pt-BR", {
      timeZone: "America/Sao_Paulo",
      day: "2-digit",
      month: "2-digit",
      year: "numeric",
      hour: "2-digit",
      minute: "2-digit",
    }).format(date);
  } catch (_) {
    return date.toISOString();
  }
}

/** «29/11 15:30» (Brasília) — linha curta do push. */
function dataCurtaBr(date) {
  try {
    return new Intl.DateTimeFormat("pt-BR", {
      timeZone: "America/Sao_Paulo",
      day: "2-digit",
      month: "2-digit",
      hour: "2-digit",
      minute: "2-digit",
    }).format(date).replace(",", "");
  } catch (_) {
    return "";
  }
}

/**
 * Corpo do push de venda/estorno em LINHAS CURTAS (o Android expande em
 * BigText; iOS e web mostram as quebras):
 *   R$ X líquido para você · bruto R$ Y
 *   Cliente: Nome Completo
 *   E-mail: fulano@…
 *   PIX · 29/11 15:30
 */
function corpoPushVenda({ linha1, cliente, email, forma, quando }) {
  const linhas = [linha1];
  if (cliente) linhas.push(`Cliente: ${cliente}`);
  if (email) linhas.push(`E-mail: ${email}`);
  linhas.push([forma, quando].filter(Boolean).join(" · "));
  return linhas.filter((l) => l && String(l).trim()).join("\n");
}

function planLabel(planCode) {
  const p = low(planCode);
  const anual = p.includes("annual") || p.includes("anual") || p.includes("year");
  const pro = p.includes("pro");
  return {
    anual,
    nome: `${pro ? "Premium PRO" : "Premium"} ${anual ? "Anual" : "Mensal"}`,
    categoria: anual ? CATEGORY_ANNUAL : CATEGORY_MONTHLY,
  };
}

function formaPagamento(payment) {
  const type = low(payment?.payment_type_id);
  const method = low(payment?.payment_method_id);
  if (method === "pix" || type === "bank_transfer") return "PIX";
  if (type === "credit_card") {
    const n = Number(payment?.installments) || 1;
    const bandeira = method ? ` ${method.toUpperCase()}` : "";
    return `Cartão${bandeira} ${n}x`;
  }
  if (type === "debit_card") return "Cartão de débito";
  if (type === "ticket") return "Boleto";
  return method ? method.toUpperCase() : "Mercado Pago";
}

function createMpSaleFinance({ mpSplit, getPaymentMetadata, inferPlanCodeFromAmount, loadMpPriceByPlanMerged }) {
  const db = () => admin.firestore();
  const FV = admin.firestore.FieldValue;
  let ownerUidCache = null;

  async function alert(code, message, extra = {}) {
    try {
      await mpSplit.raiseAlert(code, String(message).slice(0, 300), extra);
    } catch (_) {}
  }

  async function uidByEmail(email) {
    try {
      const u = await admin.auth().getUserByEmail(email);
      return u?.uid || null;
    } catch (_) {
      return null;
    }
  }

  async function ownerUid() {
    if (ownerUidCache) return ownerUidCache;
    ownerUidCache = await uidByEmail(OWNER_EMAIL);
    return ownerUidCache;
  }

  /**
   * Filtro ESTRITO de origem (todos juntos):
   *  1. Nenhum marcador de OUTRO projeto em metadata (ct_integration/integration/app/app_id).
   *  2. external_reference = uid da licença e esse uid existe em `users/` deste projeto.
   *  3. Com marcador WISDOMAPP: o pagamento consta em `pending_payment` (PIX gerado aqui)
   *     OU no ledger da divisão (estimativa gravada na criação) OU a metadata traz o
   *     mesmo uid + plano/valor de um plano WISDOMAPP (Checkout Pro criado por este backend).
   *  4. Sem marcador (pagamento antigo): external_reference de usuário do WISDOMAPP
   *     E valor igual a um preço de plano do WISDOMAPP E (pending_payment OU uid na metadata).
   */
  async function checkWisdomOrigin(payment, uid) {
    const meta = getPaymentMetadata(payment) || {};
    const marks = [meta.app, meta.ct_integration, meta.integration, meta.app_id, meta.appId]
      .map(low)
      .filter(Boolean);
    if (marks.some((m) => !WISDOM_MARKERS.has(m))) return { ok: false, reason: "marcador_outro_projeto" };
    const hasMarker = marks.some((m) => WISDOM_MARKERS.has(m));
    const extRef = String(payment?.external_reference || "").trim();
    if (!extRef || !uid || extRef !== uid) return { ok: false, reason: "external_reference_diferente" };
    const userSnap = await db().doc(`users/${extRef}`).get();
    if (!userSnap.exists) return { ok: false, reason: "usuario_inexistente" };

    const paymentId = String(payment.id || "");
    let pending = false;
    try {
      const q = await db().collectionGroup("pending_payment").where("paymentId", "==", paymentId).limit(1).get();
      pending = !q.empty && q.docs[0].ref.path.startsWith(`users/${extRef}/`);
    } catch (_) {}
    let ledger = false;
    try {
      const l = await db().collection("mp_split_ledger").doc(paymentId).get();
      ledger = l.exists && !!l.data()?.createdAt;
    } catch (_) {}
    const metaUid = String(meta.uid || meta.userId || meta.user_id || meta.firebase_uid || "").trim();
    const priceMap = await loadMpPriceByPlanMerged();
    const amountPlan = inferPlanCodeFromAmount(payment.transaction_amount, priceMap);
    const metaPlan = low(meta.plan_code || meta.planCode || meta.plan);
    const hasPromo = !!String(meta.promo_id || meta.promoId || meta.promotion_id || "").trim();

    if (hasMarker) {
      if (pending || ledger) return { ok: true, via: pending ? "marcador+pending_payment" : "marcador+ledger" };
      if (metaUid === extRef && metaPlan && (amountPlan || hasPromo)) return { ok: true, via: "marcador+metadata_checkout" };
      return { ok: false, reason: "marcador_sem_registro" };
    }
    if (amountPlan && (pending || metaUid === extRef)) return { ok: true, via: "legado_valor_plano" };
    return { ok: false, reason: "sem_marcador_e_sem_prova" };
  }

  /** Bruto, tarifa e líquidos (real quando o MP já mandou fee_details). */
  async function computeShares(payment, accountHint) {
    const meta = getPaymentMetadata(payment) || {};
    const cfg = await mpSplit.loadSplitCfg();
    const account = accountHint ||
      (low(meta.split_account || meta.splitAccount) === "partner" ? "partner" : "owner");
    const l = buildLedgerFromPayment(payment, account, cfg);
    const gross = money(l.gross);
    let mpFee;
    let ownerNet;
    let partnerNet;
    let real = l.mpFeeReal != null;
    if (real) {
      mpFee = money(l.mpFeeReal);
      ownerNet = money(l.ownerNetReal);
      partnerNet = money(l.partnerNetReal);
    } else if (account === "partner") {
      ownerNet = money(meta.split_owner_fee ?? meta.splitOwnerFee ?? payment.application_fee ?? payment.marketplace_fee ?? 0);
      const pEst = Number(meta.split_partner_net_estimate ?? meta.splitPartnerNetEstimate);
      partnerNet = money(Number.isFinite(pEst) ? pEst : gross - ownerNet);
      mpFee = money(Math.max(gross - ownerNet - partnerNet, 0));
    } else {
      const netMp = Number(l.netReceivedAmountMp);
      if (Number.isFinite(netMp) && netMp > 0) {
        ownerNet = money(netMp);
        real = true;
      } else {
        const method = low(payment.payment_method_id) === "pix" ? "pix"
          : (Number(payment.installments) > 1 ? "card_installments" : "card_upfront");
        ownerNet = computeNetSplit(gross, method, cfg).netEst;
      }
      partnerNet = 0;
      mpFee = money(Math.max(gross - ownerNet, 0));
    }
    // Sem divisão aplicada (fallback): o que o dono deve repassar no acerto.
    const pctOwner = Number(l.ownerNetPercentTarget) || cfg.ownerNetPercent || 50;
    const acerto = account === "partner"
      ? (l.acertoDonoDeveAoSocio ?? 0)
      : (low(meta.split_fallback) === "true" || meta.split_fallback === true
        ? money(((gross - mpFee) * (100 - pctOwner)) / 100)
        : 0);
    return { account, gross, mpFee, ownerNet, partnerNet, real, acerto: money(acerto), cfg };
  }

  async function clientInfo(payment, uid) {
    const meta = getPaymentMetadata(payment) || {};
    let nome = "";
    let email = "";
    try {
      const s = await db().doc(`users/${uid}`).get();
      const d = s.exists ? s.data() || {} : {};
      nome = String(d.name || d.displayName || d.nome || "").trim();
      email = String(d.email || "").trim();
    } catch (_) {}
    if (!nome) {
      nome = [payment?.payer?.first_name, payment?.payer?.last_name].filter(Boolean).join(" ").trim();
    }
    if (!email) email = String(payment?.payer?.email || meta.email || "").trim();
    return { nome: nome || "Cliente", email };
  }

  /** Conta «Mercado Pago» do usuário (usa a dele se já existir; senão cria com id fixo). */
  async function ensureMpAccount(uid) {
    const col = db().collection(`users/${uid}/finance_accounts`);
    const fixed = await col.doc(MP_ACCOUNT_DOC_ID).get();
    if (fixed.exists) return MP_ACCOUNT_DOC_ID;
    const snap = await col.where("presetId", "==", MP_PRESET_ID).limit(10).get();
    const usable = snap.docs.find((d) => {
      const pt = String(d.data()?.productType || "");
      return pt !== "card" && pt !== "vault";
    });
    if (usable) return usable.id;
    try {
      await col.doc(MP_ACCOUNT_DOC_ID).create({
        presetId: MP_PRESET_ID,
        productType: "checking",
        kind: "bank",
        nickname: "Mercado Pago",
        sortOrder: Date.now() % 1000000,
        autoCreatedBy: "mp_sales",
        createdAt: FV.serverTimestamp(),
        updatedAt: FV.serverTimestamp(),
      });
    } catch (e) {
      if (!(e?.code === 6 || /already exists/i.test(String(e?.message || "")))) throw e;
    }
    return MP_ACCOUNT_DOC_ID;
  }

  /** Categorias de receita «Licença mensal/anual» e despesa «Estorno de licença» (formato do app). */
  async function ensureCategories(uid) {
    const ref = db().doc(`users/${uid}/settings/custom_categories`);
    const snap = await ref.get();
    const d = snap.exists ? snap.data() || {} : {};
    const list = (v) => (Array.isArray(v) ? v.map((x) => String(x)) : []);
    const has = (arr, name) => arr.some((c) => c.trim().toLowerCase() === name.toLowerCase());
    const income = list(d.income);
    const expense = list(d.expense);
    const addIncome = [CATEGORY_MONTHLY, CATEGORY_ANNUAL].filter((c) => !has(income, c));
    const addExpense = [CATEGORY_REFUND].filter((c) => !has(expense, c));
    if (!addIncome.length && !addExpense.length && snap.exists) return;
    const sortPt = (a, b) => a.localeCompare(b, "pt-BR", { sensitivity: "base" });
    await ref.set(
      {
        income: [...income, ...addIncome].sort(sortPt),
        expense: [...expense, ...addExpense].sort(sortPt),
        updatedAt: FV.serverTimestamp(),
      },
      { merge: true },
    );
  }

  /** Receita idempotente `mp_<id>`. Atualiza valores só enquanto eram estimados. */
  async function upsertIncome(uid, accountId, { paymentId, amount, category, description, when, sale, cliente, real }) {
    const ref = db().doc(`users/${uid}/transactions/mp_${paymentId}`);
    const ts = admin.firestore.Timestamp.fromDate(when);
    return db().runTransaction(async (tx) => {
      const cur = await tx.get(ref);
      if (cur.exists) {
        const c = cur.data() || {};
        if (c.mpSale?.real === true || !real || c.editedByUserAt) return "exists";
        tx.set(ref, { amount, mpSale: sale, updatedAt: FV.serverTimestamp() }, { merge: true });
        return "updated";
      }
      tx.set(ref, {
        type: "income",
        amount,
        category,
        description,
        status: "paid",
        date: ts,
        effectiveDate: ts,
        recurrence: "none",
        installmentCount: 1,
        installmentIndex: 1,
        financeAccountId: accountId,
        addToCalendar: false,
        source: "mercado_pago",
        parceiroNome: cliente,
        parceiroTipo: "pessoa",
        mpPaymentId: String(paymentId),
        mpSale: sale,
        createdAt: FV.serverTimestamp(),
        updatedAt: FV.serverTimestamp(),
      });
      return "created";
    });
  }

  /**
   * Aviso de venda/estorno: vira MENSAGEM do Raio ⚡ (caixa de entrada) + push
   * que abre o chat do Raio na mensagem; o cartão tem «Abrir Financeiro» (já
   * na conta Mercado Pago). Id fixo → idempotente (repetir não duplica).
   */
  async function notify(uid, id, title, body, accountId, paymentId, extra = {}) {
    const tipo = extra.type || "mp_sale";
    const r = await raioEnviarMensagem(
      uid,
      {
        id,
        titulo: title,
        corpo: body,
        tipo,
        acao: {
          rota: "financeiro",
          rotulo: "Abrir Financeiro",
          args: { financeAccountId: accountId || "" },
        },
      },
      {
        notificacao: {
          id,
          title,
          body,
          data: {
            type: tipo,
            channelKind: "financeiro",
            category: "financeiro",
            financeAccountId: accountId || "",
            paymentId: String(paymentId),
            ...(extra.data || {}),
          },
        },
      },
    );
    return r.criada;
  }

  /** A Isabelle é sub-login ativo do dono? Então o push do dono já chega no aparelho dela. */
  async function sharedViewerNeedsOwnPush(email, ownerId) {
    try {
      const s = await db().collection("delegate_email_index").doc(email).get();
      const d = s.exists ? s.data() || {} : {};
      if (d.active === true && String(d.principalUid || "") === ownerId) return null;
    } catch (_) {}
    return uidByEmail(email);
  }

  async function postApproved(payment, ctx) {
    const paymentId = String(payment.id);
    const approvedAt = payment.date_approved ? new Date(payment.date_approved) : new Date();
    if (Number.isNaN(approvedAt.getTime()) || approvedAt.getTime() < SALE_POSTING_SINCE_MS) return;

    const postRef = db().collection(POSTS_COL).doc(paymentId);
    const prev = (await postRef.get()).data() || {};
    const cfgNow = await mpSplit.loadSplitCfg();
    const partnerUidNow = String(cfgNow.partnerAppUid || "").trim();
    const ownerDone = prev.ownerDone === true && prev.real === true;
    const partnerPendingUid = prev.partnerNeedsUid === true && !!partnerUidNow;
    if (prev.skipped === true) return;
    if (ownerDone && prev.partnerNeedsUid === true && !partnerUidNow) return;
    if (ownerDone && prev.partnerDone !== false && !partnerPendingUid) return;

    const origin = await checkWisdomOrigin(payment, ctx.uid);
    if (!origin.ok) {
      await postRef.set({ skipped: true, reason: origin.reason, updatedAt: FV.serverTimestamp() }, { merge: true });
      console.log(`mpSaleFinance: ${paymentId} não lançado (${origin.reason}).`);
      return;
    }

    const ownerId = await ownerUid();
    if (!ownerId) {
      await alert("sale_owner_uid_missing", `Venda ${paymentId}: usuário do dono (${OWNER_EMAIL}) não encontrado no Auth — não lançado no Financeiro.`);
      return;
    }
    const sh = await computeShares(payment, ctx.mpAccount);
    const plano = planLabel(ctx.planCode);
    const forma = formaPagamento(payment);
    const cli = await clientInfo(payment, ctx.uid);
    const quando = dataHoraBr(approvedAt);
    const splitApplied = sh.account === "partner" && sh.partnerNet > 0;
    const sale = {
      paymentId,
      planCode: ctx.planCode || null,
      plano: plano.nome,
      forma,
      clienteUid: ctx.uid,
      clienteNome: cli.nome,
      clienteEmail: cli.email || null,
      bruto: sh.gross,
      taxaMp: sh.mpFee,
      liquidoTotal: money(sh.gross - sh.mpFee),
      liquidoDono: sh.ownerNet,
      liquidoSocio: sh.partnerNet,
      divisaoAplicada: splitApplied,
      acertoDonoDeveAoSocio: sh.acerto,
      real: sh.real,
      origem: origin.via,
      aprovadoEm: admin.firestore.Timestamp.fromDate(approvedAt),
      aprovadoEmBr: quando,
    };
    const baseDesc = `Assinatura WisdomApp ${plano.nome} · ${forma} · ${cli.nome}${cli.email ? ` (${cli.email})` : ""} · MP #${paymentId} · ${quando}`;
    const obs = `Bruto ${brl(sh.gross)} · Taxa MP ${brl(sh.mpFee)}${splitApplied ? ` · Parte do sócio ${brl(sh.partnerNet)}` : ""}${!sh.real ? " · (taxa estimada)" : ""}`;
    const obsSocio = `Bruto ${brl(sh.gross)} · Taxa MP ${brl(sh.mpFee)} · Parte do dono ${brl(sh.ownerNet)}${!sh.real ? " · (taxa estimada)" : ""}`;
    const result = { ownerDone: prev.ownerDone === true, partnerDone: prev.partnerDone };

    // ---- DONO
    let ownerAccountId = prev.ownerAccountId || null;
    try {
      if (sh.ownerNet > 0) {
        ownerAccountId = await ensureMpAccount(ownerId);
        await ensureCategories(ownerId);
        await upsertIncome(ownerId, ownerAccountId, {
          paymentId,
          amount: sh.ownerNet,
          category: plano.categoria,
          description: `${baseDesc} — ${obs}`,
          when: approvedAt,
          sale: { ...sale, para: "dono" },
          cliente: cli.nome,
          real: sh.real,
        });
        result.ownerDone = true;
      }
    } catch (e) {
      await alert("sale_owner_post_failed", `Venda ${paymentId}: falha ao lançar no Financeiro do dono: ${e?.message || e}`);
    }

    // ---- ISABELLE (dono, 29/11/2026: «lançar nela» — mesmo líquido do dono no Financeiro dela)
    const sharedTargets = Array.isArray(prev.sharedTargets) ? prev.sharedTargets.slice() : [];
    for (const email of OWNER_SHARED_EMAILS) {
      try {
        if (!(sh.ownerNet > 0)) break;
        const sUid = await uidByEmail(email);
        if (!sUid || sUid === ownerId) continue;
        // Já vê o Financeiro do dono pelo compartilhamento (sub-login ativo) → não duplicar.
        const idx = await db().doc(`delegate_email_index/${String(email).toLowerCase()}`).get().catch(() => null);
        if (idx && idx.exists && idx.data()?.active === true && String(idx.data()?.principalUid || "") === ownerId) continue;
        const sAcc = await ensureMpAccount(sUid);
        await ensureCategories(sUid);
        await upsertIncome(sUid, sAcc, {
          paymentId,
          amount: sh.ownerNet,
          category: plano.categoria,
          description: `${baseDesc} — ${obs}`,
          when: approvedAt,
          sale: { ...sale, para: "dono_compartilhado" },
          cliente: cli.nome,
          real: sh.real,
        });
        if (!sharedTargets.some((t) => t.uid === sUid)) sharedTargets.push({ uid: sUid, accountId: sAcc });
      } catch (e) {
        await alert("sale_shared_post_failed", `Venda ${paymentId}: falha ao lançar no Financeiro de ${email}: ${e?.message || e}`);
      }
    }
    result.sharedTargets = sharedTargets;

    // ---- SÓCIO
    let partnerAccountId = prev.partnerAccountId || null;
    let partnerNeedsUid = false;
    if (splitApplied) {
      if (!partnerUidNow) {
        partnerNeedsUid = true;
        result.partnerDone = false;
        await alert("sale_partner_uid_missing", `Venda ${paymentId}: divisão aplicada mas o «e-mail do usuário do sócio no WisdomApp» não está configurado — lançamento do sócio pendente.`);
      } else if (partnerUidNow === ownerId) {
        result.partnerDone = true;
      } else {
        try {
          partnerAccountId = await ensureMpAccount(partnerUidNow);
          await ensureCategories(partnerUidNow);
          await upsertIncome(partnerUidNow, partnerAccountId, {
            paymentId,
            amount: sh.partnerNet,
            category: plano.categoria,
            description: `${baseDesc} — ${obsSocio}`,
            when: approvedAt,
            sale: { ...sale, para: "socio" },
            cliente: cli.nome,
            real: sh.real,
          });
          result.partnerDone = true;
        } catch (e) {
          result.partnerDone = false;
          await alert("sale_partner_post_failed", `Venda ${paymentId}: falha ao lançar no Financeiro do sócio: ${e?.message || e}`);
        }
      }
    } else {
      result.partnerDone = true; // nada a lançar para o sócio (sem divisão)
    }

    // ---- PUSH (um por pessoa, idempotente)
    try {
      const title = `💰 Nova venda — ${plano.nome}`;
      const quandoCurto = dataCurtaBr(approvedAt);
      const linhasBase = { cliente: cli.nome, email: cli.email || "", forma, quando: quandoCurto };
      const dadosPush = {
        data: {
          plano: plano.nome,
          clienteNome: cli.nome || "",
          clienteEmail: cli.email || "",
          forma,
          bruto: String(sh.gross),
        },
      };
      const corpoDono = corpoPushVenda({
        ...linhasBase,
        linha1: `${brl(sh.ownerNet)} líquido para você · bruto ${brl(sh.gross)}`,
      });
      if (sh.ownerNet > 0) {
        await notify(ownerId, `mp_sale_${paymentId}`, title, corpoDono, ownerAccountId, paymentId, dadosPush);
        for (const email of OWNER_SHARED_EMAILS) {
          const viewer = await sharedViewerNeedsOwnPush(email, ownerId);
          if (viewer && viewer !== ownerId) {
            await notify(viewer, `mp_sale_${paymentId}`, title, corpoDono, ownerAccountId, paymentId, dadosPush);
          }
        }
      }
      if (partnerUidNow && partnerUidNow !== ownerId) {
        const corpoSocio = corpoPushVenda({
          ...linhasBase,
          linha1: splitApplied
            ? `${brl(sh.partnerNet)} líquido para você · bruto ${brl(sh.gross)}`
            : `Sem divisão automática · sua parte ${brl(sh.acerto)} entra no acerto · bruto ${brl(sh.gross)}`,
        });
        await notify(partnerUidNow, `mp_sale_${paymentId}`, title, corpoSocio, splitApplied ? partnerAccountId : "", paymentId, dadosPush);
      }
    } catch (e) {
      await alert("sale_push_failed", `Venda ${paymentId}: falha ao criar a notificação: ${e?.message || e}`);
    }

    await postRef.set(
      {
        paymentId,
        ownerUid: ownerId,
        ownerAccountId: ownerAccountId || null,
        partnerUid: partnerUidNow || null,
        partnerAccountId: partnerAccountId || null,
        ownerDone: result.ownerDone === true,
        partnerDone: result.partnerDone !== false,
        partnerNeedsUid,
        sharedTargets: result.sharedTargets || [],
        real: sh.real,
        sale,
        skipped: false,
        updatedAt: FV.serverTimestamp(),
        ...(prev.createdAt ? {} : { createdAt: FV.serverTimestamp() }),
      },
      { merge: true },
    );
  }

  /** Estorno/chargeback: despesa `mp_<id>_estorno` + receita marcada (só se a venda foi lançada aqui). */
  async function postRefund(payment) {
    const paymentId = String(payment.id);
    const postRef = db().collection(POSTS_COL).doc(paymentId);
    const prev = (await postRef.get()).data() || {};
    if (!prev.ownerDone && !prev.partnerAccountId) return; // venda não lançada aqui (ou de outro projeto)
    if (prev.refundDone === true) return;
    const status = low(payment.status);
    const label = status === "charged_back" ? "Chargeback" : "Estorno";
    const when = new Date(payment.date_last_updated || Date.now());
    const ts = admin.firestore.Timestamp.fromDate(Number.isNaN(when.getTime()) ? new Date() : when);
    const sale = prev.sale || {};
    const targets = [
      { uid: prev.ownerUid, accountId: prev.ownerAccountId, para: "dono" },
      { uid: prev.partnerUid, accountId: prev.partnerAccountId, para: "socio" },
      ...(Array.isArray(prev.sharedTargets) ? prev.sharedTargets.map((t) => ({ ...t, para: "dono_compartilhado" })) : []),
    ].filter((t) => t.uid && t.accountId);
    let ok = true;
    for (const t of targets) {
      try {
        const incRef = db().doc(`users/${t.uid}/transactions/mp_${paymentId}`);
        const inc = await incRef.get();
        if (!inc.exists) continue;
        const amount = money(inc.data()?.amount);
        if (!(amount > 0)) continue;
        await ensureCategories(t.uid);
        const refRef = db().doc(`users/${t.uid}/transactions/mp_${paymentId}_estorno`);
        await db().runTransaction(async (tx) => {
          const r = await tx.get(refRef);
          if (!r.exists) {
            tx.set(refRef, {
              type: "expense",
              amount,
              category: CATEGORY_REFUND,
              description: `${label} da assinatura WisdomApp ${sale.plano || ""} · ${sale.clienteNome || "Cliente"} · MP #${paymentId}`,
              status: "paid",
              date: ts,
              effectiveDate: ts,
              recurrence: "none",
              installmentCount: 1,
              installmentIndex: 1,
              financeAccountId: t.accountId,
              addToCalendar: false,
              source: "mercado_pago",
              mpPaymentId: paymentId,
              mpRefundOf: `mp_${paymentId}`,
              createdAt: FV.serverTimestamp(),
              updatedAt: FV.serverTimestamp(),
            });
          }
          tx.set(incRef, { estornado: true, estornoStatus: status, estornadoEm: ts, updatedAt: FV.serverTimestamp() }, { merge: true });
        });
        await notify(
          t.uid,
          `mp_refund_${paymentId}`,
          `↩️ ${label} — ${sale.plano || "Assinatura"}`,
          corpoPushVenda({
            linha1: `${brl(amount)} saiu da sua conta Mercado Pago${sale.bruto ? ` · bruto ${brl(sale.bruto)}` : ""}`,
            cliente: sale.clienteNome || "",
            email: sale.clienteEmail || "",
            forma: sale.forma || "",
            quando: dataCurtaBr(when),
          }),
          t.accountId,
          paymentId,
          {
            type: "mp_refund",
            data: {
              plano: sale.plano || "",
              clienteNome: sale.clienteNome || "",
              clienteEmail: sale.clienteEmail || "",
              forma: sale.forma || "",
              bruto: String(sale.bruto || ""),
            },
          },
        ).catch(() => {});
      } catch (e) {
        ok = false;
        await alert("sale_refund_post_failed", `Estorno ${paymentId} (${t.para}): ${e?.message || e}`);
      }
    }
    await postRef.set({ refundDone: ok, refundStatus: status, updatedAt: FV.serverTimestamp() }, { merge: true });
  }

  /**
   * Ponto único chamado por `processMpPayment`. ctx: { uid, planCode, mpAccount, isOutgoing }.
   * NUNCA lança: a licença já foi liberada antes.
   */
  async function handlePayment(payment, ctx = {}) {
    try {
      if (!payment?.id) return;
      const status = low(payment.status);
      if (status === "approved") {
        if (ctx.isOutgoing || !ctx.uid) return;
        await postApproved(payment, ctx);
      } else if (REFUND_STATUSES.has(status)) {
        await postRefund(payment);
      }
    } catch (e) {
      console.error("mpSaleFinance:", (e?.message || String(e)).slice(0, 200));
      await alert("sale_finance_error", `Pagamento ${payment?.id}: ${e?.message || e}`);
    }
  }

  return { handlePayment, checkWisdomOrigin };
}

module.exports = { createMpSaleFinance, planLabel, formaPagamento, SALE_POSTING_SINCE_MS };
