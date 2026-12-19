/**
 * Confere no servidor (index.js) que TODO envio de e-mail passa o tipo para a
 * política (email_politica.js, regra do dono 14/12/2026):
 *   node teste_email_politica_chamadas.js
 */
"use strict";

const assert = require("assert");
const fs = require("fs");
const path = require("path");

const src = fs.readFileSync(path.join(__dirname, "index.js"), "utf8");
let ok = 0;
function t(nome, fn) {
  fn();
  ok++;
  console.log(`✔ ${nome}`);
}

t("todo sendEmailHtml( passa o tipo (4.º argumento)", () => {
  const rx = /sendEmailHtml\(/g;
  let m;
  let chamadas = 0;
  while ((m = rx.exec(src))) {
    const antes = src.slice(Math.max(0, m.index - 15), m.index);
    if (/function\s+$/.test(antes)) continue; // a própria definição
    let i = m.index + "sendEmailHtml(".length;
    let nivel = 1;
    let virgulas = 0;
    let aspas = null;
    for (; i < src.length && nivel > 0; i++) {
      const c = src[i];
      if (aspas) {
        if (c === "\\") i++;
        else if (c === aspas) aspas = null;
        continue;
      }
      if (c === '"' || c === "'" || c === "`") aspas = c;
      else if (c === "(" || c === "[" || c === "{") nivel++;
      else if (c === ")" || c === "]" || c === "}") nivel--;
      else if (c === "," && nivel === 1) virgulas++;
    }
    const linha = src.slice(0, m.index).split("\n").length;
    assert.ok(virgulas >= 3, `index.js:${linha} chama sendEmailHtml sem o tipo`);
    chamadas++;
  }
  assert.ok(chamadas >= 8, `esperava ao menos 8 chamadas, achei ${chamadas}`);
});

t("filtro está no começo de sendEmailHtml (categoria + preferência)", () => {
  assert.ok(/async function sendEmailHtml\(to, subject, html, tipo, \{ emailAtivo = false, idioma = "" \} = \{\}\) \{\s*\n\s*if \(!emailPolitica\.emailPermitido\(tipo, \{ emailAtivo \}\)\)/.test(src));
});

t("lembrete da agenda respeita a preferência (wantEmail e envio)", () => {
  assert.ok(/const wantEmail =\s*\n\s*emailPolitica\.emailPermitido\("agenda", \{ emailAtivo: config\.emailNotificacoesAtivo === true \}\)/.test(src));
  assert.ok(/sendEmailHtml\(email, emailBuilt\.subject, html, "agenda", \{\s*\n\s*emailAtivo: config\.emailNotificacoesAtivo === true,/.test(src));
  assert.ok(/emailNotificacoesAtivo: emailPolitica\.emailLigadoNasPreferencias\(notifData\)/.test(src));
});

t("promoção em massa só para quem ligou o e-mail", () => {
  assert.ok(/const destinos = recipients\.filter\(\(r\) => emailLigado\.has\(r\.uid\)\)/.test(src));
});

t("licença e verificação usam a categoria «sempre»", () => {
  assert.ok(/sendEmailHtml\(to, subject, html, "licenca", \{ idioma \}\)/.test(src));
  assert.ok(/Confirme seu e-mail", html, "seguranca", \{ idioma: idiomaEmail \}/.test(src));
});

console.log(`\n${ok} testes ok`);
