/**
 * 🧠 «Raio ⚡» secretário financeiro (WISDOMAPP) — porte das rotas do Assessor
 * do Controle Total (`telegram_ia_contexto`, `telegram_total_categoria`, clima)
 * no mesmo formato de card do MOOVAUP (`escola_assessor_dados`).
 *
 * Callable `wisdomAssessorDados` — entrada (logado):
 *   { acao: 'clima'|'resumo'|'contas'|'gasto'|'recebido'|'agenda'|'objetivos'|'receber', texto? }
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
const regrasFinanceiro = require('./financePeriodRules');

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
  const dataDe = (d, m, a) => {
    const aa = a ? (Number(a) < 100 ? 2000 + Number(a) : Number(a)) : ano;
    return `${aa}-${String(m).padStart(2, '0')}-${String(d).padStart(2, '0')}`;
  };
  // Intervalo: «de 01/11 a 15/11», «entre 01/10/2026 e 31/10/2026».
  const iv = t.match(/\b(?:de|do dia|entre)\s+(\d{1,2})\/(\d{1,2})(?:\/(\d{2,4}))?\s+(?:a|ate|e|ao dia)\s+(\d{1,2})\/(\d{1,2})(?:\/(\d{2,4}))?/);
  if (iv) {
    const de = dataDe(iv[1], iv[2], iv[3]);
    const ate = dataDe(iv[4], iv[5], iv[6]);
    if (de <= ate) return { de, ate, rotulo: `de ${iv[1].padStart(2, '0')}/${iv[2].padStart(2, '0')} a ${iv[4].padStart(2, '0')}/${iv[5].padStart(2, '0')}` };
  }
  const ult = t.match(/\bultim[oa]s?\s+(\d{1,3})\s+dias\b/);
  if (ult) {
    const n = Math.max(1, Math.min(366, Number(ult[1])));
    return { de: clima.somarDias(hoje, -(n - 1)), ate: hoje, rotulo: `nos últimos ${n} dias` };
  }
  if (/\bano passado\b/.test(t)) return { de: `${ano - 1}-01-01`, ate: `${ano - 1}-12-31`, rotulo: `em ${ano - 1}` };
  const MESES = ['janeiro', 'fevereiro', 'marco', 'abril', 'maio', 'junho', 'julho', 'agosto', 'setembro', 'outubro', 'novembro', 'dezembro'];
  const mm = t.match(new RegExp(`\\b(?:em|de|no mes de|mes de)\\s+(${MESES.join('|')})(?:\\s+de\\s+(\\d{4}))?\\b`));
  if (mm) {
    const m = MESES.indexOf(mm[1]) + 1;
    const a = mm[2] ? Number(mm[2]) : m > mes ? ano - 1 : ano;
    const ini = `${a}-${String(m).padStart(2, '0')}-01`;
    const prox = m === 12 ? `${a + 1}-01-01` : `${a}-${String(m + 1).padStart(2, '0')}-01`;
    return { de: ini, ate: clima.somarDias(prox, -1), rotulo: `em ${mm[1] === 'marco' ? 'março' : mm[1]}${a === ano ? '' : ` de ${a}`}` };
  }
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
  const t = semPeriodo(texto);
  const m = t.match(/\b(?:gast\w*|despesas?|paguei|pagamos|gastamos|gasto)\s+(?:com|de|em|no|na|nos|nas|pra|para)\s+(.+)$/);
  if (!m) return '';
  return m[1]
    .replace(/^(o|a|os|as)\s+/, '')
    .replace(/\s+(nos|nas|no|na|de|em|do|da|com)$/, '')
    .trim()
    .slice(0, 50);
}

/** A frase sem acento e SEM as palavras do período (que podem vir em qualquer lugar). */
function semPeriodo(texto) {
  // O período pode vir em QUALQUER lugar: «quanto gastei essa semana com
  // combustível» (antes só funcionava «gastei com combustível essa semana»).
  return semAcento(texto)
    .replace(/[?!.]+$/g, '')
    .replace(/\b(?:de|do dia|entre)\s+\d{1,2}\/\d{1,2}(?:\/\d{2,4})?\s+(?:a|ate|e|ao dia)\s+\d{1,2}\/\d{1,2}(?:\/\d{2,4})?/g, ' ')
    .replace(/\b(?:n[oa]s\s+)?ultim[oa]s?\s+\d{1,3}\s+dias\b/g, ' ')
    .replace(/\b(?:em|de|no mes de|mes de)\s+(?:janeiro|fevereiro|marco|abril|maio|junho|julho|agosto|setembro|outubro|novembro|dezembro)(?:\s+de\s+\d{4})?\b/g, ' ')
    .replace(/\b(?:n?ess[ea]|n?est[ea]|na|no|nesta|neste)?\s*(?:semana|mes|ano)(?:\s+(?:passad[oa]|inteir[oa]))?\b/g, ' ')
    .replace(/\b(?:hoje|ontem|amanha)\b/g, ' ')
    .replace(/\s+/g, ' ')
    .trim();
}

