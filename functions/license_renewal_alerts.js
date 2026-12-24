/**
 * Avisos de VENCIMENTO DA LICENÇA / ASSINATURA — push (+ aviso no app) e e-mail.
 * Porte do Controle Total (`license_renewal_alerts.js`), com a marca WISDOMAPP
 * e sem o canal Telegram (o WisdomApp não tem bot).
 *
 * Roda dentro de `mpLicenseReminderScheduled` (index.js), de hora em hora das
 * 9h às 20h (Brasília). Cada marco sai UMA vez por canal:
 *
 *   d8       → 8 dias antes: mensagem do Raio ⚡ (pisca + push) + e-mail com o
 *              link do checkout (token de uso único, válido até o vencimento)
 *   d7       → 7 dias antes (só e-mail — mantém o aviso que já existia)
 *   d5/d3/d1 → 5, 3 e 1 dia antes
 *   d0       → no dia do vencimento («vence HOJE»)
 *   venceu   → dia seguinte (carência: bloqueio em 3 dias)
 *   ultimo   → último dia da carência (amanhã bloqueia)
 *   bloqueio → dia do bloqueio
 *
 * Carência = 3 dias (app `UserProfile.licenseGracePeriodDays`): vence no dia D
 * → usa até D+3 → bloqueado em D+4 (só consegue pagar).
 *
 * Apple 3.1.1 (18/12/2026): push e Raio com texto NEUTRO (o iPhone vê) —
 * ver `licenca_renovacao_puro.js`. Preço, link e site só no e-mail e nos
 * botões que o app mostra no Android/web.
 *
 * Push: grava um doc em `users/{uid}/notifications` — o gatilho
 * `pushOnNotificationCreate` já envia o FCM para todos os aparelhos (respeita
 * `pushEnabled`) e o doc fica de registro do aviso.
 *
 * Controle de repetição em `users/{uid}.licenseReminders` (só o servidor grava):
 *   { "<licenseExpiresAt em ms>": { push: ["d5"], email: ["d5"] } }
 * A chave é o vencimento: renovou → vencimento muda → marcos zeram (o mapa é
 * regravado só com a chave atual, então não cresce).
 *
 * Nunca lança: cada usuário e cada canal falham isolados.
 */

"use strict";

const P = require("./licenca_renovacao_puro");

const MARCOS = {
  8: "d8",
  7: "d7",
  5: "d5",
  3: "d3",
  1: "d1",
  0: "d0",
  [-1]: "venceu",
  [-3]: "ultimo",
  [-4]: "bloqueio",
};

/** Raio ⚡ (push) e e-mail saem SEMPRE juntos, na mesma rodada (dono, 24/12/2026). */
const CANAIS_DO_MARCO = {
  // 8 dias (dono, 18/12/2026): mensagem do Raio ⚡ (pisca + push) + e-mail com o link do checkout.
  d8: ["push", "email"],
  d7: ["push", "email"],
  d5: ["push", "email"],
  d3: ["push", "email"],
  d1: ["push", "email"],
  d0: ["push", "email"],
  venceu: ["push", "email"],
  ultimo: ["push", "email"],
  bloqueio: ["push", "email"],
};

const HORA_INICIO = 9;
const HORA_FIM = 20;

/** Donos (master) — nunca recebem cobrança (espelho de `AdminMasterConfig`). */
const EMAILS_MASTER = new Set(["raihom@gmail.com", "isabelle.krdoso@gmail.com"]);

/** Pagamento feito há menos disto = ainda em processamento: não cobra. */
const PAGAMENTO_EM_PROCESSAMENTO_MS = 24 * 60 * 60 * 1000;

/** Formas de pagamento do WisdomApp (planos_page.dart): PIX ou cartão até 6x. */
const FORMAS_PAGAMENTO = "PIX ou cartão em até 6x";

