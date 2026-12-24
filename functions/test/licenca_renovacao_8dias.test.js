/**
 * Renovação do plano (8 dias, Raio, e-mail com token), pagamento da licença
 * e bloqueio pelo servidor — regras puras + simulações com Firestore falso.
 *
 *   node --test functions/test/
 */
"use strict";

const test = require("node:test");
const assert = require("node:assert/strict");
const P = require("../licenca_renovacao_puro");
const B = require("../licenca_bloqueio_servidor");
const L = require("../link_pagamento_licenca");

// 12:00 em São Paulo (15:00 UTC).
const sp = (a, m, d, h = 12) => new Date(Date.UTC(a, m - 1, d, h + 3, 0, 0));
const fimDoDiaSP = (a, m, d) => new Date(Date.UTC(a, m - 1, d, 23 + 3, 59, 59) - 0);

// ─── Textos que o iPhone vê ────────────────────────────────────────────────

test("cartão do Raio aos 8 dias: texto neutro exato (pt) e nos 3 idiomas sem palavra proibida", () => {
  const venc = fimDoDiaSP(2027, 1, 10);
  const pt = P.mensagemRaioLicenca({ dias: 8, vencimento: venc, idioma: "pt" });
  assert.equal(pt.corpo[0], "Seu plano vence em 8 dias (10/01). Enviamos as informações de renovação para o seu e-mail.");
  assert.equal(pt.acao.rota, "licenca_renovar");
  assert.equal(pt.tipo, "license_renewal");
  for (const idioma of ["pt", "en", "es"]) {
    for (const dias of [8, 7, 5, 3, 1, 0, -1, -3, -4]) {
      const m = P.mensagemRaioLicenca({ dias, vencimento: venc, idioma });
      assert.ok(P.textoSeguroIos(m.titulo), `${idioma} ${dias} titulo: ${m.titulo}`);
      for (const l of m.corpo) assert.ok(P.textoSeguroIos(l), `${idioma} ${dias}: ${l}`);
      const push = P.textoPushLicenca(dias, venc, idioma);
      assert.ok(P.textoSeguroIos(push.titulo), `${idioma} ${dias} push: ${push.titulo}`);
      assert.ok(P.textoSeguroIos(push.corpo), `${idioma} ${dias} push: ${push.corpo}`);
    }
  }
  const en = P.mensagemRaioLicenca({ dias: 8, vencimento: venc, idioma: "en" });
  assert.match(en.corpo[0], /expires in 8 days \(01\/10\)/);
  const es = P.mensagemRaioLicenca({ dias: 8, vencimento: venc, idioma: "es-ES" });
  assert.match(es.corpo[0], /vence en 8 días \(10\/01\)/);
});

test("botões ficam só em acao.args (preços + site), sem token no doc do Raio", () => {
  const m = P.mensagemRaioLicenca({ dias: 8, vencimento: sp(2027, 1, 10), idioma: "pt" });
  assert.equal(m.acao.args.precos, "https://wisdomapp-b9e98.web.app/#/escolha-plano");
  assert.equal(m.acao.args.site, "wisdomapp-b9e98.web.app");
  assert.equal(m.acao.args.url, "");
});

test("detector pega texto de compra", () => {
  for (const t of ["Pague com PIX", "R$ 14,99", "Renove pelo link", "cartão em 6x", "Buy now", "visite o site"]) {
    assert.equal(P.textoSeguroIos(t), false, t);
  }
});

