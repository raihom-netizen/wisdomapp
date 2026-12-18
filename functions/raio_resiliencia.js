'use strict';

/**
 * Raio inteligente — o Raio que RESOLVE SOZINHO (dono, 18/12/2026: «se tiver
 * problemas ele mesmo se resolver»).
 *
 * 1. `classificarErro`: qualquer erro (Firestore, HTTP da IA, rede, callable)
 *    vira um código simples: rede · tempo · permissao · nao_encontrado ·
 *    limite · ia_fora · login · desconhecido.
 * 2. `comRetentativa`: tenta de novo com espera crescente SÓ o que pode
 *    passar sozinho (rede, tempo, servidor 5xx, IA fora). Permissão, login e
 *    «não existe» não melhoram repetindo — nunca insiste nesses.
 * 3. `mensagemAmigavel`: o que a pessoa lê, nos 3 idiomas, sem nada técnico.
 *
 * Puro e AUTOCONTIDO (sem Firestore): portável para os 4 projetos.
 */
const { t } = require('./raio_textos');
const CODIGOS_FALHA = [
  "rede", "tempo", "permissao", "nao_encontrado", "limite", "ia_fora", "login", "desconhecido",
];
/** Erro → código simples. Aceita HttpsError, erro gRPC do Firestore, HTTP e fetch. */
function classificarErro(e) {
  const x = (e || {});
  const code = x.code;
  const st = Number(x.status) || 0;
  const msg = String(x.message || e || "").toLowerCase();
  // gRPC numérico (Firestore Admin) e nomes do HttpsError / callable.
  const porCodigo = {
    "14": "rede", unavailable: "rede",
    "4": "tempo", "deadline-exceeded": "tempo", deadline_exceeded: "tempo",
    "7": "permissao", "permission-denied": "permissao", permission_denied: "permissao",
    "5": "nao_encontrado", "not-found": "nao_encontrado", not_found: "nao_encontrado",
    "8": "limite", "resource-exhausted": "limite", resource_exhausted: "limite",
    "16": "login", unauthenticated: "login",
  };
  if (code != null) {
    const k = String(code).toLowerCase().replace(/^functions\//, "");
    if (porCodigo[k])
      return porCodigo[k];
  }
  if (st === 429)
    return "limite";
  if (st === 401 || st === 403)
    return "permissao";
  if (st === 404)
    return "nao_encontrado";
  if (st === 408 || st === 504)
    return "tempo";
  if (/ia_indisponivel|ia_fora|sem_modelo|gemini_|groq_/.test(msg))
    return "ia_fora";
  if (st >= 500)
    return "rede";
  if (/timeout|timed out|etimedout|deadline|aborted/.test(msg))
    return "tempo";
  if (/econnreset|enotfound|eai_again|fetch failed|network|socket hang up|offline/.test(msg))
    return "rede";
  if (/permission|insufficient/.test(msg))
    return "permissao";
  if (/not found|no document/.test(msg))
    return "nao_encontrado";
  return "desconhecido";
}
/** Vale tentar de novo? Só o que pode se resolver sozinho. */
function repetivel(c) {
  return c === "rede" || c === "tempo" || c === "ia_fora";
}
const dormirPadrao = (ms) => new Promise((ok) => setTimeout(ok, ms));
/**
 * Roda `fn`; se falhar com erro repetível, espera (300 ms, 600 ms…) e tenta
 * de novo. `autocorrigido` = falhou e depois deu certo (vai para o painel).
 * Esgotou ou o erro não é repetível → relança o último erro.
 */
async function comRetentativa(fn, opts = {}) {
  const max = Math.max(1, Math.min(opts.tentativas ?? 3, 5));
  const fator = opts.fator ?? 2;
  const dormir = opts.dormir || dormirPadrao;
  let espera = opts.esperaMs ?? 300;
  let ultimo = null;
  for (let i = 1; i <= max; i++) {
    try {
      const valor = await fn(i);
      return { valor, tentativas: i, autocorrigido: i > 1 };
    }
    catch (e) {
      ultimo = e;
      const c = classificarErro(e);
      if (!repetivel(c) || i === max)
        break;
      if (opts.antesDeRepetir)
        await opts.antesDeRepetir(i + 1, c);
      await dormir(espera);
      espera *= fator;
    }
  }
  throw ultimo;
}
/** O que a pessoa lê quando nada resolveu. */
function mensagemAmigavel(codigo, idioma = "pt") {
  const c = CODIGOS_FALHA.includes(String(codigo)) ? String(codigo) : "desconhecido";
  return t(`err_${c}`, idioma);
}

module.exports = { classificarErro, repetivel, comRetentativa, mensagemAmigavel, CODIGOS_FALHA };
