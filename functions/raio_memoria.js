'use strict';

/**
 * Raio inteligente — MEMÓRIA PRÓPRIA por usuário (dono, 18/12/2026).
 *
 * Fatos e preferências que a pessoa contou («lembre que o culto de jovens é
 * sábado 19h», «prefiro relatório em PDF», «a tesoureira é a Maria»). O Raio
 * usa nas próximas conversas (vai como contexto para a IA) e a pessoa vê e
 * apaga quando quiser («o que você lembra de mim?», «esqueça …», tela
 * 🧠 Memória do Raio).
 *
 * Segurança: NUNCA guarda CPF, senha, cartão, conta bancária nem números
 * longos (`pareceSensivel`). Só o próprio usuário e o servidor leem.
 *
 * Puro e AUTOCONTIDO (pt · en · es): portável para os 4 projetos.
 */
const { semAcento } = require('./raio_rotina');

const MAX_FATOS = 50;
const MAX_TEXTO_FATO = 200;
function memoriaVazia() {
  return { itens: [] };
}
function normalizarMemoria(d) {
  const itens = Array.isArray(d?.itens) ? d.itens : [];
  return {
    itens: itens
      .filter((f) => f && typeof f.texto === "string" && f.texto.trim())
      .map((f) => ({ id: String(f.id || idDe(f.texto)), texto: String(f.texto), em: Number(f.em) || 0, origem: f.origem === "aprendido" ? "aprendido" : "usuario" })),
  };
}
/** Id curto e estável do texto (FNV-1a). */
function idDe(texto) {
  let h = 0x811c9dc5;
  for (const ch of semAcento(texto)) {
    h ^= ch.charCodeAt(0);
    h = Math.imul(h, 0x01000193) >>> 0;
  }
  return h.toString(36);
}
const RE_SENSIVEL_PALAVRA = /\b(cpf|rg|cnh|senha|senhas|password|passcode|contrasena|clave|pin|cvv|cvc|token|cartao de credito|cartao|tarjeta|credit card|card number|agencia|conta corrente|conta bancaria|numero da conta|bank account|cuenta bancaria|chave pix|pix key|iban|swift|routing)\b/;
/** CPF/CNPJ/cartão/telefone/conta: 9+ dígitos, mesmo com pontos e traços. */
const RE_NUMERO_LONGO = /(\d[\s.\-/]?){9,}/;
function pareceSensivel(texto) {
  const s = semAcento(texto);
  return RE_SENSIVEL_PALAVRA.test(s) || RE_NUMERO_LONGO.test(s);
}
function limparFato(s) {
  return String(s || "")
    .replace(/^[\s:,\-–«"']+|[\s«»"'.!]+$/g, "")
    .replace(/\s+/g, " ")
    .trim()
    .slice(0, MAX_TEXTO_FATO);
}
/**
 * Frase → comando de memória (pt/en/es), ou null. Feito sobre o texto sem
 * acento, mas o fato guardado mantém os acentos do original.
 */
function detectarComando(texto) {
  const original = String(texto || "").trim();
  const s = semAcento(original).replace(/[?!.]+$/g, "").trim();
  if (!s)
    return null;
  if (/^(esquec(er|a|e)|apag(ar|ue|a)|zer(ar|e)|limp(ar|e)|forget|olvid(a|ar)|borra(r)?)\s+(a\s+|la\s+|my\s+|mi\s+)?(minha\s+|tu\s+|sua\s+)?(rotina|routine|habitos|habits)\b/.test(s)) {
    return { tipo: "rotina_esquecer" };
  }
  if (/^(par(ar|e) de aprender|pausar (o )?aprendizado|stop learning|deja(r)? de aprender)\b/.test(s))
    return { tipo: "rotina_pausar" };
  if (/^(voltar a aprender|volte a aprender|learn again|volver a aprender)\b/.test(s))
    return { tipo: "rotina_retomar" };
  if (/^(esquec(a|e|er)|forget|olvida(r)?)\s+(tudo|toda (a |sua )?memoria|everything|all|todo)\b/.test(s) ||
    /^(apag(ue|a|ar)|limp(e|a|ar)|zer(e|a|ar)) (a |sua |tua |toda a )?memoria\b/.test(s)) {
    return { tipo: "esquecer_tudo" };
  }
  if (/^(o )?que (voce|vc|tu) (lembra|sabe|aprendeu|guardou) (de|sobre|comigo)/.test(s) ||
    /^(minha memoria|memoria do raio|sua memoria|o que voce lembra)\b/.test(s) ||
    /^what do you (remember|know) about me/.test(s) ||
    /^(que|lo que) (recuerdas|sabes) (de|sobre) mi/.test(s)) {
    return { tipo: "listar" };
  }
  // «Lembre que …» / «remember …» / «recuerda que …» e «guarde/anote na memória: …».
  // Verbo solto («anote o dízimo de 100», «grave um vídeo») NÃO é memória.
  const lembrar = original.match(/^\s*(?:lembr(?:e|a|ar)(?:-se)?|recuerd(?:a|e|ar))\s+(?:de\s+)?que\b\s*[:,-]?\s*([\s\S]*)$/i) ||
    original.match(/^\s*(?:remember|note)\b(?:\s+that)?\s*[:,-]?\s*([\s\S]*)$/i) ||
    original.match(/^\s*(?:guard(?:e|a|ar)|anot(?:e|a|ar)|grav(?:e|a|ar)|memoriz(?:e|a|ar)|apunt(?:a|e|ar))\s+(?:na|en|in)\s+(?:sua\s+|tu\s+|your\s+)?(?:mem[oó]ria|memory)\b\s*(?:que\b|that\b)?\s*[:,-]?\s*([\s\S]*)$/i);
  if (lembrar) {
    if (/^\s*(remind me|recu[eé]rdame)\b/i.test(original))
      return null;
    return { tipo: "lembrar", fato: limparFato(lembrar[1] || "") };
  }
  // «Esqueça …» / «forget …» / «olvida …» e «apague/remova da memória …».
  const esquecer = original.match(/^\s*(?:esque(?:ça|ca|ce|cer)|forget|olvid(?:a|ar))\b(?:\s+(?:que|o que|isso de|that|about|lo de))?\s*[:,-]?\s*([\s\S]+)$/i) ||
    original.match(/^\s*(?:apag(?:ue|a|ar)|remov(?:a|e|er)|borr(?:a|ar)|delete)\s+(?:da|de la|de|from)\s+(?:sua\s+|tu\s+|your\s+)?(?:mem[oó]ria|memory)\b\s*[:,-]?\s*([\s\S]+)$/i);
  if (esquecer) {
    const termo = limparFato(esquecer[1] || "");
    if (termo)
      return { tipo: "esquecer", termo };
  }
  return null;
}
/** Guarda o fato (sem duplicar). `null` quando é sensível ou vazio. */
function lembrar(mem, textoFato, agoraMs, origem = "usuario") {
  const texto = limparFato(textoFato);
  if (texto.length < 3 || pareceSensivel(texto))
    return null;
  const alvo = semAcento(texto);
  const itens = [...mem.itens];
  const i = itens.findIndex((f) => {
    const s = semAcento(f.texto);
    return s === alvo || (s.length > 12 && alvo.includes(s)) || (alvo.length > 12 && s.includes(alvo));
  });
  if (i >= 0) {
    const fato = { ...itens[i], texto, em: agoraMs };
    itens.splice(i, 1);
    itens.push(fato);
    return { memoria: { itens }, fato, novo: false };
  }
  const fato = { id: idDe(texto + agoraMs), texto, em: agoraMs, origem };
  itens.push(fato);
  while (itens.length > MAX_FATOS)
    itens.shift(); // sai o mais antigo
  return { memoria: { itens }, fato, novo: true };
}
/** Esquece pelo id OU pelo termo (todos os fatos que contêm o termo). */
function esquecer(mem, idOuTermo) {
  const k = String(idOuTermo || "").trim();
  if (!k)
    return { memoria: mem, removidos: [] };
  const porId = mem.itens.filter((f) => f.id === k);
  const termo = semAcento(k);
  const removidos = porId.length ? porId : mem.itens.filter((f) => termo.length >= 3 && semAcento(f.texto).includes(termo));
  const ids = new Set(removidos.map((f) => f.id));
  return { memoria: { itens: mem.itens.filter((f) => !ids.has(f.id)) }, removidos };
}
/** Bloco para o sistema da IA (sempre curto). */
function contextoParaIa(mem, rotina = []) {
  const fatos = (mem?.itens || []).slice(-20).map((f) => `- ${f.texto}`);
  const partes = [];
  if (fatos.length)
    partes.push("MEMÓRIA DO RAIO (fatos que este usuário pediu para lembrar — use quando fizer sentido):", ...fatos);
  if (rotina.length)
    partes.push("ROTINA DO USUÁRIO (assuntos que mais consulta):", ...rotina.map((r) => `- ${r}`));
  return partes.join("\n").slice(0, 1800);
}

module.exports = { memoriaVazia, normalizarMemoria, idDe, pareceSensivel, detectarComando, lembrar, esquecer, contextoParaIa, MAX_FATOS, MAX_TEXTO_FATO };
