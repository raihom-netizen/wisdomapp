/**
 * 📊 Uso do «Raio ⚡» (Assessor Digital) — registrado SÓ pelo servidor
 * (porte das estatísticas do Controle Total, 29/11/2026).
 *
 * Chamado de dentro de `wisdomAssessorIa` (pergunta à IA) e
 * `wisdomAssessorDados` (cartão de dados). O app NUNCA grava aqui: as regras
 * negam escrita do cliente e só master/admin leem.
 *
 *  assessor_uso/{uid}         — por usuário: perguntas, cartões, conversas,
 *                               primeiro/último uso, último módulo/ação,
 *                               plataforma (quando o app manda), e-mail/nome
 *                               do token (para o admin saber quem é).
 *  assessor_uso_dias/{AAAA-MM-DD} — total do dia (Brasília): perguntas,
 *                               cartões, conversas, visitantes sem login,
 *                               falhas, por hora, por ação, por IA e
 *                               `uids.{uid}` (quantas interações cada um fez).
 *
 * Conversa nova = primeira interação do usuário ou mais de 30 min sem usar o
 * Raio (ou pergunta à IA sem histórico — botão «Nova conversa»).
 * Falhar aqui NUNCA derruba a resposta do Raio (só aviso no log).
 */
'use strict';

const admin = require('firebase-admin');

const COL_USUARIOS = 'assessor_uso';
const COL_DIAS = 'assessor_uso_dias';
const TZ = 'America/Sao_Paulo';
const PAUSA_CONVERSA_MS = 30 * 60 * 1000;

const db = () => admin.firestore();

function diaEHora(ms) {
  const partes = new Intl.DateTimeFormat('en-CA', {
    timeZone: TZ,
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
    hour: '2-digit',
    hourCycle: 'h23',
  }).formatToParts(new Date(ms));
  const p = Object.fromEntries(partes.map((x) => [x.type, x.value]));
  return { dia: `${p.year}-${p.month}-${p.day}`, hora: String(Number(p.hour) % 24).padStart(2, '0') };
}

/** Chave segura para mapa do Firestore (sem ponto, barra etc.). */
function chave(v, max = 40) {
  return String(v || '')
    .normalize('NFD')
    .replace(/[̀-ͯ]/g, '')
    .toLowerCase()
    .replace(/[^a-z0-9_-]+/g, '_')
    .replace(/^_+|_+$/g, '')
    .slice(0, max);
}

function texto(v, max) {
  return String(v || '').trim().slice(0, max);
}

/**
 * @param {object} context contexto do callable v1 (`context.auth`)
 * @param {object} info
 * @param {'pergunta'|'cartao'} info.tipo
 * @param {string} [info.acao]      ação do cartão (resumo, contas, clima…)
 * @param {string} [info.modulo]    módulo aberto no app
 * @param {string} [info.provedor]  IA que respondeu
 * @param {boolean} [info.ok]       false = sem resposta (limite/erro)
 * @param {boolean} [info.historicoVazio] pergunta à IA sem histórico
 * @param {string} [info.plataforma] web | android | ios (se o app mandar)
 */
async function registrarUsoRaio(context, info) {
  try {
    const inc = admin.firestore.FieldValue.increment;
    const agora = Date.now();
    const { dia, hora } = diaEHora(agora);
    const tipo = info && info.tipo === 'cartao' ? 'cartao' : 'pergunta';
    const ok = !(info && info.ok === false);
    const acao = chave(info && info.acao, 30);
    const provedor = chave(info && info.provedor, 30);
    const modulo = texto(info && info.modulo, 60);
    const plataforma = chave(info && info.plataforma, 12);
    const uid = context && context.auth && context.auth.uid ? String(context.auth.uid) : '';
    const token = (context && context.auth && context.auth.token) || {};
    const refDia = db().collection(COL_DIAS).doc(dia);

    const doDia = {
      dia,
      atualizadoEm: admin.firestore.FieldValue.serverTimestamp(),
      [tipo === 'cartao' ? 'cartoes' : 'perguntas']: inc(1),
      horas: { [hora]: inc(1) },
    };
    if (!ok) doDia.falhas = inc(1);
    if (acao) doDia.acoes = { [acao]: inc(1) };
    if (provedor) doDia.provedores = { [provedor]: inc(1) };
    if (modulo) doDia.modulos = { [chave(modulo)]: inc(1) };

    if (!uid) {
      doDia.anonimos = inc(1);
      await refDia.set(doDia, { merge: true });
      return;
    }
    doDia.uids = { [uid]: inc(1) };

    const refUser = db().collection(COL_USUARIOS).doc(uid);
    await db().runTransaction(async (tx) => {
      const snap = await tx.get(refUser);
      const atual = snap.exists ? snap.data() || {} : {};
      const ultimo = atual.ultimoUso && typeof atual.ultimoUso.toMillis === 'function'
        ? atual.ultimoUso.toMillis()
        : 0;
      const nova = !ultimo ||
        agora - ultimo > PAUSA_CONVERSA_MS ||
        (tipo === 'pergunta' && info && info.historicoVazio === true);
      const doUser = {
        uid,
        email: texto(token.email, 120),
        nome: texto(token.name, 80),
        ultimoUso: admin.firestore.Timestamp.fromMillis(agora),
        ultimoDia: dia,
        ultimoTipo: tipo,
        [tipo === 'cartao' ? 'cartoes' : 'perguntas']: inc(1),
      };
      if (!snap.exists || !atual.primeiroUso) {
        doUser.primeiroUso = admin.firestore.Timestamp.fromMillis(agora);
      }
      if (acao) doUser.ultimaAcao = acao;
      if (modulo) doUser.ultimoModulo = modulo;
      if (plataforma) doUser.plataforma = plataforma;
      if (!ok) doUser.falhas = inc(1);
      if (atual.ultimoDia !== dia) doUser.diasAtivos = inc(1);
      if (nova) {
        doUser.conversas = inc(1);
        doDia.conversas = inc(1);
      }
      tx.set(refUser, doUser, { merge: true });
      tx.set(refDia, doDia, { merge: true });
    });
  } catch (e) {
    console.warn(`[assessor_uso] não registrou: ${String((e && e.message) || e)}`);
  }
}

module.exports = { registrarUsoRaio, COL_USUARIOS, COL_DIAS, _uso: { diaEHora, chave } };
