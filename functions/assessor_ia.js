/**
 * 🤖 WISDOMAPP — IA do «Raio ⚡ Assessor Digital» (porte do
 * `assessorIa.ts` do Gestão YAHWEH, que por sua vez é o `telegram_ia.js` do
 * Controle Total). Sem Telegram: quem chama é a conversa do Assessor no
 * app/site, quando a base local (palavras-chave + FAQ) NÃO entendeu a pergunta.
 *
 * Provedores (SÓ planos grátis): Groq (prioridade 10), Gemini (20) e os extras
 * no formato OpenAI (`/chat/completions`, prioridade 50 por padrão). Rodízio
 * pela prioridade (menor primeiro): estourou o limite (429) → 60 s de molho;
 * chave recusada (401/403) ou sem créditos (402) → 10 min; o próximo responde.
 * Nenhum respondeu → `{ok:false}` e o app mostra a mensagem local de sempre.
 *
 * Configuração (sem deploy, pelo painel master «IAs do Assessor»):
 *   `app_config_private/ia_telegram` — o MESMO documento dos 4 projetos
 *   (fonte = o do Controle Total; mudou lá → copiar o doc inteiro para cá).
 *   Sem o doc = IA desligada (só vale GROQ_API_KEY/GEMINI_API_KEY do ambiente).
 *   A OpenAI (API paga) fica FORA do rodízio mesmo que o doc traga chave.
 * Uso por dia: `app_config_private/assessor_ia_uso` → `{ "2026-11-28": { groq: {ok, erro, limite} } }`.
 * Limites por pessoa/IP: `assessor_ia_limites/{janela}_{hash}` (só servidor).
 * `app_config_private` e `assessor_ia_limites` caem no deny-by-default de
 * `backend/firestore.rules` (`match /{document=**}`): só o servidor lê.
 *
 * Privacidade: vai para a IA só a pergunta, as últimas trocas da conversa e os
 * passos de ajuda (texto do manual) e, para quem está logado, o RESUMO das próprias
 * finanças (só números e títulos, sem dados bancários).
 */
'use strict';
const { registrarUsoRaio } = require('./assessor_uso');

const crypto = require('crypto');
const functions = require('firebase-functions/v1');
const admin = require('firebase-admin');
// O WisdomApp não tem App Check nos callables: o limite por pessoa/IP abaixo
// (`exigirLimite`) é a proteção. Mesma assinatura do MoovaUp.
function assertAppCheck() {}
const _porMinuto = new Map();
function assertCallableRateLimit(chave, escopo, { maxPerMinute = 10 } = {}) {
  const k = `${escopo}:${chave}`;
  const agora = Date.now();
  const v = (_porMinuto.get(k) || []).filter((t) => agora - t < 60000);
  if (v.length >= maxPerMinute) {
    throw new functions.https.HttpsError('resource-exhausted', 'Muitas perguntas seguidas.');
  }
  v.push(agora);
  _porMinuto.set(k, v);
}

const DOC_CONFIG = 'app_config_private/ia_telegram';
const DOC_USO = 'app_config_private/assessor_ia_uso';
const COL_LIMITES = 'assessor_ia_limites';
const COL_AJUDA = 'assessor_ajuda';

const REGION = 'us-central1';
const GROQ_URL = 'https://api.groq.com/openai/v1/chat/completions';
const GEMINI_URL = 'https://generativelanguage.googleapis.com/v1beta/models';
// Padrões iguais aos do CT/GY; o doc `ia_telegram` manda.
const GROQ_MODELOS_PADRAO = ['openai/gpt-oss-120b', 'qwen/qwen3.8-27b', 'openai/gpt-oss-20b'];
const GEMINI_MODELOS_PADRAO = ['gemini-3.5-flash-lite', 'gemini-3.1-flash-lite', 'gemini-flash-lite-latest'];
const TIMEOUT_MS = 12000; // 29/11/2026: troca de IA mais rápida (antes 25 s → resposta em 30 s)
const TIMEOUT_CADASTRO_MS = 9000; // por IA, cadastro por texto
const PRAZO_CADASTRO_MS = 20000; // rodízio inteiro, cadastro por texto
const MAX_TROCAS = 6;
const LIMITE_DIARIO_PADRAO = 40;
/** Visitante sem login (site, tela de entrada): por IP. */
const LIMITE_HORA_ANONIMO = 20;
/** Logado: folga maior, mas ainda com teto por hora. */
const LIMITE_HORA_LOGADO = 60;
const CONFIG_TTL_MS = 60 * 1000;
const PAUSA_429_MS = 60 * 1000;
const PAUSA_CHAVE_MS = 10 * PAUSA_429_MS;
const TZ = 'America/Sao_Paulo';

