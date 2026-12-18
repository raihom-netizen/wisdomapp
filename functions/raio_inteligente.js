'use strict';

/**
 * Raio inteligente — callable `wisdomRaioInteligente` (dono, 18/12/2026:
 * «esse Raio inteligente tem que ser em todos os projetos»). Porte do Gestão
 * YAHWEH (`functions/src/raioInteligente.ts`) para pessoa física.
 *
 * Ações (sempre do PRÓPRIO usuário — o uid vem do login, nunca do corpo):
 *   sugestoes            → cartão «⚡ Sugestões para você» (rotina + momentos + dados)
 *   registrar {eventos}  → soma à rotina (lote: a fila offline do app manda vários)
 *   mensagem {texto}     → «lembre que…», «o que você lembra de mim?», «esqueça…»
 *   memoria_listar · memoria_apagar {id} · memoria_apagar_tudo
 *   rotina_esquecer · rotina_pausar {pausar}
 *   falha {codigo, origem, autocorrigido} → contador sem dado pessoal (painel admin)
 *
 * Onde mora: `users/{uid}/raio_inteligente/perfil` (`rotina` + `memoria`).
 * Regra: só o dono lê; só o servidor grava (fora do curinga `{sub}`).
 */

const functions = require('firebase-functions/v1');
const admin = require('firebase-admin');
const {
  aplicarEvento, marcarSugeridas, normalizarPerfil, perfilVazio, resumoRotina, sugerir, semAcento,
} = require('./raio_rotina');
const { contextoParaIa, detectarComando, esquecer, lembrar, memoriaVazia, normalizarMemoria } = require('./raio_memoria');
const { CODIGOS_FALHA, classificarErro, comRetentativa, mensagemAmigavel } = require('./raio_resiliencia');
const { idiomaDe, t } = require('./raio_textos');
const projeto = require('./raio_projeto');

const { ASSUNTOS, CARGO, FUSO, MOMENTOS, assuntoConhecido, caminhoPerfil, momentosDoUsuario, rotuloDoAssunto } = projeto;

const fs = () => admin.firestore();

// ── Banco (interface mínima — o teste usa um banco de mentira) ───────────────

const dbFirestore = {
  ler: (c) => fs().doc(c).get(),
  gravar: async (c, d) => {
    await fs().doc(c).set(d, { merge: true });
  },
};

async function lerEstado(db, uid) {
  const r = await comRetentativa(() => db.ler(caminhoPerfil(uid)), { tentativas: 3, esperaMs: 200 });
  const d = r.valor.exists ? r.valor.data() || {} : {};
  return { rotina: d.rotina ? normalizarPerfil(d.rotina) : perfilVazio(), memoria: normalizarMemoria(d.memoria) };
}

async function gravarParte(db, uid, parte) {
  await comRetentativa(() => db.gravar(caminhoPerfil(uid), { ...parte, atualizadoEm: Date.now() }), {
    tentativas: 3,
    esperaMs: 200,
  });
}

// ── Lógica (testável com o banco de mentira) ────────────────────────────────

async function registrarEventos(db, uid, eventos, agoraMs = Date.now()) {
  const lista = (eventos || [])
    .filter((e) => e && (e.tipo === 'categoria' || e.tipo === 'fornecedor' || (e.tipo === 'assunto' && assuntoConhecido(String(e.chave)))))
    .slice(0, 30);
  if (!lista.length) return 0;
  const est = await lerEstado(db, uid);
  if (est.rotina.pausado) return 0;
  let n = 0;
  for (const ev of lista) {
    const base = ev.tipo === 'assunto' ? rotuloDoAssunto(String(ev.chave)) : null;
    // A frase vem SEMPRE do mapa do servidor (nunca do app).
    const frase = ev.tipo === 'assunto' ? (ASSUNTOS[String(ev.chave)] || {}).frase || '' : '';
    if (aplicarEvento(est.rotina, { ...ev, rotulo: base ? base.rotulo.pt : ev.rotulo, frase }, agoraMs, FUSO)) n += 1;
  }
  if (n) await gravarParte(db, uid, { rotina: est.rotina });
  return n;
}

function cartaoLista(est, idioma) {
  const fatos = est.memoria.itens.slice().reverse();
  const rotina = resumoRotina(est.rotina, idioma, 5);
  const linhas = [
    ...fatos.map((f) => ({ emoji: '🧠', texto: f.texto, secao: t('mem_titulo', idioma) })),
    ...rotina.map((r) => ({ emoji: '📈', texto: r, secao: t('mem_rotina_titulo', idioma) })),
  ];
  return {
    tipo: 'memoria', emoji: '🧠', titulo: t('mem_titulo', idioma), cor: '#7C3AED',
    ...(linhas.length ? { linhas } : { mensagem: t('mem_vazia', idioma) }),
    rodape: t('mem_rodape', idioma),
  };
}

