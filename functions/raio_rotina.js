'use strict';

/**
 * Raio inteligente — APRENDE A ROTINA de cada usuário (dono, 18/12/2026).
 *
 * Porte do «perfil de uso» do Controle Total (`functions/telegram_perfil_uso.js`:
 * contar por dia da semana/horário, podar mapas, «esquecer meu perfil»,
 * pausar, dicas só com base firme) adaptado a ASSUNTOS do Raio.
 *
 * O que guarda (por usuário — só ele e o servidor leem):
 *   assuntos: chave → {rotulo, frase, n, ultimo, dias{dow:n}, horas{h:n}}
 *   categorias / fornecedores: chave → {rotulo, n, ultimo}
 *   sugeridas: chave → quando foi sugerida (não repetir a mesma no dia)
 * Nada de texto livre da conversa: só a CHAVE do assunto (ex.: «dizimos»).
 *
 * Como sugere (`sugerir`):
 *   1. HÁBITO: assunto visto ≥ 3 vezes no mesmo dia da semana (≥ 30% das
 *      vezes) e perto do horário de costume → «Você costuma ver X às segundas».
 *   2. MOMENTO DO CARGO (mapa do projeto): ex. segunda de manhã → escalas da
 *      semana; domingo à noite → lançar dízimos e ofertas.
 *   3. MAIS USADOS: os 3 assuntos mais usados (n ≥ 2).
 *   4. CARGO: completa com os atalhos do cargo até 4 itens.
 *   Cada item passa por `pode(item)` — respeita as permissões do cargo.
 *
 * Puro (sem Firestore) e AUTOCONTIDO: os rótulos/momentos de cada projeto
 * entram por parâmetro (`raioProjeto.ts`).
 */
const { DIAS_PLURAL, t, tri } = require('./raio_textos');
const MAX_ROTINA = { assuntos: 40, categorias: 40, fornecedores: 40 };
/** Mesmo assunto repetido em menos que isso conta uma vez só (toques seguidos). */
const JANELA_DEDUP_MS = 10 * 60 * 1000;
/** A mesma sugestão não volta antes disso. */
const JANELA_SUGERIDA_MS = 20 * 60 * 60 * 1000;
function perfilVazio() {
  return { versao: 1, pausado: false, assuntos: {}, categorias: {}, fornecedores: {}, sugeridas: {} };
}
function normalizarPerfil(d) {
  const base = perfilVazio();
  const x = (d && typeof d === "object" ? d : {});
  return {
    ...base,
    ...x,
    pausado: x.pausado === true,
    assuntos: { ...(x.assuntos || {}) },
    categorias: { ...(x.categorias || {}) },
    fornecedores: { ...(x.fornecedores || {}) },
    sugeridas: { ...(x.sugeridas || {}) },
  };
}
function semAcento(s) {
  return String(s ?? "").toLowerCase().normalize("NFD").replace(/[̀-ͯ]/g, "").replace(/\s+/g, " ").trim();
}
/** Chave segura para mapa do Firestore (sem ponto, barra e afins). */
function chaveSegura(s) {
  return semAcento(s).replace(/[^a-z0-9 _-]+/g, " ").replace(/\s+/g, "_").replace(/^_+|_+$/g, "").slice(0, 50);
}
/** Dia da semana e hora no fuso informado (padrão Brasília). */
function quandoNoFuso(ms, fuso = "America/Sao_Paulo") {
  const partes = new Intl.DateTimeFormat("en-US", { timeZone: fuso, weekday: "short", day: "numeric", hour: "numeric", hour12: false })
    .formatToParts(new Date(ms));
  const wd = partes.find((p) => p.type === "weekday")?.value || "Sun";
  const h = Number(partes.find((p) => p.type === "hour")?.value || 0) % 24;
  const dow = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"].indexOf(wd);
  const dia = Number(partes.find((p) => p.type === "day")?.value || 1);
  return { dow: dow < 0 ? 0 : dow, h, dia };
}
function contar(m, k) {
  m[k] = (Number(m[k]) || 0) + 1;
}
function podar(mapa, max) {
  const ent = Object.entries(mapa || {});
  if (ent.length <= max)
    return mapa;
  ent.sort((a, b) => (b[1].n || 0) - (a[1].n || 0) || (b[1].ultimo || 0) - (a[1].ultimo || 0));
  return Object.fromEntries(ent.slice(0, max));
}
function limparTexto(s, max) {
  // Sem números longos (CPF, telefone, conta) no rótulo guardado.
  return String(s ?? "").replace(/\d[\d.\-/ ]{6,}\d/g, "").replace(/\s+/g, " ").trim().slice(0, max);
}
/**
 * Soma um evento ao perfil. Devolve true quando contou (false = pausado,
 * sem chave, ou repetido dentro de `JANELA_DEDUP_MS`). Não lê nada.
 */
