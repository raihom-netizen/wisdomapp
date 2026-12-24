/**
 * Link de renovação do plano enviado PELO SERVIDOR (porte do Gestão YAHWEH
 * `linkPagamentoLicenca.ts`, 18/12/2026).
 *
 * Apple 3.1.1: no iPhone o WisdomApp não mostra preço, botão nem link para
 * pagar. O servidor manda ao usuário, por e-mail (fora do app — permitido),
 * o link do checkout do site `/#/renovar?t=<token>`: token de uso único,
 * ligado à conta, válido até o vencimento. O link entra direto na conta e cai
 * em `/escolha-plano` — o MESMO checkout do Android e da web (planos, preços,
 * PIX e cartão).
 *
 * - `criarLinkComToken` — usado pelo aviso de vencimento (marco de 8 dias e
 *   seguintes) e pela callable abaixo. Só o HASH do token fica gravado em
 *   `link_pagamento_tokens/{hash}` (sem regra = negado ao app).
 * - `ctLinkPagamentoEnviar` — callable (logado): o app do iPhone pede o envio
 *   sozinho ao abrir a tela de renovação. 1 envio por usuário por dia
 *   (transação em `users/{uid}/private/link_pagamento`).
 * - `ctLinkPagamentoEntrar` — pública: troca o token por um custom token
 *   (uso único, transação). Sem token válido, o site pede o login normal.
 */
"use strict";

const P = require("./licenca_renovacao_puro");

const COLECAO_TOKENS = "link_pagamento_tokens";

const TEXTOS_EMAIL_MANUAL = {
  pt: {
    assunto: "🔑 WISDOMAPP — Renovação do seu plano",
    titulo: "Renovação do seu plano",
    ola: "Olá, {0}!",
    venc: "Seu plano vence em {0}.",
    vencido: "Seu plano venceu em {0}.",
    sem: "Aqui estão as informações para renovar ou escolher o seu plano.",
    corpo: "Pelo botão abaixo você renova com PIX ou cartão (anual em até 6x), direto no site oficial do WISDOMAPP — todos os planos e preços estão lá.",
    rodape: "Mensagem automática — não responda este e-mail.",
  },
  en: {
    assunto: "🔑 WISDOMAPP — Your plan renewal",
    titulo: "Your plan renewal",
    ola: "Hello, {0}!",
    venc: "Your plan expires on {0}.",
    vencido: "Your plan expired on {0}.",
    sem: "Here is the information to renew or choose your plan.",
    corpo: "Use the button below to renew with PIX or card (yearly in up to 6 installments), right on the official WISDOMAPP website — all plans and prices are there.",
    rodape: "Automatic message — please do not reply to this email.",
  },
  es: {
    assunto: "🔑 WISDOMAPP — Renovación de su plan",
    titulo: "Renovación de su plan",
    ola: "¡Hola, {0}!",
    venc: "Su plan vence el {0}.",
    vencido: "Su plan venció el {0}.",
    sem: "Aquí está la información para renovar o elegir su plan.",
    corpo: "Con el botón de abajo usted renueva con PIX o tarjeta (anual en hasta 6 cuotas), directamente en el sitio oficial de WISDOMAPP — allí están todos los planes y precios.",
    rodape: "Mensaje automático — no responda este correo.",
  },
};

