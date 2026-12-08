"use strict";

/**
 * «APRENDER» do Open Finance (Pluggy) e do Mercado Pago — WisdomApp, 08/12/2026.
 * ============================================================================
 * Porte do Controle Total (`open_finance_categorias.js`, `mp_extrato_categorias.js`,
 * `polp_open_finance.decidirCategoria`) adaptado ao WisdomApp:
 *
 *  - CATEGORIA que aprende: o usuário troca a categoria de um lançamento do
 *    banco/Mercado Pago → vale para os IGUAIS (mesma pessoa/estabelecimento) e
 *    para os PRÓXIMOS da sincronização (regra em
 *    `users/{uid}/settings/open_finance_regras.regras`). A chave sai do CPF
 *    quando há (dono do CT, 08/11/2026), senão do nome/descrição.
 *  - CLIENTE/FORNECEDOR que aprende: o usuário liga o lançamento a uma pessoa/
 *    empresa do cadastro (`users/{uid}/finance_parceiros`, campos
 *    `parceiroId`/`parceiroNome`/`parceiroTipo` — os mesmos do app) → os iguais e
 *    os próximos já entram ligados (mapa `parceiros` no mesmo documento).
 *  - CONTRAPARTE gravada nos lançamentos com os nomes que o card do app já lê
 *    (`lib/widgets/finance_transaction_list_tile.dart` › FinanceContraparteBloco):
 *    `contraparteNome`, `contraparteDoc`, `contraparteDocMasked`,
 *    `contraparteTipoPessoa`, `formaPagamento`, `formaPagamentoRotulo`.
 *
 * Tudo só roda com a chave `conexoes_bancarias_chave.js` LIGADA (hoje: desligada).
 * Uma implementação só (aqui) — o app não calcula chave nenhuma.
 */

const admin = require("firebase-admin");
const regrasOF = require("./open_finance_regras");
const cls = require("./open_finance_classificar");

const TS = () => admin.firestore.FieldValue.serverTimestamp();
const NEUTRA = "Outros";
const DOC_REGRAS = (uid) => `users/${uid}/settings/open_finance_regras`;

// ── Mercado Pago: contraparte e forma (puro) ─────────────────────────────────

const FORMA_MP = {
  pix: "pix",
  bank_transfer: "transferencia",
  account_money: "saldo",
  credit_card: "credito",
  debit_card: "debito",
  prepaid_card: "debito",
  ticket: "boleto",
  atm: "saque",
  digital_currency: "pix",
  digital_wallet: "saldo",
};

/** Forma do app a partir do pagamento do MP (método pix vem como bank_transfer). */
function formaDoPagamento(p) {
  const metodo = String((p && p.payment_method_id) || "").toLowerCase();
  if (metodo === "pix") return "pix";
  return FORMA_MP[String((p && p.payment_type_id) || "").toLowerCase()] || "";
}

/** Rótulo da forma para a tela (mesmos do Open Finance + saldo do MP). */
const ROTULO_FORMA = {
  ...cls.ROTULOS,
  saldo: "Saldo Mercado Pago",
  debito: "Cartão de débito",
};

/**
 * Descrição sem o «Mercado Pago» (é a mesma em todos os lançamentos da conta e,
 * como chave de regra, juntaria pessoas diferentes).
 */
function descricaoSemMp(s) {
  return String(s || "")
    .replace(/^\s*tarifa\s+/i, "")
    .replace(/\b(pelo|com saldo|no|do)?\s*mercado\s*pago\b/gi, " ")
    .replace(/\s*·\s*/g, " ")
    .replace(/\s+/g, " ")
    .trim();
}

function bancoInfo(p, lado) {
  const poi = (p && p.point_of_interaction) || {};
  const td = poi.transaction_data || {};
  const bi = td.bank_info || {};
  return (bi && bi[lado]) || {};
}

function tipoPeloDoc(identType, doc) {
  if (String(identType || "").toUpperCase() === "CNPJ" || doc.length === 14) return "PJ";
  return doc.length === 11 ? "PF" : "";
}

