/**
 * ⏰ Contas VENCIDAS no chat do Raio — porte do Controle Total
 * (`functions/raio_contas_vencidas.js`, dono 10/12/2026; WisdomApp 19/12/2026:
 * «deixar o Raio inteligente igual no Controle Total»).
 * ============================================================================
 * Uma mensagem por dia (9h, dentro do despachante `ctAgendadoMeiaHora`) para
 * quem usou o Raio nos últimos 30 dias: o que venceu (até 60 dias) e não foi
 * pago nem recebido no Financeiro. Vai para a caixa de mensagens do Raio
 * (`raio_mensagens.js`, com push) já no idioma da pessoa (`users/{uid}.idioma`)
 * e com o botão «Abrir Financeiro». No WisdomApp não há Telegram nem «Meu
 * Negócio» — a baixa é feita no Financeiro.
 *
 * Repetição: a mesma lista não volta antes de 3 dias (`settings/raio_vencidas`).
 * Desliga sem deploy: `app_config/raio_contas_vencidas.ativo = false`.
 */
'use strict';

const admin = require('firebase-admin');
const crypto = require('crypto');

const MS_DIA = 86400000;
const JANELA_DIAS = 60;
const REPETE_DIAS = 3;
const MAX_LINHAS = 6;

const TXT = {
  pt: {
    titulo1: '⏰ 1 conta vencida', tituloN: '⏰ {0} contas vencidas',
    pagar: '🔴 A pagar: {0} · {1}', receber: '🟢 A receber: {0} · {1}',
    item: '• venceu {0} · {1} · {2}', mais: '… e mais {0}.',
    dica: 'Abra o Financeiro para dar a baixa (Pago/Recebido) ou mudar o vencimento.',
    abrir: 'Abrir Financeiro', lancamento: 'Lançamento',
  },
  en: {
    titulo1: '⏰ 1 overdue bill', tituloN: '⏰ {0} overdue bills',
    pagar: '🔴 To pay: {0} · {1}', receber: '🟢 To receive: {0} · {1}',
    item: '• due {0} · {1} · {2}', mais: '… and {0} more.',
    dica: 'Open Finances to mark it as Paid/Received or change the due date.',
    abrir: 'Open Finances', lancamento: 'Entry',
  },
  es: {
    titulo1: '⏰ 1 cuenta vencida', tituloN: '⏰ {0} cuentas vencidas',
    pagar: '🔴 Por pagar: {0} · {1}', receber: '🟢 Por cobrar: {0} · {1}',
    item: '• venció {0} · {1} · {2}', mais: '… y {0} más.',
    dica: 'Abre Finanzas para marcarla como Pagada/Recibida o cambiar el vencimiento.',
    abrir: 'Abrir Finanzas', lancamento: 'Movimiento',
  },
};

const fmt = (s, ...v) => v.reduce((t, x, i) => t.split(`{${i}}`).join(String(x)), s);
const money = (v) => `R$ ${Number(v || 0).toFixed(2).replace('.', ',').replace(/\B(?=(\d{3})+(?!\d))/g, '.')}`;
const dataDe = (v) => (v && typeof v.toDate === 'function' ? v.toDate() : v instanceof Date ? v : v ? new Date(v) : null);
const ddmm = (d) => `${String(d.getDate()).padStart(2, '0')}/${String(d.getMonth() + 1).padStart(2, '0')}`;
const idiomaDe = (v) => {
  const i = String(v || '').slice(0, 2).toLowerCase();
  return i === 'en' || i === 'es' ? i : 'pt';
};

/** Lançamento conta como «vencido e pendente»? (puro, testável) */
function ehVencidoPendente(d, hoje) {
  if (!d || String(d.status || 'paid') !== 'pending') return false;
  if (String(d.category || '') === 'Transferência' || d.transferGroupId) return false;
  // Compra no cartão de crédito vence na fatura, não no dia da compra.
  if (String(d.financeAccountId || '') === 'cartao' || d.isCreditCard === true || d.cartaoCredito === true) return false;
  const venc = dataDe(d.date);
  return !!venc && venc < hoje;
}

/** Lançamentos do Financeiro vencidos e pendentes (últimos 60 dias). */
async function financeiroVencido(db, uid, hoje) {
  const ini = new Date(hoje.getTime() - JANELA_DIAS * MS_DIA);
  const snap = await db.collection(`users/${uid}/transactions`)
    .where('date', '>=', admin.firestore.Timestamp.fromDate(ini))
    .where('date', '<', admin.firestore.Timestamp.fromDate(hoje))
    .get();
  const out = [];
  snap.forEach((doc) => {
    const d = doc.data() || {};
    if (!ehVencidoPendente(d, hoje)) return;
    out.push({
      id: doc.id,
      titulo: String(d.description || d.category || '').trim(),
      valor: Math.abs(Number(d.amount) || 0),
      receber: String(d.type || 'expense') === 'income',
      venc: dataDe(d.date),
    });
  });
  return out.sort((a, b) => a.venc - b.venc);
}