// ── Recebimentos («quanto recebi de licença esse ano») ──────────────────────

/**
 * Pergunta de RECEBIDO (receitas pagas no período). Pendente («a receber»)
 * cai antes, na rota `receber`.
 */
const RE_RECEBIDO = new RegExp(
  [
    '\\bquanto (?:eu |nos |a gente )?(?:ja )?(?:recebi|recebemos|recebeu|recebido|entrou|entraram|caiu|cairam|faturei|faturamos|vendi|vendemos)\\b',
    '\\bquanto (?:eu |nos )?(?:ganhei|ganhamos) (?:de|com|no|na|do|da|em|pelo|pela)\\b',
    '\\brecebimentos?\\b',
    '\\b(?:total|soma|valor) (?:de |dos |das |do |da )?(?:receitas?|recebimentos?|recebidos?|entradas?)\\b',
    '\\breceitas? recebidas?\\b',
    '\\brecebidos? (?:de|com|no|na|em|do|da)\\b',
  ].join('|'),
);

/** Sinônimos de receita (mesma ideia do léxico dos gastos). */
const SINONIMOS_RECEITA = [
  ['salario', 'holerite', 'contracheque', 'folha de pagamento', 'pro labore', 'prolabore'],
  ['venda', 'vendas', 'vendi'],
  ['aluguel', 'alugueis', 'aluguer'],
  ['freela', 'freelance', 'bico', 'servico', 'servicos'],
  ['rendimento', 'rendimentos', 'dividendo', 'dividendos', 'proventos', 'juros'],
  ['reembolso', 'ressarcimento', 'devolucao'],
  ['comissao', 'comissoes'],
  ['decimo terceiro', '13o', '13'],
];

function termosReceita(alvo) {
  const a = semAcento(alvo);
  if (!a) return [];
  const grupo = SINONIMOS_RECEITA.find((g) => g.some((w) => w === a || (w.length >= 5 && (a.includes(w) || w.includes(a)))));
  return [...new Set([a, ...(grupo || [])])];
}

/** «quanto recebi de licença esse ano» → «licenca»; «quanto entrou no Mercado Pago» → «mercado pago». */
function alvoRecebidoDe(texto) {
  const t = semPeriodo(texto);
  const m = t.match(
    /\b(?:recebi|recebemos|recebeu|recebidos?|recebimentos?|entrou|entraram|caiu|cairam|faturei|faturamos|vendi|vendemos|ganhei|ganhamos|receitas?(?: recebidas?)?|entradas?)\s+(?:de|com|em|no|na|nos|nas|do|da|dos|das|pelo|pela|por|via)\s+(.+)$/,
  );
  if (!m) return '';
  return m[1]
    .replace(/^(o|a|os|as)\s+/, '')
    .replace(/\s+(nos|nas|no|na|de|em|do|da|com)$/, '')
    .trim()
    .slice(0, 50);
}

const PRESETS_CONTA = {
  bradesco: 'Bradesco', itau: 'Itaú', caixa: 'Caixa Econômica', nubank: 'Nubank', c6: 'C6 Bank',
  santander: 'Santander', bb: 'Banco do Brasil', mercadopago: 'Mercado Pago', inter: 'Inter',
  sicoob: 'Sicoob', sicredi: 'Sicredi', original: 'Banco Original', btg: 'BTG Pactual',
  xp: 'XP Investimentos', picpay: 'PicPay', stone: 'Stone', cielo: 'Cielo', pagbank: 'PagBank / PagSeguro',
  neon: 'Neon', will: 'Will Bank', banrisul: 'Banrisul', safra: 'Safra', pan: 'Banco PAN',
  outro_banco: 'Outro banco', outro_cartao: 'Outro cartão', cofre_pessoal: 'Cofre pessoal',
};

