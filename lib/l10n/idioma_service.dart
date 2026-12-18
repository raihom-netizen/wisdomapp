// Idioma do app (pt-BR · English · Español) — AUTOCONTIDO para copiar entre
// projetos (Gestão YAHWEH, Controle Total, MoovaUp, WisdomApp).
//
// Para levar a outro projeto: copiar a pasta `lib/l10n/` inteira, trocar o
// `package:` dos imports e ligar no MaterialApp (ver o cabeçalho de
// `traducoes.dart`). Não depende de nada do projeto além de
// `shared_preferences`, `intl` e `flutter_localizations`.
//
// Regra do dono (17/12/2026): PADRÃO é Português (Brasil).
//   automático: es* → Español · en* → English · qualquer outro (ou sem
//   idioma) → Português (Brasil).

import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Escolhas gravadas na preferência `app_idioma`.
abstract final class IdiomaPreferencia {
  static const String auto = 'auto';
  static const String ptBR = 'pt_BR';
  static const String en = 'en';
  static const String es = 'es';

  static const List<String> todas = [auto, ptBR, en, es];
}

/// Idiomas que o app fala.
const List<Locale> kIdiomasSuportados = [
  Locale('pt', 'BR'),
  Locale('en'),
  Locale('es'),
];

/// Regra única de resolução: es → es, en → en, o resto → pt_BR.
/// Vale a PRIMEIRA língua da lista do aparelho que o app conhece; se nenhuma
/// for pt/en/es, fica Português (Brasil).
Locale resolverIdiomaDoAparelho(Iterable<Locale>? doAparelho) {
  for (final l in doAparelho ?? const <Locale>[]) {
    final c = l.languageCode.toLowerCase();
    if (c == 'pt') return const Locale('pt', 'BR');
    if (c == 'es') return const Locale('es');
    if (c == 'en') return const Locale('en');
  }
  return const Locale('pt', 'BR');
}

/// Serviço único (singleton) — o [MaterialApp] escuta e troca o `locale`
/// ao vivo, sem reiniciar o app.
class IdiomaService extends ChangeNotifier {
  IdiomaService._();

  static final IdiomaService instance = IdiomaService._();

  static const String chavePreferencia = 'app_idioma';

  /// Escolha gravada; null = a pessoa ainda não escolheu.
  String? _salva;
  bool _carregado = false;
  List<Locale>? _aparelhoTeste;

  List<Locale> get _localesDoAparelho =>
      _aparelhoTeste ?? PlatformDispatcher.instance.locales;

  /// Aparelho no Brasil: idioma pt* ou região BR.
  bool get aparelhoNoBrasil => _localesDoAparelho.any(
        (l) =>
            l.languageCode.toLowerCase() == 'pt' ||
            (l.countryCode ?? '').toUpperCase() == 'BR',
      );

  /// 'auto' | 'pt_BR' | 'en' | 'es'.
  ///
  /// Sem escolha gravada (dono, 17/12/2026): no Brasil vem MARCADO
  /// «Português (Brasil)»; fora do Brasil, «Automático».
  String get preferencia =>
      _salva ??
      (aparelhoNoBrasil ? IdiomaPreferencia.ptBR : IdiomaPreferencia.auto);

  String get _preferencia => preferencia;

  bool get carregado => _carregado;

  /// Idioma que o aparelho/navegador pede, já resolvido pela regra.
  Locale get idiomaDoAparelho => resolverIdiomaDoAparelho(_localesDoAparelho);

  /// Locale que o app usa agora (escolha manual ou automático).
  Locale get locale => switch (_preferencia) {
        IdiomaPreferencia.ptBR => const Locale('pt', 'BR'),
        IdiomaPreferencia.en => const Locale('en'),
        IdiomaPreferencia.es => const Locale('es'),
        _ => idiomaDoAparelho,
      };

  /// 'pt' | 'en' | 'es' — chave dos mapas de tradução.
  String get codigo => locale.languageCode;

  /// Locale para `DateFormat` de telas (não de documentos oficiais, que
  /// seguem em pt_BR). Moeda continua R$ (dados da igreja brasileira).
  String get intlLocale => switch (codigo) {
        'en' => 'en',
        'es' => 'es',
        _ => 'pt_BR',
      };

  /// Lê a escolha salva. Chamar no arranque (não bloqueia se falhar).
  Future<void> carregar() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final v = prefs.getString(chavePreferencia);
      if (v != null && IdiomaPreferencia.todas.contains(v)) _salva = v;
    } catch (_) {}
    _carregado = true;
    await _prepararDatas();
    notifyListeners();
  }

  Future<void> definir(String preferencia) async {
    if (!IdiomaPreferencia.todas.contains(preferencia)) return;
    if (preferencia == _salva) return;
    _salva = preferencia;
    await _prepararDatas();
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(chavePreferencia, preferencia);
    } catch (_) {}
  }

  /// O aparelho trocou de idioma (`WidgetsBindingObserver.didChangeLocales`).
  void aparelhoTrocouIdioma() {
    if (_preferencia != IdiomaPreferencia.auto) return;
    _prepararDatas();
    notifyListeners();
  }

  Future<void> _prepararDatas() async {
    try {
      await initializeDateFormatting(intlLocale, null);
    } catch (_) {}
  }

  /// Isolate (PDF montado fora da tela): o isolate novo não tem a escolha
  /// gravada nem o idioma do aparelho — quem chama passa [codigo] ('pt'|'en'|'es').
  void fixarNoIsolate(String? codigo) {
    _salva = switch (codigo) {
      'en' => IdiomaPreferencia.en,
      'es' => IdiomaPreferencia.es,
      _ => IdiomaPreferencia.ptBR,
    };
    _carregado = true;
  }

  /// Só para testes: fixa a escolha e (opcional) o idioma do aparelho.
  @visibleForTesting
  void definirParaTeste(String? preferencia, {List<Locale>? aparelho}) {
    _salva = preferencia;
    _aparelhoTeste = aparelho;
    _carregado = true;
    notifyListeners();
  }
}
