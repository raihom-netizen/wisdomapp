/**
 * 🧠 «Raio ⚡» secretário financeiro (WISDOMAPP) — porte das rotas do Assessor
 * do Controle Total (`telegram_ia_contexto`, `telegram_total_categoria`, clima)
 * no mesmo formato de card do MOOVAUP (`escola_assessor_dados`).
 *
 * Callable `wisdomAssessorDados` — entrada (logado):
 *   { acao: 'clima'|'resumo'|'contas'|'gasto'|'agenda'|'objetivos'|'receber', texto? }
 *   saída: { ok:true, card } | { ok:false, motivo, mensagem }
 *
 * Só lê os dados do PRÓPRIO usuário (`users/{uid}/...`). Para a IA
 * (`contextoParaIa`) vão só números e títulos curtos (sem conta bancária).
 *
 * Tempo: cidade citada na frase («tempo em Goiânia») → fica salva em
 * `users/{uid}/settings/clima.raio` e vale para «vai chover?» depois.
 */
'use strict';

const functions = require('firebase-functions/v1');
const admin = require('firebase-admin');
const clima = require('./assessor_clima');
const { registrarUsoRaio } = require('./assessor_uso');

const REGION = 'us-central1';
const TZ = 'America/Sao_Paulo';
const LIMITE = 2500;

const db = () => admin.firestore();

// ── utilidades ──────────────────────────────────────────────────────────────

function diaDe(ms) {
  return new Intl.DateTimeFormat('en-CA', { timeZone: TZ, year: 'numeric', month: '2-digit', day: '2-digit' })
    .format(new Date(ms));
}
const inicioDoDia = (dia) => new Date(`${dia}T00:00:00-03:00`);
const fimDoDia = (dia) => new Date(`${dia}T23:59:59.999-03:00`);
const SEMANA = ['Dom', 'Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb'];

function rotuloDia(dia, hoje) {
  if (dia === hoje) return 'Hoje';
  if (dia === clima.somarDias(hoje, 1)) return 'Amanhã';
  if (dia === clima.somarDias(hoje, -1)) return 'Ontem';
  const w = new Date(`${dia}T12:00:00Z`).getUTCDay();
  return `${SEMANA[w]} ${dia.slice(8, 10)}/${dia.slice(5, 7)}`;
}

function semAcento(s) {
  return String(s == null ? '' : s).normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase().trim();
}

function brl(v) {
  const n = Math.round((Number(v) || 0) * 100) / 100;
  const neg = n < 0;
  const [i, c] = Math.abs(n).toFixed(2).split('.');
  return `${neg ? '-' : ''}R$ ${i.replace(/\B(?=(\d{3})+(?!\d))/g, '.')},${c}`;
}

/** Tira o que não pode ir para card/IA (e-mail, números longos = conta/CPF). */
function limpar(s, max = 60) {
  return String(s || '')
    .replace(/\S+@\S+/g, '[e-mail]')
    .replace(/\d[\d.\-/ ]{7,}\d/g, '[número]')
    .replace(/\s+/g, ' ')
    .trim()
    .slice(0, max);
}

const toDate = (v) => (v && typeof v.toDate === 'function' ? v.toDate() : v instanceof Date ? v : null);

