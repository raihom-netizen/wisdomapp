import '../services/ios_payments_gate.dart';

/// Apple 2.3.10 e 2.1(b) (rejeição de 24/12/2026, build 54): no app NATIVO do
/// iPhone/iPad nenhum texto pode citar outra plataforma (Android, Google Play),
/// a beta (TestFlight) nem forma de pagamento.
final RegExp kProibidoNoIos = RegExp(
  r'android|google\s*play|play\s*store|\bapk\b|testflight|mercado\s*pago|\bpix\b|cart[aã]o de cr[eé]dito',
  caseSensitive: false,
);

/// Texto que vem do SERVIDOR (avisos, novidades): no iPhone tira as linhas que
/// citam algo proibido. Android e web recebem o texto inteiro.
String textoRemotoParaPlataforma(String texto) {
  if (!IosPaymentsGate.isIosNative || !IosPaymentsGate.shouldHidePayments) return texto;
  if (!kProibidoNoIos.hasMatch(texto)) return texto;
  return texto
      .split('\n')
      .where((l) => !kProibidoNoIos.hasMatch(l))
      .join('\n')
      .trim();
}
