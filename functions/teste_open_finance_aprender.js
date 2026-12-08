"use strict";

/**
 * Teste do «aprender» (porte do Controle Total, 08/12/2026) — sem Firestore real.
 *   node teste_open_finance_aprender.js
 *
 * 1. Chave das conexões DESLIGADA: callable recusa, nada liga sozinho.
 * 2. CPF já vinculado (parceiro + regra de categoria): o PRÓXIMO lançamento com o
 *    mesmo CPF (mesmo com outro texto/nome) vem com o mesmo parceiro e categoria.
 * 3. vincularParceiro de ponta a ponta: liga os iguais já lançados e grava o mapa.
 * 4. Mercado Pago: contraparte/forma do pagamento → campos que o card do app lê.
 */

const assert = require("assert");
const admin = require("firebase-admin");
const chave = require("./conexoes_bancarias_chave");
const regrasOF = require("./open_finance_regras");
const aprender = require("./open_finance_aprender");

// ── Firestore falso (só o que o módulo usa) ────────────────────────────────
function resolver(v, antigo) {
  if (v && typeof v === "object" && typeof v.isEqual === "function") {
    if (v.isEqual(admin.firestore.FieldValue.delete())) return undefined;
    if (v.isEqual(admin.firestore.FieldValue.serverTimestamp())) return new Date();
    if (v.isEqual(admin.firestore.FieldValue.increment(1))) return (Number(antigo) || 0) + 1;
    return v;
  }
  return v;
}
function mesclar(alvo, novo) {
  const out = { ...(alvo || {}) };
  for (const [k, v] of Object.entries(novo)) {
    const simples = v && typeof v === "object" && Object.getPrototypeOf(v) === Object.prototype;
    if (simples) out[k] = mesclar(out[k], v);
    else {
      const r = resolver(v, out[k]);
      if (r === undefined) delete out[k];
      else out[k] = r;
    }
  }
  return out;
}
function criarDb(inicial = {}) {
  const dados = new Map(Object.entries(inicial));
  const ref = (path) => ({
    id: path.split("/").pop(),
    path,
    async get() {
      const d = dados.get(path);
      return { exists: d !== undefined, id: path.split("/").pop(), ref: ref(path), data: () => d };
    },
    async set(v, op) {
      dados.set(path, op && op.merge ? mesclar(dados.get(path), v) : mesclar({}, v));
    },
  });
  const consulta = (col, filtros = [], lim = 1e9) => ({
    where: (c, _op, v) => consulta(col, [...filtros, [c, v]], lim),
    orderBy: () => consulta(col, filtros, lim),
    limit: (n) => consulta(col, filtros, n),
    startAfter: () => ({ get: async () => ({ empty: true, size: 0, docs: [] }) }),
    async get() {
      const docs = [];
      for (const [p, d] of dados.entries()) {
        if (!p.startsWith(`${col}/`) || p.slice(col.length + 1).includes("/")) continue;
        if (filtros.every(([c, v]) => d[c] === v)) docs.push({ id: p.split("/").pop(), ref: ref(p), data: () => d });
      }
      const l = docs.slice(0, lim);
      return { empty: !l.length, size: l.length, docs: l };
    },
  });
  return {
    dados,
    doc: ref,
    collection: (c) => consulta(c),
    batch() {
      const ops = [];
      return { set: (r, v, op) => ops.push([r, v, op]), async commit() { for (const [r, v, op] of ops) await r.set(v, op); } };
    },
  };
}

