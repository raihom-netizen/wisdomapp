/**
 * «Minha senha» — criar ou alterar a senha da PRÓPRIA conta, sem a senha antiga.
 *
 * Tela «Como quer ser chamado?» (app). O Firebase exige login recente para
 * `updatePassword` no cliente; quem entrou só com Google/Apple nem tem senha.
 * Aqui o servidor troca a senha de `req.auth.uid` — e SÓ dele: a callable não
 * aceita uid, e-mail nem nada que aponte para outra conta. Sub-login troca a
 * senha da conta logada (o próprio sub-login), nunca a do titular.
 *
 * `admin.auth().updateUser(uid, {password})` também cria o login por
 * e-mail/senha nas contas que só tinham Google/Apple.
 *
 * Proteções:
 *   • senha de 6 a 128 caracteres;
 *   • no máximo 5 tentativas por hora por uid (contador em
 *     `minha_senha_limites/{uid}` — coleção só do servidor; regra nega o app);
 *   • auditoria em `admin_audit_log` (action 'minha_senha') SEM a senha.
 *
 * Trocar a senha invalida os refresh tokens no Firebase; o app refaz o login
 * na hora (reauthenticate com a senha nova) para o aparelho atual não cair.
 */

"use strict";

const functions = require("firebase-functions");
const { onCall } = require("firebase-functions/v2/https");
const admin = require("firebase-admin");

const MIN = 6;
const MAX = 128;
const LIMITE_HORA = 5;
const JANELA_MS = 60 * 60 * 1000;

function erro(codigo, msg) {
  return new functions.https.HttpsError(codigo, msg);
}

/** Conta a tentativa; devolve false se passou do limite da hora. */
async function consumirTentativa(db, uid) {
  const ref = db.collection("minha_senha_limites").doc(uid);
  return db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    const agora = Date.now();
    const antigas = (snap.exists && Array.isArray(snap.data().tentativas))
      ? snap.data().tentativas
      : [];
    const recentes = antigas
      .map((t) => Number(t) || 0)
      .filter((t) => agora - t < JANELA_MS);
    if (recentes.length >= LIMITE_HORA) return false;
    recentes.push(agora);
    tx.set(ref, {
      tentativas: recentes,
      atualizadoEm: admin.firestore.FieldValue.serverTimestamp(),
    });
    return true;
  });
}

async function auditar(db, dados) {
  try {
    // Mesmo formato do painel (Admin > Logs); a senha nunca entra aqui.
    await db.collection("admin_audit_log").add({
      adminId: dados.uid,
      adminEmail: dados.email || "",
      action: "minha_senha",
      targetUserId: dados.uid,
      targetUserEmail: dados.email || "",
      details: "Usuário definiu a própria senha (tela Como quer ser chamado).",
      before: {},
      after: { resultado: dados.resultado, tipo: dados.tipo || null, erro: dados.erro || null },
      timestamp: admin.firestore.FieldValue.serverTimestamp(),
    });
  } catch (e) {
    console.warn("[ctDefinirMinhaSenha] auditoria falhou:", e && e.message);
  }
}

exports.ctDefinirMinhaSenha = onCall(
  { region: "us-central1", timeoutSeconds: 30, maxInstances: 10 },
  async (req) => {
    if (!req.auth || !req.auth.uid) {
      throw erro("unauthenticated", "Entre na sua conta para trocar a senha.");
    }
    const uid = req.auth.uid;
    const data = req.data || {};
    const senha = typeof data.senha === "string" ? data.senha : "";

    if (senha.length < MIN) {
      throw erro("invalid-argument", `A senha precisa ter pelo menos ${MIN} caracteres.`);
    }
    if (senha.length > MAX) {
      throw erro("invalid-argument", `A senha pode ter no máximo ${MAX} caracteres.`);
    }

    const db = admin.firestore();
    if (!(await consumirTentativa(db, uid))) {
      await auditar(db, { uid, resultado: "bloqueado_limite" });
      throw erro(
        "resource-exhausted",
        "Muitas tentativas. Aguarde uma hora e tente de novo.",
      );
    }

    let usuario;
    try {
      usuario = await admin.auth().getUser(uid);
    } catch (_) {
      throw erro("not-found", "Conta não encontrada.");
    }
    if (usuario.disabled) {
      throw erro("permission-denied", "Esta conta está desativada.");
    }
    const email = String(usuario.email || "").trim();
    if (!email) {
      await auditar(db, { uid, resultado: "sem_email" });
      throw erro(
        "failed-precondition",
        "Sua conta não tem e-mail cadastrado; não dá para entrar com senha.",
      );
    }

    const tinhaSenha = (usuario.providerData || [])
      .some((p) => p && p.providerId === "password");

    try {
      await admin.auth().updateUser(uid, { password: senha });
    } catch (e) {
      const code = String((e && e.code) || "");
      await auditar(db, { uid, email, resultado: "erro", erro: code || "desconhecido" });
      if (code === "auth/invalid-password") {
        throw erro(
          "invalid-argument",
          "Senha recusada. Use pelo menos 6 caracteres (misture letras e números).",
        );
      }
      console.error("[ctDefinirMinhaSenha] updateUser:", e);
      throw erro("internal", "Não foi possível salvar a senha. Tente novamente.");
    }

    await auditar(db, {
      uid,
      email,
      resultado: "ok",
      tipo: tinhaSenha ? "alterou" : "criou",
    });

    return { ok: true, email, criou: !tinhaSenha };
  },
);
