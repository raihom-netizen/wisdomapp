/**
 * Classifica um lançamento do Open Finance: forma de pagamento, sentido e com
 * QUEM foi (nome da pessoa/estabelecimento), além das parcelas.
 * ============================================================================
 * O banco manda isso de dois jeitos, e os dois aparecem nos dados reais:
 *  - dentro do nome do lançamento, depois de uma barra:
 *      «Transferência enviada|MARIA DA SILVA», «Compra no débito|PADARIA»;
 *  - em campos próprios (`partie_*`, `type`) que antes eram descartados
 *    ao gravar — a Caixa manda só «PIX ENVIADO», «DEB PIX CHAVE».
 *
 * É o que alimenta os relatórios «PIX e transferências por pessoa», «débito
 * por estabelecimento» e «parcelamentos» (app e Telegram). Puro: sem Firestore,
 * testável com os padrões reais.
 *
 * WisdomApp (08/12/2026): cópia fiel do Controle Total `functions/open_finance_classificar.js`.
 */

"use strict";

function semAcento(s) {
  return String(s || "").normalize("NFD").replace(/[̀-ͯ]/g, "").toUpperCase();
}

/** Nome legível: «MARIA DA SILVA», sem sobra de documento, banco ou máscara. */
function limparNome(bruto) {
  let s = String(bruto || "").replace(/\s+/g, " ").trim();
  if (!s) return "";
  // «NOME - •••.123.456-•• - BANCO X» → «NOME».
  const partes = s.split(/\s+-\s+|\s+\|\s+/);
  if (partes.length > 1 && /[\d•*]/.test(partes.slice(1).join(" "))) s = partes[0];
  s = s.replace(/[•*]{2,}[\d.\-/•*]*/g, "").replace(/\b\d{3}\.?\d{3}\.?\d{3}-?\d{2}\b/g, "");
  // «61.694.373 LEONARDO JOSE COUTINHO DA SILVA» → «LEONARDO JOSE COUTINHO DA
  // SILVA»: alguns bancos grudam um número (conta, doc parcial, código) antes
  // do nome dentro do mesmo campo — sem isto o nome saía com lixo na frente.
  s = s.replace(/^\d[\d.\-/•*]{3,}\s+(?=[A-Za-zÀ-ÿ])/, "");
  s = s.replace(/\s{2,}/g, " ").replace(/[\s\-–|·,]+$/, "").trim();
  return s.length >= 2 ? s.toUpperCase() : "";
}

function mascararDocumento(doc) {
  const d = String(doc || "").replace(/\D/g, "");
  if (d.length === 11) return `***.${d.slice(3, 6)}.${d.slice(6, 9)}-**`;
  if (d.length === 14) return `${d.slice(0, 2)}.***.***/${d.slice(8, 12)}-${d.slice(12)}`;
  return "";
}

/**
 * Documento COMPLETO da contraparte, formatado, para o dono do extrato ver
 * (pedido de 14/11/2026). CPF que o banco manda com 14 dígitos (zeros na
 * frente, pessoa física — Caixa) vira CPF de 11. A máscara continua sendo a
 * chave das regras de categoria; este campo é só para a tela.
 */
function documentoCompleto(doc, tipo = "") {
  let d = String(doc || "").replace(/\D/g, "");
  if (d.length === 14 && tipo === "PF" && d.startsWith("000")) d = d.slice(3);
  if (d.length === 11) return { digitos: d, formatado: `${d.slice(0, 3)}.${d.slice(3, 6)}.${d.slice(6, 9)}-${d.slice(9)}`, tipo: "CPF" };
  if (d.length === 14) {
    return { digitos: d, formatado: `${d.slice(0, 2)}.${d.slice(2, 5)}.${d.slice(5, 8)}/${d.slice(8, 12)}-${d.slice(12)}`, tipo: "CNPJ" };
  }
  return { digitos: "", formatado: "", tipo: "" };
}

/** `partie_person_type` → "PF" | "PJ" | "". */
function tipoPessoa(v) {
  const s = String(v || "").toUpperCase();
  if (s === "PESSOA_NATURAL" || s === "PF" || s === "NATURAL") return "PF";
  if (s === "PESSOA_JURIDICA" || s === "PJ" || s === "JURIDICA") return "PJ";
  return "";
}