/** Contraparte de um pagamento: quem pagou (receita) ou quem recebeu (despesa). */
function contraparteDoPagamento(p, credito) {
  if (credito) {
    const pg = (p && p.payer) || {};
    const bi = bancoInfo(p, "payer");
    const nome = [pg.first_name, pg.last_name].filter(Boolean).join(" ").trim() ||
      String(bi.account_holder_name || "").trim();
    const ident = pg.identification || {};
    const doc = String(ident.number || "").replace(/\D/g, "");
    return {
      nome: nome || String(pg.email || "").split("@")[0] || "",
      doc,
      tipo: tipoPeloDoc(ident.type, doc),
      banco: String(bi.long_name || "").trim(),
    };
  }
  const c = (p && p.collector) || {};
  const bi = bancoInfo(p, "collector");
  const nome = String(c.nickname || c.first_name || bi.account_holder_name || (p && p.statement_descriptor) || "").trim();
  const ident = c.identification || {};
  const doc = String(ident.number || "").replace(/\D/g, "");
  return { nome, doc, tipo: tipoPeloDoc(ident.type, doc), banco: String(bi.long_name || "").trim() };
}

// ── Pluggy: contraparte (puro) ───────────────────────────────────────────────

/**
 * Lançamento cru do Pluggy → classificação (forma, contraparte, parcelas) no
 * formato do Controle Total. O Pluggy manda `paymentData.payer/receiver`
 * ({ name, documentNumber: { type, value } }) e `paymentData.paymentMethod`.
 */
function classificarPluggy(tx, { descricao, tipo }) {
  const pd = (tx && tx.paymentData) || {};
  const lado = tipo === "income" ? (pd.payer || {}) : (pd.receiver || {});
  const dn = lado.documentNumber || {};
  const docTipo = String(dn.type || "").toUpperCase();
  const bruto = {
    type: String(pd.paymentMethod || "").toUpperCase(),
    partie_name: lado.name || "",
    partie_cnpj_cpf: String(dn.value || ""),
    partie_person_type: docTipo === "CPF" ? "PF" : (docTipo === "CNPJ" ? "PJ" : ""),
  };
  const ci = (tx && tx.creditCardMetadata) || {};
  return cls.classificar({
    descricao,
    tipo,
    bruto,
    parcela: Number(ci.installmentNumber || 0),
    parcelas: Number(ci.totalInstallments || 0),
  });
}

// ── Decisão de categoria + parceiro ──────────────────────────────────────────

/**
 * Categoria de um lançamento do banco/Mercado Pago, na ordem de quem manda:
 *   1. regra do usuário para essa pessoa/estabelecimento (CPF primeiro) — «regra»;
 *   2. o categorizador que o WisdomApp já usava (`categorizarPadrao`);
 * e soma o cliente/fornecedor aprendido para a mesma chave.
 *
 * `categorizarPadrao(descricao, credito)` → { cat, origem }.
 */
async function criarDecisor(db, uid, { categorizarPadrao } = {}) {
  const regras = await regrasOF.carregar(db, uid, { semCache: true });
  const parceiros = await regrasOF.carregarParceiros(db, uid, { semCache: true });
  const padrao = typeof categorizarPadrao === "function"
    ? categorizarPadrao
    : () => ({ cat: NEUTRA, origem: "neutra" });

  /**
   * @param {object} p
   * @param {string} p.descricao  @param {boolean} p.credito
   * @param {string} [p.contraparteNome] @param {string} [p.doc] documento completo (só dígitos ou formatado)
   * @param {string} [p.docMasked] documento já mascarado (Open Finance)
   * @param {string} [p.docTipo] "PF" | "PJ"  @param {string} [p.forma] forma do app (pix, debito…)
   * @return {Promise<object>} campos para gravar no lançamento
   */
  async function decidir({ descricao = "", credito = false, contraparteNome = "", doc = "", docMasked = "", docTipo = "", forma = "" }) {
    const tipo = credito ? "income" : "expense";
    const mascara = docMasked || (doc ? cls.mascararDocumento(doc) : "");
    const dados = { contraparteNome, descricao, contraparteDocMasked: mascara };
    const { chave, rotulo } = regrasOF.chaveDe(dados);
    const out = {};
    if (chave) {
      out.categoriaChave = chave;
      out.categoriaRotulo = rotulo;
    }

    const chaves = regrasOF.chavesParaRegra(dados);
    const achada = regrasOF.primeiraRegra(regras, { tipo, chaves });
    if (achada) {
      out.category = String(achada.regra.categoria);
      out.categoriaOrigem = "regra";
      out.regraId = regrasOF.idDaRegra(tipo, achada.chave);
    } else {
      const r = padrao(descricao, credito) || {};
      out.category = String(r.cat || NEUTRA);
      out.categoriaOrigem = String(r.origem || "neutra");
    }

    const p = regrasOF.parceiroPara(parceiros, { tipo, chaves: [chave, ...chaves] });
    if (p) Object.assign(out, regrasOF.camposDoParceiro(p));

    if (contraparteNome) out.contraparteNome = String(contraparteNome).slice(0, 120);
    if (mascara) {
      out.contraparteDocMasked = mascara;
      const full = cls.documentoCompleto(doc, docTipo);
      if (full && full.formatado) {
        out.contraparteDoc = full.formatado;
        out.contraparteDocTipo = full.tipo;
      }
    }
    if (docTipo) out.contraparteTipoPessoa = docTipo;
    if (forma) {
      out.formaPagamento = forma;
      if (ROTULO_FORMA[forma]) out.formaPagamentoRotulo = ROTULO_FORMA[forma];
    }
    return out;
  }

  return { decidir, regras, parceiros };
}

