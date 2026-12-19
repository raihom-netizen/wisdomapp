/**
 * Renovação do plano e pagamento da licença — regras PURAS (sem Firebase),
 * para teste. Porte do Gestão YAHWEH (`licencaRenovacaoPuro.ts`,
 * `pagamentoLicencaPuro.ts`, `linkPagamentoPuro.ts`), adaptado ao WisdomApp
 * (licença POR USUÁRIO, não por igreja).
 *
 * Dono (18/12/2026):
 *  - aos 8 dias do vencimento o Raio ⚡ avisa (pisca + push); os demais
 *    avisos continuam;
 *  - iPhone (Apple 3.1.1 — o WisdomApp é de pessoa física, sem a exceção
 *    3.1.3(c)): o texto que o iPhone vê é NEUTRO — sem preço, link, site,
 *    «pagar», «comprar», PIX ou cartão. Os botões «Renovar agora», «💎
 *    Consulte nossos preços» e o site oficial vão em `acao.args` e o app só
 *    os mostra onde `config/pagamento_externo` libera (Android/web);
 *  - e-mail (fora do app): link do checkout com token de uso único, ligado à
 *    conta, válido até o vencimento;
 *  - pagamento: o usuário vem do servidor; mensal nunca vira anual; anual em
 *    até 6x (juros do cartão por conta do cliente), mensal 1x; idempotência
 *    pelo id do pagamento; +30/+365 a partir do vencimento (em dia) ou da
 *    aprovação (vencido); carência de 3 dias e depois bloqueio.
 */
"use strict";

const crypto = require("crypto");

/** `UserProfile.licenseGracePeriodDays` no app. */
const CARENCIA_DIAS = 3;
/** Marco em que o Raio manda o cartão de renovação. */
const MARCO_RAIO_DIAS = 8;
/** Site oficial do WisdomApp (o mesmo `APP_DOMAIN` das functions). */
const SITE_OFICIAL = "https://wisdomapp-b9e98.web.app";
/** Fuso de todas as datas de licença. */
const FUSO = "America/Sao_Paulo";

// ─── Idiomas ────────────────────────────────────────────────────────────────

/** `users/{uid}.idioma` → pt | en | es (qualquer outro = pt). */
function normalizarIdioma(v) {
  const s = String(v == null ? "" : v).trim().toLowerCase();
  if (s.startsWith("en")) return "en";
  if (s.startsWith("es")) return "es";
  return "pt";
}

/** Troca {0}, {1}… pelos valores. */
function preencher(modelo, ...v) {
  return String(modelo).replace(/\{(\d+)\}/g, (_, i) => String(v[Number(i)] == null ? "" : v[Number(i)]));
}

