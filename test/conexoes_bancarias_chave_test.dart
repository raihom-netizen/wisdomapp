import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:controle_total_premium/constants/conexoes_bancarias.dart';
import 'package:controle_total_premium/services/open_finance_aprender_service.dart';
import 'package:controle_total_premium/widgets/conexoes_bancarias_porta.dart';

/// Chave das conexões bancárias novas (porte CT, 08/12/2026): DESLIGADA, nada
/// de conectar aparece e nada é pedido ao servidor.
void main() {
  tearDown(() => ConexoesBancarias.paraTeste = null);

  const doBanco = <String, dynamic>{
    'source': 'mercadopago_extrato',
    'category': 'Outros',
    'type': 'expense',
  };

  test('a chave sai DESLIGADA no código', () {
    expect(kConexoesBancariasLigadas, isFalse);
    expect(ConexoesBancarias.ligadas, isFalse);
  });

  testWidgets('desligada: nenhum card/botão de conectar aparece', (t) async {
    var construiu = false;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ConexoesBancariasPorta(builder: (_) {
          construiu = true;
          return ElevatedButton(onPressed: () {}, child: const Text('Conectar banco'));
        }),
      ),
    ));
    expect(construiu, isFalse);
    expect(find.text('Conectar banco'), findsNothing);
    expect(find.byType(ElevatedButton), findsNothing);
  });

  testWidgets('ligada: a porta mostra o conteúdo', (t) async {
    ConexoesBancarias.paraTeste = true;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ConexoesBancariasPorta(
          builder: (_) => const Text('Conectar banco'),
        ),
      ),
    ));
    expect(find.text('Conectar banco'), findsOneWidget);
  });

  test('desligada: editar lançamento do banco não pede nada ao servidor', () {
    final p = OpenFinanceAprenderService.pedidosDaEdicao(
      txId: 't1',
      antes: doBanco,
      categoriaNova: 'Diarista',
      parceiroIdNovo: 'p1',
      parceiroNomeNovo: 'Maria',
      parceiroTipoNovo: 'pessoa',
    );
    expect(p, isEmpty);
  });

  test('ligada: categoria e pessoa/empresa trocadas viram pedidos de aprender', () {
    ConexoesBancarias.paraTeste = true;
    final p = OpenFinanceAprenderService.pedidosDaEdicao(
      txId: 't1',
      antes: doBanco,
      categoriaNova: 'Diarista',
      parceiroIdNovo: 'p1',
      parceiroNomeNovo: 'Maria',
      parceiroTipoNovo: 'pessoa',
    );
    expect(p.map((e) => e.acao), ['aplicar', 'vincularParceiro']);
    expect(p.first.dados['escopo'], 'sempre');
    expect(p.last.dados['parceiroId'], 'p1');
  });

  test('ligada: lançamento manual (não veio do banco) não aprende', () {
    ConexoesBancarias.paraTeste = true;
    final p = OpenFinanceAprenderService.pedidosDaEdicao(
      txId: 't1',
      antes: const {'category': 'Outros', 'type': 'expense'},
      categoriaNova: 'Diarista',
      parceiroIdNovo: 'p1',
      parceiroNomeNovo: 'Maria',
      parceiroTipoNovo: 'pessoa',
    );
    expect(p, isEmpty);
  });
}