// ── Operações do app (callable `ctOpenFinanceCategorias`) ────────────────────

function doMercadoPago(d) {
  return d.source === "mercadopago_extrato";
}

function doBanco(d) {
  return d.source === "open_finance" || !!d.openFinanceExternalId || doMercadoPago(d);
}

/** Chave do lançamento a partir do documento (gravada ou calculada). */
function chaveDoDoc(d) {
  if (doMercadoPago(d)) {
    const desc = descricaoSemMp(d.descriptionOriginal || d.description || "");
    const gravada = String(d.categoriaChave || "");
    const base = /MERCADO PAGO/.test(gravada) ? { ...d, categoriaChave: "" } : d;
    return regrasOF.chaveDoRegistro(base, desc);
  }
  return regrasOF.chaveDoRegistro(d, d.openFinanceDescription || d.description || "");
}

/**
 * Uma vez por usuário: grava a chave nos lançamentos do banco/Mercado Pago que
 * chegaram antes das regras — senão «aplicar aos iguais» não os alcança.
 */
async function completarChavesAntigas(db, uid) {
  const flagRef = db.doc(`users/${uid}/finance_stats/openFinanceChaves`);
  const flag = (await flagRef.get()).data() || {};
  if (flag.v === 1) return 0;
  let n = 0;
  for (const origem of ["open_finance", "mercadopago_extrato"]) {
    let last = null;
    for (;;) {
      let q = db.collection(`users/${uid}/transactions`)
        .where("source", "==", origem)
        .orderBy(admin.firestore.FieldPath.documentId())
        .limit(400);
      if (last) q = q.startAfter(last);
      const snap = await q.get();
      if (snap.empty) break;
      const batch = db.batch();
      let noLote = 0;
      for (const doc of snap.docs) {
        const d = doc.data() || {};
        const { chave, rotulo } = chaveDoDoc(d);
        if (!chave || chave === d.categoriaChave) continue;
        batch.set(doc.ref, { categoriaChave: chave, categoriaRotulo: rotulo }, { merge: true });
        noLote += 1;
      }
      if (noLote) await batch.commit();
      n += noLote;
      last = snap.docs[snap.docs.length - 1];
      if (snap.size < 400) break;
    }
  }
  await flagRef.set({ v: 1, completados: n, em: TS() }, { merge: true });
  return n;
}

/** Lançamentos iguais (mesma chave e tipo). */
async function iguais(db, uid, { chave, tipo }) {
  if (!chave) return [];
  const snap = await db.collection(`users/${uid}/transactions`)
    .where("categoriaChave", "==", chave)
    .limit(2000)
    .get();
  return snap.docs.filter((doc) => String((doc.data() || {}).type || "expense") === tipo);
}

async function gravarEmLotes(db, itens) {
  let batch = db.batch();
  let noLote = 0;
  for (const { ref, dados } of itens) {
    batch.set(ref, dados, { merge: true });
    noLote += 1;
    if (noLote >= 400) {
      await batch.commit();
      batch = db.batch();
      noLote = 0;
    }
  }
  if (noLote) await batch.commit();
}

/**
 * Troca a categoria. escopo: «este», «iguais» (+ os iguais já lançados),
 * «sempre» (+ iguais + regra para os que chegarem — padrão do CT, sem pergunta).
 * `garantirCategoria(uid, tipo, nome)`: põe a categoria na lista do usuário.
 */