test("e-mail: botão com token, Planos e preços e site oficial nos 3 idiomas", () => {
  const venc = fimDoDiaSP(2027, 1, 10);
  const url = P.montarUrlCheckout(P.SITE_OFICIAL, "x".repeat(43));
  assert.ok(url.startsWith("https://wisdomapp-b9e98.web.app/#/renovar?t="));
  const esperado = { pt: ["Renovar agora", "Planos e preços", "Site oficial"], en: ["Renew now", "Plans and prices", "Official website"], es: ["Renovar ahora", "Planes y precios", "Sitio oficial"] };
  for (const idioma of ["pt", "en", "es"]) {
    const h = P.blocoBotoesEmail({ urlCheckout: url, validadeAte: venc, idioma });
    for (const s of esperado[idioma]) assert.ok(h.includes(s), `${idioma}: ${s}`);
    assert.ok(h.includes(url.replace(/&/g, "&amp;")));
    assert.ok(h.includes("#/escolha-plano"));
  }
  const mail = L.montarEmailLinkManual({ nome: "MARIA FULANO DE TAL", vencimento: venc, agora: sp(2027, 1, 2), urlCheckout: url, validadeAte: venc, idioma: "en" });
  assert.match(mail.subject, /plan renewal/);
  assert.ok(mail.html.includes("Hello, MARIA FULANO DE TAL!"));
  assert.ok(mail.html.includes("01/10/2027"));
});

// ─── Token do link ─────────────────────────────────────────────────────────

test("token: formato, hash, validade até o vencimento, uso único", () => {
  const { token, hash } = P.gerarToken();
  assert.ok(P.tokenBemFormado(token));
  assert.equal(P.hashToken(token), hash);
  assert.notEqual(hash, token);
  assert.equal(P.tokenBemFormado("abc"), false);
  const agora = sp(2027, 1, 2);
  const venc = fimDoDiaSP(2027, 1, 10);
  const v = P.validadeDoToken(venc, agora);
  assert.equal(P.formatarData(v, "pt"), "10/01/2027");
  // vencido: 48 h
  const v2 = P.validadeDoToken(fimDoDiaSP(2026, 12, 30), agora);
  assert.equal(v2.getTime() - agora.getTime(), 48 * 3600 * 1000);
  assert.equal(P.recusaDoToken(null, 0), "nao_encontrado");
  assert.equal(P.recusaDoToken({ uid: "u", usado: true, expiraEmMs: 9e15 }, 0), "ja_usado");
  assert.equal(P.recusaDoToken({ uid: "u", usado: false, expiraEmMs: 1 }, 2), "expirado");
  assert.equal(P.recusaDoToken({ uid: "", usado: false, expiraEmMs: 9 }, 2), "sem_conta");
  assert.equal(P.recusaDoToken({ uid: "u", usado: false, expiraEmMs: 9 }, 2), "");
});

test("chave por plataforma: padrão iPhone sem botão", () => {
  assert.deepEqual(P.lerPlataformas(null), { ios: false, android: true, web: true });
  assert.deepEqual(P.lerPlataformas({ ios: true }), { ios: true, android: true, web: true });
  assert.deepEqual(P.lerPlataformas({ ios: "sim", web: false }), { ios: false, android: true, web: false });
});

// ─── Pagamento ─────────────────────────────────────────────────────────────

test("usuário do pagamento vem do servidor; divergência não aplica", () => {
  assert.deepEqual(P.decidirUidDoPagamento({ metaUid: "a", externalReference: "a" }), { uid: "a", recusa: "" });
  assert.equal(P.decidirUidDoPagamento({ metaUid: "a", externalReference: "b" }).recusa, "divergente");
  assert.equal(P.decidirUidDoPagamento({ metaUid: "a", pendingUid: "b" }).recusa, "divergente");
  assert.equal(P.decidirUidDoPagamento({}).recusa, "sem_usuario");
  assert.equal(P.decidirUidDoPagamento({ externalReference: "c" }).uid, "c");
  assert.equal(P.decidirUidDoPagamento({ metaUid: "a", externalReference: "b", overrideUid: "adm" }).uid, "adm");
});

test("ciclo: sem metadata = mensal; mensal nunca vira anual", () => {
  assert.equal(P.cicloDoPlanCode(""), "monthly");
  assert.equal(P.cicloDoPlanCode(undefined), "monthly");
  assert.equal(P.cicloDoPlanCode("premium_monthly"), "monthly");
  assert.equal(P.cicloDoPlanCode("premium_annual"), "annual");
  // metadata diz anual mas pagou o valor do mensal → proporcional, mensal, alerta
  const r = P.diasPeloValorPago({ ciclo: "annual", pago: 14.99, esperado: 169.9 });
  assert.equal(r.ciclo, "monthly");
  assert.equal(r.divergente, true);
  assert.ok(r.dias < 40, String(r.dias));
  // mensal pago certo → 30
  assert.deepEqual(P.diasPeloValorPago({ ciclo: "monthly", pago: 14.99, esperado: 14.99 }), { dias: 30, ciclo: "monthly", divergente: false });
  // mensal pago A MAIS nunca vira anual
  assert.equal(P.diasPeloValorPago({ ciclo: "monthly", pago: 169.9, esperado: 14.99 }).dias, 30);
});