const ok = (emoji, cor, mensagem) => ({ tipo: 'memoria', emoji, titulo: mensagem, cor });

/** Frase da conversa. `{tratado:false}` = não é comando de memória (o chat segue). */
async function tratarMensagem(db, uid, texto, idioma, agoraMs = Date.now()) {
  const cmd = detectarComando(texto);
  if (!cmd) return { tratado: false };
  const est = await lerEstado(db, uid);
  switch (cmd.tipo) {
    case 'listar':
      return { tratado: true, comando: cmd.tipo, card: cartaoLista(est, idioma) };
    case 'lembrar': {
      if (!cmd.fato) return { tratado: true, comando: cmd.tipo, card: ok('🧠', '#D97706', t('mem_vazio_fato', idioma)) };
      const r = lembrar(est.memoria, cmd.fato, agoraMs);
      if (!r) return { tratado: true, comando: cmd.tipo, card: ok('🔒', '#DC2626', t('mem_sensivel', idioma)) };
      await gravarParte(db, uid, { memoria: r.memoria });
      return {
        tratado: true, comando: cmd.tipo,
        card: { ...ok('✅', '#059669', t(r.novo ? 'mem_lembrado' : 'mem_ja_sabia', idioma, r.fato.texto)), rodape: t('mem_rodape', idioma) },
      };
    }
    case 'esquecer': {
      const r = esquecer(est.memoria, cmd.termo);
      if (!r.removidos.length) return { tratado: true, comando: cmd.tipo, card: ok('🔎', '#D97706', t('mem_nao_achei', idioma, cmd.termo)) };
      await gravarParte(db, uid, { memoria: r.memoria });
      return { tratado: true, comando: cmd.tipo, card: ok('🧹', '#0A2540', t('mem_esquecido', idioma, r.removidos.map((f) => f.texto).join(' · '))) };
    }
    case 'esquecer_tudo':
      await gravarParte(db, uid, { memoria: memoriaVazia() });
      return { tratado: true, comando: cmd.tipo, card: ok('🧹', '#0A2540', t('mem_tudo_esquecido', idioma)) };
    case 'rotina_esquecer':
      await gravarParte(db, uid, { rotina: { ...perfilVazio(), pausado: est.rotina.pausado } });
      return { tratado: true, comando: cmd.tipo, card: ok('🧹', '#0A2540', t('rotina_esquecida', idioma)) };
    case 'rotina_pausar':
    case 'rotina_retomar': {
      const pausado = cmd.tipo === 'rotina_pausar';
      await gravarParte(db, uid, { rotina: { ...est.rotina, pausado } });
      return { tratado: true, comando: cmd.tipo, card: ok(pausado ? '⏸️' : '▶️', '#0A2540', t(pausado ? 'rotina_pausada' : 'rotina_retomada', idioma)) };
    }
    default:
      return { tratado: false };
  }
}

/** Pessoa física: tudo do próprio usuário é permitido (a licença é checada ao GRAVAR, no chat). */
const todosPodem = () => true;

async function montarSugestoes(db, uid, idioma, ctxDados = null, agoraMs = Date.now()) {
  const est = await lerEstado(db, uid);
  const grupo = projeto.grupoDoCargo();
  const momentos = [...momentosDoUsuario(ctxDados || {}), ...MOMENTOS[grupo]];
  const itens = sugerir(est.rotina, agoraMs, {
    idioma, cargo: CARGO[grupo], momentos, pode: todosPodem, rotuloDoAssunto, fuso: FUSO, max: 4,
  });
  const aprendeu = Object.keys(est.rotina.assuntos).length > 0;
  if (itens.some((i) => i.origem === 'habito' || i.origem === 'momento')) {
    marcarSugeridas(est.rotina, itens, agoraMs);
    await gravarParte(db, uid, { rotina: est.rotina }).catch(() => undefined);
  }
  return {
    tipo: 'sugestoes',
    emoji: '⚡',
    titulo: t('sug_titulo', idioma),
    subtitulo: t(aprendeu ? 'sug_sub_rotina' : 'sug_sub_cargo', idioma),
    cor: '#0A2540',
    grupo,
    itens,
    rodape: t('sug_rodape', idioma),
  };
}