async function aplicar(db, uid, { txId = "", categoria, escopo = "sempre" }, { garantirCategoria } = {}) {
  const nome = String(categoria || "").trim().slice(0, 40);
  if (!nome) throw new Error("Categoria vazia.");
  if (!txId) throw new Error("Lançamento inválido.");
  await completarChavesAntigas(db, uid);
  const ref = db.doc(`users/${uid}/transactions/${txId}`);
  const snap = await ref.get();
  if (!snap.exists) throw new Error("Lançamento não encontrado.");
  const d = snap.data() || {};
  if (!doBanco(d)) return { ok: true, aprendeu: false, atualizados: 0 };
  const tipo = String(d.type || "expense") === "income" ? "income" : "expense";
  const { chave, rotulo } = chaveDoDoc(d);
  if (typeof garantirCategoria === "function") await garantirCategoria(uid, tipo, nome).catch(() => {});

  const anteriores = [{ id: txId, categoria: String(d.category || ""), origem: String(d.categoriaOrigem || "") }];
  const itens = [{
    ref,
    dados: { category: nome, categoriaOrigem: "manual", ...(chave ? { categoriaChave: chave, categoriaRotulo: rotulo } : {}), updatedAt: TS() },
  }];
  if (escopo !== "este" && chave) {
    for (const doc of await iguais(db, uid, { chave, tipo })) {
      if (doc.id === txId) continue;
      const x = doc.data() || {};
      anteriores.push({ id: doc.id, categoria: String(x.category || ""), origem: String(x.categoriaOrigem || "") });
      itens.push({ ref: doc.ref, dados: { category: nome, categoriaOrigem: escopo === "sempre" ? "regra" : "manual", updatedAt: TS() } });
    }
  }
  await gravarEmLotes(db, itens);

  let regraId = "";
  let regraAnterior = null;
  if (escopo === "sempre" && chave) {
    regraId = regrasOF.idDaRegra(tipo, chave);
    const antes = regrasOF.regraPara(await regrasOF.carregar(db, uid, { semCache: true }), { tipo, chave });
    regraAnterior = antes ? antes.categoria : null;
    await db.doc(DOC_REGRAS(uid)).set({
      regras: {
        [regraId]: { chave, tipo, rotulo, categoria: nome, vezes: admin.firestore.FieldValue.increment(1), atualizadaEm: TS() },
      },
    }, { merge: true });
    regrasOF.limparCache(uid);
  }
  return { ok: true, aprendeu: !!regraId, categoria: nome, atualizados: itens.length, chave, rotulo, regraId, regraAnterior, anteriores };
}

/** Volta o que `aplicar` fez (cada lançamento listado e a regra). */
async function desfazer(db, uid, { anteriores = [], regraId = "", regraAnterior = null }) {
  const del = admin.firestore.FieldValue.delete();
  const itens = [];
  for (const it of (Array.isArray(anteriores) ? anteriores : []).slice(0, 2000)) {
    const id = String((it && it.id) || "");
    if (!id || id.includes("/")) continue;
    itens.push({
      ref: db.doc(`users/${uid}/transactions/${id}`),
      dados: {
        category: String(it.categoria || NEUTRA).slice(0, 60),
        categoriaOrigem: it.origem ? String(it.origem).slice(0, 30) : del,
        updatedAt: TS(),
      },
    });
  }
  await gravarEmLotes(db, itens);
  if (regraId) {
    await db.doc(DOC_REGRAS(uid)).set({
      regras: { [String(regraId)]: regraAnterior ? { categoria: String(regraAnterior).slice(0, 40) } : del },
    }, { merge: true });
    regrasOF.limparCache(uid);
  }
  return { ok: true, restaurados: itens.length };
}

/**
 * Cliente/fornecedor que APRENDE: o usuário ligou um lançamento do banco/
 * Mercado Pago a uma pessoa/empresa → vale para os iguais já lançados e para os
 * próximos. Ligação escolhida à mão em OUTRO lançamento não é trocada.
 * parceiroId vazio = tirou o vínculo: a regra sai (os lançamentos ficam).
 */
