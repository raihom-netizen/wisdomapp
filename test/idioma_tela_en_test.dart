// Idioma total (dono, 17/12/2026): em English/Español a tela inteira muda —
// nenhum português visível. Telas: Termos de Uso e Política de Privacidade
// (textos vêm de listas const, traduzidos no ponto de exibição com trv()).
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:controle_total_premium/l10n/idioma_service.dart';
import 'package:controle_total_premium/l10n/notificacao_idioma.dart';
import 'package:controle_total_premium/l10n/erro_amigavel.dart';
import 'package:controle_total_premium/assessor/raio_glossario.dart';
import 'package:controle_total_premium/l10n/traducao_conteudo.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';
import 'package:controle_total_premium/services/widget_native_payload_builder.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:controle_total_premium/screens/privacidade_screen.dart';
import 'package:controle_total_premium/screens/termos_screen.dart';

Widget _app(Widget home) => MaterialApp(
      locale: IdiomaService.instance.locale,
      supportedLocales: kIdiomasSuportados,
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: home,
    );

/// Palavras que só existem em português (nem em inglês nem em espanhol).
/// (Separa por letras Unicode: o `\b` do Dart não entende «á», «ç»…)
const _palavrasPt = {
  'você', 'não', 'são', 'das', 'seu', 'seus', 'sua', 'suas', 'nosso',
  'nossos', 'um', 'uma', 'ou', 'também', 'então', 'já', 'até', 'após',
};
final _letras = RegExp(r'[\p{L}]+', unicode: true);

bool _emPortugues(String s) {
  for (final m in _letras.allMatches(s.toLowerCase())) {
    final w = m.group(0)!;
    if (_palavrasPt.contains(w)) return true;
    if (w.endsWith('ção') || w.endsWith('ções') || w.endsWith('ão') || w.endsWith('ões')) {
      return true;
    }
  }
  return false;
}

List<String> _textosVisiveis(WidgetTester t) {
  final out = <String>[];
  for (final e in find.byType(RichText).evaluate()) {
    final s = (e.widget as RichText).text.toPlainText().trim();
    if (s.isNotEmpty) out.add(s);
  }
  return out;
}

