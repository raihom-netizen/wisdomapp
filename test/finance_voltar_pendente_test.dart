import 'package:controle_total_premium/utils/finance_voltar_pendente.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('data digitada do novo vencimento', () {
    expect(dataDigitadaVencimento('09/01/2027'), DateTime(2027, 1, 9));
    expect(dataDigitadaVencimento('31/02/2027'), isNull);
    expect(dataDigitadaVencimento('9/1/2027'), isNull);
    expect(dataDigitadaVencimento('15/13/2027'), isNull);
  });
}
