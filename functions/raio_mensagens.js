"use strict";

/**
 * Caixa de entrada do Raio ⚡ («o Raio avisa o usuário») — 02/12/2026.
 *
 * Mesmo pacote do Controle Total / MoovaUp / Gestão Yahweh:
 *
 *  - `users/{uid}/raio_mensagens/{id}` = {
 *      titulo, corpo: [linhas], cor: "#RRGGBB", emoji, tipo,
 *      criadaEm, lida: false, lidaEm: null,
 *      acao: { rota, rotulo, args } | null,
 *    }
 *    Criação/exclusão SÓ pelo servidor (regra); o dono só marca `lida`/`lidaEm`.
 *
 *  - `users/{uid}/raio_estado/contador` = { naoLidas, ultima: {…} | null }
 *    Mantido SÓ pelo servidor (gatilho `raioMensagensContador`, que recalcula
 *    com `count()` a cada criação/leitura/exclusão — nunca deriva). O app
 *    escuta UM doc (barato) para piscar o botão do Raio e mostrar o cartão
 *    do Início.
 *
 *  - [raioEnviarMensagem] grava a mensagem E cria o aviso em
 *    `users/{uid}/notifications/*` — o gatilho central `pushOnNotificationCreate`
 *    manda o FCM com o ícone padrão. O push leva `type: "raio"` +
 *    `mensagemId` e `url: /#/raio?msg=<id>` (web), e o app abre o chat do Raio
 *    direto na mensagem.
 *
 * Idempotente: o id da mensagem é fixo por evento (`create`) — repetir o
 * mesmo evento não duplica mensagem nem push.
 */

const admin = require("firebase-admin");

const COL = "raio_mensagens";
const ESTADO_COL = "raio_estado";
const ESTADO_DOC = "contador";

let _dbTeste = null;
function db() {
  return _dbTeste || admin.firestore();
}
function FV() {
  return (_dbTeste && _dbTeste.__FV) || admin.firestore.FieldValue;
}

/** Só para o teste simulado (sem rede). */
function _setDbParaTeste(fake) {
  _dbTeste = fake || null;
}

/** Cor da faixa por assunto (padrão visual do Raio em todos os projetos). */
const CORES = {
  verde: "#16A34A",
  vermelho: "#DC2626",
  ambar: "#D97706",
  azul: "#2563EB",
  roxo: "#7C3AED",
};

function corPadrao(tipo) {
  const t = String(tipo || "");
  if (t === "mp_sale" || t === "mp_partner_connected") return CORES.verde;
  if (t === "mp_refund" || t === "mp_split_failed" || t === "mp_partner_connect_failed") return CORES.vermelho;
  if (t === "mp_partner_disconnected" || t === "mp_partner_expiring" || t === "license_renewal") return CORES.ambar;
  return CORES.azul;
}

const RE_EMOJI_INICIO = /^((?:\p{Extended_Pictographic}|\p{Regional_Indicator})(?:️|‍|\p{Extended_Pictographic}|\p{Emoji_Modifier})*)\s*/u;

/** «💰 Nova venda» → { emoji: "💰", texto: "Nova venda" }. */
function separarEmoji(titulo) {
  const s = String(titulo || "").trim();
  const m = s.match(RE_EMOJI_INICIO);
  if (!m) return { emoji: "", texto: s };
  return { emoji: m[1], texto: s.slice(m[0].length).trim() };
}

function linhas(corpo) {
  const arr = Array.isArray(corpo) ? corpo : String(corpo || "").split("\n");
  return arr.map((l) => String(l == null ? "" : l).trim()).filter(Boolean).slice(0, 30).map((l) => l.slice(0, 500));
}

function idSeguro(id) {
  const s = String(id || "").replace(/[/\s]+/g, "_").slice(0, 140);
  return s || "";
}

/** Normaliza a mensagem (sem campos de servidor). Exportada para o teste. */
function montarMensagem(msg) {
  const m = msg || {};
  const sep = separarEmoji(m.titulo);
  const emoji = String(m.emoji || sep.emoji || "⚡").slice(0, 16);
  const titulo = (sep.texto || "Mensagem do Raio").slice(0, 160);
  const tipo = String(m.tipo || "aviso").slice(0, 60);
  const corRaw = String(m.cor || "").trim();
  const cor = /^#[0-9a-fA-F]{6}$/.test(corRaw) ? corRaw.toUpperCase() : corPadrao(tipo);
  let acao = null;
  if (m.acao && typeof m.acao === "object" && m.acao.rota) {
    acao = {
      rota: String(m.acao.rota).slice(0, 80),
      rotulo: String(m.acao.rotulo || "Abrir").slice(0, 60),
    };
    if (m.acao.args && typeof m.acao.args === "object") {
      const args = {};
      for (const [k, v] of Object.entries(m.acao.args)) {
        if (v != null && typeof v !== "object") args[k] = String(v).slice(0, 200);
      }
      acao.args = args;
    }
  }
  // 🌐 Mensagem já montada no idioma da pessoa (ex.: contas vencidas): o app
  // mostra como está, sem passar o texto (com dado do usuário) pelo tradutor.
  const idioma = ["pt", "en", "es"].includes(String(m.idioma || "")) ? String(m.idioma) : null;
  return { titulo, corpo: linhas(m.corpo), cor, emoji, tipo, acao, ...(idioma ? { idioma } : {}) };
}

function jaExiste(e) {
  return e?.code === 6 || e?.code === "already-exists" || /already exists/i.test(String(e?.message || ""));
}

