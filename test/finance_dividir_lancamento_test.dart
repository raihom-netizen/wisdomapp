import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:controle_total_premium/services/finance_dividir_lancamento_service.dart';
import 'package:controle_total_premium/screens/finance_dividir_lancamento_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final base = <String, dynamic>{
    'type': 'income',
    'status': 'pending',
    'amount': 500.0,
    'description': 'Joao - servico',
    'category': 'Servicos',
    'parceiroId': 'p1',
    'financeAccountId': 'banco1',
    'date': Timestamp.fromDate(DateTime(2026, 12, 9)),
    'receiptUrl': 'x',
  };

  test('500 em 2x: original vira 1/2 e nasce a 2/2 com o mesmo cliente', () {
    final w = FinanceDividirLancamentoService.escritas(base,
        plano: [(valor: 250, vencimento: DateTime(2026, 12, 9)), (valor: 250, vencimento: DateTime(2027, 1, 9))],
        grupoId: 'g');
    expect(w.original['amount'], 250);
    expect(w.original['installmentIndex'], 1);
    expect(w.original['installmentCount'], 2);
    expect(w.novas, hasLength(1));
    final n = w.novas.single;
    expect(n['amount'], 250);
    expect(n['status'], 'pending');
    expect(n['parceiroId'], 'p1');
    expect(n['financeAccountId'], 'banco1');
    expect(n['installmentIndex'], 2);
    expect(n['installmentGroupId'], 'g');
    expect(n.containsKey('receiptUrl'), isFalse);
    expect((n['date'] as Timestamp).toDate(), DateTime(2027, 1, 9));
  });

  test('nao divide pago, venda, recorrente nem com 1 parcela', () {
    expect(FinanceDividirLancamentoService.aceita({...base, 'status': 'paid'}), isFalse);
    expect(FinanceDividirLancamentoService.aceita({...base, 'vendaId': 'v'}), isFalse);
    expect(FinanceDividirLancamentoService.aceita({...base, 'recurrence': 'monthly'}), isFalse);
    expect(
        () => FinanceDividirLancamentoService.escritas(base,
            plano: [(valor: 500, vencimento: DateTime(2026, 12, 9))], grupoId: 'g'),
        throwsStateError);
  });

  test('parcela de parcelado antigo guarda de onde veio', () {
    final w = FinanceDividirLancamentoService.escritas({...base, 'installmentIndex': 3, 'installmentCount': 10},
        plano: [(valor: 100, vencimento: DateTime(2026, 12, 9)), (valor: 400, vencimento: DateTime(2027, 1, 9))],
        grupoId: 'g');
    expect(w.original['description'], 'Joao - servico · parcela 3/10 dividida');
  });

  test('WisdomApp: nao divide deposito de meta nem pagamento de fatura', () {
    expect(FinanceDividirLancamentoService.aceita({...base, 'goalId': 'm1'}), isFalse);
    expect(FinanceDividirLancamentoService.aceita({...base, 'faturaPagamento': true}), isFalse);
    expect(FinanceDividirLancamentoService.aceita(base), isTrue);
  });

  testWidgets('tela de dividir a 360 px: 2x por padrao, 3x muda a previa', (t) async {
    t.view.physicalSize = const Size(360, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: FinanceDividirLancamentoPage(uid: 'u', docId: 'd', dados: base),
    ));
    await t.pump();
    expect(t.takeException(), isNull);
    expect(find.text('Dividir em 2x'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('parcelas.3')));
    await t.pump();
    expect(t.takeException(), isNull);
    expect(find.text('Dividir em 3x'), findsOneWidget);
    await t.scrollUntilVisible(find.byKey(const ValueKey('parcela.3')), 200,
        scrollable: find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).first);
    expect(find.byKey(const ValueKey('parcela.3')), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
