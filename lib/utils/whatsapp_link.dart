import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// Link do WhatsApp para COMPARTILHAR TEXTO — um ponto só para o app todo
/// (29/11/2026, bug «acentos/emoji viram �» no WhatsApp pela web).
///
/// Causas e curas:
///  1. Web/Windows: `wa.me` empurra o texto para o WhatsApp instalado pelo
///     esquema `whatsapp://`, e o protocolo do Windows entrega em 8 bits —
///     emoji (4 bytes) vira «�». Na web e no Windows o link vai direto para
///     `web.whatsapp.com/send`, que recebe o texto pela própria URL (UTF-8).
///     No celular continua `wa.me` (o app recebe pela intenção do sistema).
///  2. Texto cortado no meio de um emoji (substring) deixa um «surrogate»
///     solto, que o `Uri.encodeComponent` transforma em «�». [sanitizar]
///     remove esses pedaços antes de codificar.
///  3. O texto SEMPRE passa por `Uri.encodeComponent` — nunca cru na URL.
abstract final class WhatsAppLink {
  WhatsAppLink._();

  /// Tira surrogates soltos (meio emoji) e caracteres de controle invisíveis
  /// que viram «�»; mantém quebras de linha e tabulação.
  static String sanitizar(String texto) {
    final out = StringBuffer();
    final units = texto.codeUnits;
    for (var i = 0; i < units.length; i++) {
      final c = units[i];
      final alto = c >= 0xD800 && c <= 0xDBFF;
      final baixo = c >= 0xDC00 && c <= 0xDFFF;
      if (alto) {
        if (i + 1 < units.length &&
            units[i + 1] >= 0xDC00 &&
            units[i + 1] <= 0xDFFF) {
          out.writeCharCode(c);
          out.writeCharCode(units[i + 1]);
          i++;
        }
        continue; // alto sem par: descarta
      }
      if (baixo) continue; // baixo sem par: descarta
      if (c == 0xFFFD) continue; // «�» que já veio pronto
      if (c < 0x20 && c != 0x0A && c != 0x09 && c != 0x0D) continue;
      out.writeCharCode(c);
    }
    return out.toString();
  }

  static bool get _celular =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  /// Web no computador e app Windows: WhatsApp Web direto (sem passar pelo
  /// `whatsapp://`). Web no celular usa `api.whatsapp.com/send` (abre o app
  /// pela intenção do sistema, em UTF-8).
  static bool get _usarWhatsAppWeb =>
      (kIsWeb && !_celular) ||
      (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows);

  /// URI pronto para abrir o WhatsApp com [texto] (com [telefone] só dígitos,
  /// opcional, abre a conversa daquele número).
  static Uri uriTexto(String texto, {String? telefone}) {
    final t = Uri.encodeComponent(sanitizar(trvLinhas(texto)));
    final fone = (telefone ?? '').replaceAll(RegExp(r'\D'), '');
    if (_usarWhatsAppWeb) {
      return Uri.parse(
        'https://web.whatsapp.com/send?'
        '${fone.isEmpty ? '' : 'phone=$fone&'}text=$t',
      );
    }
    if (kIsWeb) {
      return Uri.parse(
        'https://api.whatsapp.com/send?'
        '${fone.isEmpty ? '' : 'phone=$fone&'}text=$t',
      );
    }
    return Uri.parse('https://wa.me/${fone.isEmpty ? '' : fone}?text=$t');
  }

  /// Abre o WhatsApp com o texto. `false` se não abriu (quem chama oferece
  /// «Compartilhar» do sistema).
  static Future<bool> abrirTexto(String texto, {String? telefone}) async {
    try {
      return await launchUrl(
        uriTexto(texto, telefone: telefone),
        mode: LaunchMode.externalApplication,
        webOnlyWindowName: '_blank',
      );
    } catch (_) {
      return false;
    }
  }
}
