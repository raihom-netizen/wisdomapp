// Raio inteligente (18/12/2026): cartão de sugestões e tela «Memória do Raio»
// a 360 px sem estouro, nos 3 idiomas; tentar de novo; filtro de memória.
import 'package:cloud_functions/cloud_functions.dart';
import 'package:controle_total_premium/assessor/raio_inteligente_service.dart';
import 'package:controle_total_premium/assessor/raio_memoria_page.dart';
import 'package:controle_total_premium/assessor/raio_resiliencia.dart';
import 'package:controle_total_premium/assessor/raio_sugestoes_cartao.dart';
import 'package:controle_total_premium/l10n/idioma_service.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

class _ServicoFalso extends RaioInteligenteService {
  _ServicoFalso() : super.paraTeste();

  final fatos = <RaioFato>[
    const RaioFato(id: 'a', texto: 'Estou guardando para a viagem de julho e o salário cai todo dia 5 na conta principal'),
    const RaioFato(id: 'b', texto: 'Prefiro relatório em PDF'),
  ];
  final apagados = <String>[];

  @override
  Future<RaioMemoriaDados> listar() async => RaioMemoriaDados(
        fatos: List.of(fatos),
        rotina: const ['«Contas a pagar» — 6 vezes, mais às segundas'],
      );

  @override
  Future<void> apagar(String id) async {
    apagados.add(id);
    fatos.removeWhere((f) => f.id == id);
  }
}

const _card = RaioSugestoesCard(
  titulo: 'Sugestões para você',
  subtitulo: 'Aprendi com a sua rotina financeira',
  rodape: '🧠 Diga «o que você lembra de mim?» para ver o que aprendi.',
  itens: [
    RaioSugestao(
      chave: 'contas',
      emoji: '🧾',
      rotulo: 'Contas a pagar',
      frase: 'contas a pagar',
      motivo: 'Você costuma ver «Contas a pagar» às segundas — quer ver agora?',
      origem: 'habito',
    ),
    RaioSugestao(
      chave: 'dizimo',
      emoji: '🙏',
      rotulo: 'Separar o dízimo (R\$ 300,00) do salário que caiu hoje na conta principal',
      frase: 'gastei 300 de dízimo hoje',
      motivo: '10% de «Salário» — «Honra ao Senhor com os teus bens» (Pv 3:9)',
      origem: 'momento',
    ),
    RaioSugestao(chave: 'curso', emoji: '🎓', rotulo: 'Continuar «Finanças bíblicas»', frase: 'cursos', origem: 'momento', modulo: 'cursos'),
    RaioSugestao(chave: 'resumo', emoji: '📊', rotulo: 'Resumo do mês', frase: 'meu resumo do mês', origem: 'cargo'),
  ],
);

void _idioma(String preferencia) {
  IdiomaService.instance.definirParaTeste(preferencia);
}

Future<void> _tela360(WidgetTester t, Widget filho) async {
  t.view.physicalSize = const Size(360, 800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    locale: IdiomaService.instance.locale,
    supportedLocales: kIdiomasSuportados,
    localizationsDelegates: const [
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    home: filho,
  ));
  await t.pumpAndSettle();
}

