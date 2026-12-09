import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:controle_total_premium/utils/finance_voltar_pendente.dart';
import 'package:controle_total_premium/widgets/botoes_baixa_rapida.dart';

/// Baixa rápida à vista (padrão Controle Total, 09/12/2026): a 360 px os
/// botões «Recebido» / «Receber Pix» / «Pago» cabem sem overflow, inclusive
/// com o recuo de 58 px das pendentes do Financeiro.
void main() {
  Future<void> montar(WidgetTester t, Widget filho, {double recuo = 0}) async {
    t.view.physicalSize = const Size(360, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Padding(
          padding: EdgeInsets.fromLTRB(16 + recuo, 16, 16, 16),
          child: Column(children: [filho]),
        ),
      ),
    ));
    await t.pump();
  }

  testWidgets('a receber: Recebido + Receber Pix a 360 px', (t) async {
    var baixas = 0;
    var pix = 0;
    await montar(
      t,
      LinhaBaixaRapida(receita: true, onBaixar: () => baixas++, onPix: () => pix++),
      recuo: 58,
    );
    expect(t.takeException(), isNull);
    expect(find.text('Recebido'), findsOneWidget);
    expect(find.text('Receber Pix'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('baixa.rapida')));
    await t.tap(find.byKey(const ValueKey('baixa.pix')));
    expect(baixas, 1);
    expect(pix, 1);
  });

  testWidgets('a pagar: Pago na largura toda a 360 px', (t) async {
    var baixas = 0;
    await montar(t, LinhaBaixaRapida(receita: false, onBaixar: () => baixas++));
    expect(t.takeException(), isNull);
    expect(find.text('Pago'), findsOneWidget);
    expect(find.text('Receber Pix'), findsNothing);
    expect(t.getSize(find.byKey(const ValueKey('baixa.rapida'))).width, 328);
    await t.tap(find.text('Pago'));
    expect(baixas, 1);
  });

  testWidgets('chips de parcelas 2×…12× cabem a 360 px', (t) async {
    await montar(
      t,
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final q in const [2, 3, 4, 5, 6, 10, 12])
          ChoiceChip(label: Text('$q×'), selected: q == 2, showCheckmark: false),
      ]),
    );
    expect(t.takeException(), isNull);
    expect(find.byType(ChoiceChip), findsNWidgets(7));
  });

  testWidgets('voltar para pendente: folha a 360 px, Cancelar não grava', (t) async {
    t.view.physicalSize = const Size(360, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    DateTime? resultado = DateTime(2000);
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (c) => TextButton(
            onPressed: () async {
              resultado = await voltarLancamentoParaPendente(c, uid: 'u', docId: 'd', dados: {
                'type': 'expense',
                'amount': -250.0,
                'description': 'Aluguel do escritório com nome bem comprido para testar',
              });
            },
            child: const Text('abrir'),
          ),
        ),
      ),
    ));
    await t.tap(find.text('abrir'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.byKey(const ValueKey('pendente.manter')), findsOneWidget);
    expect(find.byKey(const ValueKey('pendente.alterar')), findsOneWidget);
    expect(find.byKey(const ValueKey('pendente.calendario')), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('pendente.data')), '15012027');
    await t.pump();
    expect(find.text('15/01/2027'), findsOneWidget);
    expect(find.text('Alterar para 15/01/2027'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.tap(find.text('Cancelar'));
    await t.pumpAndSettle();
    expect(resultado, isNull);
  });
}