/** Período da frase («hoje», «semana», «mês passado», «ano»…). Padrão: mês. */
function periodoDe(texto, agoraMs = Date.now(), padrao = 'mes') {
  const t = semAcento(texto);
  const hoje = diaDe(agoraMs);
  const w = new Date(`${hoje}T12:00:00Z`).getUTCDay();
  const seg = clima.somarDias(hoje, -((w + 6) % 7));
  const [ano, mes] = [Number(hoje.slice(0, 4)), Number(hoje.slice(5, 7))];
  const mesIni = `${hoje.slice(0, 7)}-01`;
  const mesAntIni = mes === 1 ? `${ano - 1}-12-01` : `${ano}-${String(mes - 1).padStart(2, '0')}-01`;
  const proxMesIni = mes === 12 ? `${ano + 1}-01-01` : `${ano}-${String(mes + 1).padStart(2, '0')}-01`;
  const mesFim = clima.somarDias(proxMesIni, -1);
  if (/\bontem\b/.test(t)) return { de: clima.somarDias(hoje, -1), ate: clima.somarDias(hoje, -1), rotulo: 'ontem' };
  if (/\bamanha\b/.test(t)) return { de: clima.somarDias(hoje, 1), ate: clima.somarDias(hoje, 1), rotulo: 'amanhã' };
  if (/\bhoje\b/.test(t)) return { de: hoje, ate: hoje, rotulo: 'hoje' };
  if (/semana passada/.test(t)) return { de: clima.somarDias(seg, -7), ate: clima.somarDias(seg, -1), rotulo: 'na semana passada' };
  if (/\bsemana\b/.test(t)) return { de: seg, ate: clima.somarDias(seg, 6), rotulo: 'nesta semana' };
  if (/mes passado/.test(t)) return { de: mesAntIni, ate: clima.somarDias(mesIni, -1), rotulo: 'no mês passado' };
  if (/\b(esse|este|neste|nesse) ano\b|\bno ano\b/.test(t)) return { de: `${ano}-01-01`, ate: `${ano}-12-31`, rotulo: `em ${ano}` };
  if (padrao === 'semana7') return { de: hoje, ate: clima.somarDias(hoje, 6), rotulo: 'nos próximos 7 dias' };
  if (padrao === 'proximos30') return { de: hoje, ate: clima.somarDias(hoje, 30), rotulo: 'nos próximos 30 dias' };
  return { de: mesIni, ate: mesFim, rotulo: 'neste mês' };
}

/** «quanto gastei com mercado esse mês» → «mercado». */
function categoriaDe(texto) {
  const t = semAcento(texto).replace(/[?!.]+$/g, '');
  const m = t.match(/\b(?:gast\w*|despesas?|paguei|pagamos|gastamos)\s+(?:com|de|em|no|na|nos|nas|pra|para)\s+(.+)$/);
  if (!m) return '';
  return m[1]
    .replace(/\b(ess[ea]|est[ea]|nest[ea]|ness[ea]|hoje|ontem|amanha|semana( passada)?|mes( passado)?|ano)\b.*$/, '')
    .replace(/^(o|a|os|as)\s+/, '')
    .trim()
    .slice(0, 50);
}

/** Cidade da frase: «tempo em Goiânia», «previsão de Anápolis GO». */
function cidadeDe(texto) {
  const t = String(texto || '')
    .replace(/[?!.]+$/g, '')
    .replace(/\s+(hoje|amanh[aã]|agora|depois de amanh[aã]|nesta semana|nessa semana|esta semana|essa semana|semana que vem|no fim de semana)\s*$/i, '')
    .trim();
  const UFS = 'AC|AL|AP|AM|BA|CE|DF|ES|GO|MA|MT|MS|MG|PA|PB|PR|PE|PI|RJ|RN|RS|RO|RR|SC|SP|SE|TO';
  const m = t.match(new RegExp(`(?:^|\\s)(?:em|de|para|pra|no|na)\\s+([A-Za-zÀ-ÿ' ]{3,40}?)(?:(?:\\s*[-/,]\\s*|\\s+)(${UFS}))?$`, 'i'));
  if (!m) return null;
  let cidade = m[1].trim();
  const uf = (m[2] || '').toUpperCase();
  const ruido = /^(hoje|amanha|amanhã|semana|essa semana|esta semana|agora|minha cidade|sua cidade|aqui|casa)$/i;
  if (ruido.test(cidade)) return null;
  cidade = cidade.replace(/\b(hoje|amanh[aã]|agora|essa semana|esta semana)\b.*$/i, '').trim();
  if (cidade.length < 3) return null;
  return { cidade, uf: /^[A-Z]{2}$/.test(uf) ? uf : '' };
}