const SISTEMA = [
  'Você é o «Raio ⚡», o Assessor Digital do WISDOMAPP (Sabedoria Financeira, de Johnathan Tarley):',
  'um app de finanças pessoais com base nos princípios bíblicos.',
  'Módulos do menu (nomes EXATOS): Início; Financeiro (Receita, Despesa, Despesas fixas, Receitas',
  'fixas, Pendentes, Transferência, Por mensagem, Filtros, Saldos por conta, Gerar Pix, Cadastrar',
  'bancos, Cadastrar categorias); Agenda (compromissos, Adicionar compromisso, Exportar PDF);',
  'Objetivos Financeiros (Novo objetivo, Projeto 52 semanas, Depositar, Ver 52 semanas);',
  'Investimentos (Nova aplicação, reserva de emergência, CDB, Tesouro, poupança, ações e FIIs);',
  'Cursos em Vídeo; Dicas Financeiras (dica do dia com versículo); Relatórios (Período, Imprimir,',
  'PDF, Compartilhar no WhatsApp); Configurações; Adquirir planos.',
  'Personalidade (igual ao Assessor do Controle Total): o secretário financeiro de confiança —',
  'prestativo, caloroso, direto e proativo, com sabedoria bíblica quando couber (cite o versículo',
  'só se ajudar, sem pregar). Trate a pessoa pelo primeiro nome quando souber (sem nome: NÃO use',
  '«[Nome]» ou «Fulano»). Imite o jeito da pessoa: curto e informal se ela for assim. Use emojis',
  'coloridos com moderação (💰📅🎯📈✅⚠️🙏). Depois de responder, ofereça o próximo passo útil',
  '(ex.: «quer que eu abra o Financeiro?»). Nunca cite Telegram. Ao se apresentar, diga «Raio ⚡».',
  'Responda SEMPRE em português do Brasil, curto, simpático e objetivo, em PASSO A PASSO numerado',
  'quando for «como fazer», usando os nomes EXATOS dos botões e telas acima e do CONTEXTO.',
  'Formato: texto simples, sem tabelas e sem títulos (#). Pode usar «1.», «2.» ou «•».',
  'Máximo de ~900 caracteres, a não ser que a pessoa peça detalhes.',
  '',
  'Você responde QUALQUER pergunta de conhecimento geral (história, saúde, receitas, Bíblia, contas,',
  'dúvidas do dia a dia) de forma correta e honesta; se não souber ou depender de dado atual que você',
  'não tem, diga isso. Previsão do tempo, saldo, gastos, contas, agenda e objetivos o app busca sozinho',
  '— se a pergunta for isso e o RESUMO abaixo não trouxer, sugira perguntar «previsão do tempo em',
  '<cidade>», «meu resumo do mês» ou «contas a pagar».',
  'Sobre o app, use o CONTEXTO como fonte principal e NÃO invente botões, menus nem funções.',
  'Nunca peça senha, CPF, número de cartão ou dados bancários. Não dê recomendação de investimento',
  'personalizada como certeza (explique prós e contras). Assuntos perigosos ou ilegais: recuse.',
].join('\n');

// ── Catálogo ────────────────────────────────────────────────────────────────

/**
 * Mais IAs grátis, todas no formato OpenAI (`/chat/completions`). Sem chave =
 * não entra no rodízio. `{conta}` na URL (Cloudflare) vem do campo `conta`.
 */
const CATALOGO_EXTRAS = {
  openrouter: {
    nome: 'OpenRouter (modelos :free)',
    url: 'https://openrouter.ai/api/v1/chat/completions',
    modelos: ['meta-llama/llama-3.3-70b-instruct:free', 'deepseek/deepseek-chat-v3-0324:free'],
    site: 'https://openrouter.ai/settings/keys',
    onde: 'openrouter.ai → Keys → Create Key (sem cartão; ~50 pedidos/dia grátis)',
    prefixo: 'sk-or-',
  },
  cerebras: {
    nome: 'Cerebras',
    url: 'https://api.cerebras.ai/v1/chat/completions',
    modelos: ['llama-3.3-70b', 'llama3.1-8b'],
    site: 'https://cloud.cerebras.ai',
    onde: 'cloud.cerebras.ai → API Keys',
    prefixo: 'csk-',
  },
  mistral: {
    nome: 'Mistral (plano Experiment)',
    url: 'https://api.mistral.ai/v1/chat/completions',
    modelos: ['mistral-small-latest', 'open-mistral-nemo'],
    site: 'https://console.mistral.ai/api-keys',
    onde: 'console.mistral.ai → API Keys (plano Experiment, grátis)',
    prefixo: '',
  },
  sambanova: {
    nome: 'SambaNova',
    url: 'https://api.sambanova.ai/v1/chat/completions',
    modelos: ['Meta-Llama-3.3-70B-Instruct'],
    site: 'https://cloud.sambanova.ai/apis',
    onde: 'cloud.sambanova.ai → APIs → Create API Key',
    prefixo: '',
  },
  nvidia: {
    nome: 'NVIDIA NIM',
    url: 'https://integrate.api.nvidia.com/v1/chat/completions',
    modelos: ['meta/llama-3.3-70b-instruct'],
    site: 'https://build.nvidia.com',
    onde: 'build.nvidia.com → Get API Key',
    prefixo: 'nvapi-',
  },
  github: {
    nome: 'GitHub Models (GPT-4.1 mini grátis)',
    url: 'https://models.github.ai/inference/chat/completions',
    modelos: ['openai/gpt-4.1-mini'],
    site: 'https://github.com/settings/personal-access-tokens/new',
    onde: 'github.com → Settings → Developer settings → Personal access token (permissão models:read)',
    prefixo: '',
  },
  gemma: {
    nome: 'Gemma 4 (Google, grátis)',
    url: 'https://generativelanguage.googleapis.com/v1beta/openai/chat/completions',
    modelos: ['gemma-4-31b-it', 'gemma-4-26b-a4b-it', 'gemma-3-27b-it'],
    site: 'https://aistudio.google.com/apikey',
    onde: 'aistudio.google.com → Get API key (pode usar a MESMA chave do Gemini)',
    prefixo: '',
  },
  huggingface: {
    nome: 'Hugging Face',
    url: 'https://router.huggingface.co/v1/chat/completions',
    modelos: ['meta-llama/Llama-3.3-70B-Instruct'],
    site: 'https://huggingface.co/settings/tokens',
    onde: 'huggingface.co → Settings → Access Tokens (créditos grátis mensais)',
    prefixo: 'hf_',
  },
  cloudflare: {
    nome: 'Cloudflare Workers AI',
    url: 'https://api.cloudflare.com/client/v4/accounts/{conta}/ai/v1/chat/completions',
    modelos: ['@cf/meta/llama-3.3-70b-instruct-fp8-fast'],
    site: 'https://dash.cloudflare.com/profile/api-tokens',
    onde: 'dash.cloudflare.com → AI → Workers AI → Use REST API (token + ID da conta; 10 mil neurons/dia grátis)',
    prefixo: '',
    precisaConta: true,
  },
};