Future<void> _rolarTudo(WidgetTester t, Set<String> vistos) async {
  for (var i = 0; i < 40; i++) {
    vistos.addAll(_textosVisiveis(t));
    final rol = find.byType(Scrollable);
    if (rol.evaluate().isEmpty) break;
    await t.drag(rol.first, const Offset(0, -400));
    await t.pumpAndSettle();
  }
  vistos.addAll(_textosVisiveis(t));
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('trc: conteúdo do admin pede tradução uma vez e usa o cache', () async {
    final pedidos = <String>[];
    TraducaoConteudo.instance.limparParaTeste();
    TraducaoConteudo.instance.chamarParaTeste = (idioma, textos) async {
      pedidos.addAll(textos);
      return [for (final t in textos) '[$idioma] $t'];
    };
    IdiomaService.instance.definirParaTeste(IdiomaPreferencia.en);
    const dica = 'Guarde 10% de tudo o que ganhar antes de gastar.';
    expect(trc(dica), dica); // 1.ª vez: português enquanto busca
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(trc(dica), '[en] $dica');
    expect(trc('Configurações'), 'Settings'); // dicionário vem antes da IA
    expect(pedidos, [dica]);
    IdiomaService.instance.definirParaTeste(IdiomaPreferencia.ptBR);
    expect(trc(dica), dica);
    TraducaoConteudo.instance.chamarParaTeste = null;
  });

  test('widget da tela inicial: textos no idioma do app', () {
    IdiomaService.instance.definirParaTeste(IdiomaPreferencia.en);
    var t = widgetTextosNoIdioma();
    expect((t['wd'] as List)[1], 'MONDAY');
    expect(t['semHoje'], isNot(contains('COMPROMISSOS')));
    expect(t['de'], '');
    IdiomaService.instance.definirParaTeste(IdiomaPreferencia.es);
    t = widgetTextosNoIdioma();
    expect((t['mo'] as List)[0], 'ENE');
    expect(t['toqueCurto'], 'TOCA PARA ABRIR');
    IdiomaService.instance.definirParaTeste(IdiomaPreferencia.ptBR);
    t = widgetTextosNoIdioma();
    expect((t['wd'] as List)[1], 'SEGUNDA-FEIRA');
  });

  test('trv: texto montado casa com o modelo {0}; dado do usuário passa intacto', () {
    IdiomaService.instance.definirParaTeste(IdiomaPreferencia.en);
    expect(trv('Maria Fulano de Tal'), 'Maria Fulano de Tal');
    expect(trv('Configurações'), 'Settings');
    expect(vozDoIdioma(), 'en-US');
    IdiomaService.instance.definirParaTeste(IdiomaPreferencia.es);
    expect(vozDoIdioma(), 'es-ES');
    IdiomaService.instance.definirParaTeste(IdiomaPreferencia.ptBR);
    expect(vozDoIdioma(), 'pt-BR');
    expect(trv('Configurações'), 'Configurações');
  });

  test('Raio: glossário en/es → pt e erro técnico vira mensagem amigável', () {
    expect(raioGlossarioParaPt('I spent 50 dollars at the supermarket today'),
        'gastei 50 reais as the supermercado hoje');
    expect(raioGlossarioParaPt('Cita con el dentista mañana a las 3pm'),
        'compromisso com el dentista amanha as 3h da tarde');
    expect(raioGlossarioParaPt('gastei 20 no mercado'), 'gastei 20 no mercado');
    IdiomaService.instance.definirParaTeste(IdiomaPreferencia.en);
    expect(erroAmigavel(Exception('[cloud_firestore/permission-denied] Missing or insufficient permissions.')),
        "You don't have permission for this action.");
    expect(erroAmigavel('SocketException: Failed host lookup'), contains('internet'));
    expect(erroAmigavel(StateError('_Map<String, dynamic> is not a subtype')), isNot(contains('_Map')));
    IdiomaService.instance.definirParaTeste(IdiomaPreferencia.ptBR);
    expect(erroAmigavel(Exception('Saldo insuficiente.')), 'Saldo insuficiente.');
  });

  test('notificação local e PDF em isolate: partes fixas no idioma, dado intacto', () {
    const corpo = 'Olá, Maria 👋\n\nConta a pagar vence hoje:\n📌 Aluguel Fulano\n'
        '💵 Valor: R\$ 50,00\n\nToque para abrir o financeiro.';
    final en = notificacaoNoIdioma(corpo, 'en');
    expect(en, contains('Hello, Maria'));
    expect(en, contains('Bill to pay due today:'));
    expect(en, contains('📌 Aluguel Fulano'));
    expect(en, contains('💵 Amount: R\$ 50,00'));
    expect(en, contains('Tap to open finances.'));
    expect(notificacaoNoIdioma('1 hora antes — Compromisso: Dentista', 'es'),
        '1 hora antes — Compromiso: Dentista');
    expect(notificacaoNoIdioma(corpo, 'pt'), corpo);
    // Isolate: a escolha vem de fora.
    IdiomaService.instance.fixarNoIsolate('es');
    expect(IdiomaService.instance.codigo, 'es');
    IdiomaService.instance.definirParaTeste(IdiomaPreferencia.ptBR);
    expect(trvLinhas('Configurações\nMaria'), 'Configurações\nMaria');
  });

  for (final idioma in [IdiomaPreferencia.en, IdiomaPreferencia.es]) {
    for (final (nome, tela) in [
      ('Termos', const TermosScreen()),
      ('Privacidade', const PrivacidadeScreen()),
    ]) {
      testWidgets('$nome em $idioma: nenhum português visível', (t) async {
        t.view.physicalSize = const Size(390 * 3, 844 * 3);
        t.view.devicePixelRatio = 3;
        addTearDown(t.view.reset);
        IdiomaService.instance.definirParaTeste(idioma);
        await t.pumpWidget(_app(tela));
        await t.pumpAndSettle();
        final vistos = <String>{};
        await _rolarTudo(t, vistos);
        expect(t.takeException(), isNull);
        final emPt = vistos.where(_emPortugues).toList();
        expect(emPt, isEmpty, reason: 'ainda em português:\n${emPt.join('\n')}');
        expect(vistos.length, greaterThan(5));
      });
    }
  }
}
