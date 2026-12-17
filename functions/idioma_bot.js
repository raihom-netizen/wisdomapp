/**
 * 🌐 Raio ⚡ no idioma da pessoa (dono, 17/12/2026: «mudança total do app
 * para o idioma escolhido» — modelo: Controle Total `functions/idioma_bot.js`).
 *
 * O cérebro do Raio continua em português. Aqui:
 *  - `idiomaDe(db, uid, pedido)`: idioma pedido pelo app (`data.idioma`) ou o
 *    gravado em users/{uid}.idioma ('pt' | 'en' | 'es');
 *  - `instrucaoIdioma(alvo)`: linha para o sistema da IA responder no idioma;
 *  - `traduzirCard(...)`: traduz os textos do cartão de dados (título, linhas,
 *    seções, dicas, botões) com a IA gratuita do rodízio, com cache.
 * Falhou a IA → vai em português (nunca trava a resposta).
 * O WisdomApp não tem bot do Telegram: o Raio é só no app.
 */
'use strict';

const IDIOMAS = { en: 'English (United States)', es: 'Spanish (neutral)' };
const CACHE_IDIOMA_MS = 5 * 60 * 1000;
const _idioma = new Map(); // uid -> { v, em }
const _trad = { en: new Map(), es: new Map(), pt: new Map() };
const MAX_CACHE = 5000;

function _guardar(mapa, k, v) {
  if (mapa.size > MAX_CACHE) mapa.clear();
  mapa.set(k, v);
}

function normalizar(v) {
  const i = String(v || '').slice(0, 2).toLowerCase();
  return i === 'en' || i === 'es' ? i : 'pt';
}

/** Idioma de quem pergunta: o que o app mandou; senão users/{uid}.idioma. */
async function idiomaDe(db, uid, pedido) {
  if (pedido) return normalizar(pedido);
  if (!uid) return 'pt';
  const c = _idioma.get(uid);
  if (c && Date.now() - c.em < CACHE_IDIOMA_MS) return c.v;
  let v = 'pt';
  try {
    const u = await db.doc(`users/${uid}`).get();
    v = normalizar(((u.exists && u.data()) || {}).idioma);
  } catch (e) {
    console.warn('[idioma_bot] idioma', e && e.message);
  }
  _idioma.set(uid, { v, em: Date.now() });
  return v;
}

/** Linha para o sistema da IA: responder no idioma da pessoa. */
function instrucaoIdioma(alvo) {
  if (alvo === 'en') {
    return 'IDIOMA: a pessoa usa o app em INGLÊS. Responda SEMPRE em inglês (English, United States), ' +
      'com os nomes de botões e telas em inglês; valores continuam em R$.';
  }
  if (alvo === 'es') {
    return 'IDIOMA: a pessoa usa o app em ESPANHOL. Responda SEMPRE em espanhol, ' +
      'com os nomes de botões e telas em espanhol; valores continuam em R$.';
  }
  return '';
}

function _sistema(alvo) {
  return [
    `You translate messages of a Brazilian personal-finance app assistant called "Raio" from Brazilian Portuguese into ${IDIOMAS[alvo] || alvo}.`,
    'Input: a JSON array of strings. Output: ONLY a JSON array with the same number of strings, same order.',
    'Keep EXACTLY: emoji, numbers, dates, money (R$ 10,00), people and company names, e-mails, links, line breaks, and the names Raio, WisdomApp, Pix, Mercado Pago.',
    'Translate naturally and briefly (button labels stay short). Never add explanations.',
  ].join(' ');
}

function _temLetras(s) {
  return /[A-Za-zÀ-ÿ]{2}/.test(String(s || ''));
}

/** Traduz uma lista de textos (com cache por texto). [ia] = módulo assessor_ia._ia. */
async function traduzirLista(ia, textos, alvo) {
  const cache = _trad[alvo];
  if (!cache) return textos;
  const faltam = [];
  for (const t of textos) {
    if (t && _temLetras(t) && !cache.has(t) && !faltam.includes(t)) faltam.push(t);
  }
  if (faltam.length) {
    try {
      const cfg = await ia.lerConfig();
      for (let i = 0; i < faltam.length; i += 40) {
        const lote = faltam.slice(i, i + 40);
        const r = await ia.perguntarIa(cfg, [{ role: 'user', content: JSON.stringify(lote) }], {
          sistema: alvo === 'pt'
            ? 'Translate each string of the JSON array into Brazilian Portuguese. Keep numbers, names, dates, money and emoji. Output ONLY a JSON array, same order and length.'
            : _sistema(alvo),
          temperatura: 0.1,
          maxTokens: 4000,
        });
        const bruto = String((r && (r.texto || r.text || r)) || '');
        const m = bruto.match(/\[[\s\S]*\]/);
        const arr = m ? JSON.parse(m[0]) : null;
        if (Array.isArray(arr) && arr.length === lote.length) {
          lote.forEach((t, k) => {
            if (typeof arr[k] === 'string' && arr[k].trim()) _guardar(cache, t, arr[k]);
          });
        }
      }
    } catch (e) {
      console.warn('[idioma_bot] traduzir', e && e.message);
    }
  }
  return textos.map((t) => (t && cache.get(t)) || t);
}

// Campos do cartão que são texto para a pessoa ler (valor/emoji/cor/módulo não).
const CAMPOS = new Set(['titulo', 'subtitulo', 'mensagem', 'texto', 'secao', 'rodape', 'detalhe', 'rotulo', 'dicas']);

/** Cartão de dados (wisdomAssessorDados) no idioma [alvo]. Devolve cópia. */
async function traduzirCard(ia, card, alvo) {
  if (!card || typeof card !== 'object' || alvo === 'pt') return card;
  const novo = JSON.parse(JSON.stringify(card));
  const alvos = []; // [obj, chave]
  const visitar = (o, campoTexto) => {
    if (Array.isArray(o)) {
      o.forEach((v, i) => {
        if (typeof v === 'string') { if (campoTexto) alvos.push([o, i]); } else visitar(v, false);
      });
      return;
    }
    if (!o || typeof o !== 'object') return;
    for (const [k, v] of Object.entries(o)) {
      if (typeof v === 'string') {
        if (CAMPOS.has(k)) alvos.push([o, k]);
      } else {
        visitar(v, CAMPOS.has(k));
      }
    }
  };
  visitar(novo, false);
  if (!alvos.length) return novo;
  const trad = await traduzirLista(ia, alvos.map(([o, k]) => o[k]), alvo);
  alvos.forEach(([o, k], i) => { o[k] = trad[i]; });
  return novo;
}

/** Frase em inglês/espanhol → português (para a detecção de ação). */
async function entradaParaPt(ia, texto, idioma) {
  const t = String(texto || '').trim();
  if (!t || idioma === 'pt' || !_temLetras(t)) return texto;
  const [pt] = await traduzirLista(ia, [t], 'pt');
  return pt || texto;
}

/** Código de voz para a fala do Raio no app / TTS. */
function codigoVoz(idioma) {
  return idioma === 'en' ? 'en-US' : idioma === 'es' ? 'es-ES' : 'pt-BR';
}

module.exports = { idiomaDe, instrucaoIdioma, traduzirLista, traduzirCard, entradaParaPt, codigoVoz, normalizar };
