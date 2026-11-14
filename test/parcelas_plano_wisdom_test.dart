import 'package:controle_total_premium/services/transaction_save_service.dart';
import 'package:controle_total_premium/utils/installment_split.dart';
import 'package:controle_total_premium/utils/parcelas_plano_wisdom.dart';
import 'package:flutter_test/flutter_test.dart';

/// A prévia das parcelas mostra o MESMO que a gravação grava.
void main() {
  test('total dividido: última parcela leva o centavo, como na gravação', () {
    final p = planoParcelasWisdom(
      valor: 100,
      quantidade: 3,
      inicio: 1,
      dataDaParcelaInicial: DateTime(2026, 1, 31),
      valorPorParcela: false,
    );
    expect(p.parcelas.map((e) => e.valor), splitInstallmentsInCents(total: 100, installments: 3));
    expect(p.somaParcelas, 100);
    expect(p.parcelas[1].vencimento, TransactionSaveService.addMonths(DateTime(2026, 1, 31), 1));
  });

  test('começando na parcela 3: a data escolhida é a da parcela 3', () {
    final d = DateTime(2026, 5, 10);
    final p = planoParcelasWisdom(
      valor: 50,
      quantidade: 5,
      inicio: 3,
      dataDaParcelaInicial: d,
      valorPorParcela: true,
    );
    final criadas = p.aPartirDe(3);
    expect(criadas.length, 3);
    expect(criadas.first.vencimento, d);
    expect(criadas.last.vencimento, TransactionSaveService.addMonths(d, 2));
    expect(p.somaDe(3), 150);
  });
}