/** Catálogo que vale: prontas − `ocultas` + `personalizadas.<id>`. */
function catalogoCompleto(d = {}) {
  const ocultas = new Set(Array.isArray(d.ocultas) ? d.ocultas.map(String) : []);
  const out = {};
  for (const [id, cat] of Object.entries(CATALOGO_EXTRAS)) {
    if (!ocultas.has(id)) out[id] = { ...cat, pronta: true };
  }
  const pers = d.personalizadas && typeof d.personalizadas === 'object' ? d.personalizadas : {};
  for (const [id, p] of Object.entries(pers)) {
    if (!p || !p.url) continue;
    out[id] = {
      nome: String(p.nome || id),
      url: String(p.url),
      site: String(p.site || ''),
      onde: String(p.onde || 'Gere a chave no site do provedor e cole aqui.'),
      modelos: Array.isArray(p.modelos) && p.modelos.length ? p.modelos.map(String) : [],
      prefixo: '',
      pronta: false,
    };
  }
  return out;
}

// ── Configuração ────────────────────────────────────────────────────────────

let _cfg = null;
let _cfgEm = 0;
const _pausa = {};
// Uso de hoje por provedor (limite por dia, igual ao CT): o que estava no
// `assessor_ia_uso` na última leitura da configuração + o desta instância.
let _usoLido = {};
let _usoLocal = {};
let _vez = 0; // revezamento: quem começa a próxima pergunta
const PAUSA_SEM_CREDITO_MS = 6 * 60 * 60 * 1000;

function db() {
  return admin.firestore();
}

/** IA paga (API da OpenAI) — regra do dono 26/11/2026: rodízio SÓ com grátis. */
function ehPaga(id, url) {
  return id === 'openai' || /(^|\/\/)api\.openai\.com\//i.test(String(url || ''));
}

/** Converte o doc de configuração no que o rodízio usa (puro, testável). */
function montarConfig(d = {}) {
  const lista = (v, padrao) => (Array.isArray(v) && v.length ? v.map(String) : padrao);
  const cfg = {
    groqKey: String(d.groqKey || process.env.GROQ_API_KEY || '').trim(),
    geminiKey: String(d.geminiKey || process.env.GEMINI_API_KEY || '').trim(),
    groqModelos: lista(d.groqModelos, GROQ_MODELOS_PADRAO),
    geminiModelos: lista(d.geminiModelos, GEMINI_MODELOS_PADRAO),
    limiteDiario: Number(d.limiteDiario) > 0 ? Number(d.limiteDiario) : LIMITE_DIARIO_PADRAO,
    prioridade: {
      groq: 10,
      gemini: 20,
      ...(d.prioridade && typeof d.prioridade === 'object' ? d.prioridade : {}),
    },
    desligados: Array.isArray(d.desligados) ? d.desligados.map(String) : [],
    iaComContexto: d.iaComContexto !== false,
    // «revezar» (padrão do CT, dono 25/11): cada pergunta começa por uma IA
    // diferente; «prioridade»: sempre a de menor número primeiro.
    rodizio: d.rodizio === 'prioridade' ? 'prioridade' : 'revezar',
    // Limite por dia de cada IA (0 = sem limite): Groq/Gemini em `limitesDia`.
    limitesDia: d.limitesDia && typeof d.limitesDia === 'object' ? { ...d.limitesDia } : {},
    extras: [],
    ativa: false,
  };
  const ex = d.extras && typeof d.extras === 'object' ? d.extras : {};
  for (const [id, cat] of Object.entries(catalogoCompleto(d))) {
    if (ehPaga(id, cat.url)) continue;
    const e = ex[id] || {};
    const key = String(e.key || '').trim();
    if (!key || e.ativo === false) continue;
    if (cat.precisaConta && !String(e.conta || '').trim()) continue;
    const modelos = lista(e.modelos, cat.modelos);
    if (!modelos.length) continue;
    cfg.extras.push({
      id,
      nome: cat.nome,
      url: cat.url,
      key,
      conta: String(e.conta || '').trim(),
      modelos,
      prioridade: Number(e.prioridade) > 0 ? Number(e.prioridade) : 50,
      limiteDia: e.limiteDia != null && Number(e.limiteDia) >= 0 ? Number(e.limiteDia) : (Number(cat.limiteDiaPadrao) || 0),
    });
  }
  cfg.ativa = d.ativo !== false && !!(cfg.groqKey || cfg.geminiKey || cfg.extras.length);
  return cfg;
}

async function lerDocConfig() {
  try {
    const s = await db().doc(DOC_CONFIG).get();
    return (s.exists && s.data()) || {};
  } catch (_) {
    return {};
  }
}

async function lerConfig(agora = Date.now()) {
  if (_cfg && agora - _cfgEm < CONFIG_TTL_MS) return _cfg;
  _cfg = montarConfig(await lerDocConfig());
  try {
    const u = await db().doc(DOC_USO).get();
    const doDia = ((u.exists && u.data()) || {})[diaBrasilia(new Date(agora))] || {};
    definirUsoLido(doDia);
  } catch (_) {
    /* sem leitura: conta só o local */
  }
  _cfgEm = agora;
  return _cfg;
}

/** `{groq: {ok: 12, ...}, ...}` do dia → respostas certas por provedor. */
function definirUsoLido(doDia = {}) {
  _usoLido = {};
  for (const [prov, v] of Object.entries(doDia || {})) _usoLido[prov] = Number((v || {}).ok) || 0;
  _usoLocal = {};
}

/** Respostas de hoje do provedor (lidas + desta instância). */
function usoHoje(nome) {
  return (_usoLido[nome] || 0) + (_usoLocal[nome] || 0);
}

function limparCache() {
  _cfg = null;
  _cfgEm = 0;
  _usoLido = {};
  _usoLocal = {};
  _vez = 0;
  for (const k of Object.keys(_pausa)) delete _pausa[k];
}