/**
 * O usuário já mandou o pagamento e está esperando o Mercado Pago confirmar?
 * O PIX grava `users/{uid}/pending_payment/current` ao ser gerado. Enquanto
 * ele estiver lá e for recente, o aviso fica calado.
 */
async function pagamentoEmProcessamento(db, uid, agora) {
  try {
    const snap = await db.doc(`users/${uid}/pending_payment/current`).get();
    if (!snap.exists) return false;
    const d = snap.data() || {};
    const criado = d.createdAt && d.createdAt.toDate ? d.createdAt.toDate() : null;
    if (!criado) return true;
    return agora.getTime() - criado.getTime() < PAGAMENTO_EM_PROCESSAMENTO_MS;
  } catch (_) {
    return false;
  }
}

function planoNormalizado(plan) {
  return String(plan || "").trim().toLowerCase();
}

/** No app e no e-mail todo plano pago aparece como «Premium» (sem nome de convênio). */
function nomeDoPlano(plan) {
  const p = planoNormalizado(plan);
  if (!p || p === "trial" || p === "teste") return "Período de teste";
  return "Premium";
}

function brl(v) {
  const n = Number(v) || 0;
  return n.toLocaleString("pt-BR", { style: "currency", currency: "BRL" });
}

function esc(s) {
  return String(s == null ? "" : s)
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
}

/** Dia civil em Brasília → número de dias desde a época (para diferença exata). */
function diaBrasilia(deps, d) {
  const p = deps.getDatePartsBrasilia(d);
  return {
    num: Math.round(Date.UTC(p.year, p.month, p.day) / 86400000),
    dd: String(p.day).padStart(2, "0"),
    mm: String(p.month + 1).padStart(2, "0"),
    yyyy: p.year,
    hora: p.hour,
  };
}

/** Textos de cada marco (push e e-mail usam a mesma base). */
function textosDoMarco(marco, { nome, dataVenc, diasBloqueio }) {
  switch (marco) {
    case "d7":
      return {
        emoji: "📅",
        titulo: "Seu plano vence em 7 dias",
        pushTitulo: "Plano vence em 7 dias",
        pushCorpo: `Seu plano ${nome} vence em ${dataVenc}. Renove pelo app — ${FORMAS_PAGAMENTO}.`,
        destaque: "Vence em 7 dias",
        frase: `Seu plano <b>${esc(nome)}</b> vence em <b>7 dias</b>, no dia <b>${dataVenc}</b>.`,
        cor: "#2D5BFF",
      };
    case "d8":
    case "d5":
    case "d3": {
      const n = marco === "d8" ? 8 : marco === "d5" ? 5 : 3;
      return {
        emoji: "⏳",
        titulo: `Seu plano vence em ${n} dias`,
        pushTitulo: `⏳ Plano vence em ${n} dias`,
        pushCorpo: `Seu plano ${nome} vence em ${dataVenc}. Renove agora — ${FORMAS_PAGAMENTO}.`,
        destaque: `Vence em ${n} dias`,
        frase: `Seu plano <b>${esc(nome)}</b> vence em <b>${n} dias</b>, no dia <b>${dataVenc}</b>.`,
        cor: n >= 5 ? "#2D5BFF" : "#F59E0B",
      };
    }
    case "d1":
      return {
        emoji: "⚠️",
        titulo: "Seu plano vence AMANHÃ",
        pushTitulo: "⚠️ Seu plano vence amanhã",
        pushCorpo: `Plano ${nome} vence em ${dataVenc}. Renove agora — ${FORMAS_PAGAMENTO}.`,
        destaque: "Vence amanhã",
        frase: `Seu plano <b>${esc(nome)}</b> vence <b>amanhã</b> (${dataVenc}).`,
        cor: "#F97316",
      };
    case "d0":
      return {
        emoji: "🚨",
        titulo: "Seu plano vence HOJE",
        pushTitulo: "🚨 Seu plano vence HOJE",
        pushCorpo: `Renove agora para não perder o acesso — ${FORMAS_PAGAMENTO}.`,
        destaque: "Vence HOJE",
        frase: `Seu plano <b>${esc(nome)}</b> vence <b>hoje</b> (${dataVenc}).`,
        cor: "#DC2626",
      };
    case "venceu":
      return {
        emoji: "❌",
        titulo: "Seu plano venceu",
        pushTitulo: "❌ Seu plano venceu",
        pushCorpo: `Em ${diasBloqueio} dias o WISDOMAPP será bloqueado. Renove agora para não perder o acesso.`,
        destaque: `Venceu — bloqueio em ${diasBloqueio} dias`,
        frase: `Seu plano venceu. Em <b>${diasBloqueio} dias</b> o sistema será bloqueado. Renove agora para não perder o acesso.`,
        cor: "#DC2626",
      };
    case "ultimo":
      return {
        emoji: "⚠️",
        titulo: "Último dia antes do bloqueio",
        pushTitulo: "⚠️ Amanhã o WISDOMAPP será bloqueado",
        pushCorpo: `Hoje é o último dia da carência. Renove agora — ${FORMAS_PAGAMENTO}.`,
        destaque: "Venceu — bloqueio amanhã",
        frase: "Hoje é o <b>último dia</b> da carência. <b>Amanhã</b> o sistema será bloqueado. Renove agora para não perder o acesso.",
        cor: "#B91C1C",
      };
    case "bloqueio":
    default:
      return {
        emoji: "🔒",
        titulo: "Seu acesso foi bloqueado",
        pushTitulo: "🔒 Acesso bloqueado",
        pushCorpo: `A carência terminou. Renove agora para liberar o WISDOMAPP — ${FORMAS_PAGAMENTO}.`,
        destaque: "Bloqueado",
        frase: "Seu plano venceu e a carência de 3 dias terminou, por isso o acesso foi <b>bloqueado</b>. Renove agora para liberar tudo de novo — a liberação é na hora.",
        cor: "#7F1D1D",
      };
  }
}