(async () => {
  // 1) Chave desligada.
  assert.strictEqual(chave.CONEXOES_BANCARIAS_LIGADAS, false, "a chave tem de sair DESLIGADA");
  assert.strictEqual(chave.ligadas(), false);
  class FakeHttpsError extends Error {
    constructor(code, msg) { super(msg); this.code = code; }
  }
  assert.throws(() => chave.exigirLigadas(FakeHttpsError), (e) => e.code === "failed-precondition");

  // 2) CPF já vinculado → próximo lançamento com o mesmo parceiro/categoria.
  const uid = "u1";
  const cpfMasc = "***.456.789-**";
  const k = regrasOF.chaveDe({ contraparteNome: "MARIA DA SILVA", descricao: "Pix enviado", contraparteDocMasked: cpfMasc });
  assert.strictEqual(k.chave, "C:***456789**", "CPF manda na chave");
  const id = regrasOF.idDaRegra("expense", k.chave);
  const db = criarDb({
    [`users/${uid}/settings/open_finance_regras`]: {
      regras: { [id]: { chave: k.chave, tipo: "expense", rotulo: "MARIA DA SILVA", categoria: "Diarista" } },
      parceiros: { [id]: { chave: k.chave, tipo: "expense", parceiroId: "p1", parceiroNome: "Maria Diarista", parceiroTipo: "pessoa" } },
    },
  });
  const decisor = await aprender.criarDecisor(db, uid, { categorizarPadrao: () => ({ cat: "Outros", origem: "padrao" }) });
  // Mesmo CPF, outro texto e nome escrito diferente.
  const f = await decisor.decidir({
    descricao: "PIX QR CODE 12/12", credito: false, contraparteNome: "M SILVA", doc: "12345678901", docTipo: "PF", forma: "pix",
  });
  assert.strictEqual(f.parceiroId, "p1");
  assert.strictEqual(f.parceiroNome, "Maria Diarista");
  assert.strictEqual(f.parceiroOrigem, "regra");
  assert.strictEqual(f.category, "Diarista");
  assert.strictEqual(f.categoriaOrigem, "regra");
  assert.strictEqual(f.contraparteDoc, "123.456.789-01", "CPF completo para o card");
  assert.strictEqual(f.contraparteDocMasked, cpfMasc);
  assert.strictEqual(f.formaPagamentoRotulo, "PIX");
  // Outro CPF: nada aprendido.
  const g = await decisor.decidir({ descricao: "PIX", credito: false, contraparteNome: "JOAO", doc: "98765432100", docTipo: "PF", forma: "pix" });
  assert.strictEqual(g.parceiroId, undefined);
  assert.strictEqual(g.category, "Outros");
  // Receita com o mesmo CPF NÃO herda o parceiro da despesa (tipo faz parte da chave).
  const h = await decisor.decidir({ descricao: "PIX", credito: true, contraparteNome: "MARIA", doc: "12345678901", docTipo: "PF", forma: "pix" });
  assert.strictEqual(h.parceiroId, undefined);

  // 3) vincularParceiro de ponta a ponta.
  regrasOF.limparCache();
  const base = { type: "expense", source: "mercadopago_extrato", description: "Pagamento · PADARIA DO ZE", contraparteNome: "PADARIA DO ZE", category: "Outros" };
  const db2 = criarDb({
    [`users/${uid}/finance_parceiros/pz`]: { nome: "Padaria do Zé", tipo: "empresa" },
    [`users/${uid}/transactions/t1`]: { ...base },
    [`users/${uid}/transactions/t2`]: { ...base },
    [`users/${uid}/transactions/t3`]: { ...base, parceiroId: "outro", parceiroNome: "Outro", parceiroOrigem: "manual" },
    [`users/${uid}/finance_stats/openFinanceChaves`]: {},
  });
  const r = await aprender.vincularParceiro(db2, uid, { txId: "t1", parceiroId: "pz" });
  assert.strictEqual(r.aprendeu, true);
  assert.strictEqual(db2.dados.get(`users/${uid}/transactions/t2`).parceiroId, "pz", "igual já lançado ficou ligado");
  assert.strictEqual(db2.dados.get(`users/${uid}/transactions/t3`).parceiroId, "outro", "escolhido à mão é respeitado");
  assert.strictEqual(db2.dados.get(`users/${uid}/transactions/t1`).parceiroOrigem, "manual");
  regrasOF.limparCache();
  const d2 = await aprender.criarDecisor(db2, uid);
  const prox = await d2.decidir({ descricao: aprender.descricaoSemMp("Pagamento · PADARIA DO ZE"), credito: false, contraparteNome: "PADARIA DO ZE" });
  assert.strictEqual(prox.parceiroId, "pz", "o próximo da sincronização já vem ligado");
  // Cadastro inexistente = erro.
  await assert.rejects(() => aprender.vincularParceiro(db2, uid, { txId: "t1", parceiroId: "naoexiste" }));

  // 4) Mercado Pago: contraparte do pagamento.
  const pag = {
    payment_method_id: "pix", payment_type_id: "bank_transfer",
    collector: { nickname: "LOJA X", identification: { type: "CNPJ", number: "12345678000199" } },
  };
  const cp = aprender.contraparteDoPagamento(pag, false);
  assert.strictEqual(cp.nome, "LOJA X");
  assert.strictEqual(cp.tipo, "PJ");
  assert.strictEqual(aprender.formaDoPagamento(pag), "pix");
  assert.strictEqual(aprender.descricaoSemMp("Pix enviado pelo Mercado Pago"), "Pix enviado");

  // 5) Pluggy: contraparte do paymentData.
  const c = aprender.classificarPluggy({
    paymentData: { paymentMethod: "PIX", receiver: { name: "ANA LIMA", documentNumber: { type: "CPF", value: "11122233344" } } },
  }, { descricao: "PIX ENVIADO", tipo: "expense" });
  assert.strictEqual(c.contraparteNome, "ANA LIMA");
  assert.strictEqual(c.contraparteDoc, "111.222.333-44");
  assert.strictEqual(c.formaPagamentoRotulo, "PIX");

  console.log("teste_open_finance_aprender: OK");
})().catch((e) => {
  console.error(e);
  process.exit(1);
});