// ── Dados do usuário para os momentos (só leitura, tudo com teto) ───────────

function diaDe(ms) {
  return new Intl.DateTimeFormat('en-CA', { timeZone: FUSO, year: 'numeric', month: '2-digit', day: '2-digit' }).format(new Date(ms));
}
const toMs = (v) => (v && typeof v.toMillis === 'function' ? v.toMillis() : v instanceof Date ? v.getTime() : 0);
const somarDias = (dia, n) => new Date(Date.parse(`${dia}T12:00:00Z`) + n * 86400000).toISOString().slice(0, 10);

/** Valor da semana `n` no Projeto 52 semanas (mesma conta do app: `FiftyTwoWeeksPlan`). */
function valorSemana52(alvo, n) {
  if (!(alvo > 0) || n < 1 || n > 52) return 0;
  const inc = alvo / 1378;
  if (n < 52) return Math.round(inc * n * 100) / 100;
  let acc = 0;
  for (let w = 1; w <= 51; w++) acc += Math.round(inc * w * 100) / 100;
  const ult = Math.round((alvo - acc) * 100) / 100;
  return ult > 0 ? ult : Math.round(inc * 52 * 100) / 100;
}

/** Semana atual do plano (segunda-feira do início = semana 1). */
function semanaAtual52(inicioMs, agoraMs) {
  const ini = diaDe(inicioMs);
  const w = new Date(`${ini}T12:00:00Z`).getUTCDay();
  const seg = somarDias(ini, -((w + 6) % 7));
  const dias = Math.round((Date.parse(`${diaDe(agoraMs)}T12:00:00Z`) - Date.parse(`${seg}T12:00:00Z`)) / 86400000);
  if (dias < 0) return 1;
  return Math.min(Math.floor(dias / 7), 51) + 1;
}

/**
 * Monta o contexto de `raio_projeto.momentosDoUsuario` a partir de documentos
 * crus (testável sem Firestore).
 */
function contextoDosDados({ rendas = [], lancamentos = [], metas = [], cursos = [] }, agoraMs = Date.now()) {
  const hoje = diaDe(agoraMs);
  const amanha = somarDias(hoje, 1);
  const diaMes = Number(hoje.slice(8, 10));
  const ultimoDia = new Date(Date.UTC(Number(hoje.slice(0, 4)), Number(hoje.slice(5, 7)), 0)).getUTCDate();
  const rendasHoje = rendas
    .filter((r) => r && r.active === true)
    .filter((r) => {
      const d = Math.max(1, Math.min(31, Number(r.dayOfMonth) || 1));
      return d === diaMes || (diaMes === ultimoDia && d > ultimoDia);
    })
    .filter((r) => {
      const ini = toMs(r.startDate);
      const fim = toMs(r.endDate);
      return (!ini || diaDe(ini) <= hoje) && (!fim || diaDe(fim) >= hoje);
    })
    .map((r) => ({ descricao: String(r.description || r.category || ''), valor: Math.abs(Number(r.amount) || 0) }))
    .filter((r) => r.valor > 0);
  const fazDizimo = lancamentos.some((x) => String(x.type || 'expense') !== 'income' && /dizim/.test(semAcento(x.category || '')));
  const contasHojeAmanha = lancamentos.filter((x) => {
    if (String(x.type || 'expense') === 'income' || String(x.status || 'paid') === 'paid') return false;
    const ms = toMs(x.date);
    if (!ms) return false;
    const d = diaDe(ms);
    return d === hoje || d === amanha;
  }).length;
  let semana52 = null;
  const metasAtrasadas = [];
  for (const g of metas) {
    if (!g || String(g.status || '') !== 'active') continue;
    if (String(g.planType || '') === '52weeks') {
      const ini = toMs(g.planStartDate);
      if (!ini || semana52) continue;
      const n = semanaAtual52(ini, agoraMs);
      const pagas = Array.isArray(g.weeksPaid) ? g.weeksPaid.map(Number) : [];
      if (!pagas.includes(n)) {
        const valor = valorSemana52(Number(g.targetAmount) || 0, n);
        if (valor > 0) semana52 = { titulo: String(g.title || ''), semana: n, valor };
      }
      continue;
    }
    const prazo = toMs(g.dueDate);
    if (prazo && diaDe(prazo) < hoje) metasAtrasadas.push(String(g.title || ''));
  }
  const limite = agoraMs - 30 * 86400000;
  const cursosAndamento = cursos
    .filter((c) => c && (Number(c.lastOpenedMs) || 0) >= limite)
    .filter((c) => {
      const aulas = c.lessons && typeof c.lessons === 'object' ? Object.values(c.lessons) : [];
      if (aulas.length) return aulas.some((a) => a && a.done !== true);
      const p = Number(c.positionSeconds) || 0;
      const d = Number(c.durationSeconds) || 0;
      return p >= 10 && (!d || p / d < 0.92);
    })
    .sort((a, b) => (Number(b.lastOpenedMs) || 0) - (Number(a.lastOpenedMs) || 0))
    .map((c) => String(c.titulo || ''))
    .filter(Boolean);
  return { rendasHoje, fazDizimo, contasHojeAmanha, semana52, metasAtrasadas, cursos: cursosAndamento };
}

