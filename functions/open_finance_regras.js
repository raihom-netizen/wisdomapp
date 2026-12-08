/**
 * Regras de categoria do Open Finance — o que o USUÁRIO decidiu.
 * ============================================================================
 * «PIX para MARIA DA SILVA é Diarista», «SMART FIT é Academia». A regra nasce
 * quando ele troca a categoria de um lançamento do banco e escolhe «sempre»;
 * a sincronização (07h/19h, webhook, «Sincronizar agora») aplica nos que chegam.
 *
 * Onde mora: `users/{uid}/settings/open_finance_regras` →
 *   { regras: { "<tipo>|<chave>": { chave, tipo, rotulo, categoria, vezes, ... } } }
 * Um documento só, lido uma vez por sincronização.
 *
 * A chave só é calculada no servidor: o app recebe e devolve o que veio daqui.
 *
 * WisdomApp (08/12/2026): cópia fiel do Controle Total `functions/open_finance_regras.js`.
 * Só é usado com a chave `conexoes_bancarias_chave.js` LIGADA.
 */

"use strict";

const admin = require("firebase-admin");

/** Palavras que dizem COMO o dinheiro andou, não PARA QUEM. */
const RUIDO = new Set([
  "PIX", "ENVIADO", "ENVIADA", "RECEBIDO", "RECEBIDA", "TRANSFERENCIA", "TRANSF",
  "TED", "DOC", "COMPRA", "COMPRAS", "NO", "NA", "EM", "DE", "DO", "DA", "DOS",
  "DAS", "PARA", "PRA", "DEBITO", "DEB", "CREDITO", "CRED", "CARTAO", "ELO",
  "VISA", "MASTER", "MASTERCARD", "QR", "QRCODE", "COD", "CODE", "CHAVE",
  "PAGAMENTO", "PAG", "PGTO", "PAGTO", "BOLETO", "APROVADA", "APROVADO",
  "NACIONAL", "INTERNACIONAL", "AUTOMATICO", "AUTOMATICA", "AGENDADO",
  "AGENDADA", "ENVIO", "RECEBIMENTO", "SAIDA", "ENTRADA", "PARC", "PARCELA",
  "BR", "SAO", "PAULO", "BRA", "BRASIL",
  // Descrição montada quando o banco não manda o nome («Pix enviado · CNPJ
  // 00.***.***/6801-97»): documento não é pessoa, não pode virar chave.
  "CNPJ", "CPF",
]);

function normalizar(s) {
  return String(s || "")
    .normalize("NFD")
    .replace(/[̀-ͯ]/g, "")
    .toUpperCase()
    .replace(/[^A-Z0-9 ]+/g, " ")
    .replace(/\s+/g, " ")
    .trim();
}

function palavras(s) {
  return normalizar(s)
    .replace(/[0-9]+/g, " ")
    .split(" ")
    .filter((p) => p.length >= 2);
}

/**
 * Chave do lançamento. O CPF vem primeiro: cada Pix tem um destino, e duas
 * pessoas com o mesmo nome não podem dividir a mesma regra (dono, 08/11/2026).
 * Sem CPF, vale `chaveSemCpf`.
 */
function chaveDe({ contraparteNome, descricao, contraparteDocMasked } = {}) {
  const doc = chaveDoDocumento(contraparteDocMasked);
  if (doc.length === 11) {
    const nome = palavras(contraparteNome);
    // Sem nome do banco, o nome costuma estar na descrição («Pix enviado
    // Isabelle Cardoso…»): rótulo legível. A CHAVE continua sendo o CPF.
    const daDescricao = palavras(descricao).filter((p) => !RUIDO.has(p));
    let rotulo = `CPF ${String(contraparteDocMasked).trim()}`;
    if (nome.join("").length >= 3) rotulo = nome.slice(0, 6).join(" ");
    else if (daDescricao.join("").length >= 3) rotulo = daDescricao.slice(0, 6).join(" ");
    return { chave: `C:${doc}`, rotulo };
  }
  return chaveSemCpf({ contraparteNome, descricao, contraparteDocMasked });
}