/**
 * Grava a mensagem no Raio e (por padrão) cria o push.
 *
 * @param {string} uid  doc do usuário (`users/{uid}`)
 * @param {object} msg  { id?, titulo, corpo (texto com \n ou lista), cor?, emoji?, tipo, acao? }
 * @param {object} [opts]
 *   - push (true): false = só a mensagem (quem chama já manda o próprio push)
 *   - notificacao: { id?, title?, body?, url?, data? } — sobrepõe o aviso;
 *     `data` entra no payload do push (o `type` vira `tipoOrigem`).
 * @returns {Promise<{criada: boolean, id: string, push: boolean}>}
 */
async function raioEnviarMensagem(uid, msg, opts = {}) {
  const u = String(uid || "").trim();
  if (!u) return { criada: false, id: "", push: false };
  const base = montarMensagem(msg);
  const ref = msg && msg.id
    ? db().doc(`users/${u}/${COL}/${idSeguro(msg.id)}`)
    : db().collection(`users/${u}/${COL}`).doc();
  const id = ref.id;
  try {
    await ref.create({
      ...base,
      criadaEm: FV().serverTimestamp(),
      lida: false,
      lidaEm: null,
    });
  } catch (e) {
    if (jaExiste(e)) return { criada: false, id, push: false };
    throw e;
  }

  if (opts.push === false) return { criada: true, id, push: false };

  const n = opts.notificacao || {};
  const extra = {};
  for (const [k, v] of Object.entries(n.data || {})) {
    if (v != null && typeof v !== "object") extra[k] = String(v);
  }
  if (extra.type && extra.type !== "raio") extra.tipoOrigem = extra.type;
  const titulo = `${base.emoji} ${base.titulo}`.trim();
  const notifId = idSeguro(n.id) || `raio_${id}`;
  let push = false;
  try {
    await db().doc(`users/${u}/notifications/${notifId}`).create({
      title: String(n.title || titulo),
      body: String(n.body != null ? n.body : base.corpo.join("\n")),
      url: String(n.url || `/#/raio?msg=${encodeURIComponent(id)}`),
      createdAt: FV().serverTimestamp(),
      read: false,
      data: {
        channelKind: "financeiro",
        category: "financeiro",
        tipoOrigem: base.tipo,
        ...extra,
        type: "raio",
        mensagemId: id,
      },
    });
    push = true;
  } catch (e) {
    // Aviso já criado antes (evento repetido): a mensagem nova basta.
    if (!jaExiste(e)) console.warn("raioEnviarMensagem push:", String(e?.message || e).slice(0, 160));
  }
  return { criada: true, id, push };
}

/** Prévia curta da mensagem (cartão do Início). */
function previa(d) {
  const corpo = Array.isArray(d.corpo) ? d.corpo : [];
  return String(corpo[0] || "").slice(0, 140);
}

/**
 * Recalcula `users/{uid}/raio_estado/contador` a partir das mensagens (nunca
 * soma/subtrai: `count()` não deriva com gatilho repetido ou fora de ordem).
 */
async function raioRecontar(uid) {
  const col = db().collection(`users/${uid}/${COL}`);
  const naoLidasQ = col.where("lida", "==", false);
  const agg = await naoLidasQ.count().get();
  const naoLidas = Number(agg.data().count || 0);
  let ultima = null;
  if (naoLidas > 0) {
    let doc = null;
    try {
      const s = await naoLidasQ.orderBy("criadaEm", "desc").limit(1).get();
      doc = s.docs[0] || null;
    } catch (_) {
      // Índice (lida, criadaEm) ainda não publicado: pega no máximo 20 e ordena aqui.
      const s = await naoLidasQ.limit(20).get();
      const ms = (x) => (x && typeof x.toMillis === "function" ? x.toMillis() : 0);
      doc = s.docs.sort((a, b) => ms(b.data().criadaEm) - ms(a.data().criadaEm))[0] || null;
    }
    if (doc) {
      const d = doc.data() || {};
      ultima = {
        id: doc.id,
        titulo: String(d.titulo || ""),
        emoji: String(d.emoji || "⚡"),
        cor: String(d.cor || CORES.azul),
        previa: previa(d),
        criadaEm: d.criadaEm || null,
        ...(d.idioma ? { idioma: String(d.idioma) } : {}),
      };
    }
  }
  await db().doc(`users/${uid}/${ESTADO_COL}/${ESTADO_DOC}`).set({
    naoLidas,
    ultima,
    atualizadoEm: FV().serverTimestamp(),
  });
  return { naoLidas, ultima };
}

/** Gatilho: criou, leu (lida mudou) ou apagou → recalcula o contador. */
function criarGatilhoContador(onDocumentWritten) {
  return onDocumentWritten(`users/{uid}/${COL}/{mid}`, async (event) => {
    const antes = event.data?.before?.exists ? event.data.before.data() || {} : null;
    const depois = event.data?.after?.exists ? event.data.after.data() || {} : null;
    if (antes && depois && antes.lida === depois.lida) return null;
    try {
      await raioRecontar(event.params.uid);
    } catch (e) {
      console.warn("raioMensagensContador:", String(e?.message || e).slice(0, 160));
    }
    return null;
  });
}

module.exports = {
  raioEnviarMensagem,
  raioRecontar,
  criarGatilhoContador,
  montarMensagem,
  separarEmoji,
  corPadrao,
  CORES,
  _setDbParaTeste,
};
