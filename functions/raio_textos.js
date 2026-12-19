'use strict';

/**
 * Raio inteligente — textos do servidor nos 3 idiomas (pt-BR · en · es).
 *
 * Regra do dono (17/12/2026): todo texto novo nasce em português, inglês e
 * espanhol. O idioma vem de `users/{uid}.idioma` (gravado pelo app); sem
 * idioma → pt-BR. Marcadores `{0}`, `{1}` iguais nas 3 versões.
 *
 * Porte do Gestão YAHWEH (`functions/src/raioTextos.ts`, 18/12/2026) para o
 * WisdomApp: pessoa física (sem cargo) — os rótulos dos assuntos e momentos
 * ficam em `raio_projeto.js`.
 */
function idiomaDe(v) {
  const s = String(v ?? "").trim().toLowerCase();
  if (s.startsWith("en"))
    return "en";
  if (s.startsWith("es"))
    return "es";
  return "pt";
}
const TEXTOS = {
  // ── Sugestões pela rotina ────────────────────────────────────────────────
  sug_titulo: { pt: "Sugestões para você", en: "Suggestions for you", es: "Sugerencias para ti" },
  sug_sub_rotina: {
    pt: "Aprendi com a sua rotina financeira",
    en: "I learned from your financial routine",
    es: "Aprendí de tu rutina financiera",
  },
  sug_sub_cargo: {
    pt: "Atalhos para você — vou aprendendo a sua rotina",
    en: "Shortcuts for you — I'm learning your routine",
    es: "Atajos para ti — voy aprendiendo tu rutina",
  },
  sug_habito: {
    pt: "Você costuma ver «{0}» às {1} — quer ver agora?",
    en: "You usually check «{0}» on {1} — want to see it now?",
    es: "Sueles ver «{0}» los {1} — ¿quieres verlo ahora?",
  },
  sug_mais_usado: { pt: "Um dos seus mais usados", en: "One of your most used", es: "Uno de tus más usados" },
  sug_do_cargo: { pt: "Para você", en: "For you", es: "Para ti" },
  sug_rodape: {
    pt: "🧠 Diga «o que você lembra de mim?» para ver o que aprendi.",
    en: "🧠 Say «what do you remember about me?» to see what I learned.",
    es: "🧠 Di «¿qué recuerdas de mí?» para ver lo que aprendí.",
  },
  // ── Memória própria ──────────────────────────────────────────────────────
  mem_lembrado: { pt: "Guardado! Vou lembrar: «{0}»", en: "Saved! I'll remember: «{0}»", es: "¡Guardado! Recordaré: «{0}»" },
  mem_ja_sabia: {
    pt: "Eu já sabia disso — atualizei: «{0}»",
    en: "I already knew that — updated: «{0}»",
    es: "Ya lo sabía — actualicé: «{0}»",
  },
  mem_sensivel: {
    pt: "Por segurança, não guardo CPF, senha, cartão, conta bancária nem números longos. Pode me contar de outro jeito, sem esses dados.",
    en: "For your safety, I don't store ID numbers, passwords, cards, bank accounts or long numbers. Tell me another way, without that data.",
    es: "Por seguridad, no guardo documentos, contraseñas, tarjetas, cuentas bancarias ni números largos. Cuéntamelo de otra forma, sin esos datos.",
  },
  mem_vazio_fato: {
    pt: "O que devo lembrar? Ex.: «lembre que meu salário cai todo dia 5».",
    en: "What should I remember? E.g.: «remember that my salary comes in on the 5th».",
    es: "¿Qué debo recordar? Ej.: «recuerda que mi sueldo entra el día 5».",
  },
  mem_titulo: { pt: "O que eu lembro de você", en: "What I remember about you", es: "Lo que recuerdo de ti" },
  mem_vazia: {
    pt: "Ainda não guardei nada. Diga «lembre que…» e eu guardo.",
    en: "I haven't saved anything yet. Say «remember that…» and I'll keep it.",
    es: "Todavía no guardé nada. Di «recuerda que…» y lo guardo.",
  },
  mem_rodape: {
    pt: "Para apagar: «esqueça …» ou a tela 🧠 Memória do Raio.",
    en: "To delete: «forget …» or the 🧠 Raio's Memory screen.",
    es: "Para borrar: «olvida …» o la pantalla 🧠 Memoria del Raio.",
  },
  mem_esquecido: { pt: "Esqueci: «{0}»", en: "Forgotten: «{0}»", es: "Olvidado: «{0}»" },
  mem_nao_achei: {
    pt: "Não achei nada parecido com «{0}» na minha memória.",
    en: "I found nothing like «{0}» in my memory.",
    es: "No encontré nada parecido a «{0}» en mi memoria.",
  },
  mem_tudo_esquecido: {
    pt: "Pronto, apaguei tudo o que eu lembrava de você.",
    en: "Done, I deleted everything I remembered about you.",
    es: "Listo, borré todo lo que recordaba de ti.",
  },
  mem_rotina_titulo: { pt: "Sua rotina", en: "Your routine", es: "Tu rutina" },
  mem_rotina_linha: {
    pt: "«{0}» — {1} vezes, mais às {2}",
    en: "«{0}» — {1} times, mostly on {2}",
    es: "«{0}» — {1} veces, más los {2}",
  },
  rotina_esquecida: {
    pt: "Esqueci a sua rotina. Volto a aprender aos poucos.",
    en: "I forgot your routine. I'll learn again little by little.",
    es: "Olvidé tu rutina. Volveré a aprender poco a poco.",
  },
  rotina_pausada: {
    pt: "Parei de aprender a sua rotina. Diga «voltar a aprender» quando quiser.",
    en: "I stopped learning your routine. Say «learn again» whenever you want.",
    es: "Dejé de aprender tu rutina. Di «volver a aprender» cuando quieras.",
  },
  rotina_retomada: {
    pt: "Voltei a aprender a sua rotina.",
    en: "I'm learning your routine again.",
    es: "Volví a aprender tu rutina.",
  },
  // ── Erros em linguagem simples (nunca mensagem técnica) ──────────────────
  err_rede: {
    pt: "📶 A internet parece ter caído. Tentei de novo algumas vezes — confira o Wi-Fi ou os dados móveis e repita.",
    en: "📶 The internet seems to be down. I retried a few times — check your Wi-Fi or mobile data and try again.",
    es: "📶 Parece que se cayó internet. Reintenté varias veces — revisa el Wi-Fi o los datos móviles y repite.",
  },
  err_tempo: {
    pt: "⏳ O servidor demorou para responder. Já tentei de novo; aguarde um instante e repita.",
    en: "⏳ The server took too long. I already retried; wait a moment and try again.",
    es: "⏳ El servidor tardó en responder. Ya reintenté; espera un momento y repite.",
  },
  err_permissao: {
    pt: "🔒 Você não tem acesso a isso agora — confira o seu plano ou a sua licença.",
    en: "🔒 You don't have access to this right now — check your plan or license.",
    es: "🔒 No tienes acceso a esto ahora — revisa tu plan o tu licencia.",
  },
  err_nao_encontrado: {
    pt: "🔎 Não achei esse dado — ele pode ter sido apagado ou ainda não foi cadastrado.",
    en: "🔎 I couldn't find that — it may have been deleted or not registered yet.",
    es: "🔎 No encontré ese dato — puede haber sido borrado o aún no fue registrado.",
  },
  err_limite: {
    pt: "🚦 Muitas perguntas seguidas. Espere um minutinho e tente de novo.",
    en: "🚦 Too many questions in a row. Wait a minute and try again.",
    es: "🚦 Demasiadas preguntas seguidas. Espera un minuto y vuelve a intentar.",
  },
  err_ia_fora: {
    pt: "🤖 As IAs que me ajudam estão ocupadas. Troquei entre elas e nenhuma respondeu — tente de novo em alguns minutos.",
    en: "🤖 The AIs that help me are busy. I switched between them and none answered — try again in a few minutes.",
    es: "🤖 Las IA que me ayudan están ocupadas. Cambié entre ellas y ninguna respondió — intenta de nuevo en unos minutos.",
  },
  err_login: {
    pt: "🔑 Sua sessão expirou. Saia e entre de novo no app.",
    en: "🔑 Your session expired. Sign out and sign in again.",
    es: "🔑 Tu sesión expiró. Sal y vuelve a entrar en la app.",
  },
  err_desconhecido: {
    pt: "⚠️ Algo não saiu como esperado. Já anotei para a equipe olhar; tente de novo em instantes.",
    en: "⚠️ Something didn't go as expected. I've noted it for the team; try again shortly.",
    es: "⚠️ Algo no salió como se esperaba. Ya lo anoté para el equipo; intenta de nuevo en un momento.",
  },
};
const DIAS_PLURAL = {
  pt: ["domingos", "segundas", "terças", "quartas", "quintas", "sextas", "sábados"],
  en: ["Sundays", "Mondays", "Tuesdays", "Wednesdays", "Thursdays", "Fridays", "Saturdays"],
  es: ["domingos", "lunes", "martes", "miércoles", "jueves", "viernes", "sábados"],
};
/** Texto da chave no idioma, com `{0}`, `{1}`… trocados. Chave sem texto = a própria chave. */
function t(chave, idioma = "pt", ...args) {
  const tri = TEXTOS[chave];
  if (!tri)
    return chave;
  let s = tri[idiomaDe(idioma)] || tri.pt;
  args.forEach((a, i) => {
    s = s.split(`{${i}}`).join(String(a));
  });
  return s;
}
/** Rótulo {pt,en,es} vindo de mapa de projeto. */
function tri(r, idioma) {
  if (typeof r === "string")
    return r;
  return r[idioma] || r.pt;
}

module.exports = { idiomaDe, t, tri, TEXTOS, DIAS_PLURAL };