/**
 * Rótulo do documento mascarado para a TELA. CPF que o banco mandou com 14
 * dígitos («00.xxx.xxx/3792-65», pessoa física) aparecia como «CNPJ»: vira
 * «CPF ***.**3.792-65». A máscara gravada não muda (é chave de regra/nome).
 */
function rotuloDoDocumento(docMasked, tipo = "") {
  const s = String(docMasked || "").trim();
  if (!s) return "";
  const m = s.match(/^00\.\*{3}\.\*{3}\/(\d)(\d{3})-(\d{2})$/);
  if (m && tipo === "PF") return `CPF ***.**${m[1]}.${m[2]}-${m[3]}`;
  return (s.indexOf("/") >= 0 ? "CNPJ " : "CPF ") + s;
}

/** `type` do padrão Open Finance Brasil → forma do app. */
const TIPO_OF = {
  PIX: "pix",
  TED: "ted",
  DOC: "doc",
  TRANSFERENCIA_MESMA_INSTITUICAO: "transferencia",
  BOLETO: "boleto",
  CONVENIO_ARRECADACAO: "boleto",
  CARTAO: "debito",
  SAQUE: "saque",
  DEPOSITO: "deposito",
  FOLHA_PAGAMENTO: "salario",
  PORTABILIDADE_SALARIO: "salario",
  RENDIMENTO_APLIC_FINANCEIRA: "investimento",
  RESGATE_APLIC_FINANCEIRA: "investimento",
  PACOTE_TARIFA_SERVICOS: "tarifa",
  TARIFA_SERVICOS_AVULSOS: "tarifa",
  ENCARGOS_JUROS_CHEQUE_ESPECIAL: "tarifa",
  OPERACAO_CREDITO: "emprestimo",
};

const ROTULOS = {
  pix: "PIX",
  transferencia: "Transferência",
  ted: "TED",
  doc: "DOC",
  debito: "Débito",
  credito: "Cartão de crédito",
  boleto: "Boleto",
  fatura: "Pagamento de fatura",
  tarifa: "Tarifas e juros",
  saque: "Saque",
  deposito: "Depósito",
  salario: "Salário",
  investimento: "Investimento",
  emprestimo: "Empréstimo",
  outro: "Outros",
};

/** Formas em que «com quem» é uma PESSOA/conta (relatório por pessoa). */
const FORMAS_PESSOA = new Set(["pix", "transferencia", "ted", "doc"]);

/**
 * @param {object} p
 * @param {string} p.descricao  nome do lançamento (pode ter «|NOME» ou «· NOME»)
 * @param {"income"|"expense"} p.tipo
 * @param {boolean} [p.cartao]  veio do segmento de cartão de crédito
 * @param {object} [p.bruto]    lançamento cru da API (campos `partie_*`, `type`…)
 * @param {number} [p.parcela] @param {number} [p.parcelas]
 */