/** dd/mm/aaaa (pt, es) ou mm/dd/yyyy (en), no fuso de São Paulo. `curta` = sem ano. */
function formatarData(d, idioma, curta = false) {
  const p = new Intl.DateTimeFormat("en-CA", {
    timeZone: FUSO,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).formatToParts(d);
  const g = (t) => (p.find((x) => x.type === t) || {}).value || "";
  const a = g("year");
  const m = g("month");
  const dia = g("day");
  if (idioma === "en") return curta ? `${m}/${dia}` : `${m}/${dia}/${a}`;
  return curta ? `${dia}/${m}` : `${dia}/${m}/${a}`;
}

/** Número do dia civil em São Paulo (para diferença exata em dias). */
function diaCivilSP(d) {
  const p = new Intl.DateTimeFormat("en-CA", { timeZone: FUSO, year: "numeric", month: "2-digit", day: "2-digit" })
    .formatToParts(d);
  const g = (t) => Number((p.find((x) => x.type === t) || {}).value || 0);
  return Math.round(Date.UTC(g("year"), g("month") - 1, g("day")) / 86400000);
}

/** Dias do dia de hoje até o dia do vencimento (SP). Negativo = vencido. */
function diasAteVencimento(vencimento, agora) {
  return diaCivilSP(vencimento) - diaCivilSP(agora);
}

/**
 * Situação da licença pela HORA DO SERVIDOR (fuso de SP):
 * ativa (até o dia do vencimento) · carencia (3 dias depois) · bloqueada.
 */
function situacaoLicenca(vencimento, agora) {
  if (!vencimento) return "ativa";
  const d = diasAteVencimento(vencimento, agora);
  if (d >= 0) return "ativa";
  if (d >= -CARENCIA_DIAS) return "carencia";
  return "bloqueada";
}

// ─── Textos do Raio / push (o iPhone vê — NEUTROS) ─────────────────────────

/** Palavras que não podem ir no texto visto no iPhone (Apple 3.1.1). */
const PALAVRAS_PROIBIDAS_IOS = [
  "r$", "preço", "preco", "price", "precio", "link", "enlace", "pagar", "pague", "pay", "comprar", "compra",
  "buy", "purchase", "assin", "subscribe", "pix", "cartão", "cartao", "card", "tarjeta", "mercado pago",
  "http", "www", ".com", ".app", "site", "sitio", "website", "6x", "parcel",
];

function textoSeguroIos(texto) {
  const t = String(texto || "").toLowerCase();
  return !PALAVRAS_PROIBIDAS_IOS.some((p) => t.includes(p));
}

const TEXTOS_CARTAO = {
  pt: {
    titulo: "Renovação do plano",
    subtitulo: "Vencimento: {0}",
    mensagem: "Seu plano vence em {0} dias ({1}). Enviamos as informações de renovação para o seu e-mail.",
    mensagem1: "Seu plano vence amanhã ({0}). Enviamos as informações de renovação para o seu e-mail.",
    mensagem0: "Seu plano vence hoje ({0}). Enviamos as informações de renovação para o seu e-mail.",
    carencia: "Seu plano venceu em {0}. Você está no período de carência: o acesso fica liberado por mais {1} dia(s). Enviamos as informações de renovação para o seu e-mail.",
    bloqueio: "Seu plano venceu em {0} e a carência de 3 dias terminou: o acesso está bloqueado. Enviamos as informações de renovação para o seu e-mail.",
  },
  en: {
    titulo: "Plan renewal",
    subtitulo: "Expiration: {0}",
    mensagem: "Your plan expires in {0} days ({1}). We sent the renewal information to your email.",
    mensagem1: "Your plan expires tomorrow ({0}). We sent the renewal information to your email.",
    mensagem0: "Your plan expires today ({0}). We sent the renewal information to your email.",
    carencia: "Your plan expired on {0}. You are in the grace period: access stays open for {1} more day(s). We sent the renewal information to your email.",
    bloqueio: "Your plan expired on {0} and the 3-day grace period is over: access is blocked. We sent the renewal information to your email.",
  },
  es: {
    titulo: "Renovación del plan",
    subtitulo: "Vencimiento: {0}",
    mensagem: "Su plan vence en {0} días ({1}). Enviamos la información de renovación a su correo.",
    mensagem1: "Su plan vence mañana ({0}). Enviamos la información de renovación a su correo.",
    mensagem0: "Su plan vence hoy ({0}). Enviamos la información de renovación a su correo.",
    carencia: "Su plan venció el {0}. Está en el período de gracia: el acceso sigue liberado por {1} día(s) más. Enviamos la información de renovación a su correo.",
    bloqueio: "Su plan venció el {0} y terminó el período de gracia de 3 días: el acceso está bloqueado. Enviamos la información de renovación a su correo.",
  },
};

/** Mensagem neutra do cartão/push para `dias` até o vencimento. */
function mensagemNeutra(dias, vencimento, idioma) {
  const T = TEXTOS_CARTAO[normalizarIdioma(idioma)];
  const curta = formatarData(vencimento, normalizarIdioma(idioma), true);
  if (dias > 1) return preencher(T.mensagem, dias, curta);
  if (dias === 1) return preencher(T.mensagem1, curta);
  if (dias === 0) return preencher(T.mensagem0, curta);
  const restam = CARENCIA_DIAS + 1 + dias; // -1 → 3, -3 → 1
  if (restam > 0) return preencher(T.carencia, curta, restam);
  return preencher(T.bloqueio, curta);
}

/** URL da página de planos e preços do site (Android/web). */
function urlPrecos(base = SITE_OFICIAL) {
  return `${String(base || SITE_OFICIAL).trim().replace(/\/+$/, "")}/#/escolha-plano`;
}

function siteSemProtocolo(base = SITE_OFICIAL) {
  return String(base || SITE_OFICIAL).trim().replace(/^https?:\/\//, "").replace(/\/+$/, "");
}

/**
 * Mensagem do Raio (`raio_mensagens`) do aviso de renovação.
 * `titulo` e `corpo` = o que o iPhone mostra (neutros). Os botões vão em
 * `acao` (rota `licenca_renovar`) e o app só os mostra onde a chave libera.
 */
function mensagemRaioLicenca({ dias, vencimento, idioma, urlCheckout, base }) {
  const id = normalizarIdioma(idioma);
  const T = TEXTOS_CARTAO[id];
  return {
    titulo: `🔑 ${T.titulo}`,
    emoji: "🔑",
    cor: "#D97706",
    tipo: "license_renewal",
    corpo: [mensagemNeutra(dias, vencimento, id)],
    acao: {
      rota: "licenca_renovar",
      rotulo: "Renovar agora",
      args: {
        idioma: id,
        dias: String(dias),
        vencimento: formatarData(vencimento, id),
        subtitulo: preencher(T.subtitulo, formatarData(vencimento, id)),
        url: String(urlCheckout || ""),
        precos: urlPrecos(base),
        site: siteSemProtocolo(base),
      },
    },
  };
}

const TEXTOS_PUSH = {
  pt: {
    tN: "🔑 Seu plano vence em {0} dias",
    t1: "⚠️ Seu plano vence amanhã",
    t0: "🚨 Seu plano vence hoje",
    tV: "🔔 Plano vencido — período de carência",
    tU: "⚠️ Último dia da carência",
    tB: "🔒 Acesso bloqueado — plano vencido",
  },
  en: {
    tN: "🔑 Your plan expires in {0} days",
    t1: "⚠️ Your plan expires tomorrow",
    t0: "🚨 Your plan expires today",
    tV: "🔔 Plan expired — grace period",
    tU: "⚠️ Last day of the grace period",
    tB: "🔒 Access blocked — plan expired",
  },
  es: {
    tN: "🔑 Su plan vence en {0} días",
    t1: "⚠️ Su plan vence mañana",
    t0: "🚨 Su plan vence hoy",
    tV: "🔔 Plan vencido — período de gracia",
    tU: "⚠️ Último día del período de gracia",
    tB: "🔒 Acceso bloqueado — plan vencido",
  },
};

/** Push e sino: NEUTROS (o push chega também no iPhone). */
function textoPushLicenca(dias, vencimento, idioma) {
  const id = normalizarIdioma(idioma);
  const T = TEXTOS_PUSH[id];
  let titulo;
  if (dias > 1) titulo = preencher(T.tN, dias);
  else if (dias === 1) titulo = T.t1;
  else if (dias === 0) titulo = T.t0;
  else if (dias === -CARENCIA_DIAS) titulo = T.tU;
  else if (dias > -CARENCIA_DIAS) titulo = T.tV;
  else titulo = T.tB;
  return { titulo, corpo: mensagemNeutra(dias, vencimento, id) };
}

// ─── E-mail (fora do app: pode ter preço, link e site) ──────────────────────

const TEXTOS_EMAIL = {
  pt: {
    cta: "🔄 Renovar agora",
    precos: "💎 Planos e preços",
    site: "🌐 Site oficial",
    validade: "O botão «Renovar agora» já abre a sua conta no checkout (o mesmo do app Android e do site: planos, PIX e cartão — anual em até 6x). Vale uma vez só, até {0}. Depois disso, é só entrar com o seu login.",
    semToken: "Entre com o seu login no site para renovar.",
    naoCompartilhe: "Não compartilhe este link: ele dá acesso à sua conta.",
  },
  en: {
    cta: "🔄 Renew now",
    precos: "💎 Plans and prices",
    site: "🌐 Official website",
    validade: "The «Renew now» button opens your account straight in the checkout (the same as the Android app and the website: plans, PIX and card — yearly in up to 6 installments). It works only once, until {0}. After that, just sign in with your login.",
    semToken: "Sign in on the website to renew.",
    naoCompartilhe: "Do not share this link: it gives access to your account.",
  },
  es: {
    cta: "🔄 Renovar ahora",
    precos: "💎 Planes y precios",
    site: "🌐 Sitio oficial",
    validade: "El botón «Renovar ahora» ya abre su cuenta en el checkout (el mismo de la app Android y del sitio: planes, PIX y tarjeta — anual en hasta 6 cuotas). Vale una sola vez, hasta el {0}. Después, solo inicie sesión con su usuario.",
    semToken: "Inicie sesión en el sitio para renovar.",
    naoCompartilhe: "No comparta este enlace: da acceso a su cuenta.",
  },
};

function esc(s) {
  return String(s == null ? "" : s)
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
}

/**
 * Bloco HTML dos botões do e-mail de renovação, já no idioma (não passa pelo
 * tradutor de regex: é gerado direto em pt/en/es).
 */
function blocoBotoesEmail({ urlCheckout, validadeAte, idioma, base }) {
  const id = normalizarIdioma(idioma);
  const T = TEXTOS_EMAIL[id];
  const site = String(base || SITE_OFICIAL).replace(/\/+$/, "");
  const nota = urlCheckout && validadeAte
    ? preencher(T.validade, formatarData(validadeAte, id))
    : T.semToken;
  const alvo = urlCheckout || urlPrecos(site);
  return `
    <a href="${esc(alvo)}" style="display:block;background:#16A34A;background-image:linear-gradient(135deg,#15803D,#22C55E);color:#FFFFFF;text-decoration:none;font-weight:800;font-size:17px;padding:16px 18px;border-radius:14px;border-bottom:3px solid #D4AF37">${esc(T.cta)}</a>
    <a href="${esc(urlPrecos(site))}" style="display:block;margin-top:10px;background:#FFF8E1;color:#0A2540;text-decoration:none;font-weight:800;font-size:15px;padding:13px 18px;border-radius:14px;border:1px solid #D4AF37">${esc(T.precos)}</a>
    <a href="${esc(site)}" style="display:block;margin-top:10px;color:#2D5BFF;text-decoration:none;font-weight:700;font-size:14px;padding:6px">${esc(T.site)}: ${esc(siteSemProtocolo(site))}</a>
    <div style="margin-top:8px;font-size:12.5px;color:#475569;text-align:center;line-height:1.5">${esc(nota)}<br>${esc(T.naoCompartilhe)}</div>`;
}

// ─── Token do link do e-mail (uso único, ligado à conta) ────────────────────

/** Token aleatório (vai só no link) e o hash (o que fica gravado). */
function gerarToken() {
  const token = crypto.randomBytes(32).toString("base64url");
  return { token, hash: hashToken(token) };
}

function hashToken(token) {
  return crypto.createHash("sha256").update(String(token || "")).digest("hex");
}

function tokenBemFormado(token) {
  return typeof token === "string" && /^[A-Za-z0-9_-]{40,60}$/.test(token);
}

/**
 * Validade do link: até o fim do dia do vencimento (SP). Se o plano já venceu
 * (carência/bloqueio), 48 h. Nunca menos de 24 h.
 */
function validadeDoToken(vencimento, agora) {
  const min = agora.getTime() + 24 * 3600 * 1000;
  if (vencimento && diasAteVencimento(vencimento, agora) >= 0) {
    // fim do dia do vencimento em SP (UTC-3, sem horário de verão)
    const dia = diaCivilSP(vencimento);
    const fimDia = dia * 86400000 + 86400000 - 1 + 3 * 3600 * 1000;
    return new Date(Math.max(fimDia, min));
  }
  return new Date(agora.getTime() + 48 * 3600 * 1000);
}

/** Motivo de recusa do token, ou "" se vale. */
function recusaDoToken(t, agoraMs) {
  if (!t) return "nao_encontrado";
  if (t.usado) return "ja_usado";
  if (!(t.expiraEmMs > agoraMs)) return "expirado";
  if (!String(t.uid || "").trim()) return "sem_conta";
  return "";
}

/** URL do checkout com token: `/#/renovar?t=…` (entra e cai em /escolha-plano). */
function montarUrlCheckout(base, token) {
  const root = String(base || SITE_OFICIAL).trim().replace(/\/+$/, "");
  const q = new URLSearchParams({ t: token, utm_source: "email_renovacao" });
  return `${root}/#/renovar?${q.toString()}`;
}

/** Chave por plataforma `config/pagamento_externo` (padrão: iPhone sem botão). */
const PLATAFORMAS_PADRAO = Object.freeze({ ios: false, android: true, web: true });
function lerPlataformas(doc) {
  const d = doc || {};
  const b = (k) => (typeof d[k] === "boolean" ? d[k] : PLATAFORMAS_PADRAO[k]);
  return { ios: b("ios"), android: b("android"), web: b("web") };
}

// ─── Pagamento da licença ───────────────────────────────────────────────────

function num(v) {
  const n = Number(v);
  return Number.isFinite(n) ? n : 0;
}

/**
 * Qual usuário recebe o pagamento. O servidor grava o MESMO uid em
 * `metadata.uid` e `external_reference` ao criar a cobrança; divergência
 * (ou uid de pending_payment diferente) = não aplica e registra.
 */
function decidirUidDoPagamento({ metaUid, externalReference, pendingUid, overrideUid } = {}) {
  const o = String(overrideUid || "").trim();
  if (o) return { uid: o, recusa: "" }; // só admin (sync por e-mail / ID)
  const m = String(metaUid || "").trim();
  const e = String(externalReference || "").trim();
  const p = String(pendingUid || "").trim();
  if (m && e && m !== e) return { uid: "", recusa: "divergente" };
  const t = m || e;
  if (t && p && t !== p) return { uid: "", recusa: "divergente" };
  const final = t || p;
  if (!final) return { uid: "", recusa: "sem_usuario" };
  return { uid: final, recusa: "" };
}

/** Ciclo pelo planCode gravado PELO SERVIDOR na cobrança. Sem planCode = mensal. */
function cicloDoPlanCode(planCode) {
  const p = String(planCode || "").trim().toLowerCase();
  if (!p) return "monthly";
  if (p.includes("monthly") || p.includes("mensal")) return "monthly";
  return p.includes("annual") || p.includes("anual") || p.includes("yearly") ? "annual" : "monthly";
}

/** Tolerância de centavos na conferência do valor pago. */
const TOLERANCIA_VALOR = 0.10;

/**
 * Dias que o pagamento compra. Usa `transaction_amount` (preço cobrado),
 * NUNCA `total_paid_amount` (que soma os juros do parcelamento, por conta do
 * cliente).
 * - pagou o esperado (± centavos) → ciclo cheio (30/365);
 * - pagou menos → só os dias proporcionais, ciclo vira mensal se < 365,
 *   `divergente` (alerta ao master);
 * - sem valor esperado conhecido → ciclo cheio do planCode.
 */
function diasPeloValorPago({ ciclo, pago, esperado, tolerancia }) {
  const c = ciclo === "annual" ? "annual" : "monthly";
  const diasCiclo = c === "annual" ? 365 : 30;
  const p = num(pago);
  const e = num(esperado);
  const tol = tolerancia == null ? TOLERANCIA_VALOR : tolerancia;
  if (!(e > 0)) return { dias: diasCiclo, ciclo: c, divergente: false };
  if (p + tol >= e) return { dias: diasCiclo, ciclo: c, divergente: false };
  const dias = Math.max(0, Math.floor((diasCiclo * Math.max(0, p)) / e));
  return { dias, ciclo: dias >= 365 ? "annual" : "monthly", divergente: true };
}

/**
 * Parcelas do Checkout Pro: anual até 6x (juros do cartão por conta do
 * cliente — taxa do Mercado Pago), mensal 1x. Default 1 (o cliente escolhe).
 */
function parcelasDoCheckout(planCode) {
  if (cicloDoPlanCode(planCode) !== "annual") return { installments: 1, default_installments: 1 };
  return { installments: 6, default_installments: 1 };
}

/** Só pagamento APROVADO mexe na licença (pendente/recusado/expirado/estorno não). */
function pagamentoLibera(status) {
  return String(status || "").toLowerCase() === "approved";
}

/** Status que DESFAZ um pagamento aprovado (registrar e alertar o master). */
function ehEstorno(status) {
  const s = String(status || "").toLowerCase();
  return s === "refunded" || s === "charged_back" || s === "cancelled" || s === "in_mediation";
}

/**
 * Base da prorrogação: vencimento atual se ainda em dia (no dia do
 * vencimento conta como em dia), senão a aprovação. Devolve ms da base.
 */
function baseDaProrrogacao({ vencimentoAtualMs, aprovadoEmMs }) {
  const v = num(vencimentoAtualMs);
  const a = num(aprovadoEmMs) || Date.now();
  if (v > 0 && diasAteVencimento(new Date(v), new Date(a)) >= 0) return v;
  return a;
}

module.exports = {
  CARENCIA_DIAS,
  MARCO_RAIO_DIAS,
  SITE_OFICIAL,
  PALAVRAS_PROIBIDAS_IOS,
  TEXTOS_CARTAO,
  TEXTOS_EMAIL,
  PLATAFORMAS_PADRAO,
  TOLERANCIA_VALOR,
  normalizarIdioma,
  preencher,
  formatarData,
  diaCivilSP,
  diasAteVencimento,
  situacaoLicenca,
  textoSeguroIos,
  mensagemNeutra,
  mensagemRaioLicenca,
  textoPushLicenca,
  blocoBotoesEmail,
  urlPrecos,
  siteSemProtocolo,
  gerarToken,
  hashToken,
  tokenBemFormado,
  validadeDoToken,
  recusaDoToken,
  montarUrlCheckout,
  lerPlataformas,
  decidirUidDoPagamento,
  cicloDoPlanCode,
  diasPeloValorPago,
  parcelasDoCheckout,
  pagamentoLibera,
  ehEstorno,
  baseDaProrrogacao,
};