/** Lê do Firestore o que os momentos precisam (cada parte falha sozinha). */
async function lerContexto(uid, agoraMs = Date.now()) {
  const u = fs().collection('users').doc(uid);
  const hoje = diaDe(agoraMs);
  const ts = (dia, fim) => admin.firestore.Timestamp.fromDate(new Date(`${dia}T${fim ? '23:59:59.999' : '00:00:00'}-03:00`));
  const seguro = async (fn) => {
    try {
      return (await comRetentativa(fn, { tentativas: 2, esperaMs: 200 })).valor;
    } catch (e) {
      functions.logger.warn('[raioInteligente] contexto', { e: String((e && e.message) || e) });
      return [];
    }
  };
  const docs = (snap) => snap.docs.map((d) => ({ id: d.id, ...(d.data() || {}) }));
  const [rendas, metas, cursosBrutos] = await Promise.all([
    seguro(async () => docs(await u.collection('fixed_incomes').where('active', '==', true).limit(30).get())),
    seguro(async () => docs(await u.collection('goals').where('status', '==', 'active').limit(20).get())),
    seguro(async () => docs(await u.collection('course_progress').where('lastOpenedMs', '>=', agoraMs - 30 * 86400000).limit(5).get())),
  ]);
  // Contas: hoje e amanhã. Dízimo: só quando há receita hoje (olha 120 dias).
  const doPeriodo = (de, ate, max) => seguro(async () => docs(await u.collection('transactions')
    .where('date', '>=', ts(de, false))
    .where('date', '<=', ts(ate, true))
    .limit(max)
    .get()));
  const temRendaHoje = contextoDosDados({ rendas }, agoraMs).rendasHoje.length > 0;
  const [proximos, historico] = await Promise.all([
    doPeriodo(hoje, somarDias(hoje, 1), 300),
    temRendaHoje ? doPeriodo(somarDias(hoje, -120), somarDias(hoje, -1), 800) : Promise.resolve([]),
  ]);
  const lancamentos = [...proximos, ...historico];
  const cursos = await Promise.all(cursosBrutos.map(async (c) => {
    try {
      const v = await fs().collection('course_videos').doc(c.id).get();
      return { ...c, titulo: (v.exists && (v.get('title') || v.get('titulo'))) || '' };
    } catch (_) {
      return { ...c, titulo: '' };
    }
  }));
  return contextoDosDados({ rendas, lancamentos, metas, cursos }, agoraMs);
}

// ── Painel admin: falhas sem dado pessoal ──────────────────────────────────

/**
 * Vai no MESMO doc do dia que o painel «Uso do Raio» já lê
 * (`assessor_uso_dias/{AAAA-MM-DD}`): só o código, a origem e se resolveu.
 */
async function registrarFalha(codigo, origem, autocorrigido) {
  const c = CODIGOS_FALHA.includes(codigo) ? codigo : 'desconhecido';
  const o = String(origem || 'chat').replace(/[^a-z0-9_]/gi, '').slice(0, 30) || 'chat';
  const ymd = diaDe(Date.now());
  const inc = admin.firestore.FieldValue.increment(1);
  try {
    await fs().collection('assessor_uso_dias').doc(ymd).set({
      dia: ymd,
      raioFalhas: { [c]: inc },
      raioFalhasOrigem: { [o]: inc },
      [autocorrigido ? 'raioAutocorrigidas' : 'raioFalhasPendentes']: inc,
    }, { merge: true });
  } catch (e) {
    functions.logger.warn('[raioInteligente] registrar falha', { c, e: String(e) });
  }
}

/** Gancho das consultas do servidor (`wisdomAssessorDados`): aprende sem custar nada ao app. */
async function aprenderDaConsulta(uid, acao) {
  try {
    if (!uid || !rotuloDoAssunto(acao)) return;
    await registrarEventos(dbFirestore, uid, [{ tipo: 'assunto', chave: acao }]);
  } catch (e) {
    functions.logger.warn('[raioInteligente] aprender', { acao, e: String(e) });
  }
}