function classificar({ descricao = "", tipo = "expense", cartao = false, bruto = null, parcela, parcelas } = {}) {
  const desc = String(descricao || "");
  // Contraparte embutida no nome: «BASE|NOME» ou «BASE · NOME».
  let base = desc;
  let nomeNoTexto = "";
  const barra = desc.indexOf("|");
  if (barra >= 0) {
    base = desc.slice(0, barra);
    nomeNoTexto = desc.slice(barra + 1);
  } else if (desc.indexOf(" · ") >= 0) {
    const i = desc.indexOf(" · ");
    base = desc.slice(0, i);
    nomeNoTexto = desc.slice(i + 3);
  }
  const b = semAcento(base);
  const r = bruto && typeof bruto === "object" ? bruto : {};
  const tipoOf = semAcento(r.type || r.transaction_type || "").replace(/\s+/g, "_");

  let forma = TIPO_OF[tipoOf] || "";
  if (cartao) forma = "credito";
  if (!forma) {
    if (/\bPIX\b/.test(b)) forma = "pix";
    else if (/PAGAMENTO DE FATURA|PAG(TO)? FATURA|FATURA CARTAO/.test(b)) forma = "fatura";
    else if (/\bTED\b/.test(b)) forma = "ted";
    else if (/\bDOC\b/.test(b)) forma = "doc";
    else if (/COMPRA (NO )?(CARTAO )?DEBITO|COMPRA DEB|DEBITO VISA|DEBITO MASTER|ELO DEBITO/.test(b)) forma = "debito";
    else if (/COMPRA (NO )?CREDITO/.test(b)) forma = "credito";
    else if (/BOLETO|CONVENIO|ARRECADACAO/.test(b)) forma = "boleto";
    else if (/TARIFA|ANUIDADE|\bIOF\b|JUROS|MULTA|ENCARGO/.test(b)) forma = "tarifa";
    else if (/\bSAQUE\b/.test(b)) forma = "saque";
    else if (/SALARIO|FOLHA/.test(b)) forma = "salario";
    else if (/RENDIMENTO|APLICACAO|RESGATE|\bCDB\b|POUPANCA|INVEST/.test(b)) forma = "investimento";
    else if (/VALOR ADICIONADO|DEPOSITO/.test(b)) forma = "deposito";
    else if (/TRANSF/.test(b)) forma = "transferencia";
    else forma = "outro";
  }

  // Sentido: o texto do banco manda («enviado», «recebido», «DEB», «CRED»);
  // sem ele, o tipo do lançamento.
  let fluxo = tipo === "income" ? "recebido" : "enviado";
  if (/RECEBID|\bCRED\b|CREDITO TRANSF|ENTRADA/.test(b)) fluxo = "recebido";
  else if (/ENVIAD|\bDEB\b|PAGAMENTO|SAIDA|QR COD/.test(b)) fluxo = "enviado";

  const nomeCampo = r.partie_name || r.partie_person_name || r.counter_part_name ||
    r.counterpart_name || (r.partie && (r.partie.name || r.partie.person_name)) || "";
  const contraparteNome = limparNome(nomeCampo) || limparNome(nomeNoTexto);
  const docCru = r.partie_cnpj_cpf || r.partie_document || (r.partie && (r.partie.cnpj_cpf || r.partie.document)) || "";
  const contraparteDocMasked = mascararDocumento(docCru);
  // PESSOA_NATURAL com 14 dígitos = CPF com zeros na frente (Caixa): a
  // máscara (e a chave das regras) continua a mesma; só o RÓTULO muda.
  const contraparteTipoPessoa = tipoPessoa(r.partie_person_type || (r.partie && r.partie.person_type));
  const completo = documentoCompleto(docCru, contraparteTipoPessoa);

  // Parcelas: campos do cartão ou «PARC 02/10» no texto.
  let pAtual = Number(parcela) || 0;
  let pTotal = Number(parcelas) || 0;
  if (!(pTotal > 1)) {
    const m = semAcento(desc).match(/\bPARC(?:ELA)?\.?\s*(\d{1,2})\s*(?:\/|DE)\s*(\d{1,2})\b/) ||
      (forma === "credito" ? semAcento(desc).match(/\b(\d{1,2})\/(\d{1,2})\s*$/) : null);
    if (m && Number(m[2]) > 1 && Number(m[1]) <= Number(m[2])) {
      pAtual = Number(m[1]);
      pTotal = Number(m[2]);
    }
  }

  return {
    formaPagamento: forma,
    formaPagamentoRotulo: ROTULOS[forma] || ROTULOS.outro,
    fluxo,
    contraparteNome,
    contraparteDocMasked,
    contraparteDoc: completo.formatado || null,
    contraparteDocTipo: completo.tipo || null,
    parcelaAtual: pTotal > 1 ? pAtual || 1 : null,
    parcelasTotal: pTotal > 1 ? pTotal : null,
    contraparteTipoPessoa: contraparteTipoPessoa || null,
    classificacaoV: 1,
  };
}

module.exports = { classificar, limparNome, mascararDocumento, documentoCompleto, tipoPessoa, rotuloDoDocumento, ROTULOS, FORMAS_PESSOA };
