/**
 * `wisdomCursosAcessos` — painel de ACESSOS dos Cursos (29/11/2026, pedido do
 * dono). Aba «Acessos» dentro do próprio módulo Cursos, visível só para:
 *   - os donos (raihom@ / isabelle.krdoso@, e-mail VERIFICADO no token);
 *   - o editor de conteúdo (`users/{uid}.role == 'editor_conteudo'` — o
 *     Johnathan Tarley, criador dos cursos).
 *
 * As regras NÃO deixam o editor ler `course_stats` nem dados de outros
 * usuários; por isso a leitura agregada é feita aqui (Admin SDK) e devolve só
 * o necessário: por curso (visualizações, reproduções, curtidas, tempo e
 * série por dia) e por usuário (nome, e-mail — mascarado para quem não é
 * dono —, progresso por aula, tempo assistido e último acesso).
 *
 * Fontes (o que o app já grava):
 *   - `course_stats/{courseId}` → viewCount, playCount, likeCount, daily,
 *     watchSeconds, dailyWatchSeconds (tempo: gravado desde 29/11/2026);
 *   - `course_stats/{courseId}/viewers/{uid}` → name, liked, watchCount,
 *     lastWatchedAt, watchSeconds;
 *   - `users/{uid}/course_progress/{courseId}` → lessons {key:{p,d,done}},
 *     lastOpenedMs, liked.
 * O cálculo do progresso (aulas do curso) fica no app, com a mesma regra da
 * vitrine (`CourseLessons`), para os números baterem com o que o aluno vê.
 *
 * Parâmetros: { dias?: number (0 = tudo; padrão 30), forcar?: boolean }.
 * A base («tudo») é cacheada (memória 3 min + doc gzip 5 min) — ver abaixo.
 * Somente leitura; tetos de leitura evitam custo sem limite.
 */

const { onCall, HttpsError } = require("firebase-functions/v2/https");
const admin = require("firebase-admin");
const { isMasterToken } = require("./admin_auth");

const REGIAO = "us-central1";
const DIA = 86400000;
const LIMITE_PROGRESSO = 20000;
const LIMITE_VIEWERS = 20000;
const LIMITE_USUARIOS = 3000;

function ms(v) {
  if (!v) return 0;
  if (typeof v.toMillis === "function") return v.toMillis();
  if (v instanceof Date) return v.getTime();
  const n = Number(v);
  return Number.isFinite(n) ? n : 0;
}

function num(v) {
  const n = Number(v);
  return Number.isFinite(n) ? n : 0;
}

function mascararEmail(email) {
  const e = (email || "").toString().trim();
  const at = e.indexOf("@");
  if (at <= 0) return "";
  const user = e.slice(0, at);
  const dom = e.slice(at);
  const vis = user.slice(0, Math.min(2, user.length));
  return `${vis}${"*".repeat(Math.max(3, user.length - vis.length))}${dom}`;
}

/** Mapa {dia: n} só com os dias a partir de [desdeDia] (yyyy-MM-dd). */
function mapaDiario(raw, desdeDia, legado) {
  const out = {};
  if (raw && typeof raw === "object") {
    for (const [k, v] of Object.entries(raw)) {
      if (desdeDia && k < desdeDia) continue;
      out[k] = (out[k] || 0) + num(v);
    }
  }
  // Legado (até 02/10/2026): campos literais «daily.<dia>».
  if (legado && typeof legado === "object") {
    for (const [k, v] of Object.entries(legado)) {
      if (!k.startsWith("daily.")) continue;
      const dia = k.slice("daily.".length);
      if (!dia || (desdeDia && dia < desdeDia)) continue;
      out[dia] = (out[dia] || 0) + num(v);
    }
  }
  return out;
}

function diaBrasilia(t) {
  // UTC-3 fixo (Brasil sem horário de verão desde 2019).
  const d = new Date(t - 3 * 3600000);
  return d.toISOString().slice(0, 10);
}

