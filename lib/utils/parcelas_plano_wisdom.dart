import '../services/transaction_save_service.dart';
import 'installment_split.dart';
import 'parcelas_calculo.dart';

/// Plano de parcelas pela regra de gravação do PRÓPRIO WisdomApp.
///
/// A prévia ([ParcelasPrevia], vinda do Controle Total) mostra exatamente o
/// que [TransactionSaveService] vai gravar: total dividido em centavos com a
/// ÚLTIMA parcela absorvendo a diferença ([splitInstallmentsInCents]) e as
/// datas mês a mês a partir da parcela [inicio] ([TransactionSaveService.addMonths]).
/// Sem acréscimo: o WisdomApp não grava acréscimo de parcelamento.
PlanoParcelas planoParcelasWisdom({
  required double valor,
  required int quantidade,
  required int inicio,
  required DateTime dataDaParcelaInicial,
  required bool valorPorParcela,
}) {
  final n = quantidade < 1 ? 1 : quantidade;
  final ini = inicio.clamp(1, n);
  final split = valorPorParcela
      ? [for (var i = 0; i < n; i++) valor]
      : splitInstallmentsInCents(total: valor, installments: n);
  final parcelas = <Parcela>[
    for (var i = 1; i <= n; i++)
      Parcela(
        numero: i,
        total: n,
        valor: split[i - 1],
        vencimento: TransactionSaveService.addMonths(dataDaParcelaInicial, i - ini),
      ),
  ];
  final somaCents = parcelas.fold<int>(0, (s, p) => s + (p.valor * 100).round());
  return PlanoParcelas(
    parcelas: parcelas,
    somaParcelas: somaCents / 100,
    acrescimoTotal: 0,
    valorBase: somaCents / 100,
  );
}
