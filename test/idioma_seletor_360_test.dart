// Idiomas (pt-BR · English · Español): regra automática, padrão marcado no
// Brasil e seletor das Configurações a 360 px sem estouro.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:controle_total_premium/l10n/idioma_service.dart';
import 'package:controle_total_premium/l10n/seletor_idioma_page.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';
import 'package:controle_total_premium/widgets/rotulo_botao_uma_linha.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _app(Widget home) => ListenableBuilder(
      listenable: IdiomaService.instance,
      builder: (context, child) => MaterialApp(
        locale: IdiomaService.instance.locale,
        supportedLocales: kIdiomasSuportados,
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: home,
      ),
    );

void _tela360(WidgetTester t) {
  t.view.physicalSize = const Size(360 * 3, 740 * 3);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('regra automática', () {
    test('es → Español, en → English, pt → pt-BR', () {
      expect(resolverIdiomaDoAparelho([const Locale('es', 'MX')]).languageCode, 'es');
      expect(resolverIdiomaDoAparelho([const Locale('en', 'US')]).languageCode, 'en');
      expect(resolverIdiomaDoAparelho([const Locale('pt', 'PT')]), const Locale('pt', 'BR'));
    });
    test('qualquer outro idioma ou nenhum → Português (Brasil)', () {
      expect(resolverIdiomaDoAparelho([const Locale('fr', 'FR')]), const Locale('pt', 'BR'));
      expect(resolverIdiomaDoAparelho([const Locale('de')]), const Locale('pt', 'BR'));
      expect(resolverIdiomaDoAparelho(const []), const Locale('pt', 'BR'));
      expect(resolverIdiomaDoAparelho(null), const Locale('pt', 'BR'));
    });
    test('vale a 1.ª língua conhecida da lista', () {
      expect(
        resolverIdiomaDoAparelho([const Locale('fr'), const Locale('es')]).languageCode,
        'es',
      );
    });
  });

  group('padrão marcado sem escolha gravada', () {
    test('no Brasil vem marcado Português (Brasil)', () {
      IdiomaService.instance.definirParaTeste(null, aparelho: [const Locale('pt', 'BR')]);
      expect(IdiomaService.instance.preferencia, IdiomaPreferencia.ptBR);
      IdiomaService.instance.definirParaTeste(null, aparelho: [const Locale('en', 'BR')]);
      expect(IdiomaService.instance.preferencia, IdiomaPreferencia.ptBR);
    });
    test('fora do Brasil vem marcado Automático', () {
      IdiomaService.instance.definirParaTeste(null, aparelho: [const Locale('en', 'US')]);
      expect(IdiomaService.instance.preferencia, IdiomaPreferencia.auto);
      expect(IdiomaService.instance.codigo, 'en');
      IdiomaService.instance.definirParaTeste(null, aparelho: [const Locale('es', 'ES')]);
      expect(IdiomaService.instance.preferencia, IdiomaPreferencia.auto);
      expect(IdiomaService.instance.codigo, 'es');
    });
  });

  test('tr: sem tradução volta o português; {0} e {nome} trocados', () {
    IdiomaService.instance.definirParaTeste(IdiomaPreferencia.en);
    expect(tr('Configurações'), 'Settings');
    expect(tr('Texto que não existe no dicionário'), 'Texto que não existe no dicionário');
    expect(tr('Detectado: {idioma}', {'idioma': 'English'}), 'Detected: English');
    IdiomaService.instance.definirParaTeste(IdiomaPreferencia.ptBR);
    expect(tr('Configurações'), 'Configurações');
  });

  test('WisdomApp: módulos, rodapé e boas-vindas do Raio em en/es', () {
    IdiomaService.instance.definirParaTeste(IdiomaPreferencia.en);
    expect(tr('Objetivos Financeiros'), isNot('Objetivos Financeiros'));
    expect(tr('Cursos em Vídeo'), 'Video Courses');
    expect(tr('Bom dia'), 'Good morning');
    final boasVindas = tr(
        '👋 {0}! Eu sou o Raio ⚡, seu Assessor Digital.\n\n'
        'Pergunte ou peça o que quiser: previsão do tempo, resumo do mês, contas a pagar, quanto gastou com algo, '
        'sua agenda, seus objetivos — e eu também lanço despesas, receitas e compromissos para você.',
        ['Good morning, Ana']);
    expect(boasVindas, contains('Good morning, Ana'));
    expect(boasVindas, contains('Raio'));
    expect(boasVindas, isNot(contains('Eu sou')));
    IdiomaService.instance.definirParaTeste(IdiomaPreferencia.es);
    expect(tr('Cursos em Vídeo'), 'Cursos en video');
    expect(tr('Projeto 52 semanas'), contains('52'));
    expect(tr('Projeto 52 semanas'), isNot('Projeto 52 semanas'));
    IdiomaService.instance.definirParaTeste(IdiomaPreferencia.ptBR);
    expect(tr('Cursos em Vídeo'), 'Cursos em Vídeo');
  });

  for (final idioma in [IdiomaPreferencia.en, IdiomaPreferencia.es, IdiomaPreferencia.ptBR]) {
    testWidgets('cartão + seletor a 360 px sem estouro ($idioma)', (t) async {
      _tela360(t);
      IdiomaService.instance.definirParaTeste(idioma, aparelho: [const Locale('pt', 'BR')]);
      await t.pumpWidget(_app(
        Scaffold(
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: const [
              CartaoIdiomaConfiguracoes(),
              SizedBox(height: 12),
              Row(children: [
                Expanded(child: FilledButton(onPressed: null, child: RotuloBotaoUmaLinha('Cancelar'))),
                SizedBox(width: 8),
                Expanded(child: FilledButton(onPressed: null, child: RotuloBotaoUmaLinha('Salvar alterações'))),
              ]),
            ],
          ),
        ),
      ));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      final esperado = switch (idioma) {
        IdiomaPreferencia.en => '🌐 Language',
        IdiomaPreferencia.es => '🌐 Idioma',
        _ => '🌐 Idioma',
      };
      expect(find.text(esperado), findsOneWidget);
      if (idioma == IdiomaPreferencia.en) expect(find.text('Cancel'), findsOneWidget);
      if (idioma == IdiomaPreferencia.es) expect(find.text('Guardar cambios'), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('cartao_idioma_configuracoes')));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(find.byKey(const ValueKey('idioma_gravar')), findsOneWidget);
      expect(find.text('English'), findsWidgets);
      expect(find.text('Español'), findsWidgets);
    });
  }

  testWidgets('trocar para Español e gravar muda o app ao vivo', (t) async {
    _tela360(t);
    IdiomaService.instance.definirParaTeste(IdiomaPreferencia.ptBR);
    await t.pumpWidget(_app(const Scaffold(body: CartaoIdiomaConfiguracoes())));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('cartao_idioma_configuracoes')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('idioma_opcao_es')));
    await t.pumpAndSettle();
    expect(find.text('Guardar'), findsOneWidget); // prévia já em espanhol
    await t.tap(find.byKey(const ValueKey('idioma_gravar')));
    await t.pumpAndSettle();
    expect(IdiomaService.instance.preferencia, IdiomaPreferencia.es);
    expect(IdiomaService.instance.codigo, 'es');
    expect(find.text('Idioma cambiado.'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(IdiomaService.chavePreferencia), 'es');
    expect(t.takeException(), isNull);
  });
}