const _fmtDia = new Intl.DateTimeFormat('en-CA', {
  timeZone: TZ,
  year: 'numeric',
  month: '2-digit',
  day: '2-digit',
});

function diaBrasilia(d = new Date()) {
  return _fmtDia.format(d);
}

const _fmtAgora = new Intl.DateTimeFormat('pt-BR', {
  timeZone: TZ,
  weekday: 'long',
  day: '2-digit',
  month: '2-digit',
  year: 'numeric',
  hour: '2-digit',
  minute: '2-digit',
  hourCycle: 'h23',
});

/**
 * Data/hora de Brasília para o prompt (29/11/2026: a IA dizia «Boa noite» às
 * 17h50 — o servidor roda em UTC e o modelo não sabe a hora).
 */
function agoraBrasilia(d = new Date()) {
  const p = {};
  for (const x of _fmtAgora.formatToParts(d)) p[x.type] = x.value;
  const h = Number(p.hour) || 0;
  const saudacao = h < 12 ? 'Bom dia' : h < 18 ? 'Boa tarde' : 'Boa noite';
  return {
    saudacao,
    texto:
      `Agora no horário de Brasília (America/Sao_Paulo): ${p.weekday}, ${p.day}/${p.month}/${p.year}, ${p.hour}:${p.minute}. ` +
      `Se for cumprimentar, use EXATAMENTE «${saudacao}» (nunca outra saudação). Use esta data para «hoje», «amanhã» e dias da semana.`,
  };
}

/** Uso por provedor e por dia (painel master). Melhor esforço, sem esperar. */
function contarUso(provedor, ok, status) {
  try {
    const campo = ok ? 'ok' : status === 429 ? 'limite' : 'erro';
    db()
      .doc(DOC_USO)
      .set(
        { [diaBrasilia()]: { [provedor]: { [campo]: admin.firestore.FieldValue.increment(1) } } },
        { merge: true },
      )
      .catch(() => undefined);
  } catch (_) {
    /* sem Firebase */
  }
}

// ── Provedores ──────────────────────────────────────────────────────────────

async function postar(url, headers, corpo, fetchFn, timeoutMs) {
  const ctrl = new AbortController();
  const timer = setTimeout(() => ctrl.abort(), timeoutMs || TIMEOUT_MS);
  try {
    return await fetchFn(url, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', ...headers },
      body: JSON.stringify(corpo),
      signal: ctrl.signal,
    });
  } finally {
    clearTimeout(timer);
  }
}

function falha(status, msg) {
  const e = new Error(msg || `http_${status}`);
  e.status = status;
  return e;
}

async function lerTexto(res) {
  try {
    return typeof res.text === 'function' ? await res.text() : '';
  } catch (_) {
    return '';
  }
}

async function chamarOpenAiCompat(id, url, key, modelos, mensagens, fetchFn, extra) {
  let ultimo = null;
  for (const modelo of modelos) {
    const res = await postar(
      url,
      { Authorization: `Bearer ${key}` },
      {
        model: modelo,
        messages: [{ role: 'system', content: extra.sistema || SISTEMA }, ...mensagens],
        temperature: extra.temperatura != null ? extra.temperatura : 0.4,
        // Modelos que «pensam» (gpt-oss) gastam tokens antes de responder.
        max_tokens: Math.max(extra.maxTokens || 900, 400),
      },
      fetchFn,
      extra.timeoutMs,
    );
    if (res.ok) {
      const j = await res.json().catch(() => null);
      const texto = j && j.choices && j.choices[0] && j.choices[0].message && j.choices[0].message.content;
      if (texto && String(texto).trim()) return { texto: String(texto), provedor: id, modelo };
      ultimo = falha(502, `${id}_vazio`);
      continue;
    }
    // Conta paga sem créditos: 429 `insufficient_quota` → pausa longa (402).
    if (res.status === 429) {
      const corpo = await lerTexto(res);
      if (/insufficient_quota|billing|credit|exceeded your current quota/i.test(corpo)) {
        const e = falha(402, `${id}_sem_creditos`);
        e.semCredito = true;
        throw e;
      }
      throw falha(429, `${id}_http_429`);
    }
    // Modelo não existe mais / sem acesso: tenta o próximo da lista.
    if (res.status === 404 || res.status === 400 || res.status === 422) {
      ultimo = falha(res.status, `${id}_modelo_${modelo}`);
      continue;
    }
    throw falha(res.status, `${id}_http_${res.status}`);
  }
  throw ultimo || falha(502, `${id}_sem_modelo`);
}

async function chamarGemini(cfg, mensagens, fetchFn, extra) {
  const contents = mensagens.map((m) => ({
    role: m.role === 'assistant' ? 'model' : 'user',
    parts: [{ text: m.content }],
  }));
  let ultimo = null;
  for (const modelo of cfg.geminiModelos) {
    const res = await postar(
      `${GEMINI_URL}/${encodeURIComponent(modelo)}:generateContent`,
      { 'x-goog-api-key': cfg.geminiKey },
      {
        systemInstruction: { parts: [{ text: extra.sistema || SISTEMA }] },
        contents,
        generationConfig: {
          temperature: extra.temperatura != null ? extra.temperatura : 0.4,
          maxOutputTokens: extra.maxTokens || 900,
        },
      },
      fetchFn,
      extra.timeoutMs,
    );
    if (res.ok) {
      const j = await res.json().catch(() => null);
      const partes = (j && j.candidates && j.candidates[0] && j.candidates[0].content &&
        j.candidates[0].content.parts) || [];
      const texto = partes.map((p) => (p && p.text) || '').join('').trim();
      if (texto) return { texto, provedor: 'gemini', modelo };
      ultimo = falha(502, 'gemini_vazio');
      continue;
    }
    if (res.status === 404 || res.status === 400) {
      ultimo = falha(res.status, `gemini_modelo_${modelo}`);
      continue;
    }
    throw falha(res.status, `gemini_http_${res.status}`);
  }
  throw ultimo || falha(502, 'gemini_sem_modelo');
}