test("anual em 6x: transaction_amount = preço (juros só no total_paid_amount) → 365", () => {
  const pagamento = { transaction_amount: 169.9, total_paid_amount: 189.42, installments: 6 };
  const r = P.diasPeloValorPago({ ciclo: "annual", pago: pagamento.transaction_amount, esperado: 169.9 });
  assert.deepEqual(r, { dias: 365, ciclo: "annual", divergente: false });
  assert.deepEqual(P.parcelasDoCheckout("premium_annual"), { installments: 6, default_installments: 1 });
  assert.deepEqual(P.parcelasDoCheckout("premium_monthly"), { installments: 1, default_installments: 1 });
  assert.deepEqual(P.parcelasDoCheckout(""), { installments: 1, default_installments: 1 });
});

test("só aprovado libera; pendente/recusado/expirado/estorno não", () => {
  assert.equal(P.pagamentoLibera("approved"), true);
  for (const s of ["pending", "in_process", "rejected", "cancelled", "expired", "refunded", "charged_back", ""]) {
    assert.equal(P.pagamentoLibera(s), false, s);
  }
  for (const s of ["refunded", "charged_back", "cancelled", "in_mediation"]) assert.equal(P.ehEstorno(s), true, s);
  assert.equal(P.ehEstorno("pending"), false);
});

test("prorrogação: em dia conta do vencimento; vencido conta da aprovação; dia do vencimento = em dia", () => {
  const venc = fimDoDiaSP(2027, 1, 10).getTime();
  assert.equal(P.baseDaProrrogacao({ vencimentoAtualMs: venc, aprovadoEmMs: sp(2027, 1, 5).getTime() }), venc);
  assert.equal(P.baseDaProrrogacao({ vencimentoAtualMs: venc, aprovadoEmMs: sp(2027, 1, 10, 20).getTime() }), venc);
  const aprov = sp(2027, 1, 12).getTime();
  assert.equal(P.baseDaProrrogacao({ vencimentoAtualMs: venc, aprovadoEmMs: aprov }), aprov);
  assert.equal(P.baseDaProrrogacao({ vencimentoAtualMs: 0, aprovadoEmMs: aprov }), aprov);
});

// ─── Carência e bloqueio pelo servidor ─────────────────────────────────────

const VENC = fimDoDiaSP(2027, 1, 10);
const pago = (extra = {}) => ({
  plan: "premium",
  planStatus: "active",
  email: "maria.fulano@exemplo.com",
  createdAt: sp(2026, 1, 1),
  licenseExpiresAt: VENC,
  ...extra,
});

test("situação pela hora do servidor (fuso SP): em dia, carência 1/2/3, bloqueada", () => {
  assert.equal(P.situacaoLicenca(VENC, sp(2027, 1, 10, 23)), "ativa");
  assert.equal(P.situacaoLicenca(VENC, sp(2027, 1, 11, 0)), "carencia");
  assert.equal(P.situacaoLicenca(VENC, sp(2027, 1, 12)), "carencia");
  assert.equal(P.situacaoLicenca(VENC, sp(2027, 1, 13, 23)), "carencia");
  assert.equal(P.situacaoLicenca(VENC, sp(2027, 1, 14, 0)), "bloqueada");
});