async function exigirGestorCursos(req) {
  const uid = req.auth && req.auth.uid;
  if (!uid) throw new HttpsError("unauthenticated", "Entre na sua conta.");
  if (isMasterToken(req.auth.token)) return { uid, master: true };
  const snap = await admin.firestore().doc(`users/${uid}`).get();
  const role = ((snap.data() || {}).role || "").toString().trim().toLowerCase();
  if (role === "editor_conteudo") return { uid, master: false };
  throw new HttpsError(
    "permission-denied",
    "Painel de acessos dos cursos: só o editor de conteúdo e os donos.",
  );
}

// ── Cache (29/11/2026 — painel lento) ──────────────────────────────────────
// A leitura pesada (course_stats + todos os viewers + todo o course_progress
// + perfis) NÃO depende do período: o período só recorta. Por isso a base é
// montada UMA vez («tudo») e cada pedido só filtra. Duas camadas:
//   1. memória da instância (TTL curto) + promessa em voo partilhada;
//   2. doc `admin_cache/cursos_acessos_tudo` (gzip, só Admin SDK — as regras
//      não casam `admin_cache`, logo negam ao cliente) para instância fria.
// `forcar: true` (botão «Atualizar») ignora as duas.
const zlib = require("zlib");

const TTL_MEMORIA_MS = 3 * 60 * 1000;
const TTL_DOC_MS = 5 * 60 * 1000;
const DOC_CACHE = "admin_cache/cursos_acessos_tudo";
const TETO_DOC_BYTES = 900 * 1024;

let memoBase = null; // { at, base }
let baseEmVoo = null;

async function lerBaseDoDoc(db) {
  try {
    const s = await db.doc(DOC_CACHE).get();
    if (!s.exists) return null;
    const d = s.data() || {};
    const at = num(d.geradoEm);
    if (!at || Date.now() - at > TTL_DOC_MS || !d.gz) return null;
    const buf = Buffer.isBuffer(d.gz)
      ? d.gz
      : Buffer.from(typeof d.gz.toUint8Array === "function" ? d.gz.toUint8Array() : d.gz);
    return JSON.parse(zlib.gunzipSync(buf).toString("utf8"));
  } catch (e) {
    console.warn("wisdomCursosAcessos: cache doc ilegível", e && e.message);
    return null;
  }
}

async function gravarBaseNoDoc(db, base) {
  try {
    const gz = zlib.gzipSync(Buffer.from(JSON.stringify(base), "utf8"));
    if (gz.length > TETO_DOC_BYTES) {
      await db.doc(DOC_CACHE).delete().catch(() => {});
      return;
    }
    await db.doc(DOC_CACHE).set({ geradoEm: base.geradoEm, bytes: gz.length, gz });
  } catch (e) {
    console.warn("wisdomCursosAcessos: cache doc não gravou", e && e.message);
  }
}