function logAviso(msg) {
  try {
    functions.logger.warn(msg);
  } catch (_) {
    /* fora do runtime */
  }
}

/**
 * Rodízio: todos os provedores com chave, pela prioridade (menor primeiro).
 * 429 → 60 s de molho; 401/403/402 → 10 min; o próximo responde.
 * Devolve {texto, provedor, modelo} ou lança o último erro.
 * opts: { fetchFn, agora, sistema, temperatura, maxTokens, contar (false = testes) }
 */
async function perguntarIa(cfg, mensagens, opts = {}) {
  const fetchFn = opts.fetchFn || fetch;
  const agora = opts.agora != null ? opts.agora : Date.now();
  const contar = opts.contar !== false;
  const extra = { sistema: opts.sistema, temperatura: opts.temperatura, maxTokens: opts.maxTokens, timeoutMs: opts.timeoutMs };
  const desl = new Set(cfg.desligados || []);
  const prio = cfg.prioridade || {};
  const ordem = [];
  if (cfg.groqKey && !desl.has('groq')) {
    ordem.push({
      nome: 'groq',
      p: Number(prio.groq) || 10,
      fn: () => chamarOpenAiCompat('groq', GROQ_URL, cfg.groqKey, cfg.groqModelos, mensagens, fetchFn, extra),
    });
  }
  if (cfg.geminiKey && !desl.has('gemini')) {
    ordem.push({ nome: 'gemini', p: Number(prio.gemini) || 20, fn: () => chamarGemini(cfg, mensagens, fetchFn, extra) });
  }
  for (const prov of cfg.extras || []) {
    if (ehPaga(prov.id, prov.url)) continue;
    const url = prov.url.replace('{conta}', encodeURIComponent(prov.conta || ''));
    ordem.push({
      nome: prov.id,
      p: prov.prioridade,
      fn: () => chamarOpenAiCompat(prov.id, url, prov.key, prov.modelos, mensagens, fetchFn, extra),
    });
  }
  ordem.sort((a, b) => a.p - b.p);
  // Limite por dia: quem já respondeu o máximo de hoje sai da roda até amanhã.
  const limites = { ...(cfg.limitesDia || {}) };
  for (const prov of cfg.extras || []) limites[prov.id] = prov.limiteDia;
  const dentro = ordem.filter(({ nome }) => {
    const lim = Number(limites[nome]) || 0;
    return !lim || usoHoje(nome) < lim;
  });
  // Revezar (padrão): cada pergunta começa por uma IA diferente; a ordem de
  // prioridade continua valendo para quem vem depois, se a primeira falhar.
  // `opts.semRevezar` (cadastro): sempre pela prioridade, o mais rápido primeiro.
  if (cfg.rodizio !== 'prioridade' && !opts.semRevezar && dentro.length > 1) {
    const ini = _vez++ % dentro.length;
    dentro.push(...dentro.splice(0, ini));
  }
  // `opts.prazoMs`: tempo TOTAL do rodízio (não deixa a pessoa esperando 35 s+).
  const inicio = Date.now();
  let ultimo = null;
  for (const { nome, fn } of dentro) {
    if (_pausa[nome] && _pausa[nome] > agora) continue;
    if (opts.prazoMs && Date.now() - inicio >= opts.prazoMs) {
      ultimo = ultimo || falha(504, 'ia_prazo_esgotado');
      break;
    }
    try {
      const r = await fn();
      if (contar) contarUso(nome, true);
      _usoLocal[nome] = (_usoLocal[nome] || 0) + 1;
      return r;
    } catch (err) {
      ultimo = err;
      const st = err && err.status;
      if (err && err.semCredito) _pausa[nome] = agora + PAUSA_SEM_CREDITO_MS; // sem crédito: 6 h fora
      else if (st === 429) _pausa[nome] = agora + PAUSA_429_MS;
      else if (st === 401 || st === 403 || st === 402) _pausa[nome] = agora + PAUSA_CHAVE_MS;
      if (contar) contarUso(nome, false, st);
      logAviso(`[wisdomAssessorIa] ${nome}: ${(err && err.message) || 'erro'}`);
    }
  }
  throw ultimo || falha(503, 'ia_indisponivel');
}

/** Até quando cada provedor está de molho (testes / painel). */
function pausas() {
  return { ..._pausa };
}

// ── Leitura de imagem/texto → JSON (cadastro inteligente) ───────────────────

/** Tira o JSON da resposta (às vezes vem com ```json ou texto em volta). */
function jsonDe(texto) {
  const t = String(texto || '');
  const i = t.indexOf('{');
  const f = t.lastIndexOf('}');
  if (i < 0 || f <= i) return null;
  try {
    const j = JSON.parse(t.slice(i, f + 1));
    return j && typeof j === 'object' && !Array.isArray(j) ? j : null;
  } catch (_) {
    return null;
  }
}

/**
 * Chaves do Gemini que ENXERGAM imagem (endpoint nativo `generateContent` com
 * `inline_data`): a principal e as extras do Google com modelo «gemini»
 * (porte do `produto_por_imagem.js` do CT). Gemma/Groq não leem foto.
 */
function chavesVisao(cfg) {
  const out = [];
  const desl = new Set(cfg.desligados || []);
  if (cfg.geminiKey && !desl.has('gemini')) out.push({ id: 'gemini', key: cfg.geminiKey, modelos: cfg.geminiModelos });
  for (const e of cfg.extras || []) {
    if (e.key && /generativelanguage/.test(e.url || '') && /gemini/i.test((e.modelos || []).join(' '))) {
      out.push({ id: e.id, key: e.key, modelos: e.modelos.filter((m) => /gemini/i.test(m)) });
    }
  }
  return out;
}

