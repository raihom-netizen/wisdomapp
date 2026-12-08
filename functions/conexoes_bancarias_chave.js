"use strict";

/**
 * CHAVE ÚNICA das conexões bancárias novas do WisdomApp (08/12/2026).
 * ============================================================================
 * Pedido do dono: deixar PREPARADO, igual ao Controle Total, o «aprender» do
 * Open Finance e do Mercado Pago (categoria e cliente/fornecedor que aprendem
 * por CPF/CNPJ/nome da contraparte, receitas do Mercado Pago do usuário com
 * contraparte) — mas DESLIGADO até ele mandar ligar.
 *
 * Desligada (false):
 *   - a callable `ctOpenFinanceCategorias` recusa tudo (failed-precondition);
 *   - a sincronização do Mercado Pago e o webhook do Pluggy funcionam EXATAMENTE
 *     como antes (nenhum campo novo, nenhuma receita nova).
 *
 * Para LIGAR: trocar para `true` AQUI e no app
 * (`lib/constants/conexoes_bancarias.dart` › `kConexoesBancariasLigadas`) e
 * publicar functions ANTES do app.
 */
const CONEXOES_BANCARIAS_LIGADAS = false;

function ligadas() {
  return CONEXOES_BANCARIAS_LIGADAS === true;
}

/** Na callable: chave desligada = recusa com mensagem amigável. */
function exigirLigadas(HttpsError) {
  if (ligadas()) return;
  throw new HttpsError("failed-precondition", "Este recurso ainda não está disponível.");
}

module.exports = { CONEXOES_BANCARIAS_LIGADAS, ligadas, exigirLigadas };
