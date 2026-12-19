import 'package:controle_total_premium/l10n/traducoes.dart';

/// Versículo exibido no rodapé (site divulgação, login, configurações).
class AppVerse {
  AppVerse._();

  static const String reference = 'Provérbios 16:3';
  static const String text =
      'Consagre ao Senhor tudo o que você faz, e os seus planos serão bem-sucedidos.';
  static const String short = reference;
  static const String full = '$reference — $text';

  /// 🌐 Versículo no idioma do app (referência e texto traduzidos à parte).
  static String get fullNoIdioma => '${trv(reference)} — ${trv(text)}';
}
