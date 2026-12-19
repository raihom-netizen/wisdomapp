// PRINTS da renovação do plano (18/12/2026) — dados fictícios.
// Gerar: flutter test test/print_renovacao_test.dart --update-goldens
// Saem em docs/prints_renovacao/.
import 'dart:io';

import 'package:controle_total_premium/assessor/raio_licenca_cartao.dart';
import 'package:controle_total_premium/l10n/idioma_service.dart';
import 'package:controle_total_premium/services/ios_payments_gate.dart';
import 'package:controle_total_premium/widgets/renovacao_ios_info.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _fontes = r'C:\dev\gestao-yahweh-toolchain\flutter\bin\cache\artifacts\material_fonts';

Future<void> _carregar(String familia, List<String> arqs) async {
  final l = FontLoader(familia);
  for (final a in arqs) {
    l.addFont(Future.value(ByteData.sublistView(File(a.contains(':') ? a : '$_fontes/$a').readAsBytesSync())));
  }
  await l.load();
}

const _txt = {
  IdiomaPreferencia.ptBR: (
    '🔑 Renovação do plano',
    '🔑 Seu plano vence em 8 dias (26/12). Enviamos as informações de renovação para o seu e-mail.',
    'Olá, MARIA FULANO DE TAL',
  ),
  IdiomaPreferencia.en: (
    '🔑 Plan renewal',
    '🔑 Your plan expires in 8 days (12/26). We sent the renewal information to your email.',
    'Hi, MARIA FULANO DE TAL',
  ),
  IdiomaPreferencia.es: (
    '🔑 Renovación del plan',
    '🔑 Tu plan vence en 8 días (26/12). Enviamos la información de renovación a tu correo electrónico.',
    'Hola, MARIA FULANO DE TAL',
  ),
};

Future<void> _preparar(WidgetTester t, String idioma, bool iphone) async {
  await t.runAsync(() async {
    await _carregar('Roboto', ['roboto-regular.ttf', 'roboto-medium.ttf', 'roboto-bold.ttf', 'roboto-black.ttf']);
    await _carregar('MaterialIcons', ['materialicons-regular.otf']);
    await _carregar('Emoji', [r'C:\Windows\Fonts\seguiemj.ttf']);
  });
  IdiomaService.instance.definirParaTeste(idioma);
  IosPaymentsGate.simularIosParaTeste = iphone;
  t.view.physicalSize = const Size(360 * 2, 640 * 2);
  t.view.devicePixelRatio = 2;
  addTearDown(t.view.reset);
}

Widget _chat(String idioma) {
  final x = _txt[idioma]!;
  return Scaffold(
    backgroundColor: const Color(0xFFF4F6FB),
    appBar: AppBar(
      backgroundColor: const Color(0xFF0A2540),
      foregroundColor: Colors.white,
      title: const Text('Raio ⚡', style: TextStyle(fontWeight: FontWeight.w800)),
      bottom: const PreferredSize(
        preferredSize: Size.fromHeight(3),
        child: ColoredBox(color: Color(0xFFD4AF37), child: SizedBox(height: 3, width: double.infinity)),
      ),
    ),
    body: ListView(padding: const EdgeInsets.all(12), children: [
      Text(x.$3, style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF0A2540))),
      const SizedBox(height: 10),
      RaioLicencaCartao(
        titulo: x.$1,
        mensagem: x.$2,
        subtitulo: '26/12/2026',
        urlPrecos: 'https://wisdomapp-b9e98.web.app/#/escolha-plano',
        site: 'wisdomapp-b9e98.web.app',
      ),
    ]),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() {
    IosPaymentsGate.simularIosParaTeste = null;
    IdiomaService.instance.definirParaTeste(IdiomaPreferencia.ptBR);
  });

  for (final idioma in [IdiomaPreferencia.ptBR, IdiomaPreferencia.en, IdiomaPreferencia.es]) {
    final sufixo = idioma == IdiomaPreferencia.ptBR ? 'pt' : idioma;
    for (final iphone in [true, false]) {
      testWidgets('cartão do Raio ${iphone ? 'iPhone' : 'Android'} [$sufixo]', (t) async {
        await _preparar(t, idioma, iphone);
        await t.pumpWidget(MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(fontFamily: 'Roboto', fontFamilyFallback: const ['Emoji']),
          home: _chat(idioma),
        ));
        await t.pump();
        expect(t.takeException(), isNull);
        await expectLater(find.byType(MaterialApp),
            matchesGoldenFile('../docs/prints_renovacao/raio_cartao_${iphone ? 'iphone' : 'android'}_$sufixo.png'));
      });
    }
    testWidgets('iPhone bloqueado (carência terminou) [$sufixo]', (t) async {
      await _preparar(t, idioma, true);
      await t.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(fontFamily: 'Roboto', fontFamilyFallback: const ['Emoji']),
        home: const RenovacaoIosInfoPage(bloqueado: true, pedirEnvio: false),
      ));
      await t.pump();
      expect(t.takeException(), isNull);
      expect(find.byType(FilledButton), findsNothing);
      await expectLater(find.byType(MaterialApp),
          matchesGoldenFile('../docs/prints_renovacao/iphone_bloqueado_$sufixo.png'));
    });
  }
}