void main() {
  tearDown(() => _idioma(IdiomaPreferencia.ptBR));

  testWidgets('cartão de sugestões a 360 px sem estouro; toque manda a frase ou abre o módulo', (t) async {
    RaioSugestao? tocada;
    var memoria = false;
    await _tela360(
      t,
      Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(8),
          child: RaioSugestoesCartao(
            card: _card,
            onSugestao: (s) => tocada = s,
            onMemoria: () => memoria = true,
          ),
        ),
      ),
    );
    expect(t.takeException(), isNull);
    await t.tap(find.text('Resumo do mês'));
    expect(tocada?.frase, 'meu resumo do mês');
    await t.tap(find.text('Continuar «Finanças bíblicas»'));
    expect(tocada?.modulo, 'cursos');
    await t.tap(find.text('Memória do Raio'));
    expect(memoria, isTrue);
  });

  for (final (pref, cache, chip) in [
    (IdiomaPreferencia.en, 'Offline — showing the last saved suggestions.', "Raio's Memory"),
    (IdiomaPreferencia.es, 'Sin conexión — mostrando las últimas sugerencias guardadas.', 'Memoria del Raio'),
  ]) {
    testWidgets('cartão vindo do cache avisa (sem rede) em $pref', (t) async {
      _idioma(pref);
      await _tela360(
        t,
        Scaffold(
          body: SingleChildScrollView(
            child: RaioSugestoesCartao(
              card: RaioSugestoesCard.fromMap(_card.toMap(), doCache: true),
              onSugestao: (_) {},
              onMemoria: () {},
            ),
          ),
        ),
      );
      expect(t.takeException(), isNull);
      expect(find.text(cache), findsOneWidget);
      expect(find.text(chip), findsOneWidget);
    });
  }

  for (final (pref, titulo) in [
    (IdiomaPreferencia.ptBR, '🧠 Memória do Raio'),
    (IdiomaPreferencia.en, "🧠 Raio's Memory"),
    (IdiomaPreferencia.es, '🧠 Memoria del Raio'),
  ]) {
    testWidgets('Memória do Raio a 360 px em $pref: lista, rotina e apagar item', (t) async {
      _idioma(pref);
      final s = _ServicoFalso();
      await _tela360(t, RaioMemoriaPage(servico: s));
      expect(t.takeException(), isNull);
      expect(find.text(titulo), findsOneWidget);
      expect(find.text('Prefiro relatório em PDF'), findsOneWidget);
      expect(find.textContaining('Contas a pagar'), findsOneWidget);
      await t.tap(find.byTooltip(tr('Apagar')).last);
      await t.pumpAndSettle();
      await t.tap(find.text(tr('Confirmar')).last);
      await t.pumpAndSettle();
      expect(s.apagados, ['b']);
      expect(find.text('Prefiro relatório em PDF'), findsNothing);
      expect(t.takeException(), isNull);
    });
  }

  test('textos novos do Raio inteligente têm en e es na central', () {
    for (final pt in [
      '🧠 Memória do Raio',
      'Memória do Raio',
      'Sugestões para você',
      'Apagar tudo',
      '🧹 Esquecer minha rotina',
      'Apagar este item da memória do Raio?',
    ]) {
      expect(traduzirPara('en', pt), isNot(pt), reason: 'en: $pt');
      expect(traduzirPara('es', pt), isNot(pt), reason: 'es: $pt');
    }
    for (final c in kRaioCodigosFalha) {
      final pt = raioMensagemAmigavel(c);
      expect(traduzirPara('en', pt), isNot(pt), reason: c);
      expect(traduzirPara('es', pt), isNot(pt), reason: c);
    }
  });

  test('filtro de memória: só frases de memória vão ao servidor', () {
    expect(raioPareceComandoMemoria('lembre que meu salário cai dia 5'), isTrue);
    expect(raioPareceComandoMemoria('o que você lembra de mim?'), isTrue);
    expect(raioPareceComandoMemoria('esqueça a viagem'), isTrue);
    expect(raioPareceComandoMemoria('remember that I prefer PDF'), isTrue);
    expect(raioPareceComandoMemoria('olvida todo'), isTrue);
    expect(raioPareceComandoMemoria('quanto gastei com combustível?'), isFalse);
    expect(raioPareceComandoMemoria('anote o dízimo de 100'), isFalse);
    expect(raioPareceComandoMemoria('me lembra de pagar a luz'), isFalse);
  });

  test('tenta de novo só o passageiro e explica em linguagem simples', () async {
    var n = 0;
    final r = await raioComRetentativa<String>((_) async {
      n++;
      if (n < 3) throw FirebaseFunctionsException(code: 'unavailable', message: 'x');
      return 'ok';
    }, dormir: (_) async {});
    expect(r.valor, 'ok');
    expect(r.tentativas, 3);

    var m = 0;
    await expectLater(
      raioComRetentativa<String>((_) async {
        m++;
        throw FirebaseFunctionsException(code: 'permission-denied', message: 'x');
      }, dormir: (_) async {}),
      throwsA(isA<RaioFalha>().having((f) => f.codigo, 'codigo', 'permissao')),
    );
    expect(m, 1);
    expect(raioMensagemAmigavel('rede'), contains('internet'));
    expect(raioMensagemAmigavel('xyz'), raioMensagemAmigavel('desconhecido'));
  });
}