/**
 * Lê FOTO/PRINT (Gemini, grátis) ou só TEXTO (rodízio inteiro) e devolve o
 * JSON pedido no [prompt]. `imagens` = [{b64, mime}] (até 3).
 * Devolve {dados, provedor, modelo} ou lança o último erro.
 * Nada é gravado; a imagem não fica guardada em lugar nenhum.
 */
async function lerComIa(cfg, { prompt, imagens = [], texto = '' }, opts = {}) {
  const fetchFn = opts.fetchFn || fetch;
  const contar = opts.contar !== false;
  const t = String(texto || '').trim().slice(0, 8000);
  const fotos = (imagens || []).filter((im) => im && im.b64).slice(0, 3);
  if (!fotos.length) {
    if (!t) throw falha(400, 'sem_foto_nem_texto');
    const r = await perguntarIa(cfg, [{ role: 'user', content: `Texto para ler:\n${t}` }], {
      fetchFn,
      contar,
      agora: opts.agora,
      sistema: prompt,
      temperatura: 0.1,
      maxTokens: 900,
      // Cadastro por texto (29/11/2026: a 1.ª leitura levou ~35 s): o mais
      // rápido primeiro (Groq pela prioridade), 9 s por IA e 20 s no total.
      semRevezar: true,
      timeoutMs: opts.timeoutMs || TIMEOUT_CADASTRO_MS,
      prazoMs: opts.prazoMs || PRAZO_CADASTRO_MS,
    });
    const dados = jsonDe(r.texto);
    if (!dados) throw falha(502, `${r.provedor}_sem_json`);
    return { dados, provedor: r.provedor, modelo: r.modelo };
  }
  const chaves = chavesVisao(cfg);
  if (!chaves.length) throw falha(503, 'sem_chave_gemini');
  const parts = [{ text: prompt }];
  fotos.forEach((im, i) => {
    parts.push({ text: `Imagem ${i + 1}:` });
    parts.push({ inline_data: { mime_type: String(im.mime || 'image/jpeg'), data: String(im.b64) } });
  });
  if (t) parts.push({ text: `Texto escrito pelo usuário:\n${t}` });
  // Foto: os «lite» primeiro (CT, 26/11: o flash cheio passou de 45 s).
  const ordem = (l) => [...(l || [])].sort((x, y) => (/lite/.test(y) ? 1 : 0) - (/lite/.test(x) ? 1 : 0));
  let ultimo = null;
  for (const { id, key, modelos } of chaves) {
    for (const modelo of ordem(modelos)) {
      try {
        const res = await fetchFn(`${GEMINI_URL}/${encodeURIComponent(modelo)}:generateContent`, {
          method: 'POST',
          headers: { 'Content-Type': 'application/json', 'x-goog-api-key': key },
          body: JSON.stringify({
            contents: [{ role: 'user', parts }],
            generationConfig: { temperature: 0.1, responseMimeType: 'application/json', maxOutputTokens: 1200 },
          }),
          signal: AbortSignal.timeout ? AbortSignal.timeout(45000) : undefined,
        });
        if (!res.ok) {
          ultimo = falha(res.status, `${id}_visao_${res.status}_${modelo}`);
          if (res.status === 429 || res.status === 401 || res.status === 403) break; // próxima chave
          continue;
        }
        const j = await res.json().catch(() => null);
        const partes = (j && j.candidates && j.candidates[0] && j.candidates[0].content &&
          j.candidates[0].content.parts) || [];
        const dados = jsonDe(partes.map((p) => (p && p.text) || '').join(''));
        if (dados) {
          if (contar) contarUso(`${id}_visao`, true);
          return { dados, provedor: id, modelo };
        }
        ultimo = falha(502, `${id}_sem_json_${modelo}`);
      } catch (e) {
        ultimo = e;
      }
    }
    if (contar) contarUso(`${id}_visao`, false, ultimo && ultimo.status);
  }
  throw ultimo || falha(503, 'visao_indisponivel');
}

// ── Contexto (manual do app) ────────────────────────────────────────────────

function semAcento(s) {
  return String(s == null ? '' : s)
    .toLowerCase()
    .normalize('NFD')
    .replace(/[̀-ͯ]/g, '')
    .trim();
}

const PARADAS = new Set([
  'como', 'para', 'que', 'uma', 'com', 'por', 'onde', 'qual', 'quais', 'fazer', 'faco',
  'posso', 'quero', 'minha', 'meu', 'nao', 'sim', 'dos', 'das', 'nos', 'nas', 'mais',
  'esta', 'isso', 'aqui', 'tem', 'ter', 'ser', 'voce', 'pelo', 'pela', 'sobre',
]);

function palavrasDe(s) {
  return semAcento(s)
    .replace(/[^a-z0-9 ]+/g, ' ')
    .split(/\s+/)
    .filter((w) => w.length >= 3 && !PARADAS.has(w));
}

let _ajuda = null;
let _ajudaEm = 0;

/** `assessor_ajuda` (manual mantido pelo painel master), cache de 10 min. */
async function temasDoManual() {
  if (_ajuda && Date.now() - _ajudaEm < 10 * 60 * 1000) return _ajuda;
  const out = [];
  try {
    const snap = await db().collection(COL_AJUDA).limit(300).get();
    snap.forEach((doc) => {
      const m = doc.data() || {};
      if (m.ativo === false) return;
      const passos = (Array.isArray(m.passos) ? m.passos : []).map((x) => String(x || '').trim()).filter(Boolean);
      const titulo = String(m.titulo || doc.id).trim();
      const modulo = String(m.modulo || '').trim();
      const dica = String(m.dica || '').trim();
      const perguntas = (Array.isArray(m.perguntas) ? m.perguntas : [])
        .map((p) => `${(p && p.pergunta) || ''} ${(p && p.resposta) || ''}`)
        .join(' ');
      const palavras = (Array.isArray(m.palavras) ? m.palavras : []).join(' ');
      out.push({
        titulo,
        modulo,
        passos,
        dica,
        texto: `${titulo} ${modulo} ${palavras} ${passos.join(' ')} ${dica} ${perguntas}`,
      });
    });
  } catch (e) {
    logAviso(`[wisdomAssessorIa] assessor_ajuda indisponível: ${String(e)}`);
  }
  _ajuda = out;
  _ajudaEm = Date.now();
  return out;
}

