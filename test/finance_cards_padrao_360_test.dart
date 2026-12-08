import 'dart:io';
import 'dart:ui' as ui;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:controle_total_premium/models/finance_account.dart';
import 'package:controle_total_premium/models/user_profile.dart';
import 'package:controle_total_premium/screens/finance_accounts_screen.dart';
import 'package:controle_total_premium/widgets/acoes_card.dart';
import 'package:controle_total_premium/widgets/finance_premium_ui.dart';
import 'package:controle_total_premium/widgets/finance_transaction_list_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';

// ignore_for_file: subtype_of_sealed_class

/// Documento falso: o card só lê `id` e `data()`.
class _Doc implements QueryDocumentSnapshot<Map<String, dynamic>> {
  _Doc(this.id, this._d);
  @override
  final String id;
  final Map<String, dynamic> _d;
  @override
  Map<String, dynamic> data() => _d;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

Future<void> _fonte(String familia, List<String> arquivos) async {
  final l = FontLoader(familia);
  for (final a in arquivos) {
    final f = File(a);
    if (f.existsSync()) {
      l.addFont(Future.value(ByteData.view(Uint8List.fromList(f.readAsBytesSync()).buffer)));
    }
  }
  await l.load();
}

Future<void> _fontes(WidgetTester t) async {
  final sdk = Platform.environment['FLUTTER_ROOT'] ?? 'C:/dev/gestao-yahweh-toolchain/flutter';
  final mf = '$sdk/bin/cache/artifacts/material_fonts';
  await t.runAsync(() async {
    await _fonte('Roboto', ['$mf/roboto-regular.ttf', '$mf/roboto-bold.ttf', '$mf/roboto-black.ttf']);
    await _fonte('MaterialIcons', ['$mf/materialicons-regular.otf']);
  });
}

Future<void> _print(WidgetTester t, GlobalKey chave, String nome) async {
  final dir = Platform.environment['PRINT_DIR'];
  if (dir == null) return;
  await t.runAsync(() async {
    final img = await (chave.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 3);
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    Directory(dir).createSync(recursive: true);
    File('$dir/$nome').writeAsBytesSync(png!.buffer.asUint8List());
  });
}

const _perfil = UserProfile(
  uid: 'u1',
  cpf: '',
  cpfMasked: '',
  email: 't@t.com',
  name: 'Teste',
  role: 'user',
  plan: 'premium',
  planStatus: 'active',
);

const _contas = [
  FinanceAccount(id: 'nu', presetId: 'nubank', productType: FinanceAccount.kChecking),
  FinanceAccount(id: 'itau', presetId: 'itau', productType: FinanceAccount.kChecking),
];

FinanceTransactionListTile _tile(String id, Map<String, dynamic> d, {List<String>? editados}) =>
    FinanceTransactionListTile(
      doc: _Doc(id, d),
      profile: _perfil,
      financeAccounts: _contas,
      gridSelectionMode: false,
      isSelected: false,
      optimisticPaidIds: const {},
      onEdit: (c, docId, m, ty) async => editados?.add(docId),
      onDelete: (c, i) async {},
      onConfirmPayment: (c, i) async => null,
      onAttachReceipt: (c, i) async {},
    );

Widget _app(GlobalKey chave, List<Widget> filhos) => RepaintBoundary(
      key: chave,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(fontFamily: 'Roboto'),
        home: Scaffold(
          backgroundColor: const Color(0xFFF4F6FB),
          body: ListView(padding: const EdgeInsets.all(12), children: filhos),
        ),
      ),
    );

