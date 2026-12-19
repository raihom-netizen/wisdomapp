/**
 * 🗑️ «Excluir minha conta» — App Store 5.1.1(v) e LGPD (dono, 19/12/2026;
 * lição do MoovaUp: a Apple rejeitou quando a opção não estava à vista).
 *
 * Exclusão DE VERDADE, feita pelo servidor para a própria pessoa logada:
 *   1. apaga `users/{uid}` com TODAS as subcoleções (financeiro, agenda,
 *      objetivos, Raio, configurações…);
 *   2. apaga os arquivos dela no Storage (`users/{uid}/…`), quando houver;
 *   3. apaga o login (Firebase Auth).
 * Fica só um registro mínimo em `contas_excluidas/{uid}` (data e plataforma —
 * sem e-mail, nome ou dado financeiro) para o painel admin.
 * Conta da equipe (master/admin) não se exclui por aqui.
 */
'use strict';

const admin = require('firebase-admin');
const { HttpsError } = require('firebase-functions/v2/https');

const PAPEIS_EQUIPE = new Set(['master', 'admin', 'adm', 'gestor', 'suporte']);

function ehEquipe(d) {
  const papel = String((d && (d.role || d.adminLevel)) || '').toLowerCase();
  return PAPEIS_EQUIPE.has(papel) || (d && d.isAdmin === true);
}

async function apagarStorage(uid) {
  try {
    const bucket = admin.storage().bucket();
    await bucket.deleteFiles({ prefix: `users/${uid}/`, force: true });
  } catch (e) {
    console.warn('[excluirMinhaConta] storage', uid, (e && e.message) || e);
  }
}

/** Handler do callable (v2 onCall). */
async function excluirMinhaConta(req) {
  const uid = req.auth && req.auth.uid;
  if (!uid) throw new HttpsError('unauthenticated', 'Entre na sua conta para excluí-la.');
  const db = admin.firestore();
  const ref = db.doc(`users/${uid}`);
  const snap = await ref.get();
  const d = snap.exists ? snap.data() || {} : {};
  if (ehEquipe(d)) {
    throw new HttpsError('failed-precondition', 'Conta da equipe não pode ser excluída pelo app.');
  }
  // 1) dados do Firestore (perfil + subcoleções)
  await db.recursiveDelete(ref);
  // 2) arquivos
  await apagarStorage(uid);
  // 3) registro mínimo para o painel (sem dado pessoal)
  try {
    await db.doc(`contas_excluidas/${uid}`).set({
      em: admin.firestore.FieldValue.serverTimestamp(),
      plataforma: String((req.data && req.data.plataforma) || '').slice(0, 20),
    });
  } catch (_) { /* segue */ }
  // 4) login
  await admin.auth().deleteUser(uid);
  console.log('[excluirMinhaConta] conta excluída', uid);
  return { ok: true };
}

module.exports = { excluirMinhaConta, _interno: { ehEquipe } };