test("bloqueio: casos do app", () => {
  const casos = [
    ["em dia", pago(), sp(2027, 1, 9), "nada"],
    ["carência dia 1", pago(), sp(2027, 1, 11), "nada"],
    ["carência dia 2", pago(), sp(2027, 1, 12), "nada"],
    ["carência dia 3", pago(), sp(2027, 1, 13), "nada"],
    ["passou", pago(), sp(2027, 1, 14), "bloquear"],
    ["gratuito", pago({ plan: "free" }), sp(2027, 2, 1), "nada"],
    ["convênio", pago({ partnershipId: "assego" }), sp(2027, 2, 1), "nada"],
    ["convênio plano", pago({ plan: "premium_assego" }), sp(2027, 2, 1), "nada"],
    ["liberação manual", pago({ isentoBloqueioServidor: true }), sp(2027, 2, 1), "nada"],
    ["já bloqueado manual", pago({ planStatus: "blocked" }), sp(2027, 2, 1), "nada"],
    ["admin", pago({ role: "admin" }), sp(2027, 2, 1), "nada"],
    ["e-mail do dono", pago({ email: "raihom@gmail.com" }), sp(2027, 2, 1), "nada"],
    ["sub-login", pago({ principalUid: "t1" }), sp(2027, 2, 1), "nada"],
    ["teste novo usuário", pago({ createdAt: sp(2027, 1, 20) }), sp(2027, 2, 1), "nada"],
    ["dados faltando", pago({ licenseExpiresAt: null }), sp(2027, 2, 1), "alertar"],
    ["pagou depois (vencimento futuro)", pago({ licenseExpiresAt: fimDoDiaSP(2027, 2, 9) }), sp(2027, 2, 1), "nada"],
  ];
  for (const [nome, u, agora, acao] of casos) {
    assert.equal(B.decidirBloqueio(u, agora).acao, acao, nome);
  }
  // PIX aguardando confirmação há < 24 h: espera
  assert.equal(B.decidirBloqueio(pago(), sp(2027, 1, 14), { pagamentoPendenteEm: sp(2027, 1, 14, 6) }).acao, "nada");
});

test("freio e modo", () => {
  assert.equal(B.freioAcionado(0, 0), false);
  assert.equal(B.freioAcionado(2, 100), false);
  assert.equal(B.freioAcionado(21, 100), true);
  assert.equal(B.freioAcionado(1, 0), true);
  assert.equal(B.lerModo(null), "ensaio");
  assert.equal(B.lerModo({ modo: "ATIVO" }), "ativo");
  assert.equal(B.lerModo({ modo: "qualquer" }), "ensaio");
});

// ─── Firestore falso para as execuções ────────────────────────────────────

function fakeAdmin(users, { config = null, pendentes = {} } = {}) {
  const store = new Map(); // path -> data
  for (const [uid, d] of Object.entries(users)) store.set(`users/${uid}`, { ...d });
  if (config) store.set("config/licenca_bloqueio_servidor", config);
  for (const [uid, d] of Object.entries(pendentes)) store.set(`users/${uid}/pending_payment/current`, d);
  const DEL = { __del: true };
  const TS = { __ts: true };
  const tsOf = (d) => ({ toDate: () => d, toMillis: () => d.getTime() });
  const aplicar = (path, patch, merge) => {
    const base = merge ? { ...(store.get(path) || {}) } : {};
    for (const [k, v] of Object.entries(patch)) {
      if (v === DEL) delete base[k];
      else base[k] = v === TS ? new Date() : v;
    }
    store.set(path, base);
  };
  const snapOf = (path) => {
    const d = store.get(path);
    return {
      exists: d !== undefined,
      id: path.split("/").pop(),
      data: () => (d === undefined ? undefined : { ...d }),
      get: (k) => (d ? d[k] : undefined),
      ref: docRef(path),
    };
  };
  function docRef(path) {
    return {
      path,
      id: path.split("/").pop(),
      get: async () => snapOf(path),
      set: async (patch, opt) => aplicar(path, patch, !!(opt && opt.merge)),
      update: async (patch) => aplicar(path, patch, true),
      collection: (c) => collRef(`${path}/${c}`),
    };
  }
  const ms = (v) => (v instanceof Date ? v.getTime() : v && v.toMillis ? v.toMillis() : v && v.toDate ? v.toDate().getTime() : NaN);
  function collRef(path, filtros = []) {
    return {
      doc: (id) => docRef(`${path}/${id}`),
      where: (campo, op, valor) => collRef(path, [...filtros, [campo, op, valor]]),
      _docs() {
        const out = [];
        for (const [p] of store) {
          const rest = p.slice(path.length + 1);
          if (!p.startsWith(`${path}/`) || rest.includes("/")) continue;
          const d = store.get(p);
          const ok = filtros.every(([c, op, v]) => {
            const a = ms(d[c]);
            const b = ms(v);
            if (!Number.isFinite(a)) return false;
            return op === "<" ? a < b : op === ">=" ? a >= b : op === "<=" ? a <= b : a > b;
          });
          if (ok) out.push(snapOf(p));
        }
        return out;
      },
      get: async function () {
        const docs = this._docs();
        return { docs, size: docs.length, empty: !docs.length };
      },
      count() {
        const n = this._docs().length;
        return { get: async () => ({ data: () => ({ count: n }) }) };
      },
    };
  }
  const db = {
    doc: (p) => docRef(p),
    collection: (c) => collRef(c),
    runTransaction: async (fn) =>
      fn({
        get: async (ref) => snapOf(ref.path),
        update: (ref, patch) => aplicar(ref.path, patch, true),
        set: (ref, patch, opt) => aplicar(ref.path, patch, !!(opt && opt.merge)),
      }),
  };
  const firestore = () => db;
  firestore.FieldValue = { delete: () => DEL, serverTimestamp: () => TS };
  firestore.Timestamp = { fromDate: (d) => tsOf(d), now: () => tsOf(new Date()) };
  return { admin: { firestore, auth: () => ({ createCustomToken: async (uid) => `ct_${uid}` }) }, store, DEL };
}