void main() {
  setUpAll(() async {
    await initializeDateFormatting('pt_BR');
    Intl.defaultLocale = 'pt_BR';
  });

  testWidgets('💳 card do lançamento a 360 px: grade GY + ações CT, sem overflow', (t) async {
    await _fontes(t);
    t.view.physicalSize = const Size(360 * 3, 1500 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final editados = <String>[];
    final chave = GlobalKey();
    await t.pumpWidget(_app(chave, [
      _tile('r1', {
        'type': 'income',
        'status': 'paid',
        'amount': 350.0,
        'category': 'Dízimos e ofertas',
        'description': 'Pix recebido · Maria Aparecida dos Santos Oliveira',
        'date': Timestamp.fromDate(DateTime(2026, 12, 8, 9, 30)),
        'financeAccountId': 'nu',
        'contraparteNome': 'Maria Aparecida dos Santos Oliveira',
        'contraparteDoc': '12345678900',
        'contraparteTipoPessoa': 'PF',
        'formaPagamentoRotulo': 'PIX',
      }, editados: editados),
      _tile('d1', {
        'type': 'expense',
        'status': 'pending',
        'amount': 1280.5,
        'category': 'Fornecedores',
        'description': 'Compra de material de escritório',
        'date': Timestamp.fromDate(DateTime(2026, 12, 8, 14, 5)),
        'financeAccountId': 'itau',
        'parceiroId': 'p1',
        'parceiroNome': 'Papelaria Central Comércio de Materiais Ltda',
        'parceiroTipo': 'empresa',
        'contraparteDoc': '12345678000190',
      }),
      _tile('d2', {
        'type': 'expense',
        'status': 'paid',
        'amount': 45.9,
        'category': 'Alimentação',
        'date': Timestamp.fromDate(DateTime(2026, 12, 7, 12, 0)),
      }),
    ]));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.text('RECEBIDO DE'), findsOneWidget);
    expect(find.text('PAGO A'), findsOneWidget);
    expect(find.text('CPF 123.456.789-00'), findsOneWidget);
    expect(find.text('CNPJ 12.345.678/0001-90'), findsOneWidget);
    expect(find.text('PIX'), findsOneWidget);
    expect(find.text('Pessoa física'), findsOneWidget);
    expect(find.text('Pessoa jurídica'), findsOneWidget);
    expect(find.byType(LinhaAcoesCard), findsNWidgets(3));
    await t.tap(find.byTooltip('Editar').first);
    await t.pump();
    expect(editados, ['r1']);
    await _print(t, chave, 'wisdom_lancamentos.png');
  });

  testWidgets('🏦 card de banco/cartão a 360 px, sem overflow', (t) async {
    await _fontes(t);
    t.view.physicalSize = const Size(360 * 3, 700 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final chave = GlobalKey();
    await t.pumpWidget(_app(chave, [
      previaCardContaFinanceira(
        const FinanceAccount(
          id: 'nu',
          presetId: 'nubank',
          productType: FinanceAccount.kChecking,
          bankBranchCode: '0001',
          bankAccountNumber: '1234567',
          bankAccountCheckDigit: '8',
          holderName: 'Maria Aparecida dos Santos',
        ),
        padrao: true,
      ),
      previaCardContaFinanceira(
        const FinanceAccount(
          id: 'itau',
          presetId: 'itau',
          productType: FinanceAccount.kCard,
          bankCardNumber: '4321',
          statementClosingDay: 3,
          cardDueDay: 10,
        ),
      ),
      previaCardContaFinanceira(
        const FinanceAccount(id: 'bb', presetId: 'bb', productType: FinanceAccount.kBankAndCard),
      ),
    ]));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.text('Padrão'), findsOneWidget);
    expect(find.byType(AcaoCard), findsNWidgets(6));
    // Padrão visual único: todos os cards da lista com a MESMA altura.
    final alturas = find.byType(InkWell).evaluate().map((e) => e.size!.height.round()).where((h) => h > 60).toList();
    expect(alturas.length, 3);
    expect(alturas.toSet().length, 1, reason: 'alturas: $alturas');
    await _print(t, chave, 'wisdom_cadastro_bancos.png');
  });

  testWidgets('🏦 card de banco do painel do Financeiro = Controle Total (mesmo tamanho)', (t) async {
    await _fontes(t);
    t.view.physicalSize = const Size(360 * 3, 420 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final chave = GlobalKey();
    Widget banco(String nome, String sub, String saldo, Color cor, List<Color> g) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: FinancePremiumAccountCard(
            leading: CircleAvatar(
              backgroundColor: g.first,
              child: const Icon(Icons.account_balance_rounded, color: Colors.white),
            ),
            title: nome,
            subtitle: sub,
            balanceText: saldo,
            balanceColor: cor,
            gradient: g,
            onTap: () {},
          ),
        );
    await t.pumpWidget(_app(chave, [
      banco('Nubank', 'Conta corrente', r'R$ 4.250,30', const Color(0xFF16A34A),
          const [Color(0xFF7C3AED), Color(0xFFA855F7)]),
      banco('Banco do Brasil', 'Conta corrente', r'R$ 1.180,00', const Color(0xFF16A34A),
          const [Color(0xFF2563EB), Color(0xFFFACC15)]),
      banco('Itaú', 'Cartão · fatura em aberto', r'-R$ 89,90', const Color(0xFFDC2626),
          const [Color(0xFFF97316), Color(0xFF1D4ED8)]),
    ]));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    final alturas = find.byType(FinancePremiumAccountCard).evaluate().map((e) => e.size!.height).toSet();
    expect(alturas.length, 1, reason: 'todos os cards de banco do mesmo tamanho');
    await _print(t, chave, 'wisdom_bancos.png');
  });
}