/** Nome da conta como o app mostra (`FinanceAccount.displayName`). */
function nomeDaConta(d) {
  const n = String((d && d.nickname) || '').trim();
  if (n) return n;
  const p = String((d && d.presetId) || 'outro_banco');
  return PRESETS_CONTA[p] || p;
}

const chaveConta = (s) => semAcento(s).replace(/[^a-z0-9]/g, '');

/** Contas do usuário que casam com o nome citado («mercado pago», «nubank»). */
function contaQueCasa(alvo, contas) {
  const a = chaveConta(alvo);
  if (a.length < 2) return [];
  return contas.filter((c) => {
    const chaves = [chaveConta(c.nome), chaveConta(c.presetId), chaveConta(PRESETS_CONTA[c.presetId] || '')].filter(Boolean);
    return chaves.some((k) => k === a || (k.length >= 5 && a.includes(k)) || (a.length >= 5 && k.includes(a)));
  });
}

/**
 * Mesma regra do Financeiro (`financePeriodRules.somarPeriodo`): receita
 * PAGA, data efetiva (effectiveDate › paidAt › date) no período, fora
 * pagamento de fatura / transferência própria / meta — e também fora o par
 * de transferência entre contas (`transferPairId`, categoria «Transferência»),
 * que é dinheiro mudando de conta, não recebimento.
 */
function contaComoRecebido(x) {
  if (!x || String(x.type || 'expense') !== 'income') return false;
  if (String(x.status || 'paid') !== 'paid') return false;
  if (x.deleted === true) return false;
  if (regrasFinanceiro.foraDosTotais(x)) return false;
  if (String(x.transferPairId || '').trim() || x.transferGroupId) return false;
  if (semAcento(x.category) === 'transferencia') return false;
  return Math.abs(Number(x.amount) || 0) > 0;
}

/**
 * Descrição para o cartão: mantém nome e e-mail do cliente (o dono vê os
 * PRÓPRIOS lançamentos), tira o «MP #id», a data repetida e a parte técnica
 * («— Bruto … Taxa MP …») das vendas; números longos (conta/CPF) somem.
 */