/** Base completa («tudo»), e-mails crus (mascarados só na saída). */
async function montarBase(db) {
  const t0 = Date.now();
  const [statsSnap, viewersSnap, progSnap] = await Promise.all([
    db.collection("course_stats").get(),
    db
      .collectionGroup("viewers")
      .select("name", "liked", "watchCount", "lastWatchedAt", "watchSeconds",
        "positionSeconds", "durationSeconds")
      .limit(LIMITE_VIEWERS)
      .get(),
    db
      .collectionGroup("course_progress")
      .select("lessons", "lastOpenedMs", "liked")
      .limit(LIMITE_PROGRESSO)
      .get(),
  ]);
  const tLeitura = Date.now() - t0;

  // ── Por curso (séries diárias completas; o período recorta na saída) ──
  // `course_stats` fica sem `select`: o legado guarda «daily.<dia>» como
  // campos literais com ponto, que um select não alcança (são poucos docs).
  const cursos = {};
  for (const doc of statsSnap.docs) {
    const d = doc.data() || {};
    cursos[doc.id] = {
      titulo: (d.title || "").toString(),
      tipo: (d.type || "curso").toString(),
      viewCount: num(d.viewCount),
      playCount: num(d.playCount),
      likeCount: num(d.likeCount),
      watchSeconds: Math.round(num(d.watchSeconds)),
      daily: mapaDiario(d.daily, "", d),
      dailyWatch: mapaDiario(d.dailyWatchSeconds, "", null),
      ultimaAtividadeMs: ms(d.lastActivityAt),
    };
  }

  // ── Por usuário ──
  const usuarios = new Map();
  const pegar = (uid) => {
    let u = usuarios.get(uid);
    if (!u) {
      u = { uid, nome: "", email: "", cursos: {}, ultimoAcessoMs: 0, watchSeconds: 0 };
      usuarios.set(uid, u);
    }
    return u;
  };
  const cursoDe = (u, cid) => {
    let c = u.cursos[cid];
    if (!c) {
      c = { lessons: {}, lastOpenedMs: 0, liked: false, watchSeconds: 0, watchCount: 0, lastWatchedMs: 0 };
      u.cursos[cid] = c;
    }
    return c;
  };

  for (const doc of viewersSnap.docs) {
    // Só os viewers de course_stats (o nome «viewers» pode existir em outro lugar).
    const statsRef = doc.ref.parent.parent;
    if (!statsRef || statsRef.parent.id !== "course_stats") continue;
    const d = doc.data() || {};
    const u = pegar(doc.id);
    if (!u.nome && d.name) u.nome = d.name.toString();
    const c = cursoDe(u, statsRef.id);
    c.liked = c.liked || d.liked === true;
    c.watchCount = num(d.watchCount);
    c.watchSeconds = Math.round(num(d.watchSeconds));
    c.lastWatchedMs = ms(d.lastWatchedAt);
    if (c.watchSeconds <= 0 && num(d.durationSeconds) > 0) {
      // Antes de 29/11/2026 não havia tempo: usa a posição como estimativa.
      c.posicaoEstimadaSeg = Math.round(num(d.positionSeconds));
    }
  }

  for (const doc of progSnap.docs) {
    const userRef = doc.ref.parent.parent;
    if (!userRef || userRef.parent.id !== "users") continue;
    const d = doc.data() || {};
    const u = pegar(userRef.id);
    const c = cursoDe(u, doc.id);
    const lessons = {};
    if (d.lessons && typeof d.lessons === "object") {
      for (const [k, v] of Object.entries(d.lessons)) {
        if (!v || typeof v !== "object") continue;
        lessons[k] = { p: Math.round(num(v.p)), d: Math.round(num(v.d)), done: v.done === true };
      }
    }
    c.lessons = lessons;
    c.lastOpenedMs = num(d.lastOpenedMs);
    c.liked = c.liked || d.liked === true;
  }

  let lista = [];
  for (const u of usuarios.values()) {
    let ultimo = 0;
    let tempo = 0;
    for (const c of Object.values(u.cursos)) {
      ultimo = Math.max(ultimo, c.lastOpenedMs || 0, c.lastWatchedMs || 0);
      tempo += c.watchSeconds || 0;
    }
    u.ultimoAcessoMs = ultimo;
    u.watchSeconds = tempo;
    if (ultimo <= 0 && Object.keys(u.cursos).length === 0) continue;
    lista.push(u);
  }
  lista.sort((a, b) => b.ultimoAcessoMs - a.ultimoAcessoMs);
  // Os N mais recentes: qualquer período é um PREFIXO desta lista, então
  // cortar aqui dá o mesmo resultado que cortar depois de filtrar.
  const cortou = lista.length > LIMITE_USUARIOS;
  if (cortou) lista = lista.slice(0, LIMITE_USUARIOS);

  // Perfis (nome/e-mail) em lotes PARALELOS (antes: um lote após o outro).
  const t1 = Date.now();
  const lotes = [];
  for (let i = 0; i < lista.length; i += 300) {
    const parte = lista.slice(i, i + 300).map((u) => db.doc(`users/${u.uid}`));
    if (parte.length) {
      lotes.push(db.getAll(...parte, { fieldMask: ["name", "displayName", "email"] }));
    }
  }
  for (const snaps of await Promise.all(lotes)) {
    for (const s of snaps) {
      const u = usuarios.get(s.id);
      if (!u || !s.exists) continue;
      const d = s.data() || {};
      const nome = (d.name || d.displayName || "").toString().trim();
      if (nome) u.nome = nome;
      u.email = (d.email || "").toString().trim();
    }
  }
  const tPerfis = Date.now() - t1;

  // Medição no log (Cloud Logging): quanto leu e quanto demorou.
  console.log("wisdomCursosAcessos: base", JSON.stringify({
    stats: statsSnap.size,
    viewers: viewersSnap.size,
    progresso: progSnap.size,
    usuarios: lista.length,
    lotesPerfis: lotes.length,
    msLeitura: tLeitura,
    msPerfis: tPerfis,
    msTotal: Date.now() - t0,
  }));

  return {
    geradoEm: Date.now(),
    parcial:
      viewersSnap.size >= LIMITE_VIEWERS ||
      progSnap.size >= LIMITE_PROGRESSO ||
      cortou,
    cursos,
    usuarios: lista,
  };
}