async function vincularParceiro(db, uid, { txId, parceiroId = "", parceiroNome = "", parceiroTipo = "" }) {
  if (!txId) throw new Error("Lançamento inválido.");
  await completarChavesAntigas(db, uid);
  const txRef = db.doc(`users/${uid}/transactions/${txId}`);
  const snap = await txRef.get();
  if (!snap.exists) throw new Error("Lançamento não encontrado.");
  const d = snap.data() || {};
  if (!doBanco(d)) return { ok: true, aprendeu: false, atualizados: 0 };
  const tipo = String(d.type || "expense") === "income" ? "income" : "expense";
  const { chave, rotulo } = chaveDoDoc(d);
  if (!chave) return { ok: true, aprendeu: false, atualizados: 0 };
  const id = regrasOF.idDaRegra(tipo, chave);
  const ref = db.doc(DOC_REGRAS(uid));
  if (!parceiroId) {
    await ref.set({ parceiros: { [id]: admin.firestore.FieldValue.delete() } }, { merge: true });
    regrasOF.limparCache(uid);
    return { ok: true, aprendeu: false, removido: true, atualizados: 0 };
  }
  const pid = String(parceiroId);
  if (pid.includes("/")) throw new Error("Cadastro inválido.");
  // O cadastro tem de existir (nome e tipo vêm dele quando houver).
  const pSnap = await db.doc(`users/${uid}/finance_parceiros/${pid}`).get();
  if (!pSnap.exists) throw new Error("Pessoa/empresa não encontrada.");
  const p = pSnap.data() || {};
  const nome = String(p.nome || parceiroNome || "").slice(0, 120);
  const tipoP = String(p.tipo || parceiroTipo || "").slice(0, 30);
  await ref.set({
    parceiros: {
      [id]: {
        chave, tipo, rotulo: String(rotulo || "").slice(0, 80),
        parceiroId: pid, parceiroNome: nome, parceiroTipo: tipoP,
        vezes: admin.firestore.FieldValue.increment(1),
        atualizadoEm: TS(),
      },
    },
  }, { merge: true });
  regrasOF.limparCache(uid);

  const itens = [{ ref: txRef, dados: { parceiroOrigem: "manual" } }];
  for (const doc of await iguais(db, uid, { chave, tipo })) {
    if (doc.id === txId) continue;
    const x = doc.data() || {};
    const atual = String(x.parceiroId || "");
    if (atual && atual !== pid && String(x.parceiroOrigem || "") !== "regra") continue;
    if (atual === pid && String(x.parceiroNome || "") === nome) continue;
    itens.push({ ref: doc.ref, dados: { parceiroId: pid, parceiroNome: nome, parceiroTipo: tipoP, parceiroOrigem: "regra", updatedAt: TS() } });
  }
  await gravarEmLotes(db, itens);
  return { ok: true, aprendeu: true, atualizados: itens.length - 1, rotulo, parceiroNome: nome };
}

async function listarRegras(db, uid) {
  const regras = await regrasOF.carregar(db, uid, { semCache: true });
  const parceiros = await regrasOF.carregarParceiros(db, uid, { semCache: true });
  const lista = Object.entries(regras)
    .filter(([, r]) => r && r.categoria)
    .map(([id, r]) => ({ id, chave: r.chave || "", tipo: r.tipo || id.split("|")[0], rotulo: r.rotulo || "", categoria: r.categoria }));
  const vinculos = Object.entries(parceiros)
    .filter(([, p]) => p && p.parceiroId)
    .map(([id, p]) => ({ id, chave: p.chave || "", tipo: p.tipo || id.split("|")[0], rotulo: p.rotulo || "", parceiroId: p.parceiroId, parceiroNome: p.parceiroNome || "" }));
  return { regras: lista, parceiros: vinculos };
}

async function excluirRegra(db, uid, { id }) {
  if (!id) throw new Error("Regra inválida.");
  await db.doc(DOC_REGRAS(uid)).set({ regras: { [String(id)]: admin.firestore.FieldValue.delete() } }, { merge: true });
  regrasOF.limparCache(uid);
  return { ok: true };
}

/** Despacho da callable (a chave e o login são conferidos em index.js). */
async function executar(db, uid, acao, dados, deps = {}) {
  const x = dados || {};
  switch (String(acao || "")) {
    case "aplicar": return aplicar(db, uid, x, deps);
    case "desfazer": return desfazer(db, uid, x);
    case "vincularParceiro": return vincularParceiro(db, uid, x);
    case "regras": return listarRegras(db, uid);
    case "excluirRegra": return excluirRegra(db, uid, x);
    default: throw new Error("Ação inválida.");
  }
}

module.exports = {
  NEUTRA,
  formaDoPagamento,
  contraparteDoPagamento,
  descricaoSemMp,
  classificarPluggy,
  ROTULO_FORMA,
  criarDecisor,
  doBanco,
  chaveDoDoc,
  completarChavesAntigas,
  aplicar,
  desfazer,
  vincularParceiro,
  listarRegras,
  excluirRegra,
  executar,
};
