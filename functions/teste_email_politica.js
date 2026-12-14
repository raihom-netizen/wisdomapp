/**
 * Teste da política única de e-mail (regra do dono, 14/12/2026):
 * só licença e segurança da conta saem por e-mail ao usuário.
 *   node teste_email_politica.js
 * As chamadas no servidor são conferidas em teste_email_politica_chamadas.js.
 */
"use strict";

const assert = require("assert");
const p = require("./email_politica");

let ok = 0;
function t(nome, fn) {
  fn();
  ok++;
  console.log(`✔ ${nome}`);
}

t("licença e segurança saem", () => {
  assert.strictEqual(p.emailPermitido("licenca"), true);
  assert.strictEqual(p.emailPermitido("seguranca"), true);
  assert.strictEqual(p.emailPermitido(" LICENCA "), true);
});

t("aviso ao dono e teste da configuração saem", () => {
  assert.strictEqual(p.emailPermitido("admin"), true);
  assert.strictEqual(p.emailPermitido("teste_config"), true);
});

t("agenda, resumo, promoção, financeiro, banco e erro NÃO saem", () => {
  for (const tipo of ["agenda", "resumo", "promocao", "financeiro", "banco", "erro"]) {
    assert.strictEqual(p.emailPermitido(tipo), false, tipo);
  }
});

t("sem tipo ou tipo desconhecido NÃO sai", () => {
  for (const tipo of [undefined, null, "", "  ", "novidade", "lembrete"]) {
    assert.strictEqual(p.emailPermitido(tipo), false, String(tipo));
  }
});

t("permitidos e bloqueados não se misturam", () => {
  for (const tipo of p.TIPOS_BLOQUEADOS) {
    assert.strictEqual(p.TIPOS_PERMITIDOS.has(tipo), false, tipo);
  }
});

console.log(`\n${ok} testes ok`);