/** Rota da frase (o app já manda `acao`; isto é a rede de segurança). */
function detectarAcao(texto) {
  const t = semAcento(texto);
  if (!t) return null;
  if (/previsao|\bclima\b|\btempo\b.*(hoje|amanha|semana|vai|esta|fazer|em |de )|vai chover|chuva|calor|frio|temperatura/.test(t) &&
    !/\btempo de\b|quanto tempo/.test(t)) return 'clima';
  if (/(contas?|boletos?|despesas?).*(pagar|vencer|vencendo|vence|pendente)|o que (tenho|eu tenho) (a|pra|para) pagar/.test(t)) return 'contas';
  if (/(receber|recebimentos?|receitas? pendentes?)/.test(t) && /receber|pendente/.test(t)) return 'receber';
  if (/quanto (eu )?(gastei|paguei)|total (de )?(gastos?|despesas?) (com|de|em)|gastos? (com|de|em) /.test(t)) return 'gasto';
  if (/objetivos?|metas?|52 semanas|quanto (ja )?guardei/.test(t)) return 'objetivos';
  if (/resumo|saldo|como (estao|esta) (as |minhas |meu )?(financas|financeiro|contas|dinheiro)|balanco|quanto (eu )?(ganhei|recebi|sobrou)/.test(t)) return 'resumo';
  if (/o que (eu )?tenho|agenda|compromissos?|programad/.test(t) &&
    /hoje|amanha|semana|mes|agenda|compromissos?/.test(t)) return 'agenda';
  return null;
}

// ── Leitura ─────────────────────────────────────────────────────────────────

/** Lançamentos do período (pela data do lançamento). */
async function lancamentos(uid, de, ate) {
  const ref = db().collection('users').doc(uid).collection('transactions');
  const snap = await ref
    .where('date', '>=', admin.firestore.Timestamp.fromDate(inicioDoDia(de)))
    .where('date', '<=', admin.firestore.Timestamp.fromDate(fimDoDia(ate)))
    .limit(LIMITE)
    .get();
  return snap.docs.map((d) => {
    const x = d.data() || {};
    return {
      tipo: String(x.type || 'expense') === 'income' ? 'income' : 'expense',
      valor: Math.abs(Number(x.amount) || 0),
      pago: String(x.status || 'paid') === 'paid',
      data: toDate(x.date),
      categoria: limpar(x.category || 'Outros', 40) || 'Outros',
      descricao: limpar(x.description || '', 50),
      transferencia: String(x.category || '') === 'Transferência' || !!x.transferGroupId,
    };
  });
}

// ── Cards ───────────────────────────────────────────────────────────────────

const CORES = {
  resumo: '#0C2D6B',
  contas: '#EA580C',
  receber: '#16A34A',
  gasto: '#0891B2',
  agenda: '#2563EB',
  objetivos: '#7C3AED',
};

function card(tipo, titulo, emoji, linhas, extra = {}) {
  return { tipo, titulo, emoji, cor: CORES[tipo] || '#2563EB', linhas, vazio: !linhas.length, ...extra };
}

async function cardResumo(uid, texto) {
  const p = periodoDe(texto);
  const l = (await lancamentos(uid, p.de, p.ate)).filter((x) => !x.transferencia);
  const rec = l.filter((x) => x.tipo === 'income' && x.pago).reduce((s, x) => s + x.valor, 0);
  const desp = l.filter((x) => x.tipo === 'expense' && x.pago).reduce((s, x) => s + x.valor, 0);
  const aPagar = l.filter((x) => x.tipo === 'expense' && !x.pago);
  const aReceber = l.filter((x) => x.tipo === 'income' && !x.pago);
  const saldo = rec - desp;
  const porCat = new Map();
  for (const x of l.filter((y) => y.tipo === 'expense' && y.pago)) porCat.set(x.categoria, (porCat.get(x.categoria) || 0) + x.valor);
  const top = [...porCat.entries()].sort((a, b) => b[1] - a[1]).slice(0, 4);
  const linhas = [
    { emoji: '⬇️', texto: 'Receitas recebidas', valor: brl(rec), secao: 'Período' },
    { emoji: '⬆️', texto: 'Despesas pagas', valor: brl(desp), secao: 'Período' },
    { emoji: saldo >= 0 ? '✅' : '⚠️', texto: saldo >= 0 ? 'Sobrou' : 'Faltou', valor: brl(saldo), destaque: true, secao: 'Período' },
  ];
  if (aPagar.length) linhas.push({ emoji: '🧾', texto: `${aPagar.length} conta(s) a pagar`, valor: brl(aPagar.reduce((s, x) => s + x.valor, 0)), secao: 'Pendentes' });
  if (aReceber.length) linhas.push({ emoji: '💵', texto: `${aReceber.length} a receber`, valor: brl(aReceber.reduce((s, x) => s + x.valor, 0)), secao: 'Pendentes' });
  for (const [c, v] of top) linhas.push({ emoji: '🏷️', texto: c, valor: brl(v), secao: 'Onde mais gastou' });
  const dicas = [];
  if (desp > 0 && rec > 0 && desp > rec) dicas.push('⚠️ As despesas passaram as receitas — veja onde dá para cortar.');
  else if (saldo > 0) dicas.push('🙏 «O sábio guarda» (Pv 21:20) — que tal levar uma parte do que sobrou para um objetivo?');
  return card('resumo', `Resumo ${p.rotulo}`, '📊', l.length ? linhas : [], {
    mensagem: l.length ? '' : `Nenhum lançamento ${p.rotulo}. Lance em Financeiro › Receita ou Despesa.`,
    dicas,
    acao: { rotulo: 'Abrir Financeiro', modulo: 'financeiro' },
  });
}