function aplicarEvento(perfil, ev, agoraMs, fuso) {
  if (!ev || perfil.pausado)
    return false;
  const k = chaveSegura(ev.chave);
  if (!k)
    return false;
  const rotulo = limparTexto(ev.rotulo || ev.chave, 60);
  if (ev.tipo === "assunto") {
    const a = perfil.assuntos[k] || { rotulo, frase: "", n: 0, ultimo: 0, dias: {}, horas: {} };
    if (a.ultimo && agoraMs - a.ultimo < JANELA_DEDUP_MS)
      return false;
    const q = quandoNoFuso(agoraMs, fuso);
    a.n += 1;
    a.rotulo = rotulo || a.rotulo;
    if (ev.frase)
      a.frase = limparTexto(ev.frase, 80);
    a.ultimo = agoraMs;
    a.dias = { ...(a.dias || {}) };
    a.horas = { ...(a.horas || {}) };
    contar(a.dias, String(q.dow));
    contar(a.horas, String(q.h));
    perfil.assuntos[k] = a;
    perfil.assuntos = podar(perfil.assuntos, MAX_ROTINA.assuntos);
  }
  else if (ev.tipo === "categoria" || ev.tipo === "fornecedor") {
    const alvo = ev.tipo === "categoria" ? "categorias" : "fornecedores";
    const mapa = perfil[alvo];
    const c = mapa[k] || { rotulo, n: 0, ultimo: 0 };
    if (c.ultimo && agoraMs - c.ultimo < JANELA_DEDUP_MS)
      return false;
    c.n += 1;
    c.ultimo = agoraMs;
    c.rotulo = rotulo || c.rotulo;
    mapa[k] = c;
    perfil[alvo] = podar(mapa, MAX_ROTINA[alvo]);
  }
  else {
    return false;
  }
  perfil.atualizadoEm = agoraMs;
  return true;
}
function horarioPerto(horas, h) {
  const top = Object.entries(horas || {}).sort((a, b) => b[1] - a[1])[0];
  if (!top)
    return true;
  const hh = Number(top[0]);
  return h >= hh - 1 && h <= hh + 2;
}
function sugerir(perfil, agoraMs, o) {
  const p = perfil || perfilVazio();
  const max = o.max ?? 4;
  const q = quandoNoFuso(agoraMs, o.fuso);
  const out = [];
  const ja = new Set();
  const recente = (k) => (Number(p.sugeridas[k]) || 0) > agoraMs - JANELA_SUGERIDA_MS;
  const doCargo = new Map(o.cargo.map((c) => [c.chave, c]));
  const nomeDe = (k, a) => {
    const r = o.rotuloDoAssunto?.(k);
    return { emoji: r?.emoji || "⚡", rotulo: r ? tri(r.rotulo, o.idioma) : a.rotulo };
  };
  const add = (it) => {
    if (out.length >= max || ja.has(it.chave) || !it.frase)
      return;
    ja.add(it.chave);
    out.push(it);
  };
  const exigeDe = (k) => doCargo.get(k)?.exige ?? o.momentos.find((m) => m.chave === k)?.exige ?? k;
  if (!p.pausado) {
    // 1) Hábito do dia da semana e do horário.
    const habitos = Object.entries(p.assuntos)
      .map(([k, a]) => ({ k, a, vezes: Number((a.dias || {})[String(q.dow)]) || 0 }))
      .filter((x) => x.vezes >= 3 && x.vezes / Math.max(1, x.a.n) >= 0.3 && horarioPerto(x.a.horas, q.h))
      .filter((x) => !recente(x.k) && o.pode(exigeDe(x.k)))
      .sort((a, b) => b.vezes - a.vezes);
    for (const { k, a } of habitos.slice(0, 1)) {
      const n = nomeDe(k, a);
      add({
        chave: k, emoji: n.emoji, rotulo: n.rotulo, frase: a.frase || doCargo.get(k)?.frase || "",
        motivo: t("sug_habito", o.idioma, n.rotulo, DIAS_PLURAL[o.idioma][q.dow]), origem: "habito",
      });
    }
  }
  // 2) Momento do cargo (segunda de manhã, domingo à noite…).
  for (const m of o.momentos) {
    if (!m.dias.includes(q.dow) || q.h < m.deHora || q.h > m.ateHora)
      continue;
    // WisdomApp (18/12/2026): momento por dia do MÊS (início/fim do mês).
    if (Array.isArray(m.diasDoMes) && m.diasDoMes.length && !m.diasDoMes.includes(q.dia))
      continue;
    if (recente(m.chave) || !o.pode(m.exige))
      continue;
    add({
      chave: m.chave, emoji: m.emoji, rotulo: tri(m.rotulo, o.idioma), frase: m.frase, motivo: tri(m.motivo, o.idioma), origem: "momento",
      ...(m.modulo ? { modulo: m.modulo } : {}),
    });
  }
  // 3) Mais usados.
  if (!p.pausado) {
    const top = Object.entries(p.assuntos)
      .filter(([k, a]) => a.n >= 2 && o.pode(exigeDe(k)))
      .sort((a, b) => b[1].n - a[1].n || b[1].ultimo - a[1].ultimo)
      .slice(0, 3);
    for (const [k, a] of top) {
      const n = nomeDe(k, a);
      add({
        chave: k, emoji: n.emoji, rotulo: n.rotulo, frase: a.frase || doCargo.get(k)?.frase || "",
        motivo: t("sug_mais_usado", o.idioma), origem: "mais_usado",
      });
    }
  }
  // 4) Atalhos do cargo.
  for (const c of o.cargo) {
    if (!o.pode(c.exige))
      continue;
    add({ chave: c.chave, emoji: c.emoji, rotulo: tri(c.rotulo, o.idioma), frase: c.frase, motivo: t("sug_do_cargo", o.idioma), origem: "cargo" });
  }
  return out;
}
/** Marca as sugestões mostradas (hábito/momento não voltam no mesmo dia). */
function marcarSugeridas(perfil, itens, agoraMs) {
  for (const it of itens)
    if (it.origem === "habito" || it.origem === "momento")
      perfil.sugeridas[it.chave] = agoraMs;
  const corte = agoraMs - 3 * JANELA_SUGERIDA_MS;
  perfil.sugeridas = Object.fromEntries(Object.entries(perfil.sugeridas).filter(([, ms]) => Number(ms) >= corte));
}
/** Resumo legível da rotina (tela «Memória do Raio» e contexto da IA). */
function resumoRotina(perfil, idioma, n = 5) {
  if (!perfil)
    return [];
  return Object.values(perfil.assuntos)
    .sort((a, b) => b.n - a.n)
    .slice(0, n)
    .map((a) => {
    const dia = Object.entries(a.dias || {}).sort((x, y) => y[1] - x[1])[0];
    return t("mem_rotina_linha", idioma, a.rotulo, a.n, dia ? DIAS_PLURAL[idioma][Number(dia[0])] : "—");
  });
}

module.exports = { perfilVazio, normalizarPerfil, semAcento, chaveSegura, quandoNoFuso, aplicarEvento, sugerir, marcarSugeridas, resumoRotina, MAX_ROTINA, JANELA_DEDUP_MS, JANELA_SUGERIDA_MS };
