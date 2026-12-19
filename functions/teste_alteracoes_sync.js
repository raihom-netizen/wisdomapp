/* Teste: node teste_alteracoes_sync.js — registo central de alterações (07/12/2026). */
"use strict";
const assert = require("assert");
const S = require("./alteracoes_sync");

/** Firestore de mentira: só `doc(path).set(dados)`. */
class FakeDb {
  constructor() {
    this.dados = new Map();
  }
  doc(path) {
    return {
      set: async (d) => {
        this.dados.set(path, d);
      },
    };
  }
}

// O que gera registo
assert.strictEqual(S.deveRegistrar("reminders", "r1"), true, "agenda");
assert.strictEqual(S.deveRegistrar("fixed_expenses", "f1"), true, "despesas fixas");
assert.strictEqual(S.deveRegistrar("finance_accounts", "c1"), true, "bancos");
assert.strictEqual(S.deveRegistrar("goals", "g1"), true, "objetivos");
assert.strictEqual(S.deveRegistrar("settings", "custom_categories"), true, "configuração com tela");
assert.strictEqual(S.deveRegistrar("transactions", "t1"), true, "lançamento (pelo gatilho dos buckets)");

// O que NÃO gera (sem tela / ruído)
for (const c of ["alteracoes", "finance_stats", "finance_month_buckets", "finance_account_month_buckets", "notifications", "agendaAlerts", "fcmTokens", "deviceTokens", "private"]) {
  assert.strictEqual(S.deveRegistrar(c, "x"), false, c);
}
assert.strictEqual(S.deveRegistrar("settings", "goias_rates_recalc"), false, "flag do servidor");
assert.strictEqual(S.deveRegistrar("", "x"), false);
assert.strictEqual(S.deveRegistrar("reminders", ""), false);

// Lançamento sai do gatilho dos buckets, não do central
assert.strictEqual(S.gatilhoCentralRegistra("transactions", "t1"), false);
assert.strictEqual(S.gatilhoCentralRegistra("scales", "s1"), true);

// Tipo e id
assert.strictEqual(S.tipoDaMudanca(false, true), "criado");
assert.strictEqual(S.tipoDaMudanca(true, true), "editado");
assert.strictEqual(S.tipoDaMudanca(true, false), "excluido");
assert.strictEqual(S.idRegistro("goals", "a/b"), "goals__a_b");

(async () => {
  const db = new FakeDb();
  assert.strictEqual(await S.registrarAlteracao("u1", "goals", "g9", "editado", db), true);
  const doc = db.dados.get("sync_alteracoes/u1/itens/goals__g9");
  assert.ok(doc, "registo gravado fora de users/{uid} (não redispara o gatilho)");
  assert.strictEqual(doc.colecao, "goals");
  assert.strictEqual(doc.docId, "g9");
  assert.strictEqual(doc.tipo, "editado");
  assert.strictEqual(doc.path, "users/u1/goals/g9");
  assert.ok(doc.emMs > 0);
  // Um registo por documento: regravar não cria outro.
  await S.registrarAlteracao("u1", "goals", "g9", "excluido", db);
  const itens = [...db.dados.keys()].filter((k) => k.startsWith("sync_alteracoes/u1/itens/"));
  assert.strictEqual(itens.length, 1);
  assert.strictEqual(db.dados.get(itens[0]).tipo, "excluido");
  // Ignorados não gravam.
  assert.strictEqual(await S.registrarAlteracao("u1", "notifications", "n1", "criado", db), false);
  assert.strictEqual(await S.registrarAlteracao("", "goals", "g1", "criado", db), false);
  console.log("teste_alteracoes_sync: OK");
})().catch((e) => {
  console.error(e);
  process.exit(1);
});