/** Os [n] temas do manual mais parecidos com a pergunta, já em texto. */
function contextoDosTemas(pergunta, temas, n = 3) {
  const alvo = new Set(palavrasDe(pergunta));
  if (!alvo.size) return '';
  return temas
    .map((t) => {
      const ws = new Set(palavrasDe(t.texto));
      let p = 0;
      for (const w of alvo) if (ws.has(w)) p += 1;
      return { t, p };
    })
    .filter((x) => x.p > 0)
    .sort((a, b) => b.p - a.p)
    .slice(0, n)
    .map(({ t }) =>
      [
        `Tema: ${t.titulo}${t.modulo ? ` (menu: ${t.modulo})` : ''}`,
        ...t.passos.map((p, i) => `${i + 1}. ${p}`),
        t.dica ? `Dica: ${t.dica}` : '',
      ]
        .filter(Boolean)
        .join('\n'),
    )
    .join('\n\n');
}

/** Aceita [{role, content}] ou [{pergunta, resposta}] (trocas). */
function historicoLimpo(v) {
  if (!Array.isArray(v)) return [];
  const out = [];
  for (const m of v) {
    if (!m || typeof m !== 'object') continue;
    if (m.pergunta != null || m.resposta != null) {
      const q = String(m.pergunta || '').trim().slice(0, 1500);
      const a = String(m.resposta || '').trim().slice(0, 1500);
      if (q) out.push({ role: 'user', content: q });
      if (a) out.push({ role: 'assistant', content: a });
      continue;
    }
    const role = m.role === 'assistant' ? 'assistant' : m.role === 'user' ? 'user' : null;
    const content = String(m.content || '').trim().slice(0, 1500);
    if (role && content) out.push({ role, content });
  }
  return out.slice(-MAX_TROCAS * 2);
}