/** E-mail curto do link (pedido pelo app do iPhone), já no idioma. */
function montarEmailLinkManual({ nome, vencimento, agora, urlCheckout, validadeAte, idioma, base, iconUrl }) {
  const id = P.normalizarIdioma(idioma);
  const T = TEXTOS_EMAIL_MANUAL[id];
  const e = (s) => String(s == null ? "" : s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
  let linhaVenc = T.sem;
  if (vencimento) {
    const data = P.formatarData(vencimento, id);
    linhaVenc = P.diasAteVencimento(vencimento, agora) >= 0 ? P.preencher(T.venc, data) : P.preencher(T.vencido, data);
  }
  const html = `<!DOCTYPE html>
<html lang="${id === "pt" ? "pt-BR" : id}"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1.0"><title>${e(T.titulo)}</title></head>
<body style="margin:0;padding:0;background:#EEF2F8;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Helvetica,Arial,sans-serif;color:#0F172A">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:#EEF2F8;padding:24px 12px"><tr><td align="center">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:560px;background:#FFFFFF;border-radius:20px;overflow:hidden">
  <tr><td style="background:#0B1F4B;background-image:linear-gradient(135deg,#0B1F4B 0%,#122B6B 55%,#2D5BFF 100%);padding:26px 24px;text-align:center">
    ${iconUrl ? `<img src="${e(iconUrl)}" alt="WISDOMAPP" width="60" height="60" style="display:block;margin:0 auto 10px;border-radius:16px;border:2px solid #D4AF37">` : ""}
    <div style="font-size:13px;letter-spacing:2px;font-weight:800;color:#F5C542">WISDOMAPP</div>
    <div style="font-size:22px;font-weight:800;color:#FFFFFF;margin-top:10px">🔑 ${e(T.titulo)}</div>
  </td></tr>
  <tr><td style="padding:20px 24px 6px;font-size:16px;line-height:1.6;color:#1E293B">
    <p style="margin:0 0 10px">${e(P.preencher(T.ola, nome || "WISDOMAPP"))}</p>
    <p style="margin:0 0 10px"><b>${e(linhaVenc)}</b></p>
    <p style="margin:0">${e(T.corpo)}</p>
  </td></tr>
  <tr><td style="padding:14px 24px;text-align:center">${P.blocoBotoesEmail({ urlCheckout, validadeAte, idioma: id, base })}</td></tr>
  <tr><td style="padding:12px 24px 22px;text-align:center;font-size:12px;color:#94A3B8">${e(T.rodape)}</td></tr>
</table></td></tr></table></body></html>`;
  return { subject: T.assunto, html };
}

/** Quem pode receber o link do plano (titular pagante). */
function podeRenovar(d) {
  const role = String(d.role || "").toLowerCase();
  if (role === "admin" || role === "master" || role === "editor_conteudo") return false;
  const plan = String(d.plan || "").trim().toLowerCase();
  if (plan === "delegate" || plan === "premium_assego") return false;
  if (String(d.partnershipId || "").trim()) return false;
  if (String(d.principalUid || d.linkedPrincipalUid || "").trim()) return false;
  return true;
}

/**
 * @param {object} deps { admin, HttpsError, sendEmailHtml, APP_DOMAIN, APP_ICON_URL }
 */
function criarLinkPagamento(deps) {
  const { admin } = deps;
  const db = () => admin.firestore();

  /** Grava o token (só o hash) e devolve { url, validadeAte }. */
  async function criarLinkComToken({ uid, vencimento, agora, motivo }) {
    const now = agora || new Date();
    const { token, hash } = P.gerarToken();
    const validadeAte = P.validadeDoToken(vencimento || null, now);
    await db().collection(COLECAO_TOKENS).doc(hash).set({
      uid: String(uid),
      motivo: String(motivo || "manual").slice(0, 30),
      criadoEm: admin.firestore.FieldValue.serverTimestamp(),
      expiraEm: admin.firestore.Timestamp.fromDate(validadeAte),
      usadoEm: null,
    });
    return { url: P.montarUrlCheckout(deps.APP_DOMAIN, token), validadeAte };
  }

  /** Callable: o app (iPhone) pede o envio do link por e-mail. */
  async function enviarHandler(req) {
    if (!req.auth || !req.auth.uid) throw new deps.HttpsError("unauthenticated", "Login obrigatório.");
    const uid = req.auth.uid;
    const userRef = db().doc(`users/${uid}`);
    const snap = await userRef.get();
    const d = snap.exists ? snap.data() || {} : {};
    if (!podeRenovar(d)) return { ok: false, podeRenovar: false };
    const email = String(d.email || req.auth.token?.email || "").trim();
    if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) return { ok: false, podeRenovar: true, semEmail: true };

    const agora = new Date();
    const hoje = agora.toLocaleDateString("en-CA", { timeZone: "America/Sao_Paulo" });
    const estadoRef = userRef.collection("private").doc("link_pagamento");
    const reservou = await db().runTransaction(async (tx) => {
      const st = await tx.get(estadoRef);
      if (st.exists && String((st.data() || {}).dia || "") === hoje && (st.data() || {}).email === true) return false;
      tx.set(estadoRef, { dia: hoje, status: "enviando", reservadoEm: admin.firestore.FieldValue.serverTimestamp() }, { merge: true });
      return true;
    });
    if (!reservou) return { ok: true, podeRenovar: true, jaEnviado: true, email: true };

    const venc = d.licenseExpiresAt && d.licenseExpiresAt.toDate ? d.licenseExpiresAt.toDate() : null;
    const { url, validadeAte } = await criarLinkComToken({ uid, vencimento: venc, agora, motivo: "app_ios" });
    const mail = montarEmailLinkManual({
      nome: String(d.name || "").trim(),
      vencimento: venc,
      agora,
      urlCheckout: url,
      validadeAte,
      idioma: d.idioma,
      base: deps.APP_DOMAIN,
      iconUrl: deps.APP_ICON_URL,
    });
    let ok = false;
    try {
      // Licença/pagamento sai SEMPRE (email_politica.js). Sem idioma: o e-mail já
      // sai montado no idioma certo (não passa pelo tradutor).
      const r = await deps.sendEmailHtml(email, mail.subject, mail.html, "licenca");
      ok = !!(r && r.ok);
    } catch (e) {
      console.warn("[ctLinkPagamentoEnviar]", uid, (e && e.message) || e);
    }
    // Raio ⚡ e e-mail chegam juntos (dono, 24/12/2026). Texto NEUTRO (Apple
    // 3.1.1); os botões de pagar só aparecem no Android e na web.
    if (ok && venc && P.diasAteVencimento(venc, agora) <= 8) {
      try {
        const enviar = deps.raioEnviarMensagem || require("./raio_mensagens").raioEnviarMensagem;
        const msg = P.mensagemRaioLicenca({
          dias: P.diasAteVencimento(venc, agora),
          vencimento: venc,
          idioma: d.idioma,
          base: deps.APP_DOMAIN,
        });
        await enviar(uid, { id: `link_renovacao_${hoje}`, ...msg }, { push: false });
      } catch (e) {
        console.warn("[ctLinkPagamentoEnviar] raio", uid, (e && e.message) || e);
      }
    }
    await estadoRef.set(
      { status: ok ? "enviado" : "falhou", email: ok, enviadoEm: admin.firestore.FieldValue.serverTimestamp(), ...(ok ? {} : { dia: "" }) },
      { merge: true },
    );
    return { ok, podeRenovar: true, email: ok, jaEnviado: false };
  }

  /** Callable pública: token → custom token (uso único). */
  async function entrarHandler(req) {
    const t = req.data && req.data.t;
    if (!P.tokenBemFormado(t)) return { ok: false, motivo: "invalido" };
    const ref = db().collection(COLECAO_TOKENS).doc(P.hashToken(t));
    const agoraMs = Date.now();
    const r = await db().runTransaction(async (tx) => {
      const s = await tx.get(ref);
      if (!s.exists) return { motivo: "nao_encontrado" };
      const d = s.data() || {};
      const estado = {
        uid: d.uid,
        usado: !!d.usadoEm,
        expiraEmMs: d.expiraEm && d.expiraEm.toMillis ? d.expiraEm.toMillis() : 0,
      };
      const recusa = P.recusaDoToken(estado, agoraMs);
      if (recusa) return { motivo: recusa };
      tx.update(ref, { usadoEm: admin.firestore.FieldValue.serverTimestamp() });
      return { motivo: "", uid: String(d.uid) };
    });
    if (r.motivo) return { ok: false, motivo: r.motivo };
    try {
      const token = await admin.auth().createCustomToken(r.uid, { via: "link_renovacao" });
      return { ok: true, token };
    } catch (e) {
      console.warn("[ctLinkPagamentoEntrar] createCustomToken:", (e && e.message) || e);
      return { ok: false, motivo: "sem_token" };
    }
  }

  return { criarLinkComToken, enviarHandler, entrarHandler };
}

module.exports = { criarLinkPagamento, montarEmailLinkManual, podeRenovar, COLECAO_TOKENS };
