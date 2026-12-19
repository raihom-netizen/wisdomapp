/**
 * Teste da política única de e-mail (dono, 14/12/2026):
 *  - e-mail DESLIGADO por padrão; ligando nas configurações, recebe;
 *  - licença/pagamento e o que o usuário pede (verificação, senha) SEMPRE.
 *   node teste_email_politica.js
 * As chamadas no servidor são conferidas em teste_email_politica_chamadas.js.
 */
"use strict";

const assert = require("assert");
const p = require("./email_politica");
const entrega = require("./agenda_delivery_prefs");

let ok = 0;
function t(nome, fn) {
  fn();
  ok++;
  console.log(`✔ ${nome}`);
}

t("licença e segurança saem SEMPRE, mesmo com o e-mail desligado", () => {
  for (const c of ["licenca", "seguranca", " LICENCA "]) {
    assert.strictEqual(p.emailPermitido(c), true, c);
    assert.strictEqual(p.emailPermitido(c, { emailAtivo: false }), true, c);
  }
});

t("aviso ao dono e testes do admin saem sempre", () => {
  assert.strictEqual(p.emailPermitido("admin"), true);
  assert.strictEqual(p.emailPermitido("teste_config"), true);
});

t("agenda, resumo, promoção, financeiro, banco e erro: só com o e-mail LIGADO", () => {
  for (const c of ["agenda", "resumo", "promocao", "financeiro", "banco", "erro"]) {
    assert.strictEqual(p.emailPermitido(c), false, `${c} padrão`);
    assert.strictEqual(p.emailPermitido(c, { emailAtivo: false }), false, `${c} desligado`);
    assert.strictEqual(p.emailPermitido(c, { emailAtivo: true }), true, `${c} ligado`);
  }
});

t("sem categoria ou desconhecida NÃO sai, nem com o e-mail ligado", () => {
  for (const c of [undefined, null, "", "  ", "novidade", "lembrete"]) {
    assert.strictEqual(p.emailPermitido(c, { emailAtivo: true }), false, String(c));
  }
});

t("preferência: só emailNotificacoesAtivo === true liga (padrão desligado)", () => {
  assert.strictEqual(p.emailLigadoNasPreferencias(undefined), false);
  assert.strictEqual(p.emailLigadoNasPreferencias({}), false);
  // o campo antigo vinha `true` do cadastro sem o usuário escolher — não vale
  assert.strictEqual(p.emailLigadoNasPreferencias({ emailReminderEnabled: true }), false);
  assert.strictEqual(p.emailLigadoNasPreferencias({ emailNotificacoesAtivo: "true" }), false);
  assert.strictEqual(p.emailLigadoNasPreferencias({ emailNotificacoesAtivo: true }), true);
});

t("categorias «sempre» e opcionais não se misturam", () => {
  for (const c of p.CATEGORIAS_OPCIONAIS) {
    assert.strictEqual(p.CATEGORIAS_SEMPRE.has(c), false, c);
  }
});

t("agenda: e-mail só com o e-mail ligado", () => {
  const desligado = { deliveryCompromisso: "both" };
  const ligado = { deliveryCompromisso: "both", emailNotificacoesAtivo: true };
  assert.strictEqual(entrega.allowsEmailForChannel(desligado, "compromisso"), false);
  assert.strictEqual(entrega.allowsEmailForChannel({ ...desligado, emailReminderEnabled: true }, "compromisso"), false);
  assert.strictEqual(entrega.allowsEmailForChannel(ligado, "compromisso"), true);
});

t("agenda: «Só e-mail» com o e-mail desligado cai no push (nunca fica sem aviso)", () => {
  const soEmail = { deliveryCompromisso: "email_only" };
  assert.strictEqual(entrega.allowsPushForChannel(soEmail, "compromisso"), true);
  assert.strictEqual(entrega.allowsEmailForChannel(soEmail, "compromisso"), false);
  const soEmailLigado = { ...soEmail, emailNotificacoesAtivo: true };
  assert.strictEqual(entrega.allowsPushForChannel(soEmailLigado, "compromisso"), false);
  assert.strictEqual(entrega.allowsEmailForChannel(soEmailLigado, "compromisso"), true);
  // push desligado continua desligado
  assert.strictEqual(entrega.allowsPushForChannel({ ...soEmail, scaleReminderEnabled: false }, "compromisso"), false);
});

console.log(`\n${ok} testes ok`);