/**
 * Mensagem do Raio (pura, testável) no idioma [idioma]. Devolve null quando não
 * há nada vencido. O título do lançamento é dado do usuário: vai como está.
 */
function montarMensagem({ fin = [], idioma = 'pt' }) {
  const t = TXT[idiomaDe(idioma)];
  const pagar = fin.filter((c) => !c.receber);
  const receber = fin.filter((c) => c.receber);
  if (!pagar.length && !receber.length) return null;
  const total = (l) => l.reduce((s, c) => s + c.valor, 0);
  const corpo = [];
  const bloco = (lista, rotulo) => {
    if (!lista.length) return;
    corpo.push(fmt(rotulo, lista.length, money(total(lista))));
    for (const c of lista.slice(0, MAX_LINHAS)) {
      corpo.push(fmt(t.item, ddmm(c.venc), c.titulo || t.lancamento, money(c.valor)));
    }
    if (lista.length > MAX_LINHAS) corpo.push(fmt(t.mais, lista.length - MAX_LINHAS));
  };
  bloco(pagar, t.pagar);
  bloco(receber, t.receber);
  corpo.push(t.dica);
  const qtd = pagar.length + receber.length;
  return {
    titulo: qtd === 1 ? t.titulo1 : fmt(t.tituloN, qtd),
    corpo,
    tipo: 'vencidas',
    cor: '#EA580C',
    idioma: idiomaDe(idioma),
    acao: { rota: 'financeiro', rotulo: t.abrir },
    assinatura: crypto.createHash('sha1').update(fin.map((c) => c.id).sort().join(',')).digest('hex'),
  };
}

/** Quem usou o Raio nos últimos 30 dias (`assessor_uso.ultimoUso`). */
async function usuariosDoRaio(db, agora) {
  const desde = admin.firestore.Timestamp.fromDate(new Date(agora.getTime() - 30 * MS_DIA));
  const snap = await db.collection('assessor_uso').where('ultimoUso', '>=', desde).select('uid').get();
  return [...new Set(snap.docs.map((d) => String((d.data() || {}).uid || d.id || '')).filter(Boolean))];
}

async function avisarUsuario(db, uid, agora) {
  const hoje = new Date(agora.getFullYear(), agora.getMonth(), agora.getDate());
  const [fin, perfil] = await Promise.all([
    financeiroVencido(db, uid, hoje).catch(() => []),
    db.doc(`users/${uid}`).get().catch(() => null),
  ]);
  const idioma = idiomaDe(perfil && perfil.exists ? (perfil.data() || {}).idioma : 'pt');
  const m = montarMensagem({ fin, idioma });
  if (!m) return false;
  const marca = db.doc(`users/${uid}/settings/raio_vencidas`);
  const ant = (await marca.get()).data() || {};
  const ultima = dataDe(ant.em);
  if (ant.assinatura === m.assinatura && ultima && agora - ultima < REPETE_DIAS * MS_DIA) return false;
  const dia = hoje.toISOString().slice(0, 10);
  const r = await require('./raio_mensagens').raioEnviarMensagem(uid, {
    id: `vencidas_${dia}`,
    titulo: m.titulo,
    corpo: m.corpo,
    tipo: m.tipo,
    cor: m.cor,
    idioma: m.idioma,
    acao: m.acao,
  });
  if (!r || !r.criada) return false;
  await marca.set({ assinatura: m.assinatura, em: admin.firestore.FieldValue.serverTimestamp() }, { merge: true });
  return true;
}

async function rodar(db, agora = new Date()) {
  const cfg = await db.doc('app_config/raio_contas_vencidas').get().catch(() => null);
  if (cfg && cfg.exists && cfg.data().ativo === false) return { enviados: 0, desligado: true };
  const uids = await usuariosDoRaio(db, agora);
  let enviados = 0;
  for (const uid of uids) {
    try {
      if (await avisarUsuario(db, uid, agora)) enviados++;
    } catch (e) {
      console.warn('[raioVencidas]', uid, e && e.message);
    }
  }
  return { usuarios: uids.length, enviados };
}

module.exports = { rodar, montarMensagem, ehVencidoPendente, _interno: { financeiroVencido, usuariosDoRaio } };
