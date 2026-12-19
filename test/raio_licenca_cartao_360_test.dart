// Cartão do Raio «Renovação do plano» (18/12/2026) a 360 px, iPhone × Android,
// em pt/en/es. iPhone (Apple 3.1.1): só o texto neutro, SEM botão, preço,
// link nem site. Android/web: Renovar agora + Consulte nossos preços + site.
import 'package:controle_total_premium/assessor/raio_licenca_cartao.dart';
import 'package:controle_total_premium/l10n/idioma_service.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';
import 'package:controle_total_premium/services/ios_payments_gate.dart';
import 'package:controle_total_premium/widgets/renovacao_ios_info.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// Textos como o servidor grava (licenca_renovacao_puro.js, TEXTOS_CARTAO).
const _servidor = {
  IdiomaPreferencia.ptBR: (
    '🔑 Renovação do plano',
    '🔑 Seu plano vence em 8 dias (26/12). Enviamos as informações de renovação para o seu e-mail.',
  ),
  IdiomaPreferencia.en: (
    '🔑 Plan renewal',
    '🔑 Your plan expires in 8 days (12/26). We sent the renewal information to your email.',
  ),
  IdiomaPreferencia.es: (
    '🔑 Renovación del plan',
    '🔑 Tu plan vence en 8 días (26/12). Enviamos la información de renovación a tu correo electrónico.',
  ),
};

final _proibidas = RegExp(
  r'R\$|pre[cç]o|price|precio|pagar|pague|pay|comprar|buy|compra|assin|subscri|suscrib|http|www\.|\.web\.app|site|sitio|website',
  caseSensitive: false,
);

Future<void> _montar(WidgetTester t, String idioma, {required bool iphone}) async {
  IdiomaService.instance.definirParaTeste(idioma);
  IosPaymentsGate.simularIosParaTeste = iphone;
  t.view.physicalSize = const Size(360, 800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  final txt = _servidor[idioma]!;
  await t.pumpWidget(MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: RaioLicencaCartao(
          titulo: txt.$1,
          mensagem: txt.$2,
          subtitulo: '26/12/2026',
          urlPrecos: 'https://wisdomapp-b9e98.web.app/#/escolha-plano',
          site: 'wisdomapp-b9e98.web.app',
        ),
      ),
    ),
  ));
  await t.pump();
}

List<String> _textos(WidgetTester t) => t
    .widgetList<Text>(find.byType(Text))
    .map((w) => w.data ?? w.textSpan?.toPlainText() ?? '')
    .toList();

void main() {
  tearDown(() {
    IosPaymentsGate.simularIosParaTeste = null;
    IdiomaService.instance.definirParaTeste(IdiomaPreferencia.ptBR);
  });

  for (final idioma in [IdiomaPreferencia.ptBR, IdiomaPreferencia.en, IdiomaPreferencia.es]) {
    testWidgets('iPhone 360 px [$idioma]: só o texto, sem botão nem compra', (t) async {
      await _montar(t, idioma, iphone: true);
      expect(t.takeException(), isNull);
      expect(find.byKey(const ValueKey('raio.licenca.cartao')), findsOneWidget);
      expect(find.byKey(const ValueKey('raio.licenca.renovar')), findsNothing);
      expect(find.byKey(const ValueKey('raio.licenca.precos')), findsNothing);
      expect(find.byKey(const ValueKey('raio.licenca.site')), findsNothing);
      expect(find.byType(ButtonStyleButton), findsNothing);
      for (final s in _textos(t)) {
        expect(_proibidas.hasMatch(s), isFalse, reason: 'texto proibido no iPhone: $s');
      }
    });

    testWidgets('Android 360 px [$idioma]: Renovar agora + preços + site', (t) async {
      await _montar(t, idioma, iphone: false);
      expect(t.takeException(), isNull);
      expect(find.byKey(const ValueKey('raio.licenca.renovar')), findsOneWidget);
      expect(find.byKey(const ValueKey('raio.licenca.precos')), findsOneWidget);
      expect(find.byKey(const ValueKey('raio.licenca.site')), findsOneWidget);
      final todos = _textos(t).join(' | ');
      expect(todos, contains(tr('Renovar agora')));
      expect(todos, contains(tr('💎 Consulte nossos preços')));
      if (idioma != IdiomaPreferencia.ptBR) {
        expect(tr('Renovar agora'), isNot('Renovar agora'), reason: 'sem tradução em $idioma');
      }
    });

    testWidgets('Aviso neutro do iPhone 360 px [$idioma] sem compra', (t) async {
      IdiomaService.instance.definirParaTeste(idioma);
      IosPaymentsGate.simularIosParaTeste = true;
      t.view.physicalSize = const Size(360, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.pumpWidget(const MaterialApp(home: Scaffold(body: RenovacaoIosAviso(pedirEnvio: false))));
      await t.pump();
      expect(t.takeException(), isNull);
      expect(find.byType(ButtonStyleButton), findsNothing);
      for (final s in _textos(t)) {
        expect(_proibidas.hasMatch(s), isFalse, reason: 'texto proibido no iPhone: $s');
      }
    });
  }
}