const usuariosBase = () => {
  const u = {};
  for (let i = 0; i < 20; i++) u[`ok${i}`] = pago({ licenseExpiresAt: fimDoDiaSP(2027, 3, 1) });
  u.venceu = pago();
  u.gratis = pago({ plan: "free" });
  u.manual = pago({ planStatus: "blocked" });
  return u;
};

test("execução em ENSAIO: lista, não grava no usuário", async () => {
  const f = fakeAdmin(usuariosBase());
  const r = await B.executarBloqueioServidor({ admin: f.admin, agora: sp(2027, 1, 15) });
  assert.equal(r.modo, "ensaio");
  assert.equal(r.candidatos, 1);
  assert.equal(r.bloqueados, 0);
  assert.equal(f.store.get("users/venceu").planStatus, "active");
  assert.deepEqual(f.store.get("licenca_bloqueio_execucoes/2027-01-15").uids, ["venceu"]);
});

test("execução ATIVA: bloqueia só quem passou da carência; manual e grátis intactos", async () => {
  const f = fakeAdmin(usuariosBase(), { config: { modo: "ativo" } });
  // relógio do servidor (a transação refaz a conta com new Date(): use data passada)
  const r = await B.executarBloqueioServidor({ admin: f.admin, agora: sp(2027, 1, 15) });
  assert.equal(r.bloqueados, 1);
  assert.equal(f.store.get("users/venceu").planStatus, "vencido");
  assert.ok(f.store.get("users/venceu").bloqueadoPeloServidorEm);
  assert.equal(f.store.get("users/manual").planStatus, "blocked");
  assert.equal(f.store.get("users/gratis").planStatus, "active");
});

test("freio: mais de 20% dos pagos → nada gravado e alerta ao master", async () => {
  const u = {};
  for (let i = 0; i < 4; i++) u[`v${i}`] = pago();
  u.ok = pago({ licenseExpiresAt: fimDoDiaSP(2027, 3, 1) });
  const f = fakeAdmin(u, { config: { modo: "ativo" } });
  const r = await B.executarBloqueioServidor({ admin: f.admin, agora: sp(2027, 1, 15) });
  assert.equal(r.freio, true);
  assert.equal(f.store.get("users/v0").planStatus, "active");
  assert.ok(f.store.get("alertas_pagamento/bloqueio_freio_2027-01-15"));
});