async function obterBase(db, forcar) {
  if (!forcar && memoBase && Date.now() - memoBase.at < TTL_MEMORIA_MS) {
    return { base: memoBase.base, origem: "memoria" };
  }
  // Pedidos simultâneos (ex.: troca rápida de período) partilham a leitura.
  if (baseEmVoo) return { base: await baseEmVoo, origem: "em-voo" };
  let origem = "servidor";
  const voo = (async () => {
    if (!forcar) {
      const doDoc = await lerBaseDoDoc(db);
      if (doDoc) {
        origem = "doc-cache";
        memoBase = { at: Date.now(), base: doDoc };
        return doDoc;
      }
    }
    const base = await montarBase(db);
    memoBase = { at: Date.now(), base };
    await gravarBaseNoDoc(db, base);
    return base;
  })();
  baseEmVoo = voo;
  try {
    return { base: await voo, origem };
  } finally {
    if (baseEmVoo === voo) baseEmVoo = null;
  }
}

function recortarDiario(mapa, desdeDia) {
  if (!desdeDia) return mapa || {};
  const out = {};
  for (const [k, v] of Object.entries(mapa || {})) {
    if (k >= desdeDia) out[k] = v;
  }
  return out;
}

exports.wisdomCursosAcessos = onCall(
  { region: REGIAO, timeoutSeconds: 120, memory: "512MiB", cors: true },
  async (req) => {
    const quem = await exigirGestorCursos(req);
    const db = admin.firestore();

    // App novo pede `dias: 0` (tudo) uma vez e recorta 7/30/90/365 local;
    // app antigo segue mandando o período — recortado aqui, da mesma base.
    const diasRaw = req.data && req.data.dias;
    let dias = diasRaw === undefined || diasRaw === null ? 30 : Math.round(num(diasRaw));
    if (!(dias >= 0)) dias = 30;
    if (dias > 3650) dias = 3650;
    const forcar = !!(req.data && req.data.forcar === true);
    const agora = Date.now();
    const desdeMs = dias > 0 ? agora - dias * DIA : 0;
    const desdeDia = dias > 0 ? diaBrasilia(desdeMs) : "";

    const { base, origem } = await obterBase(db, forcar);

    const cursos = {};
    for (const [id, c] of Object.entries(base.cursos || {})) {
      cursos[id] = dias > 0
        ? { ...c, daily: recortarDiario(c.daily, desdeDia), dailyWatch: recortarDiario(c.dailyWatch, desdeDia) }
        : c;
    }
    const usuarios = [];
    for (const u of base.usuarios || []) {
      if (desdeMs && u.ultimoAcessoMs < desdeMs) break; // lista por recência
      const email = quem.master ? (u.email || "") : mascararEmail(u.email);
      const nome = u.nome || (email ? email.split("@")[0] : "Usuário");
      usuarios.push({ ...u, nome, email });
    }

    return {
      ok: true,
      geradoEm: base.geradoEm,
      dias,
      desdeMs,
      desdeDia,
      parcial: base.parcial === true,
      master: quem.master,
      origem,
      cursos,
      usuarios,
    };
  },
);
