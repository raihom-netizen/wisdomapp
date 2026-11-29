/// Identidade visual dos avisos — MESMO padrão (e tamanhos) do Controle Total,
/// com o ícone do WisdomApp: ícone pequeno monocromático na barra de status +
/// logo reduzido (128 px) como ícone grande + texto inteiro (BigText).
library;

class NotificationBranding {
  NotificationBranding._();

  /// Ícone pequeno monocromático (branco, fundo transparente) — drawable
  /// Android em mdpi→xxxhdpi; também é o `default_notification_icon` do FCM
  /// no AndroidManifest (push desenhado pelo sistema).
  static const String androidSmallIcon = 'ic_stat_wisdomapp';

  /// Ícone colorido grande (drawable Android, 512 px) — reserva quando o
  /// asset abaixo não carrega.
  static const String androidLargeIconDrawable = 'ic_notification_large';

  /// Logo REDUZIDO do WisdomApp (128 px, fundo transparente, ~6 KB): ícone
  /// grande (largeIcon) de TODOS os avisos que o app desenha. Mesmo arquivo
  /// que o servidor manda em `data.largeIcon` (functions/notification_templates_config.js).
  static const String pushLargeIconAsset =
      'assets/images/push_banners/push-logo-wisdomapp-128.png';

  /// Cor da marca (dourado do WisdomApp) — igual a `@color/notification_accent`.
  static const int brandColorArgb = 0xFFD4AF37;
}