/**
 * Todas as chaves em que uma regra deste lançamento pode estar, da mais exata
 * para a menos: a de `chaveDe`, a do documento e a antiga pelo nome ou descrição.
 * A última mantém valendo as regras criadas antes de o CPF ter prioridade.
 */
function chavesParaRegra(dados = {}) {
  const doc = chaveDoDocumento(dados.contraparteDocMasked);
  return [...new Set([
    chaveDe(dados).chave,
    doc ? `C:${doc}` : "",
    chaveSemCpf(dados).chave,
  ].filter(Boolean))];
}

/** Regra de maior prioridade entre as `chaves`, ou null. */
function primeiraRegra(regras, { tipo, chaves }) {
  for (const chave of chaves || []) {
    const regra = regraPara(regras, { tipo, chave });
    if (regra) return { regra, chave };
  }
  return null;
}

/**
 * Chave de um lançamento já gravado. A gravada vale, a não ser que ele tenha
 * CPF: quem foi gravado com o nome («P:») antes dessa prioridade passa para «C:».
 */
function chaveDoRegistro(d = {}, descricao = "") {
  const temCpf = chaveDoDocumento(d.contraparteDocMasked).length === 11;
  if (d.categoriaChave && !temCpf) {
    const chave = String(d.categoriaChave);
    return { chave, rotulo: String(d.categoriaRotulo || d.contraparteNome || chave.slice(2)) };
  }
  return chaveDe({
    contraparteNome: d.contraparteNome || "",
    descricao,
    contraparteDocMasked: d.contraparteDocMasked || "",
  });
}

/**
 * Pela pessoa/estabelecimento quando o banco mandou o nome («P:MARIA DA SILVA»),
 * senão pela descrição sem as palavras de forma de pagamento («D:SMART FIT»).
 * "" = não dá para reconhecer («PIX ENVIADO»).
 */
function chaveSemCpf({ contraparteNome, descricao, contraparteDocMasked } = {}) {
  const nome = palavras(contraparteNome);
  if (nome.join("").length >= 3) {
    return { chave: `P:${nome.slice(0, 5).join(" ").slice(0, 60)}`, rotulo: nome.slice(0, 6).join(" ") };
  }
  const desc = palavras(descricao).filter((p) => !RUIDO.has(p));
  if (desc.join("").length >= 3) {
    return { chave: `D:${desc.slice(0, 5).join(" ").slice(0, 60)}`, rotulo: desc.slice(0, 6).join(" ") };
  }
  // Pix sem nome («DEB PIX CHAVE») mas com o CNPJ mascarado. Vem por último: o
  // CNPJ muda de filial para filial e o nome da rede agrupa melhor.
  const doc = chaveDoDocumento(contraparteDocMasked);
  if (doc) {
    const bruto = String(contraparteDocMasked || "").trim();
    return { chave: `C:${doc}`, rotulo: (bruto.indexOf("/") >= 0 ? "CNPJ " : "CPF ") + bruto };
  }
  return { chave: "", rotulo: "" };
}

/**
 * Documento mascarado → parte da chave («***.456.789-**» → «***456789**»).
 * Só vale com pelo menos 4 dígitos à vista; menos que isso não separa pessoas.
 */
function chaveDoDocumento(docMasked) {
  const s = String(docMasked || "").replace(/[•xX]/g, "*").replace(/[^0-9*]/g, "");
  if (s.length !== 11 && s.length !== 14) return "";
  if (s.replace(/\*/g, "").length < 4) return "";
  return s;
}

function idDaRegra(tipo, chave) {
  return `${tipo === "income" ? "income" : "expense"}|${chave}`;
}

const CACHE = new Map();
const VALIDADE_MS = 60 * 1000;