async function cardPendentes(uid, texto, tipo) {
  const p = periodoDe(texto, Date.now(), 'proximos30');
  const ini = /vencid|atrasad/.test(semAcento(texto)) ? clima.somarDias(diaDe(Date.now()), -365) : clima.somarDias(diaDe(Date.now()), -60);
  const l = (await lancamentos(uid, ini, p.ate))
    .filter((x) => !x.pago && x.tipo === (tipo === 'contas' ? 'expense' : 'income'))
    .sort((a, b) => (a.data ? a.data.getTime() : 0) - (b.data ? b.data.getTime() : 0));
  const hoje = diaDe(Date.now());
  const linhas = l.slice(0, 15).map((x) => {
    const dia = x.data ? diaDe(x.data.getTime()) : hoje;
    const venc = dia < hoje;
    return {
      emoji: venc ? '🔴' : dia === hoje ? '🟠' : '🟢',
      texto: x.descricao || x.categoria,
      detalhe: `${venc ? 'Venceu' : 'Vence'} ${rotuloDia(dia, hoje).toLowerCase()} · ${x.categoria}`,
      valor: brl(x.valor),
      destaque: venc,
    };
  });
  const total = l.reduce((s, x) => s + x.valor, 0);
  const ehContas = tipo === 'contas';
  return card(tipo, ehContas ? 'Contas a pagar' : 'Valores a receber', ehContas ? '🧾' : '💵', linhas, {
    subtitulo: l.length ? `${l.length} lançamento(s) · total ${brl(total)}` : '',
    mensagem: l.length ? '' : ehContas ? 'Nenhuma conta pendente. 🙌' : 'Nada pendente para receber.',
    acao: { rotulo: 'Abrir Financeiro', modulo: 'financeiro' },
  });
}

async function cardGasto(uid, texto) {
  const p = periodoDe(texto);
  const cat = categoriaDe(texto);
  const alvo = semAcento(cat);
  const l = (await lancamentos(uid, p.de, p.ate)).filter((x) => x.tipo === 'expense' && x.pago && !x.transferencia);
  const filtrados = alvo
    ? l.filter((x) => semAcento(x.categoria).includes(alvo) || semAcento(x.descricao).includes(alvo))
    : l;
  const total = filtrados.reduce((s, x) => s + x.valor, 0);
  const linhas = filtrados
    .sort((a, b) => b.valor - a.valor)
    .slice(0, 12)
    .map((x) => ({
      emoji: '🏷️',
      texto: x.descricao || x.categoria,
      detalhe: `${x.categoria}${x.data ? ` · ${rotuloDia(diaDe(x.data.getTime()), diaDe(Date.now()))}` : ''}`,
      valor: brl(x.valor),
    }));
  return card('gasto', alvo ? `Gastos com ${cat} ${p.rotulo}` : `Gastos ${p.rotulo}`, '💸', linhas, {
    topo: { grande: brl(total), emoji: '💸', texto: `${filtrados.length} despesa(s) paga(s)`, detalhe: '' },
    mensagem: filtrados.length ? '' : `Nenhuma despesa${alvo ? ` com «${cat}»` : ''} ${p.rotulo}.`,
    acao: { rotulo: 'Ver no Financeiro', modulo: 'financeiro' },
  });
}

