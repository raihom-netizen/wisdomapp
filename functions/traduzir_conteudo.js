/**
 * 🌐 `wisdomTraduzirConteudo` — traduz CONTEÚDO ESCRITO PELO ADMIN (dicas, cursos,
 * avisos/novidades, textos da página de divulgação editados no painel) para o
 * idioma do app (dono, 17/12/2026: «mudança total do app para o idioma escolhido»).
 *
 * Nunca recebe dado do usuário: o app só chama nos pontos de conteúdo do admin
 * (`trc()` em lib/l10n/traducao_conteudo.dart).
 * Cache permanente em `traducoes_conteudo/{idioma}_{sha1}` (só o servidor lê/grava;
 * sem regra = negado ao app) + cache em memória; IA gratuita do rodízio.
 * Entrada: { idioma: 'en'|'es', textos: [string] (até 40, até 3000 caracteres) }.
 * Saída:   { ok: true, textos: [string] } — mesma ordem; o que falhar volta em pt.
 */
'use strict';

const crypto = require('crypto');
const functions = require('firebase-functions/v1');
const admin = require('firebase-admin');

const REGION = 'us-central1';
const MAX_TEXTOS = 40;
const MAX_CHARS = 3000;
const _porMinuto = new Map(); // chave -> { n, desde }

function db() {
  if (!admin.apps.length) admin.initializeApp();
  return admin.firestore();
}

function chaveDoc(idioma, texto) {
  return `${idioma}_${crypto.createHash('sha1').update(texto).digest('hex')}`;
}

function limitar(chave, max) {
  const agora = Date.now();
  const r = _porMinuto.get(chave);
  if (!r || agora - r.desde > 60000) {
    _porMinuto.set(chave, { n: 1, desde: agora });
    return;
  }
  r.n += 1;
  if (r.n > max) throw new functions.https.HttpsError('resource-exhausted', 'Muitas traduções seguidas.');
}

/** Traduz com cache permanente (Firestore) + IA. Exportado para testes. */
async function traduzirComCache(base, ia, idiomaBot, textos, idioma) {
  const saida = textos.slice();
  const faltam = [];
  const refs = textos.map((t) => base.collection('traducoes_conteudo').doc(chaveDoc(idioma, t)));
  const docs = refs.length ? await base.getAll(...refs) : [];
  docs.forEach((d, i) => {
    const v = d.exists ? (d.data() || {}).t : null;
    if (typeof v === 'string' && v.trim()) saida[i] = v;
    else faltam.push(i);
  });
  if (faltam.length) {
    const trad = await idiomaBot.traduzirLista(ia, faltam.map((i) => textos[i]), idioma);
    const lote = base.batch();
    let gravar = 0;
    faltam.forEach((i, k) => {
      const t = trad[k];
      if (typeof t === 'string' && t.trim() && t !== textos[i]) {
        saida[i] = t;
        lote.set(refs[i], { pt: textos[i].slice(0, MAX_CHARS), t, idioma, em: admin.firestore.FieldValue.serverTimestamp() });
        gravar += 1;
      }
    });
    if (gravar) await lote.commit();
  }
  return saida;
}

const wisdomTraduzirConteudo = functions
  .region(REGION)
  .runWith({ timeoutSeconds: 60, memory: '256MB', maxInstances: 10 })
  .https.onCall(async (data, context) => {
    const d = data || {};
    const idioma = String(d.idioma || '').slice(0, 2);
    if (idioma !== 'en' && idioma !== 'es') return { ok: true, textos: Array.isArray(d.textos) ? d.textos : [] };
    const textos = (Array.isArray(d.textos) ? d.textos : [])
      .slice(0, MAX_TEXTOS)
      .map((t) => String(t == null ? '' : t).slice(0, MAX_CHARS));
    if (!textos.length) return { ok: true, textos: [] };
    const quem = (context.auth && context.auth.uid) ||
      String((context.rawRequest && (context.rawRequest.ip || (context.rawRequest.headers || {})['x-forwarded-for'])) || 'anon');
    limitar(quem, context.auth ? 30 : 10);
    try {
      const ia = require('./assessor_ia')._ia;
      const idiomaBot = require('./idioma_bot');
      const out = await traduzirComCache(db(), ia, idiomaBot, textos, idioma);
      return { ok: true, textos: out };
    } catch (e) {
      console.warn('[wisdomTraduzirConteudo]', (e && e.message) || e);
      return { ok: false, textos };
    }
  });

module.exports = { wisdomTraduzirConteudo, _t: { traduzirComCache, chaveDoc } };