/** Contexto para a IA (memória + rotina). Vazio quando não há nada. */
async function contextoDoUsuario(uid, idioma) {
  try {
    const est = await lerEstado(dbFirestore, uid);
    return contextoParaIa(est.memoria, resumoRotina(est.rotina, idioma, 5));
  } catch (_) {
    return '';
  }
}

async function idiomaDoUsuario(uid, pedido) {
  try {
    return idiomaDe(await require('./idioma_bot').idiomaDe(fs(), uid, pedido));
  } catch (_) {
    return idiomaDe(pedido);
  }
}

// ── Callable ───────────────────────────────────────────────────────────────

const wisdomRaioInteligente = functions
  .region('us-central1')
  .runWith({ timeoutSeconds: 30, memory: '256MB', maxInstances: 20 })
  .https.onCall(async (data, context) => {
    const uid = context.auth && context.auth.uid;
    const d = data || {};
    const idioma = uid ? await idiomaDoUsuario(uid, d.idioma) : idiomaDe(d.idioma);
    if (!uid) return { ok: false, motivo: 'login', mensagem: mensagemAmigavel('login', idioma) };
    const acao = String(d.acao || '').trim();

    if (acao === 'falha') {
      await registrarFalha(String(d.codigo || ''), String(d.origem || ''), d.autocorrigido === true);
      return { ok: true };
    }
    const db = dbFirestore;
    try {
      switch (acao) {
        case 'sugestoes': {
          const ctx = await lerContexto(uid).catch(() => ({}));
          const card = await montarSugestoes(db, uid, idioma, ctx);
          return { ok: true, card, idioma };
        }
        case 'registrar': {
          const eventos = (Array.isArray(d.eventos) ? d.eventos : []).map((e) => ({
            tipo: String((e && e.tipo) || ''), chave: String((e && e.chave) || '').slice(0, 60),
            rotulo: String((e && e.rotulo) || '').slice(0, 60),
          }));
          return { ok: true, n: await registrarEventos(db, uid, eventos) };
        }
        case 'mensagem': {
          const r = await tratarMensagem(db, uid, String(d.texto || '').slice(0, 400), idioma);
          return { ok: true, ...r };
        }
        case 'memoria_listar': {
          const est = await lerEstado(db, uid);
          return {
            ok: true,
            itens: est.memoria.itens.slice().reverse(),
            rotina: resumoRotina(est.rotina, idioma, 10),
            pausado: est.rotina.pausado,
          };
        }
        case 'memoria_apagar': {
          const est = await lerEstado(db, uid);
          const r = esquecer(est.memoria, String(d.id || ''));
          if (r.removidos.length) await gravarParte(db, uid, { memoria: r.memoria });
          return { ok: true, removidos: r.removidos.length };
        }
        case 'memoria_apagar_tudo':
          await gravarParte(db, uid, { memoria: memoriaVazia() });
          return { ok: true, mensagem: t('mem_tudo_esquecido', idioma) };
        case 'rotina_esquecer': {
          const est = await lerEstado(db, uid);
          await gravarParte(db, uid, { rotina: { ...perfilVazio(), pausado: est.rotina.pausado } });
          return { ok: true, mensagem: t('rotina_esquecida', idioma) };
        }
        case 'rotina_pausar': {
          const est = await lerEstado(db, uid);
          const pausado = d.pausar !== false;
          await gravarParte(db, uid, { rotina: { ...est.rotina, pausado } });
          return { ok: true, pausado, mensagem: t(pausado ? 'rotina_pausada' : 'rotina_retomada', idioma) };
        }
        default:
          return { ok: false, motivo: 'desconhecido', mensagem: mensagemAmigavel('desconhecido', idioma) };
      }
    } catch (e) {
      const codigo = classificarErro(e);
      functions.logger.warn('[raioInteligente] falhou', { acao, codigo });
      await registrarFalha(codigo, `srv_${acao}`, false);
      return { ok: false, motivo: codigo, mensagem: mensagemAmigavel(codigo, idioma) };
    }
  });

module.exports = {
  wisdomRaioInteligente,
  dbFirestore,
  lerEstado,
  registrarEventos,
  tratarMensagem,
  montarSugestoes,
  contextoDosDados,
  lerContexto,
  registrarFalha,
  aprenderDaConsulta,
  contextoDoUsuario,
  idiomaDoUsuario,
  _raio: { valorSemana52, semanaAtual52, diaDe },
};