async function cardAgenda(uid, texto) {
  const p = periodoDe(texto, Date.now(), /\bmes\b/.test(semAcento(texto)) ? 'mes' : 'semana7');
  const snap = await db().collection('users').doc(uid).collection('reminders')
    .where('date', '>=', admin.firestore.Timestamp.fromDate(inicioDoDia(p.de)))
    .where('date', '<=', admin.firestore.Timestamp.fromDate(fimDoDia(p.ate)))
    .limit(200)
    .get();
  const hoje = diaDe(Date.now());
  const itens = snap.docs
    .map((d) => d.data() || {})
    .filter((x) => x.deleted !== true && x.done !== true)
    .map((x) => ({ titulo: limpar(x.title || 'Compromisso', 60), data: toDate(x.date), hora: String(x.time || '').slice(0, 5) }))
    .filter((x) => x.data)
    .sort((a, b) => a.data - b.data || a.hora.localeCompare(b.hora));
  const linhas = itens.slice(0, 15).map((x) => {
    const dia = diaDe(x.data.getTime());
    return { emoji: '📅', texto: x.titulo, detalhe: rotuloDia(dia, hoje), valor: x.hora && x.hora !== '00:00' ? x.hora : '', destaque: dia === hoje };
  });
  return card('agenda', `Agenda ${p.rotulo}`, '📅', linhas, {
    mensagem: linhas.length ? '' : `Nenhum compromisso ${p.rotulo}. Toque em Agenda › Adicionar compromisso.`,
    acao: { rotulo: 'Abrir Agenda', modulo: 'agenda' },
  });
}

async function cardObjetivos(uid) {
  const snap = await db().collection('users').doc(uid).collection('goals').where('status', '==', 'active').limit(20).get();
  const linhas = [];
  for (const g of snap.docs) {
    const d = g.data() || {};
    const alvo = Number(d.targetAmount) || 0;
    if (alvo <= 0) continue;
    const c = await g.ref.collection('contributions').limit(600).get();
    const guardado = c.docs.reduce((s, x) => s + (Number((x.data() || {}).amount) || 0), 0);
    const pct = Math.max(0, Math.min(100, Math.round((guardado / alvo) * 100)));
    linhas.push({
      emoji: pct >= 100 ? '🏆' : '🎯',
      texto: limpar(d.title || 'Objetivo', 50),
      detalhe: `${pct}% · guardado ${brl(guardado)} · falta ${brl(Math.max(0, alvo - guardado))}`,
      valor: brl(alvo),
      destaque: pct >= 100,
    });
  }
  return card('objetivos', 'Seus objetivos', '🎯', linhas, {
    mensagem: linhas.length ? '' : 'Nenhum objetivo ativo. Toque em Objetivos Financeiros › Novo objetivo.',
    dicas: linhas.length ? ['🙏 «Os planos do diligente tendem à abundância» (Pv 21:5).'] : [],
    acao: { rotulo: 'Abrir Objetivos', modulo: 'objetivos' },
  });
}

async function cardClima(uid, texto) {
  const ref = db().doc(`users/${uid}/settings/clima`);
  let local = cidadeDe(texto);
  if (local) {
    await ref.set({ raio: { cidade: local.cidade, uf: local.uf, em: Date.now() } }, { merge: true }).catch(() => undefined);
  } else {
    const s = await ref.get().catch(() => null);
    const d = (s && s.exists && s.data()) || {};
    const r = d.raio || {};
    const app = d.app || {};
    if (r.cidade) local = { cidade: r.cidade, uf: r.uf || '' };
    else if (app.cidade || app.city) local = { cidade: app.cidade || app.city, uf: app.uf || app.estado || '' };
    if (app.lat != null && app.lon != null && !local) {
      const prev = await clima.obterPrevisao(db(), Number(app.lat), Number(app.lon));
      return clima.montarCardClima({ cidade: app.cidade || 'sua cidade', uf: app.uf || '' }, prev.serie);
    }
  }
  if (!local) {
    return {
      tipo: 'clima', vazio: true, titulo: 'Previsão do tempo', emoji: '🌤️', cor: '#0284C7', linhas: [],
      mensagem: 'Qual a sua cidade? Pergunte, por exemplo: «previsão do tempo em Goiânia» — eu guardo e da próxima vez é só perguntar «vai chover?».',
    };
  }
  const geo = await clima.geocodificar(db(), { cidade: local.cidade, uf: local.uf });
  if (!geo) {
    return {
      tipo: 'clima', vazio: true, titulo: 'Previsão do tempo', emoji: '🌤️', cor: '#0284C7', linhas: [],
      mensagem: `Não achei «${local.cidade}». Tente com a UF: «tempo em ${local.cidade} GO».`,
    };
  }
  const prev = await clima.obterPrevisao(db(), geo.lat, geo.lon);
  return clima.montarCardClima({ cidade: geo.cidade || local.cidade, uf: geo.uf || local.uf }, prev.serie);
}

