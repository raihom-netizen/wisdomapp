// node teste_email_idioma.js — e-mail no idioma do destinatário (email_idioma.js).
'use strict';
const assert = require('assert');
const { emailNoIdioma } = require('./email_idioma');

const html = '<html lang="pt-BR"><p>Olá, Maria 👋</p>' +
  '<p>Seu plano <b>Premium</b> vence em <b>5 dias</b>, no dia <b>20/12/2026</b>.</p>' +
  '<p>📅 Data: <strong>19/12/2026</strong></p><p>📝 <strong>Reunião com Fulano</strong></p>' +
  '<a>ABRIR AGENDA</a>';

const en = emailNoIdioma('⏳ WISDOMAPP — Seu plano vence em 5 dias', html, 'en');
assert.strictEqual(en.subject, '⏳ WISDOMAPP — Your plan expires in 5 days');
assert.ok(en.html.includes('<html lang="en">'));
assert.ok(en.html.includes('Hello, Maria'));
assert.ok(en.html.includes('Your <b>Premium</b> plan expires in <b>5 days</b>'));
assert.ok(en.html.includes('📅 Date: '));
assert.ok(en.html.includes('OPEN CALENDAR'));
assert.ok(en.html.includes('Reunião com Fulano'), 'dado do usuário fica intacto');

const es = emailNoIdioma('Bem-vindo(a) ao WISDOMAPP — Confirme seu e-mail', html, 'es');
assert.strictEqual(es.subject, 'Bienvenido(a) a WISDOMAPP — Confirma tu correo');
assert.ok(es.html.includes('Hola, Maria'));
assert.ok(es.html.includes('📅 Fecha: '));

const pt = emailNoIdioma('Assunto', html, 'pt');
assert.strictEqual(pt.html, html);
assert.strictEqual(emailNoIdioma('Assunto', html, undefined).html, html);

console.log('teste_email_idioma: OK');