function descricaoRecebido(s) {
  return String(s || '')
    .split(' — ')[0]
    .replace(/^Assinatura WisdomApp\s+/i, '')
    .replace(/\s*·\s*MP #\d+/gi, '')
    .replace(/\s*·?\s*\b\d{2}\/\d{2}\/\d{4}(?:,?\s+\d{2}:\d{2})?\b/g, '')
    .replace(/\d[\d.\-/ ]{7,}\d/g, '[número]')
    .replace(/\s+/g, ' ')
    .trim()
    .slice(0, 90);
}

const somaDias = (dia, n) => clima.somarDias(dia, n);
const diasEntre = (de, ate) => Math.round((Date.parse(`${ate}T12:00:00Z`) - Date.parse(`${de}T12:00:00Z`)) / 86400000);
function fimDoMes(ano, mes) {
  return new Date(Date.UTC(ano, mes, 0)).getUTCDate();
}
function mesmoDiaEm(dia, anoAlvo, mesAlvo) {
  const d = Math.min(Number(dia.slice(8, 10)), fimDoMes(anoAlvo, mesAlvo));
  return `${anoAlvo}-${String(mesAlvo).padStart(2, '0')}-${String(d).padStart(2, '0')}`;
}

/**
 * Período de comparação. Período ainda em curso («esse ano», «esse mês») é
 * cortado em HOJE e comparado com o MESMO trecho do anterior (1/1 a hoje × 1/1
 * a hoje do ano passado) — senão compararia meio ano com um ano inteiro.
 */
function periodoAnterior(p, hoje) {
  // Intervalo explícito («de 01/10 a 30/11») e «últimos N dias» não são cortados.
  const emCurso = p.ate > hoje && p.de <= hoje && !/^de \d|ultimos|últimos/.test(p.rotulo || '');
  const ate = emCurso ? hoje : p.ate;
  const [a1, m1, d1] = [Number(p.de.slice(0, 4)), Number(p.de.slice(5, 7)), p.de.slice(8, 10)];
  const ehAno = d1 === '01' && m1 === 1 && p.ate === `${a1}-12-31`;
  const ehMes = d1 === '01' && p.ate.slice(0, 7) === p.de.slice(0, 7) && Number(p.ate.slice(8, 10)) === fimDoMes(a1, m1);
  if (ehAno) {
    return { atual: { de: p.de, ate }, de: `${a1 - 1}-01-01`, ate: mesmoDiaEm(ate, a1 - 1, Number(ate.slice(5, 7))), rotulo: `mesmo período de ${a1 - 1}` };
  }
  if (ehMes) {
    const [ap, mp] = m1 === 1 ? [a1 - 1, 12] : [a1, m1 - 1];
    const MESES = ['janeiro', 'fevereiro', 'março', 'abril', 'maio', 'junho', 'julho', 'agosto', 'setembro', 'outubro', 'novembro', 'dezembro'];
    return {
      atual: { de: p.de, ate },
      de: `${ap}-${String(mp).padStart(2, '0')}-01`,
      ate: ate === p.ate ? `${ap}-${String(mp).padStart(2, '0')}-${fimDoMes(ap, mp)}` : mesmoDiaEm(ate, ap, mp),
      rotulo: `${ate === p.ate ? '' : 'mesmo trecho de '}${MESES[mp - 1]}${ap === a1 ? '' : ` de ${ap}`}`,
    };
  }
  const n = diasEntre(p.de, ate) + 1;
  return { atual: { de: p.de, ate }, de: somaDias(p.de, -n), ate: somaDias(p.de, -1), rotulo: `${n} dia(s) anteriores` };
}

const horaDe = (date) =>
  new Intl.DateTimeFormat('pt-BR', { timeZone: TZ, hour: '2-digit', minute: '2-digit', hour12: false }).format(date);

/**
 * Sinônimos da fala (porte do léxico do CT): «gasolina», «posto» e «etanol»
 * acham os lançamentos da categoria Combustível, e vice-versa.
 */
const SINONIMOS = [
  ['combustivel', 'gasolina', 'posto', 'etanol', 'alcool', 'diesel', 'abastec', 'gnv'],
  ['supermercado', 'mercado', 'atacad', 'hortifrut', 'feira', 'acougue', 'mercearia', 'sacolao'],
  ['alimentacao', 'restaurante', 'lanche', 'ifood', 'padaria', 'comida', 'almoco', 'jantar', 'pizza', 'lanchonete'],
  ['farmacia', 'drogaria', 'remedio', 'medicamento'],
  ['energia', 'luz', 'eletrica'],
  ['agua', 'saneamento', 'saneago', 'sabesp'],
  ['transporte', 'uber', 'taxi', 'onibus', 'passagem', 'estacionamento', 'pedagio'],
  ['plano de saude', 'saude', 'medico', 'consulta', 'dentista', 'exame', 'hospital', 'clinica'],
  ['tv / streaming', 'streaming', 'netflix', 'spotify', 'disney'],
  ['telefone', 'celular', 'recarga'],
  ['internet', 'wifi', 'fibra'],
  ['lazer', 'cinema', 'viagem', 'passeio', 'festa'],
  ['vestuario', 'roupa', 'calcado', 'tenis', 'sapato'],
  ['pet', 'racao', 'veterinario'],
  ['manutencao', 'oficina', 'mecanico', 'conserto', 'reforma'],
  ['dizimos', 'dizimo', 'igreja', 'oferta'],
  ['cuidados pessoais', 'salao', 'barbearia', 'cabelo', 'manicure'],
  ['ipva / licenciamento', 'ipva', 'licenciamento', 'detran'],
  ['iptu / condominio', 'iptu', 'condominio', 'aluguel'],
];

/** Termos para casar categoria/descrição (o alvo + o grupo de sinônimos). */
function termosDe(alvo) {
  const a = semAcento(alvo);
  if (!a) return [];
  const grupo = SINONIMOS.find((g) => g.some((w) => w === a || a.includes(w) || (w.length >= 5 && w.includes(a))));
  return [...new Set([a, ...(grupo || [])])];
}

function casaTermo(texto, termo) {
  const t = semAcento(texto);
  if (termo.length <= 3) return new RegExp(`\\b${termo.replace(/[.*+?^${}()|[\]\\/]/g, '\\$&')}\\b`).test(t);
  return t.includes(termo);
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
  if (RE_RECEBIDO.test(t)) return 'recebido';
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
  recebido: '#16A34A',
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

/**
 * Nome da categoria para o TÍTULO do cartão, com acento. `categoriaDe` devolve
 * o texto já sem acento (vem de `semPeriodo`) — o cartão saía «Gastos com
 * alimentacao». Prioridade: a categoria do próprio usuário que casou (a de
 * maior total, ex.: «Alimentação»); senão as palavras como a pessoa escreveu.
 */
function nomeCategoriaComAcento(cat, texto, filtrados, termos) {
  const porCat = new Map();
  for (const x of filtrados || []) {
    const c = String(x.categoria || '').trim();
    if (!c || !termos.some((w) => casaTermo(c, w))) continue;
    porCat.set(c, (porCat.get(c) || 0) + (Number(x.valor) || 0));
  }
  if (porCat.size) return [...porCat.entries()].sort((a, b) => b[1] - a[1])[0][0];
  const originais = new Map();
  for (const tok of String(texto || '').split(/\s+/)) {
    const limpo = tok.replace(/^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$/gu, '');
    if (limpo) originais.set(semAcento(limpo), limpo.toLowerCase());
  }
  return String(cat || '')
    .split(/\s+/)
    .map((w) => originais.get(w) || w)
    .join(' ');
}

async function cardGasto(uid, texto) {
  const p = periodoDe(texto);
  const cat = categoriaDe(texto);
  const alvo = semAcento(cat);
  const l = (await lancamentos(uid, p.de, p.ate)).filter((x) => x.tipo === 'expense' && x.pago && !x.transferencia);
  const termos = termosDe(alvo);
  const filtrados = alvo
    ? l.filter((x) => termos.some((w) => casaTermo(x.categoria, w) || casaTermo(x.descricao, w)))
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
  const nome = alvo ? nomeCategoriaComAcento(cat, texto, filtrados, termos) : '';
  return card('gasto', alvo ? `Gastos com ${nome} ${p.rotulo}` : `Gastos ${p.rotulo}`, '💸', linhas, {
    topo: { grande: brl(total), emoji: '💸', texto: `${filtrados.length} despesa(s) paga(s)`, detalhe: '' },
    mensagem: filtrados.length ? '' : `Nenhuma despesa${alvo ? ` com «${nome}»` : ''} ${p.rotulo}.`,
    acao: { rotulo: 'Ver no Financeiro', modulo: 'financeiro' },
  });
}

/**
 * «quanto recebi de licença esse ano», «quanto entrou no Mercado Pago esse
 * mês»: total RECEBIDO no período (regra do Financeiro, ver
 * `contaComoRecebido`), filtrado por conta/banco OU por categoria/descrição,
 * com a comparação com o período anterior.
 */
async function cardRecebido(uid, texto) {
  const agora = Date.now();
  const hoje = diaDe(agora);
  const p = periodoDe(texto, agora);
  const ant = periodoAnterior(p, hoje);
  const alvoBruto = alvoRecebidoDe(texto);

  // Contas do usuário (para «no Mercado Pago», «no Nubank» e o nome na lista).
  const contasSnap = await db().collection('users').doc(uid).collection('finance_accounts').limit(200).get()
    .catch(() => null);
  const contas = contasSnap
    ? contasSnap.docs.map((d) => {
      const x = d.data() || {};
      return { id: d.id, nome: nomeDaConta(x), presetId: String(x.presetId || '') };
    })
    : [];
  const nomeConta = new Map(contas.map((c) => [c.id, c.nome]));

  // Filtro: conta (frase inteira ou o fim «… no Mercado Pago») e/ou categoria/descrição.
  let alvo = alvoBruto;
  let contasAlvo = alvo ? contaQueCasa(alvo, contas) : [];
  if (alvo && !contasAlvo.length) {
    const sep = alvo.match(/^(.+?)\s+(?:no|na|nos|nas|pelo|pela|em|via)\s+(.+)$/);
    if (sep) {
      const cs = contaQueCasa(sep[2], contas);
      if (cs.length) {
        contasAlvo = cs;
        alvo = sep[1].trim();
      }
    }
  } else if (contasAlvo.length) {
    alvo = '';
  }
  const idsConta = new Set(contasAlvo.map((c) => c.id));
  const termos = termosReceita(alvo);

  // Uma leitura para os dois períodos. A consulta é por `date` (todo
  // lançamento tem), com folga, e o corte é pela data EFETIVA, como no
  // Financeiro (receita recebida antes/depois do vencimento).
  const ref = db().collection('users').doc(uid).collection('transactions');
  const snap = await ref
    .where('type', '==', 'income')
    .where('date', '>=', admin.firestore.Timestamp.fromDate(inicioDoDia(somaDias(ant.de, -120))))
    .where('date', '<=', admin.firestore.Timestamp.fromDate(fimDoDia(somaDias(p.ate, 60))))
    .limit(LIMITE)
    .get();

  const noPeriodo = (eff, de, ate) => eff && eff >= inicioDoDia(de) && eff <= fimDoDia(ate);
  const atual = [];
  let totalAnt = 0;
  let qtdAnt = 0;
  for (const doc of snap.docs) {
    const x = doc.data() || {};
    if (!contaComoRecebido(x)) continue;
    if (idsConta.size && !idsConta.has(String(x.financeAccountId || '').trim())) continue;
    if (termos.length) {
      const cat = String(x.category || '');
      const desc = String(x.description || '');
      const parc = String(x.parceiroNome || '');
      if (!termos.some((w) => casaTermo(cat, w) || casaTermo(desc, w) || casaTermo(parc, w))) continue;
    }
    const eff = regrasFinanceiro.effectiveJsDate(x);
    const valor = Math.abs(Number(x.amount) || 0);
    if (noPeriodo(eff, p.de, p.ate)) {
      atual.push({
        valor,
        data: eff,
        categoria: limpar(x.category || 'Outros', 40) || 'Outros',
        descricao: descricaoRecebido(x.description || ''),
        conta: nomeConta.get(String(x.financeAccountId || '').trim()) || '',
        estornado: x.estornado === true,
      });
    } else if (noPeriodo(eff, ant.de, ant.ate)) {
      totalAnt += valor;
      qtdAnt += 1;
    }
  }

  const total = atual.reduce((s, x) => s + x.valor, 0);
  // Comparação justa: período em curso conta só até hoje.
  const totalAtualCmp = ant.atual.ate === p.ate
    ? total
    : atual.filter((x) => noPeriodo(x.data, ant.atual.de, ant.atual.ate)).reduce((s, x) => s + x.valor, 0);

  const nomeFiltro = [
    alvo ? `de «${alvo.replace(/\blicenca\b/g, 'licença').replace(/\bsalario\b/g, 'salário')}»` : '',
    // Neutro, sem gênero: o nome da conta pode ser «Conta do dia a dia», «Nubank»…
    contasAlvo.length ? `na conta «${contasAlvo.map((c) => c.nome).join(' / ')}»` : '',
  ].filter(Boolean).join(' ');
  const titulo = `Recebido${alvo ? ` de ${alvo.replace(/\blicenca\b/g, 'licença').replace(/\bsalario\b/g, 'salário')}` : ''}${
    contasAlvo.length ? ` em: ${contasAlvo.map((c) => c.nome).join(' / ')} ·` : ''} ${p.rotulo}`;

  const linhaItem = (x) => {
    const dia = diaDe(x.data.getTime());
    const hora = horaDe(x.data);
    return {
      emoji: x.estornado ? '↩️' : '💵',
      texto: x.descricao || x.categoria,
      detalhe: [x.categoria, x.conta, `${rotuloDia(dia, hoje)}${hora && hora !== '00:00' ? ` ${hora}` : ''}`, x.estornado ? 'estornado' : '']
        .filter(Boolean).join(' · '),
      valor: brl(x.valor),
    };
  };
  const linhas = [];
  // Comparação com o período anterior.
  if (atual.length || qtdAnt) {
    const dif = totalAtualCmp - totalAnt;
    const pct = totalAnt > 0 ? Math.round((dif / totalAnt) * 100) : null;
    if (ant.atual.ate !== p.ate) {
      linhas.push({ emoji: '📅', texto: `Até hoje (${hoje.slice(8, 10)}/${hoje.slice(5, 7)})`, valor: brl(totalAtualCmp), secao: 'Comparação' });
    }
    linhas.push({ emoji: '🕘', texto: `${ant.rotulo.charAt(0).toUpperCase()}${ant.rotulo.slice(1)}`, detalhe: `${qtdAnt} lançamento(s)`, valor: brl(totalAnt), secao: 'Comparação' });
    linhas.push({
      emoji: dif > 0 ? '📈' : dif < 0 ? '📉' : '➖',
      texto: dif > 0 ? 'Recebeu a mais' : dif < 0 ? 'Recebeu a menos' : 'Igual ao anterior',
      detalhe: pct == null ? (totalAnt === 0 && totalAtualCmp > 0 ? 'sem recebimentos no anterior' : '') : `${pct > 0 ? '+' : ''}${pct}%`,
      valor: brl(Math.abs(dif)),
      destaque: dif !== 0,
      secao: 'Comparação',
    });
  }
  // Por categoria (quando o filtro junta mais de uma, ex.: «licença» = mensal + anual).
  const porCat = new Map();
  for (const x of atual) {
    const c = porCat.get(x.categoria) || { v: 0, n: 0 };
    c.v += x.valor;
    c.n += 1;
    porCat.set(x.categoria, c);
  }
  if (porCat.size > 1) {
    for (const [c, s] of [...porCat.entries()].sort((a, b) => b[1].v - a[1].v).slice(0, 6)) {
      linhas.push({ emoji: '🏷️', texto: c, detalhe: `${s.n} lançamento(s)`, valor: brl(s.v), secao: 'Por categoria' });
    }
  }
  const recentes = [...atual].sort((a, b) => b.data - a.data);
  if (atual.length <= 8) {
    for (const x of recentes) linhas.push({ ...linhaItem(x), secao: 'Lançamentos' });
  } else {
    for (const x of recentes.slice(0, 6)) linhas.push({ ...linhaItem(x), secao: 'Últimos recebimentos' });
    for (const x of [...atual].sort((a, b) => b.valor - a.valor).slice(0, 6)) linhas.push({ ...linhaItem(x), secao: 'Maiores recebimentos' });
  }

  const estornados = atual.filter((x) => x.estornado);
  const dicas = [];
  if (estornados.length) {
    dicas.push(`↩️ ${estornados.length} venda(s) do período foram estornadas — o estorno aparece como despesa no Financeiro.`);
  }
  if (atual.length && !alvo && !contasAlvo.length) {
    dicas.push('💡 Filtre: «quanto recebi de salário esse ano», «quanto entrou no Mercado Pago esse mês».');
  }

  return card('recebido', titulo.replace(/\s+/g, ' ').trim(), '💰', atual.length ? linhas : [], {
    topo: {
      grande: brl(total),
      emoji: '💰',
      texto: `${atual.length} recebimento(s)`,
      detalhe: `Só receitas recebidas (pagas) · sem pendentes e sem transferências entre contas`,
    },
    mensagem: atual.length
      ? ''
      : `Nenhum recebimento${nomeFiltro ? ` ${nomeFiltro}` : ''} ${p.rotulo}.${
        qtdAnt ? ` (${ant.rotulo}: ${brl(totalAnt)})` : ''}${
        alvo && !contasAlvo.length ? ' Confira o nome da categoria ou da descrição no Financeiro.' : ''}`,
    dicas,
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

const ACOES = new Set(['clima', 'resumo', 'contas', 'receber', 'gasto', 'recebido', 'agenda', 'objetivos']);

const wisdomAssessorDados = functions
  .region(REGION)
  .runWith({ timeoutSeconds: 30, memory: '256MB', maxInstances: 20 })
  .https.onCall(async (data, context) => {
    const uid = context.auth && context.auth.uid;
    const d = data || {};
    // 🌐 Idioma do app: frase em inglês/espanhol vira português para a detecção
    // e o período; o cartão volta traduzido (functions/idioma_bot.js).
    const idiomaBot = require('./idioma_bot');
    const ia = require('./assessor_ia')._ia;
    const idioma = await idiomaBot.idiomaDe(db(), uid, d.idioma);
    const noIdioma = async (r) => {
      if (idioma === 'pt' || !r) return r;
      if (r.card) return { ...r, card: await idiomaBot.traduzirCard(ia, r.card, idioma) };
      if (r.mensagem) return { ...r, mensagem: (await idiomaBot.traduzirLista(ia, [r.mensagem], idioma))[0] };
      return r;
    };
    let texto = String(d.texto || '').slice(0, 300);
    let acao = String(d.acao || '').trim();
    // 🌐 Só traduzir a frase (en/es → pt) para o entendimento local do app.
    if (acao === 'traduzir') {
      if (!uid || idioma === 'pt' || !texto.trim()) return { ok: true, texto };
      return { ok: true, texto: String(await idiomaBot.entradaParaPt(ia, texto, idioma)).slice(0, 300) };
    }
    if (idioma !== 'pt' && texto && d.textoEmPt !== true) texto = String(await idiomaBot.entradaParaPt(ia, texto, idioma)).slice(0, 300);
    if (!ACOES.has(acao)) acao = detectarAcao(texto) || '';
    if (!acao) return { ok: false, motivo: 'sem_acao', mensagem: '' };
    if (!uid && acao !== 'clima') {
      return noIdioma({ ok: false, motivo: 'sem_login', mensagem: 'Entre na sua conta para eu ver as suas finanças.' });
    }
    // Raio inteligente (18/12/2026): aprende a rotina com a consulta (em
    // paralelo, nunca atrasa nem derruba o cartão) e tenta de novo sozinho o
    // que for passageiro (rede/tempo) antes de desistir.
    const raio = require('./raio_inteligente');
    const resil = require('./raio_resiliencia');
    const aprender = uid ? raio.aprenderDaConsulta(uid, acao) : Promise.resolve();
    try {
      const montar = async () => {
        if (acao === 'clima') return uid ? cardClima(uid, texto) : null;
        if (acao === 'resumo') return cardResumo(uid, texto);
        if (acao === 'contas' || acao === 'receber') return cardPendentes(uid, texto, acao);
        if (acao === 'gasto') return cardGasto(uid, texto);
        if (acao === 'recebido') return cardRecebido(uid, texto);
        if (acao === 'agenda') return cardAgenda(uid, texto);
        if (acao === 'objetivos') return cardObjetivos(uid);
        return null;
      };
      const tentativa = await resil.comRetentativa(montar, { tentativas: 3, esperaMs: 300 });
      if (tentativa.autocorrigido) await raio.registrarFalha('rede', `dados_${acao}`, true);
      const c = tentativa.valor;
      await aprender;
      // Estatística do Raio (Admin › Uso do Raio) — gravada só aqui, no servidor.
      await registrarUsoRaio(context, { tipo: 'cartao', acao, ok: !!c, plataforma: d.plataforma });
      if (!c) return noIdioma({ ok: false, motivo: 'indisponivel', mensagem: 'Entre na sua conta para eu ver a previsão.' });
      return noIdioma({ ok: true, card: c });
    } catch (e) {
      console.warn(`[wisdomAssessorDados] ${acao}: ${String((e && e.message) || e)}`);
      await aprender;
      await registrarUsoRaio(context, { tipo: 'cartao', acao, ok: false, plataforma: d.plataforma });
      // Mensagem simples já no idioma (raio_textos), sem nada técnico.
      const codigo = resil.classificarErro(e);
      await raio.registrarFalha(codigo, `dados_${acao}`, false);
      return { ok: false, motivo: 'indisponivel', codigo, mensagem: resil.mensagemAmigavel(codigo, idioma) };
    }
  });

module.exports = {
  wisdomAssessorDados,
  contextoParaIa,
  sistemaComResumo,
  _dados: {
    periodoDe, categoriaDe, termosDe, cidadeDe, detectarAcao, brl, limpar,
    alvoRecebidoDe, periodoAnterior, contaQueCasa, descricaoRecebido, contaComoRecebido,
  },
};