// ── Resumo para a IA ────────────────────────────────────────────────────────

async function contextoParaIa(_db, uid) {
  if (!uid) return '';
  const p = periodoDe('');
  const l = (await lancamentos(uid, p.de, p.ate)).filter((x) => !x.transferencia);
  if (!l.length) return 'Sem lançamentos neste mês.';
  const soma = (f) => l.filter(f).reduce((s, x) => s + x.valor, 0);
  const rec = soma((x) => x.tipo === 'income' && x.pago);
  const desp = soma((x) => x.tipo === 'expense' && x.pago);
  const aPagar = soma((x) => x.tipo === 'expense' && !x.pago);
  const porCat = new Map();
  for (const x of l.filter((y) => y.tipo === 'expense' && y.pago)) porCat.set(x.categoria, (porCat.get(x.categoria) || 0) + x.valor);
  const top = [...porCat.entries()].sort((a, b) => b[1] - a[1]).slice(0, 5).map(([c, v]) => `${c} ${brl(v)}`).join('; ');
  return [
    `Mês atual: receitas recebidas ${brl(rec)}, despesas pagas ${brl(desp)}, saldo ${brl(rec - desp)}.`,
    `Contas a pagar pendentes no mês: ${brl(aPagar)}.`,
    top ? `Maiores gastos por categoria: ${top}.` : '',
  ].filter(Boolean).join('\n');
}

function sistemaComResumo(sistema, resumo) {
  return `${sistema}\n\nVocê vê SÓ o RESUMO financeiro abaixo (do próprio usuário). Use-o para responder com números quando perguntarem.\n\n===== RESUMO =====\n${resumo}\n===== FIM DO RESUMO =====`;
}

// ── Callable ────────────────────────────────────────────────────────────────

const ACOES = new Set(['clima', 'resumo', 'contas', 'receber', 'gasto', 'agenda', 'objetivos']);

const wisdomAssessorDados = functions
  .region(REGION)
  .runWith({ timeoutSeconds: 30, memory: '256MB', maxInstances: 20 })
  .https.onCall(async (data, context) => {
    const uid = context.auth && context.auth.uid;
    const d = data || {};
    const texto = String(d.texto || '').slice(0, 300);
    let acao = String(d.acao || '').trim();
    if (!ACOES.has(acao)) acao = detectarAcao(texto) || '';
    if (!acao) return { ok: false, motivo: 'sem_acao', mensagem: '' };
    if (!uid && acao !== 'clima') {
      return { ok: false, motivo: 'sem_login', mensagem: 'Entre na sua conta para eu ver as suas finanças.' };
    }
    try {
      let c;
      if (acao === 'clima') c = uid ? await cardClima(uid, texto) : null;
      else if (acao === 'resumo') c = await cardResumo(uid, texto);
      else if (acao === 'contas' || acao === 'receber') c = await cardPendentes(uid, texto, acao);
      else if (acao === 'gasto') c = await cardGasto(uid, texto);
      else if (acao === 'agenda') c = await cardAgenda(uid, texto);
      else if (acao === 'objetivos') c = await cardObjetivos(uid);
      // Estatística do Raio (Admin › Uso do Raio) — gravada só aqui, no servidor.
      await registrarUsoRaio(context, { tipo: 'cartao', acao, ok: !!c, plataforma: d.plataforma });
      if (!c) return { ok: false, motivo: 'indisponivel', mensagem: 'Entre na sua conta para eu ver a previsão.' };
      return { ok: true, card: c };
    } catch (e) {
      console.warn(`[wisdomAssessorDados] ${acao}: ${String((e && e.message) || e)}`);
      await registrarUsoRaio(context, { tipo: 'cartao', acao, ok: false, plataforma: d.plataforma });
      return { ok: false, motivo: 'indisponivel', mensagem: 'Não consegui buscar agora. Tente de novo em instantes.' };
    }
  });

module.exports = {
  wisdomAssessorDados,
  contextoParaIa,
  sistemaComResumo,
  _dados: { periodoDe, categoriaDe, cidadeDe, detectarAcao, brl, limpar },
};
