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

t("filtro está no começo de sendEmailHtml", () => {
  assert.ok(/async function sendEmailHtml\(to, subject, html, tipo\) \{\s*\n\s*if \(!emailPolitica\.emailPermitido\(tipo\)\)/.test(src));
});

t("lembrete da agenda não fica esperando e-mail (wantEmail usa a política)", () => {
  assert.ok(/const wantEmail =\s*\n\s*emailPolitica\.emailPermitido\("agenda"\)/.test(src));
});

t("promoção em massa e teste de promoção param antes de enviar", () => {
  const n = (src.match(/if \(!emailPolitica\.emailPermitido\("promocao"\)\)/g) || []).length;
  assert.strictEqual(n, 2);
});

console.log(`\n${ok} testes ok`);
