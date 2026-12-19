// node teste_raio_contas_vencidas.js — aviso diário de contas vencidas no Raio.
'use strict';
const assert = require('assert');
const { montarMensagem, ehVencidoPendente } = require('./raio_contas_vencidas');

const hoje = new Date(2026, 11, 19);
const d = (dia) => new Date(2026, 11, dia);

// Quem entra na lista.
assert.ok(ehVencidoPendente({ status: 'pending', date: d(10) }, hoje));
assert.ok(!ehVencidoPendente({ status: 'paid', date: d(10) }, hoje), 'pago não entra');
assert.ok(!ehVencidoPendente({ status: 'pending', date: d(19) }, hoje), 'vence hoje não é vencido');
assert.ok(!ehVencidoPendente({ status: 'pending', date: d(10), financeAccountId: 'cartao' }, hoje), 'cartão vence na fatura');
assert.ok(!ehVencidoPendente({ status: 'pending', date: d(10), category: 'Transferência' }, hoje));

// Nada vencido = sem mensagem.
assert.strictEqual(montarMensagem({ fin: [] }), null);

const fin = [
  { id: 'a', titulo: 'Conta de luz', valor: 150.5, receber: false, venc: d(10) },
  { id: 'b', titulo: 'Aluguel recebido', valor: 1200, receber: true, venc: d(12) },
];
const pt = montarMensagem({ fin });
assert.strictEqual(pt.titulo, '⏰ 2 contas vencidas');
assert.ok(pt.corpo.some((l) => l.includes('A pagar: 1 · R$ 150,50')));
assert.ok(pt.corpo.some((l) => l.includes('• venceu 10/12 · Conta de luz · R$ 150,50')));
assert.strictEqual(pt.acao.rota, 'financeiro');
assert.strictEqual(pt.idioma, 'pt');

// Inglês e espanhol: partes fixas traduzidas, dado do usuário intacto.
const en = montarMensagem({ fin, idioma: 'en' });
assert.strictEqual(en.titulo, '⏰ 2 overdue bills');
assert.ok(en.corpo.some((l) => l.includes('due 10/12 · Conta de luz')));
assert.strictEqual(en.acao.rotulo, 'Open Finances');
const es = montarMensagem({ fin: [fin[0]], idioma: 'es' });
assert.strictEqual(es.titulo, '⏰ 1 cuenta vencida');

// Mesma lista = mesma assinatura (não repete antes de 3 dias).
assert.strictEqual(montarMensagem({ fin }).assinatura, montarMensagem({ fin: [...fin].reverse() }).assinatura);

console.log('teste_raio_contas_vencidas: ok');