function linhaPrecos(precos) {
  if (!precos) return "";
  const partes = [];
  if (Number(precos.premium_monthly) > 0) partes.push(`${brl(precos.premium_monthly)}/mês`);
  if (Number(precos.premium_annual) > 0) partes.push(`${brl(precos.premium_annual)}/ano`);
  return partes.join(" · ");
}

// ── E-mail ──────────────────────────────────────────────────────────────────

function montarEmail({ nomeUsuario, nome, dataVenc, t, precos, iconUrl, siteUrl, marco, botoesHtml }) {
  const faixaDias = marco === "bloqueio" ? "🔒 Sistema bloqueado" : `${t.emoji} ${esc(t.destaque)}`;
  const linhaPreco = precos
    ? `<tr><td style="padding:10px 0;border-top:1px solid #E2E8F0;font-size:14px;color:#475569">💰 Valor do plano</td>
       <td style="padding:10px 0;border-top:1px solid #E2E8F0;font-size:14px;color:#0F172A;font-weight:700;text-align:right">${esc(precos)}</td></tr>`
    : "";
  const siteTxt = String(siteUrl || "").replace(/^https?:\/\//, "");
  return `<!DOCTYPE html>
<html lang="pt-BR"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1.0">
<meta name="color-scheme" content="light">
<title>${esc(t.titulo)}</title></head>
<body style="margin:0;padding:0;background:#EEF2F8;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Helvetica,Arial,sans-serif;color:#0F172A">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:#EEF2F8;padding:24px 12px">
<tr><td align="center">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:560px;background:#FFFFFF;border-radius:20px;overflow:hidden;box-shadow:0 8px 28px rgba(11,31,75,.14)">
  <tr><td style="background:linear-gradient(135deg,#0B1F4B 0%,#122B6B 55%,#2D5BFF 100%);background-color:#0B1F4B;padding:28px 24px;text-align:center">
    <img src="${esc(iconUrl)}" alt="WISDOMAPP" width="64" height="64" style="display:block;margin:0 auto 10px;border-radius:16px;border:2px solid #D4AF37">
    <div style="font-size:13px;letter-spacing:2px;font-weight:800;color:#F5C542">WISDOMAPP</div>
    <div style="font-size:11px;color:rgba(255,255,255,.72);margin-top:2px">Sabedoria financeira baseada nos princípios bíblicos</div>
    <div style="font-size:22px;line-height:1.3;font-weight:800;color:#FFFFFF;margin-top:12px">${t.emoji} ${esc(t.titulo)}</div>
  </td></tr>
  <tr><td style="padding:0 24px">
    <div style="margin:-14px auto 0;display:inline-block;background:${t.cor};color:#FFFFFF;font-weight:800;font-size:14px;padding:8px 16px;border-radius:999px">${faixaDias}</div>
  </td></tr>
  <tr><td style="padding:20px 24px 4px;font-size:16px;line-height:1.6;color:#1E293B">
    <p style="margin:0 0 12px">Olá, <b>${esc(nomeUsuario)}</b>!</p>
    <p style="margin:0 0 4px">${t.frase}</p>
  </td></tr>
  <tr><td style="padding:12px 24px">
    <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:#F8FAFC;border:1px solid #E2E8F0;border-left:4px solid #D4AF37;border-radius:14px;padding:6px 16px">
      <tr><td style="padding:10px 0;font-size:14px;color:#475569">💎 Plano atual</td>
          <td style="padding:10px 0;font-size:14px;color:#0F172A;font-weight:700;text-align:right">${esc(nome)}</td></tr>
      <tr><td style="padding:10px 0;border-top:1px solid #E2E8F0;font-size:14px;color:#475569">📅 Vencimento</td>
          <td style="padding:10px 0;border-top:1px solid #E2E8F0;font-size:14px;color:#0F172A;font-weight:700;text-align:right">${esc(dataVenc)}</td></tr>
      <tr><td style="padding:10px 0;border-top:1px solid #E2E8F0;font-size:14px;color:#475569">⏱️ Situação</td>
          <td style="padding:10px 0;border-top:1px solid #E2E8F0;font-size:14px;color:${t.cor};font-weight:800;text-align:right">${esc(t.destaque)}</td></tr>
      ${linhaPreco}
    </table>
  </td></tr>
  <tr><td style="padding:8px 24px 4px;text-align:center">
    ${botoesHtml}
  </td></tr>
  <tr><td style="padding:16px 24px 8px">
    <div style="background:#FEF3C7;border-left:4px solid #F59E0B;border-radius:10px;padding:12px 14px;font-size:13px;line-height:1.5;color:#78350F">
      ⚠️ <b>Bloqueio:</b> depois do vencimento há 3 dias de carência. Passado esse prazo, o sistema fica bloqueado até a renovação.
    </div>
  </td></tr>
  <tr><td style="padding:16px 24px 24px;text-align:center;font-size:12px;color:#94A3B8">
    © WISDOMAPP — Sabedoria financeira baseada nos princípios bíblicos.<br>
    <a href="${esc(siteUrl)}" style="color:#2D5BFF;text-decoration:none;font-weight:700">${esc(siteTxt)}</a><br>
    Você recebeu este aviso porque seu plano está perto do vencimento.
  </td></tr>
</table>
</td></tr></table>
</body></html>`;
}

// ── Execução ────────────────────────────────────────────────────────────────

/**
 * @param {object} deps  helpers do index.js:
 *   admin, getDatePartsBrasilia, startOfDayBrasilia, endOfDayBrasilia,
 *   loadPrices, sendEmailHtml(to, subject, html), APP_DOMAIN, APP_ICON_URL
 */
async function runLicenseRenewalAlerts(deps) {
  const { admin } = deps;
  let _link = null;
  const linkPagamento = () =>
    _link || (_link = require("./link_pagamento_licenca").criarLinkPagamento(deps));
  const db = admin.firestore();
  const agora = new Date();
  const hoje = diaBrasilia(deps, agora);
  if (hoje.hora < HORA_INICIO || hoje.hora > HORA_FIM) return { push: 0, email: 0 };

  const inicio = new Date(deps.startOfDayBrasilia(agora).getTime() - 4 * 86400000);
  const fim = new Date(deps.endOfDayBrasilia(agora).getTime() + 8 * 86400000);

  const snap = await db
    .collection("users")
    .where("licenseExpiresAt", ">=", admin.firestore.Timestamp.fromDate(inicio))
    .where("licenseExpiresAt", "<=", admin.firestore.Timestamp.fromDate(fim))
    .get();

  let precos = null;
  const cont = { push: 0, email: 0 };

  for (const doc of snap.docs) {
    try {
      const d = doc.data() || {};
      const uid = doc.id;
      const role = String(d.role || "").toLowerCase();
      if (role === "admin" || role === "master" || role === "editor_conteudo") continue;
      const email = String(d.email || "").trim();
      if (EMAILS_MASTER.has(email.toLowerCase())) continue;
      const plan = planoNormalizado(d.plan);
      if (plan === "free") continue; // grátis: não tem o que renovar
      if (plan === "delegate") continue; // sub-login segue o titular
      // Convênio (ASSEGO / parceria): quem paga é a associação — sem cobrança nem bloqueio (dono, 29/11/2026).
      if (String(d.plan || "").trim().toLowerCase() === "premium_assego") continue;
      if (String(d.partnershipId || "").trim()) continue;
      const status = String(d.planStatus || "active").trim().toLowerCase();
      // Bloqueado PELO SERVIDOR (carência terminou) ainda recebe o aviso do
      // bloqueio; outro status (bloqueio manual, cancelado) não recebe nada.
      const bloqueioServidor = status === "vencido" && !!d.bloqueadoPeloServidorEm;
      if (status && status !== "active" && status !== "ativo" && !bloqueioServidor) continue;
      // Sub-login: o titular recebe (e o push do titular já toca no sub-login).
      if (String(d.principalUid || d.linkedPrincipalUid || "").trim()) continue;

      const exp = d.licenseExpiresAt && d.licenseExpiresAt.toDate ? d.licenseExpiresAt.toDate() : null;
      if (!exp) continue;
      const venc = diaBrasilia(deps, exp);
      const diff = venc.num - hoje.num;
      const marco = MARCOS[diff];
      if (!marco) continue;

      const chave = String(exp.getTime());
      const antigo = (d.licenseReminders && d.licenseReminders[chave]) || {};
      const estado = {
        push: Array.isArray(antigo.push) ? [...antigo.push] : [],
        email: Array.isArray(antigo.email) ? [...antigo.email] : [],
      };
      const pendentes = CANAIS_DO_MARCO[marco].filter((c) => !estado[c].includes(marco));
      if (!pendentes.length) continue;

      // Pagou e está esperando a confirmação: nenhum aviso sai agora.
      if (await pagamentoEmProcessamento(db, uid, agora)) continue;

      if (!precos) {
        try {
          precos = await deps.loadPrices();
        } catch (_) {
          precos = {};
        }
      }

      const nome = nomeDoPlano(plan);
      const dataVenc = `${venc.dd}/${venc.mm}/${venc.yyyy}`;
      const diasBloqueio = Math.max(0, 4 + diff);
      const t = textosDoMarco(marco, { nome, dataVenc, diasBloqueio });
      const precoTxt = linhaPrecos(precos);
      const idioma = P.normalizarIdioma(d.idioma);

      const marcar = async (canal) => {
        estado[canal].push(marco);
        await doc.ref.update({ licenseReminders: { [chave]: estado } });
      };

      // PUSH + mensagem do Raio ⚡ (pisca). Apple 3.1.1: o texto é NEUTRO —
      // chega também no iPhone (sem preço, link, site, «pagar», PIX ou
      // cartão). Os botões «Renovar agora» / «💎 Consulte nossos preços» /
      // site oficial vão em `acao.args`; o app só os mostra onde a chave
      // `config/pagamento_externo` libera (Android/web).
      if (pendentes.includes("push")) {
        try {
          const push = P.textoPushLicenca(diff, exp, idioma);
          let mensagemId = "";
          try {
            const { raioEnviarMensagem } = require("./raio_mensagens");
            const msg = P.mensagemRaioLicenca({ dias: diff, vencimento: exp, idioma, base: deps.APP_DOMAIN });
            const r = await raioEnviarMensagem(uid, { id: `license_${chave}_${marco}`, ...msg }, { push: false });
            mensagemId = r.id || "";
          } catch (e) {
            console.warn(`[licenseRenewal] raio ${uid}:`, (e && e.message) || e);
          }
          await doc.ref.collection("notifications").doc(`license_${chave}_${marco}`).set({
            title: push.titulo,
            body: push.corpo,
            // O toque abre o chat do Raio já no cartão (nunca a tela de planos direto).
            url: mensagemId ? `${deps.APP_DOMAIN}/#/raio?msg=${encodeURIComponent(mensagemId)}` : deps.APP_DOMAIN,
            idioma,
            createdAt: admin.firestore.FieldValue.serverTimestamp(),
            data: {
              type: "license_renewal",
              ...(mensagemId ? { mensagemId } : {}),
              route: "/raio",
              marco,
              plan: plan || "premium",
              expiresAt: exp.toISOString(),
              channelKind: "financeiro",
              category: "financeiro",
            },
          });
          cont.push += 1;
        } catch (e) {
          console.warn(`[licenseRenewal] push ${uid}:`, (e && e.message) || e);
        }
        await marcar("push");
      }

      // E-MAIL (fora do app — pode ter preço, link e site): botão «Renovar
      // agora» com token de uso único ligado à conta (válido até o
      // vencimento), «Planos e preços» e o site oficial.
      if (pendentes.includes("email")) {
        if (email && /^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) {
          try {
            let urlCheckout = "";
            let validadeAte = null;
            try {
              const link = await linkPagamento().criarLinkComToken({ uid, vencimento: exp, agora, motivo: marco });
              urlCheckout = link.url;
              validadeAte = link.validadeAte;
            } catch (e) {
              console.warn(`[licenseRenewal] token ${uid}:`, (e && e.message) || e);
            }
            const html = montarEmail({
              nomeUsuario: String(d.name || "").trim() || "Usuário",
              nome,
              dataVenc,
              t,
              precos: precoTxt,
              iconUrl: deps.APP_ICON_URL,
              siteUrl: deps.APP_DOMAIN,
              marco,
              botoesHtml: P.blocoBotoesEmail({ urlCheckout, validadeAte, idioma, base: deps.APP_DOMAIN }),
            });
            const res = await deps.sendEmailHtml(email, `${t.emoji} WISDOMAPP — ${t.titulo}`, html, d.idioma);
            if (res && res.ok) cont.email += 1;
          } catch (e) {
            console.warn(`[licenseRenewal] e-mail ${uid}:`, (e && e.message) || e);
          }
        }
        await marcar("email");
      }
    } catch (e) {
      console.warn(`[licenseRenewal] usuário ${doc.id}:`, (e && e.message) || e);
    }
  }

  if (cont.push || cont.email) {
    console.log(`[licenseRenewal] push=${cont.push} e-mail=${cont.email} (candidatos=${snap.size})`);
  }
  return cont;
}

module.exports = {
  runLicenseRenewalAlerts,
  // exportados para teste
  textosDoMarco,
  montarEmail,
  nomeDoPlano,
  linhaPrecos,
  MARCOS,
};