test("pagou depois → campos de desbloqueio voltam active e apagam o bloqueio", async () => {
  const f = fakeAdmin({ x: pago({ planStatus: "vencido", bloqueadoPeloServidorEm: new Date() }) });
  await f.admin.firestore().doc("users/x").set(
    { ...B.camposDesbloqueio(f.admin.firestore.FieldValue), licenseExpiresAt: fimDoDiaSP(2027, 2, 14) },
    { merge: true },
  );
  const d = f.store.get("users/x");
  assert.equal(d.planStatus, "active");
  assert.equal("bloqueadoPeloServidorEm" in d, false);
  assert.equal(B.decidirBloqueio(d, sp(2027, 1, 20)).acao, "nada");
});

test("link do e-mail: token troca por login UMA vez", async () => {
  const f = fakeAdmin({ u1: pago({ idioma: "es" }) });
  const lp = L.criarLinkPagamento({ admin: f.admin, APP_DOMAIN: P.SITE_OFICIAL, sendEmailHtml: async () => ({ ok: true }) });
  const { url } = await lp.criarLinkComToken({ uid: "u1", vencimento: fimDoDiaSP(2099, 1, 10), agora: new Date() });
  const t = new URL(url.replace("/#/", "/")).searchParams.get("t");
  const r1 = await lp.entrarHandler({ data: { t } });
  assert.deepEqual(r1, { ok: true, token: "ct_u1" });
  const r2 = await lp.entrarHandler({ data: { t } });
  assert.deepEqual(r2, { ok: false, motivo: "ja_usado" });
  assert.equal((await lp.entrarHandler({ data: { t: "x".repeat(43) } })).motivo, "nao_encontrado");
});

test("envio pedido pelo iPhone: 1 por dia, recusa sub-login e convênio", async () => {
  let enviados = 0;
  const raio = [];
  const em3 = new Date(Date.now() + 3 * 86400000);
  const f = fakeAdmin({ u1: pago({ licenseExpiresAt: { toDate: () => em3 } }), sub: pago({ principalUid: "u1" }), conv: pago({ partnershipId: "p" }) });
  const lp = L.criarLinkPagamento({
    admin: f.admin,
    APP_DOMAIN: P.SITE_OFICIAL,
    HttpsError: class extends Error {},
    raioEnviarMensagem: async (uid, msg) => {
      raio.push({ uid, msg });
      return { id: msg.id };
    },
    sendEmailHtml: async (to, subject, html, tipo) => {
      enviados += 1;
      assert.equal(tipo, "licenca"); // política: licença sai sempre
      assert.ok(html.includes("#/renovar?t="));
      return { ok: true };
    },
  });
  const r1 = await lp.enviarHandler({ auth: { uid: "u1", token: {} } });
  assert.equal(r1.email, true);
  const r2 = await lp.enviarHandler({ auth: { uid: "u1", token: {} } });
  assert.equal(r2.jaEnviado, true);
  assert.equal(enviados, 1);
  // Raio e e-mail juntos (24/12/2026): 1 mensagem, neutra e sem o link/token.
  assert.equal(raio.length, 1);
  assert.equal(raio[0].uid, "u1");
  for (const l of [raio[0].msg.titulo, ...raio[0].msg.corpo]) assert.ok(P.textoSeguroIos(l), l);
  assert.ok(!JSON.stringify(raio[0].msg).includes("renovar?t="));
  assert.equal((await lp.enviarHandler({ auth: { uid: "sub", token: {} } })).podeRenovar, false);
  assert.equal((await lp.enviarHandler({ auth: { uid: "conv", token: {} } })).podeRenovar, false);
});

test("todos os avisos de vencimento saem no Raio e no e-mail juntos", () => {
  const src = require("node:fs").readFileSync(require("node:path").join(__dirname, "..", "license_renewal_alerts.js"), "utf8");
  const bloco = src.slice(src.indexOf("const CANAIS_DO_MARCO"), src.indexOf("const HORA_INICIO"));
  const marcos = bloco.match(/^\s+\w+: \[.*\],$/gm);
  assert.equal(marcos.length, 9);
  for (const m of marcos) assert.match(m, /\["push", "email"\]/);
});
