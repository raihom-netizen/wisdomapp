// PRINTS do aviso «Nova versão» em tela cheia (13/12/2026): Android e iPhone.
// Gerar: flutter test test/print_atualizacao_test.dart --update-goldens
import 'dart:io';

import 'package:controle_total_premium/services/version_check_service.dart';
import 'package:controle_total_premium/widgets/ct_update_sheet.dart';
import 'package:controle_total_premium/widgets/aviso_midias.dart';
import 'package:controle_total_premium/widgets/logos_app_raio.dart';
import 'package:controle_total_premium/widgets/premium_center_message_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _fontes = r'C:\dev\gestao-yahweh-toolchain\flutter\bin\cache\artifacts\material_fonts';

Future<void> _carregar(String familia, List<String> arqs) async {
  final l = FontLoader(familia);
  for (final a in arqs) {
    l.addFont(Future.value(ByteData.sublistView(File(a.contains(':') ? a : '$_fontes/$a').readAsBytesSync())));
  }
  await l.load();
}

Future<void> _print(WidgetTester t, bool apple, String? arq, {double largura = 390}) async {
  await t.runAsync(() async {
    await _carregar('Roboto', ['roboto-regular.ttf', 'roboto-medium.ttf', 'roboto-bold.ttf', 'roboto-black.ttf']);
    await _carregar('MaterialIcons', ['materialicons-regular.otf']);
    await _carregar('Emoji', [r'C:\Windows\Fonts\seguiemj.ttf']);
  });
  t.view.physicalSize = Size(largura * 2, 844 * 2);
  t.view.devicePixelRatio = 2;
  addTearDown(t.view.reset);
  VersionCheckService.pendingUpdateVersion = '10.06+52';
  await t.pumpWidget(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(fontFamily: 'Roboto', fontFamilyFallback: const ['Emoji']),
    home: CtUpdateTela(appleTeste: apple, bloqueiaTeste: false),
  ));
  final ctx = t.element(find.byType(CtUpdateTela));
  await t.runAsync(() async {
    await precacheImage(const AssetImage('assets/images/icon.png'), ctx);
    await precacheImage(const AssetImage('assets/images/raio_assessor.png'), ctx);
  });
  await t.pump(const Duration(milliseconds: 300));
  expect(find.byKey(const ValueKey('atualizacao.retornar')), findsOneWidget);
  expect(find.byKey(const ValueKey('atualizacao.ok')), findsOneWidget);
  expect(find.byKey(const ValueKey('selo.melhorias')), findsOneWidget);
  expect(find.byKey(const ValueKey('atualizacao.versiculo')), findsOneWidget);
  expect(t.takeException(), isNull);
  if (arq != null) {
    await expectLater(find.byType(CtUpdateTela), matchesGoldenFile('prints/$arq'));
  }
  // Botão da loja fixo no topo, inteiro à vista, antes da mensagem (dono, 22/12/2026).
  final topoLoja = t.getRect(find.byKey(const ValueKey('atualizacao.loja')));
  expect(topoLoja.top, lessThan(120));
  expect(topoLoja.bottom, lessThan(t.getRect(find.byKey(const ValueKey('atualizacao.mensagem'), skipOffstage: false)).top));
  // O botão da loja ficava no fim da rolagem (a mensagem + versículo ocupam a tela).
  final loja = find.text(apple ? 'Atualizar no iPhone' : 'Atualizar na Google Play');
  await t.scrollUntilVisible(loja, 200, scrollable: find.byType(Scrollable).first);
  expect(loja, findsOneWidget);
  expect(t.takeException(), isNull);
  if (arq != null) {
    await expectLater(find.byType(CtUpdateTela), matchesGoldenFile('prints/${arq.replaceAll('.png', '_fim.png')}'));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets('nova versão — Android', (t) => _print(t, false, 'atualizacao_android.png'));
  testWidgets('nova versão — iPhone', (t) => _print(t, true, 'atualizacao_iphone.png'));
  testWidgets('nova versão — 360 px sem estouro (Android)', (t) => _print(t, false, null, largura: 360));
  testWidgets('nova versão — 360 px sem estouro (iPhone)', (t) => _print(t, true, null, largura: 360));
  testWidgets('aviso de manutenção/novidades com as duas logos', (t) async {
    await t.runAsync(() async {
      await _carregar('Roboto', ['roboto-regular.ttf', 'roboto-medium.ttf', 'roboto-bold.ttf', 'roboto-black.ttf']);
      await _carregar('MaterialIcons', ['materialicons-regular.otf']);
      await _carregar('Emoji', [r'C:\Windows\Fonts\seguiemj.ttf']);
    });
    t.view.physicalSize = const Size(390 * 2, 844 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(fontFamily: 'Roboto', fontFamilyFallback: const ['Emoji']),
      home: Builder(builder: (c) => Scaffold(body: Center(child: TextButton(
          onPressed: () => showPremiumCenterMessageDialog<void>(
                context: c,
                headerIcon: Icons.workspace_premium_rounded,
                logosAppRaio: true,
                tipoAviso: TipoAviso.manutencao,
                title: 'Aviso da Equipe WisdomApp',
                subtitle: '13/12/2026 às 22:00',
                bodyText: '🔧 Estamos fazendo uma manutenção rápida para deixar o sistema ainda melhor. '
                    'Pode haver instabilidade por alguns minutos — já voltamos!',
                laterLabel: 'OK',
              ),
          child: const Text('abrir'))))),
    ));
    await t.tap(find.text('abrir'));
    await t.pump(const Duration(milliseconds: 400));
    final ctx = t.element(find.text('Aviso da Equipe WisdomApp'));
    await t.runAsync(() async {
      await precacheImage(const AssetImage('assets/images/icon.png'), ctx);
      await precacheImage(const AssetImage('assets/images/raio_assessor.png'), ctx);
    });
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('selo.manutencao')), findsOneWidget);
    expect(find.byKey(const ValueKey('aviso.versiculo')), findsOneWidget);
    expect(t.takeException(), isNull);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('prints/aviso_manutencao_logos.png'));
  });

  Future<void> divulgacao(WidgetTester t, double largura, String? arq) async {
    await t.runAsync(() async {
      await _carregar('Roboto', ['roboto-regular.ttf', 'roboto-medium.ttf', 'roboto-bold.ttf', 'roboto-black.ttf']);
      await _carregar('MaterialIcons', ['materialicons-regular.otf']);
      await _carregar('Emoji', [r'C:\Windows\Fonts\seguiemj.ttf']);
    });
    t.view.physicalSize = Size(largura * 2, 844 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(fontFamily: 'Roboto', fontFamilyFallback: const ['Emoji']),
      home: const AvisoMidiasTela(midias: [
        AvisoMidia(tipo: 'link', url: 'https://wisdomapp-b9e98.web.app', rotulo: '🌐 Conheça as novidades no site'),
        AvisoMidia(tipo: 'video', url: 'https://youtube.com/shorts/exemplo', rotulo: '🎬 Vídeo: o Raio em 1 minuto'),
        AvisoMidia(tipo: 'link', url: 'https://instagram.com/wisdomapp', rotulo: '📸 Siga no Instagram'),
      ]),
    ));
    await t.runAsync(() async {
      for (final el in find.byType(Image).evaluate()) {
        await precacheImage((el.widget as Image).image, el);
      }
    });
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('midias.retornar')), findsOneWidget);
    expect(find.text('🎬 Vídeos'), findsOneWidget);
    expect(find.text('🔗 Links'), findsOneWidget);
    expect(t.takeException(), isNull);
    if (arq != null) {
      await expectLater(find.byType(AvisoMidiasTela), matchesGoldenFile('prints/$arq'));
    }
  }

  testWidgets('divulgação: mídias em tela cheia', (t) => divulgacao(t, 390, 'divulgacao_midias.png'));
  testWidgets('divulgação: 360 px sem estouro', (t) => divulgacao(t, 360, null));
}
