import 'dart:io';

import 'package:controle_total_premium/assessor/raio_menu_ordem.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _fonte(String familia, List<String> arquivos) async {
  final l = FontLoader(familia);
  for (final a in arquivos) {
    final f = File(a);
    if (f.existsSync()) l.addFont(Future.value(ByteData.view(Uint8List.fromList(f.readAsBytesSync()).buffer)));
  }
  await l.load();
}

const _itens = [
  RaioItemMenu('🧾', 'Contas a pagar', Color(0xFFDC2626)),
  RaioItemMenu('🎯', 'Como estão meus objetivos?', Color(0xFF16A34A)),
  RaioItemMenu('📊', 'Meu resumo do mês', Color(0xFF7C3AED)),
  RaioItemMenu('💸', 'Quanto gastei essa semana com combustível?', Color(0xFFEA580C)),
  RaioItemMenu('🏦', 'Meus bancos e saldos', Color(0xFF0F766E)),
  RaioItemMenu('🙏', 'Me dê uma dica financeira com versículo', Color(0xFFD97706)),
];

void main() {
  test('🔤 menu em A→Z ignorando emoji e acento; login sempre primeiro; ordem salva manda', () {
    final az = RaioMenuOrdem.ordenar(_itens, const []);
    expect(az.first.texto, 'Como estão meus objetivos?');
    expect(az.last.texto, 'Quanto gastei essa semana com combustível?');
    final comLogin = RaioMenuOrdem.ordenar(
      [..._itens, const RaioItemMenu('🔐', 'Entrar', Color(0xFF071A33))],
      const [],
      primeiro: (b) => b.texto == 'Entrar',
    );
    expect(comLogin.first.texto, 'Entrar');
    final salva = RaioMenuOrdem.ordenar(_itens, const ['Meus bancos e saldos']);
    expect(salva.first.texto, 'Meus bancos e saldos');
    expect(salva[1].texto, 'Como estão meus objetivos?');
  });

  testWidgets('✋ ordem dos botões do Raio a 360 px: sem overflow', (t) async {
    final sdk = Platform.environment['FLUTTER_ROOT'] ?? 'C:/dev/gestao-yahweh-toolchain/flutter';
    final mf = '$sdk/bin/cache/artifacts/material_fonts';
    await t.runAsync(() async {
      await _fonte('Roboto', ['$mf/roboto-regular.ttf', '$mf/roboto-bold.ttf', '$mf/roboto-black.ttf']);
      await _fonte('MaterialIcons', ['$mf/materialicons-regular.otf']);
    });
    t.view.physicalSize = const Size(360 * 3, 800 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(fontFamily: 'Roboto'),
      home: RaioOrganizarMenuPage(itens: RaioMenuOrdem.ordenar(_itens, const [])),
    ));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.text('Ordem A→Z'), findsOneWidget);
    expect(find.text('Quanto gastei essa semana com combustível?'), findsOneWidget);
    expect(find.byIcon(Icons.drag_handle_rounded), findsNWidgets(_itens.length));
  });

  testWidgets('📱 botões do Raio a 360 px: um por linha, sem overflow', (t) async {
    t.view.physicalSize = const Size(360 * 3, 800 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: RaioBotoesLegiveis(children: [
            for (final s in _itens) RaioBotaoColorido(emoji: s.emoji, texto: s.texto, cor: s.cor, onTap: () {}),
          ]),
        ),
      ),
    ));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    final a = t.getTopLeft(find.text('Contas a pagar'));
    final b = t.getTopLeft(find.text('Meu resumo do mês'));
    expect(a.dy == b.dy, isFalse);
  });
}