async function carregar(db, uid, { semCache = false } = {}) {
  const agora = Date.now();
  const c = CACHE.get(uid);
  if (!semCache && c && agora - c.em < VALIDADE_MS) return c.regras;
  let regras = {};
  try {
    const snap = await db.doc(`users/${uid}/settings/open_finance_regras`).get();
    const d = snap.exists ? snap.data() || {} : {};
    regras = d.regras && typeof d.regras === "object" ? d.regras : {};
  } catch (e) {
    console.warn("[regras OF] carregar:", (e && e.message) || e);
  }
  CACHE.set(uid, { regras, em: agora });
  return regras;
}

/** Regra que vale para o lançamento, ou null. */
function regraPara(regras, { tipo, chave }) {
  if (!chave || !regras) return null;
  const r = regras[idDaRegra(tipo, chave)];
  return r && r.categoria ? r : null;
}

/** Soma uma aplicação na regra (quantos lançamentos ela já categorizou). */
async function contarAplicacoes(db, uid, contagem) {
  const ids = Object.keys(contagem || {});
  if (!ids.length) return;
  const dados = {};
  for (const id of ids) {
    dados[id] = {
      aplicadasPeloBanco: admin.firestore.FieldValue.increment(contagem[id]),
      ultimaAplicacaoEm: admin.firestore.FieldValue.serverTimestamp(),
    };
  }
  try {
    await db.doc(`users/${uid}/settings/open_finance_regras`).set({ regras: dados }, { merge: true });
  } catch (e) {
    console.warn("[regras OF] contar:", (e && e.message) || e);
  }
}

function limparCache(uid) {
  if (uid) {
    CACHE.delete(uid);
    CACHE_PARCEIROS.delete(uid);
  } else {
    CACHE.clear();
    CACHE_PARCEIROS.clear();
  }
}

// ── Fornecedor/cliente que APRENDE (dono, 04/12/2026) ─────────────────────
// «Pix para MARIA (CPF ***.123.456-**) é a fornecedora Maria Diarista»: quando
// o usuário liga um lançamento do banco/Mercado Pago a um cadastro, os
// iguais e os próximos da sincronização já entram ligados. Mesmo documento
// das regras, mapa próprio `parceiros` (não mexe na regra de categoria).
const CACHE_PARCEIROS = new Map();

async function carregarParceiros(db, uid, { semCache = false } = {}) {
  const agora = Date.now();
  const c = CACHE_PARCEIROS.get(uid);
  if (!semCache && c && agora - c.em < VALIDADE_MS) return c.parceiros;
  let parceiros = {};
  try {
    const snap = await db.doc(`users/${uid}/settings/open_finance_regras`).get();
    const d = snap.exists ? snap.data() || {} : {};
    parceiros = d.parceiros && typeof d.parceiros === "object" ? d.parceiros : {};
  } catch (e) {
    console.warn("[regras OF] parceiros:", (e && e.message) || e);
  }
  CACHE_PARCEIROS.set(uid, { parceiros, em: agora });
  return parceiros;
}

/** Fornecedor/cliente aprendido para as chaves (a primeira que tiver), ou null. */
function parceiroPara(parceiros, { tipo, chaves }) {
  if (!parceiros) return null;
  for (const k of chaves || []) {
    if (!k) continue;
    const p = parceiros[idDaRegra(tipo, k)];
    if (p && p.parceiroId) return p;
  }
  return null;
}

/** Campos do lançamento para o parceiro aprendido. */
function camposDoParceiro(p) {
  if (!p || !p.parceiroId) return {};
  return {
    parceiroId: String(p.parceiroId),
    parceiroNome: String(p.parceiroNome || ""),
    parceiroTipo: String(p.parceiroTipo || ""),
    parceiroOrigem: "regra",
  };
}

module.exports = {
  RUIDO,
  normalizar,
  chaveDe,
  chavesParaRegra,
  primeiraRegra,
  chaveDoRegistro,
  chaveDoDocumento,
  idDaRegra,
  carregar,
  regraPara,
  contarAplicacoes,
  limparCache,
  carregarParceiros,
  parceiroPara,
  camposDoParceiro,
};
