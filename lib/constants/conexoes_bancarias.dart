/// CHAVE ÚNICA das conexões bancárias novas do WisdomApp (08/12/2026).
///
/// Pedido do dono: deixar PREPARADO, igual ao Controle Total, o «aprender» do
/// Open Finance e do Mercado Pago (categoria e pessoa/empresa que aprendem pelo
/// CPF/CNPJ/nome de quem pagou ou recebeu) — mas ESCONDIDO até ele mandar ligar.
///
/// Com `false`:
///  * nenhum card, botão, menu ou aviso novo de conectar aparece
///    ([ConexoesBancariasPorta] não desenha nada);
///  * [OpenFinanceAprenderService] não chama o servidor;
///  * o que já existia antes (Pluggy do Premium PRO, faixa do Mercado Pago na
///    conta «Mercado Pago», «Conectar banco» desligado nos investimentos)
///    continua exatamente como estava — esta chave não liga nem desliga isso.
///
/// Para LIGAR: `true` aqui E em `functions/conexoes_bancarias_chave.js`;
/// publicar as functions ANTES do app.
const bool kConexoesBancariasLigadas = false;

/// Leitura da chave (com troca só para teste).
class ConexoesBancarias {
  ConexoesBancarias._();

  static bool? _paraTeste;

  /// A chave vale? (em produção = [kConexoesBancariasLigadas]).
  static bool get ligadas => _paraTeste ?? kConexoesBancariasLigadas;

  /// Só para testes: força a chave (null volta ao valor do código).
  // ignore: avoid_setters_without_getters
  static set paraTeste(bool? v) => _paraTeste = v;
}
