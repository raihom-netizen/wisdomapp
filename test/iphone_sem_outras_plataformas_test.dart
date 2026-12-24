// Apple 24/12/2026 (build 54): 2.3.10 (app citava Android) e 2.1(b)/3.1.1
// (primeira tela falava em comprar licença, PIX e cartão). No iPhone/iPad
// nativo nada disso pode aparecer, em pt/en/es.
import 'dart:io';

import 'package:controle_total_premium/l10n/idioma_service.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';
import 'package:controle_total_premium/screens/landing_screen.dart';
import 'package:controle_total_premium/screens/termos_screen.dart';
import 'package:controle_total_premium/services/ios_payments_gate.dart';
import 'package:controle_total_premium/services/version_check_service.dart';
import 'package:controle_total_premium/utils/app_update_launcher.dart';
import 'package:controle_total_premium/utils/texto_ios.dart';
import 'package:controle_total_premium/widgets/renovacao_ios_info.dart';
import 'package:firebase_core/firebase_core.dart';
// ignore: depend_on_referenced_packages
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _pagamento = RegExp(
    r'R\$|\bpix\b|cart[aã]o|tarjeta|\bcard\b|compra|\bbuy\b|purchase|assin|subscri|suscri|renov|renew|licen[cç]a|license|licencia|free trial|gr[aá]tis',
    caseSensitive: false);

List<String> _textos(WidgetTester t) => t
    .widgetList<RichText>(find.byType(RichText, skipOffstage: false))
    .map((w) => w.text.toPlainText())
    .toList();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setupFirebaseCoreMocks();
  setUpAll(() async => Firebase.initializeApp());
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() {
    IosPaymentsGate.simularIosParaTeste = null;
    IdiomaService.instance.definirParaTeste(IdiomaPreferencia.ptBR);
  });

  for (final idioma in [IdiomaPreferencia.ptBR, IdiomaPreferencia.en, IdiomaPreferencia.es]) {
    for (final tam in const [Size(360, 780), Size(834, 1194)]) {
      testWidgets('primeira tela do iPhone/iPad limpa — $idioma $tam', (t) async {
        IdiomaService.instance.definirParaTeste(idioma);
        IosPaymentsGate.simularIosParaTeste = true;
        t.view.physicalSize = tam;
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        await t.pumpWidget(const MaterialApp(home: LandingScreen()));
        await t.pump(const Duration(seconds: 1));
        final textos = _textos(t);
        expect(textos.length, greaterThan(15));
        expect(textos.any((x) => x.contains('Android')), isFalse);
        for (final x in textos) {
          expect(kProibidoNoIos.hasMatch(x), isFalse, reason: x);
          expect(_pagamento.hasMatch(x), isFalse, reason: x);
        }
        expect(textos, contains(tr('Entrar no WISDOMAPP')));
        await t.pumpWidget(const SizedBox());
      });
    }

    testWidgets('termos e renovação do iPhone — $idioma', (t) async {
      IdiomaService.instance.definirParaTeste(idioma);
      IosPaymentsGate.simularIosParaTeste = true;
      t.view.physicalSize = const Size(360, 6000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      for (final tela in <Widget>[
        const TermosScreen(),
        const RenovacaoIosInfoPage(pedirEnvio: false),
        const RenovacaoIosInfoPage(pedirEnvio: false, bloqueado: true),
      ]) {
        await t.pumpWidget(MaterialApp(home: tela));
        await t.pump(const Duration(milliseconds: 500));
        for (final x in _textos(t)) {
          expect(kProibidoNoIos.hasMatch(x), isFalse, reason: x);
        }
      }
    });
  }

  test('Android e web continuam com a loja e o pagamento', () {
    IosPaymentsGate.simularIosParaTeste = false;
    expect(textoRemotoParaPlataforma('Atualize na Google Play'), 'Atualize na Google Play');
    expect(TermosScreen.secoesDaPlataforma, same(TermosScreen.secoes));
  });

  test('aviso do servidor: iPhone perde só as linhas proibidas; loja = App Store', () {
    IosPaymentsGate.simularIosParaTeste = true;
    expect(textoRemotoParaPlataforma('Novidades!\nAndroid: Google Play\nBom uso'), 'Novidades!\nBom uso');
    expect(showIosPromoUi, isFalse);
    VersionCheckService.testFlightUrl = 'https://testflight.apple.com/join/x';
    addTearDown(() => VersionCheckService.testFlightUrl = null);
    expect(VersionCheckService.effectiveTestFlightUrl, VersionCheckService.appStoreAppUrl);
  });

  // Trava para o futuro: texto novo citando outra plataforma quebra o teste.
  test('nenhum texto novo cita Android/Google Play/TestFlight fora dos pontos conferidos', () {
    // Só aparecem no Android, na web ou no painel do dono.
    const conferidos = {
      'constants/landing_defaults.dart', // site; no iPhone a landing usa textos próprios
      'pwa_install/install_card.dart', // só web
      'services/apple_calendar_sync_service.dart', // só fora do iPhone
      'widgets/call_block_settings_card.dart', // só Android
      'screens/login_para_plano_screen.dart', // rota bloqueada no iPhone
      'screens/landing_screen.dart',
      'screens/downloads_screen.dart',
      'screens/dashboard_screen.dart',
      'screens/maintenance_screen.dart',
      'screens/force_update_screen.dart',
      'screens/settings_screen.dart',
      'screens/notification_despertador_screen.dart',
      'utils/app_update_launcher.dart',
      'widgets/maintenance_app_update_buttons.dart',
      'widgets/ct_update_sheet.dart',
      'widgets/new_version_dialog.dart',
      'widgets/floating_version_update_strip.dart',
      'widgets/premium_global_message_host.dart',
      'services/user_client_telemetry_service.dart', // painel do dono
      'utils/texto_ios.dart',
    };
    final literal = RegExp(r"'(?:[^'\\]|\\.)*(?:Android|Google Play|Play Store|TestFlight)(?:[^'\\]|\\.)*'");
    final achados = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      final p = f.path.replaceAll('\\', '/').replaceFirst('lib/', '');
      if (!p.endsWith('.dart') || p.startsWith('l10n/') || p.contains('admin') || conferidos.contains(p)) continue;
      for (final l in f.readAsLinesSync()) {
        final s = l.trim();
        if (s.startsWith('//') || s.startsWith('import')) continue;
        for (final m in literal.allMatches(s)) {
          if (m[0]!.contains(' ')) achados.add('$p: ${m[0]}');
        }
      }
    }
    expect(achados, isEmpty);
  });
}
