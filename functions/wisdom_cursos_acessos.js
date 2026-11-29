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
 * Parâmetros: { dias?: number (0 = tudo; padrão 30) }.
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

exports.wisdomCursosAcessos = onCall(
  { region: REGIAO, timeoutSeconds: 120, memory: "512MiB", cors: true },
  async (req) => {
    const quem = await exigirGestorCursos(req);
    const db = admin.firestore();

    const diasRaw = req.data && req.data.dias;
    let dias = diasRaw === undefined || diasRaw === null ? 30 : Math.round(num(diasRaw));
    if (!(dias >= 0)) dias = 30;
    if (dias > 3650) dias = 3650;
    const agora = Date.now();
    const desdeMs = dias > 0 ? agora - dias * DIA : 0;
    const desdeDia = dias > 0 ? diaBrasilia(desdeMs) : "";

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

    // ── Por curso ──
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
        daily: mapaDiario(d.daily, desdeDia, d),
        dailyWatch: mapaDiario(d.dailyWatchSeconds, desdeDia, null),
        ultimaAtividadeMs: ms(d.lastActivityAt),
      };
    }

    // ── Por usuário ──
    const usuarios = new Map();
    const pegar = (uid) => {
      let u = usuarios.get(uid);
      if (!u) {
        u = { uid, nome: "", cursos: {}, ultimoAcessoMs: 0, watchSeconds: 0 };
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

    // Fecha cada usuário: último acesso, tempo total e filtro do período.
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
      if (desdeMs && ultimo < desdeMs) continue;
      if (ultimo <= 0 && Object.keys(u.cursos).length === 0) continue;
      lista.push(u);
    }
    lista.sort((a, b) => b.ultimoAcessoMs - a.ultimoAcessoMs);
    const parcial =
      viewersSnap.size >= LIMITE_VIEWERS ||
      progSnap.size >= LIMITE_PROGRESSO ||
      lista.length > LIMITE_USUARIOS;
    if (lista.length > LIMITE_USUARIOS) lista = lista.slice(0, LIMITE_USUARIOS);

    // Nome e e-mail do perfil (só os campos usados).
    const refs = lista.map((u) => db.doc(`users/${u.uid}`));
    for (let i = 0; i < refs.length; i += 300) {
      const parte = refs.slice(i, i + 300);
      if (!parte.length) continue;
      const snaps = await db.getAll(...parte, { fieldMask: ["name", "displayName", "email"] });
      for (const s of snaps) {
        const u = usuarios.get(s.id);
        if (!u || !s.exists) continue;
        const d = s.data() || {};
        const nome = (d.name || d.displayName || "").toString().trim();
        if (nome) u.nome = nome;
        const email = (d.email || "").toString().trim();
        u.email = quem.master ? email : mascararEmail(email);
      }
    }
    for (const u of lista) {
      if (!u.nome) u.nome = u.email ? u.email.split("@")[0] : "Usuário";
    }

    return {
      ok: true,
      geradoEm: agora,
      dias,
      desdeMs,
      desdeDia,
      parcial,
      master: quem.master,
      cursos,
      usuarios: lista,
    };
  },
);