/** Tira marcação Markdown (o balão mostra texto puro). */
function limparTexto(t) {
  return String(t || '')
    .replace(/\*\*|__/g, '')
    .replace(/^#{1,6}\s*/gm, '')
    .replace(/[ \t]+$/gm, '')
    .trim();
}

// ── Limite por pessoa / IP ──────────────────────────────────────────────────

function ipDe(context) {
  const req = context && context.rawRequest;
  if (!req) return '';
  const xff = req.headers && (req.headers['x-forwarded-for'] || req.headers['X-Forwarded-For']);
  if (xff) return String(xff).split(',')[0].trim();
  return String(req.ip || (req.socket && req.socket.remoteAddress) || '');
}

/** uid quando logado; senão hash do IP (nunca grava o IP puro). */
function chaveDe(context) {
  const uid = context && context.auth && context.auth.uid;
  if (uid) return `u_${uid}`;
  const ip = ipDe(context) || 'sem_ip';
  return `ip_${crypto.createHash('sha256').update(ip).digest('hex').slice(0, 32)}`;
}

/** Janela fixa num doc do Firestore; lança `resource-exhausted` ao passar. */
async function exigirLimite(escopo, chave, max, janelaSeg) {
  const ref = db().collection(COL_LIMITES).doc(`${escopo}_${chave}`.slice(0, 1400));
  const agora = Date.now();
  await db().runTransaction(async (tx) => {
    const s = await tx.get(ref);
    const d = (s.exists && s.data()) || {};
    const inicio = Number(d.inicio) || 0;
    if (!inicio || agora - inicio >= janelaSeg * 1000) {
      tx.set(ref, { inicio: agora, n: 1, expiraEm: new Date(agora + janelaSeg * 1000) });
      return;
    }
    const n = Number(d.n) || 0;
    if (n >= max) {
      throw new functions.https.HttpsError('resource-exhausted', 'Limite de perguntas atingido.');
    }
    tx.update(ref, { n: n + 1 });
  });
}

// ── Callable da conversa ────────────────────────────────────────────────────

/**
 * `wisdomAssessorIa` — entrada:
 *   { pergunta (obrigatória, 2..1200),
 *     historico?: [{role:'user'|'assistant', content}] ou trocas?: [{pergunta, resposta}],
 *     contexto?|ajuda?: texto do manual local (passos com nomes dos botões),
 *     modulo?, papel?, nome? }
 * saída: { ok:true, texto, provedor, modelo } ou { ok:false, motivo:'desligada'|'limite'|'indisponivel' }.
 * Abre com ou sem login (site/tela de entrada): limite por uid ou por IP.
 */
const wisdomAssessorIa = functions
  .region(REGION)
  .runWith({ timeoutSeconds: 60, memory: '256MB', maxInstances: 20 })
  .https.onCall(async (data, context) => {
    assertAppCheck(context, { soft: true });
    const d = data || {};
    const pergunta = String(d.pergunta || '').trim().slice(0, 1200);
    if (pergunta.length < 2) {
      throw new functions.https.HttpsError('invalid-argument', 'Escreva a sua dúvida.');
    }

    const cfg = await lerConfig();
    if (!cfg.ativa) return { ok: false, motivo: 'desligada' };

    const logado = !!(context.auth && context.auth.uid);
    const chave = chaveDe(context);
    try {
      assertCallableRateLimit(chave, 'assessor_ia', { maxPerMinute: 10 });
      await exigirLimite('hora', chave, logado ? LIMITE_HORA_LOGADO : LIMITE_HORA_ANONIMO, 3600);
      await exigirLimite('dia', chave, cfg.limiteDiario, 86400);
    } catch (e) {
      if (e instanceof functions.https.HttpsError && e.code === 'resource-exhausted') {
        await registrarUsoRaio(context, { tipo: 'pergunta', ok: false, modulo: d.modulo, plataforma: d.plataforma });
        return { ok: false, motivo: 'limite' };
      }
      throw e;
    }

    const modulo = String(d.modulo || '').trim().slice(0, 80);
    const papel = String(d.papel || '').trim().slice(0, 40);
    const doApp = String(d.contexto || d.ajuda || '').trim().slice(0, 6000);
    const doManual = contextoDosTemas(pergunta, await temasDoManual()).slice(0, 4000);
    // Só o primeiro nome, sem número nem e-mail (privacidade).
    const nome = (String(d.nome || '')
      .replace(/[^A-Za-zÀ-ÿ' -]/g, '')
      .trim()
      .split(/\s+/)[0] || '').slice(0, 30);
    const quem = [
      papel
        ? `Papel de quem pergunta: ${papel}.`
        : logado
          ? ''
          : 'Quem pergunta é um visitante sem login (site ou tela de entrada).',
      nome ? `Primeiro nome de quem pergunta: ${nome}.` : '',
    ]
      .filter(Boolean)
      .join(' ');
    // 🌐 Idioma do app (pt | en | es): a IA responde no idioma da pessoa.
    const idiomaBot = require('./idioma_bot');
    const idioma = await idiomaBot.idiomaDe(db(), logado ? context.auth.uid : null, d.idioma);
    const sistema = [
      SISTEMA,
      '',
      idiomaBot.instrucaoIdioma(idioma),
      quem,
      agoraBrasilia().texto,
      modulo ? `Módulo aberto no momento: ${modulo}.` : '',
      '',
      'CONTEXTO (manual do app — passos com os nomes exatos dos botões):',
      doApp || '(o app não enviou temas parecidos)',
      doManual ? `\n${doManual}` : '',
    ]
      .filter((x) => x !== '')
      .join('\n');

    // Secretário de verdade (CT `telegram_ia_contexto`): quem está logado recebe
    // o RESUMO das próprias finanças (só números e títulos). Desliga pelo admin
    // com `iaComContexto: false` no doc da IA.
    let sistemaFinal = sistema;
    if (logado && cfg.iaComContexto !== false) {
      try {
        const dados = require('./assessor_dados');
        const resumo = await dados.contextoParaIa(db(), context.auth.uid);
        if (resumo) sistemaFinal = dados.sistemaComResumo(sistema, resumo);
      } catch (e) {
        logAviso(`[wisdomAssessorIa] resumo indisponível: ${String((e && e.message) || e)}`);
      }
    }

    // Raio inteligente (18/12/2026): memória própria + rotina do usuário no
    // sistema da IA (só para quem está logado; nunca dado sensível).
    const raio = require('./raio_inteligente');
    const resil = require('./raio_resiliencia');
    if (logado) {
      const memoriaTxt = await raio.contextoDoUsuario(context.auth.uid, idioma);
      if (memoriaTxt) sistemaFinal = `${sistemaFinal}\n\n${memoriaTxt}`;
    }

    const anteriores = historicoLimpo(d.historico || d.trocas);
    const mensagens = [...anteriores, { role: 'user', content: pergunta }];
    // Estatística do Raio (Admin › Uso do Raio) — gravada só aqui, no servidor.
    const uso = { tipo: 'pergunta', modulo, plataforma: d.plataforma, historicoVazio: anteriores.length === 0 };
    try {
      // Resolve sozinho: todas as IAs falharam por algo passageiro → mais uma
      // volta no rodízio antes de desistir (nunca insiste em chave/limite).
      const tentativa = await resil.comRetentativa(() => perguntarIa(cfg, mensagens, { sistema: sistemaFinal }), {
        tentativas: 2,
        esperaMs: 800,
      });
      const r = tentativa.valor;
      if (tentativa.autocorrigido) await raio.registrarFalha('ia_fora', 'ia', true);
      await registrarUsoRaio(context, { ...uso, provedor: r.provedor });
      return { ok: true, texto: limparTexto(r.texto).slice(0, 4000), provedor: r.provedor, modelo: r.modelo };
    } catch (e) {
      logAviso(`[wisdomAssessorIa] todas as IAs falharam: ${String((e && e.message) || e)}`);
      await registrarUsoRaio(context, { ...uso, ok: false });
      const codigo = resil.classificarErro(e);
      await raio.registrarFalha(codigo === 'desconhecido' ? 'ia_fora' : codigo, 'ia', false);
      return { ok: false, motivo: 'indisponivel', codigo, mensagem: resil.mensagemAmigavel(codigo === 'desconhecido' ? 'ia_fora' : codigo, idioma) };
    }
  });

module.exports = {
  wisdomAssessorIa,
  // Internos (admin + testes) — não são Cloud Functions.
  _ia: {
    DOC_CONFIG,
    DOC_USO,
    SISTEMA,
    CATALOGO_EXTRAS,
    GROQ_MODELOS_PADRAO,
    GEMINI_MODELOS_PADRAO,
    LIMITE_DIARIO_PADRAO,
    PAUSA_429_MS,
    PAUSA_CHAVE_MS,
    PAUSA_SEM_CREDITO_MS,
    usoHoje,
    definirUsoLido,
    catalogoCompleto,
    ehPaga,
    montarConfig,
    lerDocConfig,
    lerConfig,
    limparCache,
    diaBrasilia,
    agoraBrasilia,
    perguntarIa,
    pausas,
    jsonDe,
    chavesVisao,
    lerComIa,
    exigirLimite,
    contextoDosTemas,
    historicoLimpo,
    limparTexto,
    chaveDe,
  },
};
