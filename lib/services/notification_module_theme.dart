import 'package:controle_total_premium/l10n/traducoes.dart';
/// Tema visual unificado por módulo — push local, FCM foreground e paridade com Cloud Functions.
class NotificationModuleTheme {
  const NotificationModuleTheme({
    required this.kind,
    required this.label,
    required this.emoji,
    required this.channelId,
    required this.channelName,
    required this.channelDescription,
    required this.colorArgb,
    required this.threadId,
    this.bannerAsset,
    this.webBannerPath,
  });

  final String kind;
  final String label;

  /// Emoji no título/canal — padrão bancário (iOS + Web; Android canal).
  final String emoji;
  final String channelId;
  final String channelName;
  final String channelDescription;
  final int colorArgb;
  final String threadId;

  /// Asset Flutter (rich push local Android).
  final String? bannerAsset;

  /// Caminho no hosting (`/icons/push-banner-*.png`).
  final String? webBannerPath;

  static String normalizeKind(String? raw) {
    final k = (raw ?? 'escala').toLowerCase().trim();
    if (k == 'audiencia' ||
        k == 'compromisso' ||
        k == 'financeiro' ||
        k == 'folga' ||
        k == 'escala') {
      return k;
    }
    return 'escala';
  }

  /// Servidor pode enviar `category` ou `channelKind` (paridade manual bancário).
  static String resolveKindFromData(Map<String, dynamic> data) {
    final raw =
        (data['category'] ?? data['channelKind'] ?? 'escala').toString();
    return normalizeKind(raw);
  }

  static NotificationModuleTheme forKind(String? raw) {
    switch (normalizeKind(raw)) {
      case 'audiencia':
        return NotificationModuleTheme(
          kind: 'audiencia',
          label: tr('Compromisso'),
          emoji: '📅',
          channelId: 'controletotal_audiencia',
          channelName: '📅 Compromissos',
          channelDescription: 'Lembretes de compromissos particulares',
          colorArgb: 0xFF2563EB,
          threadId: 'controletotal_audiencia',
          bannerAsset: 'assets/images/push_banners/push-banner-compromisso.png',
          webBannerPath: '/icons/push-banner-compromisso.png',
        );
      case 'compromisso':
        return NotificationModuleTheme(
          kind: 'compromisso',
          label: tr('Compromisso'),
          emoji: '📅',
          channelId: 'controletotal_compromisso',
          channelName: '📅 Compromissos e Reuniões',
          channelDescription: 'Lembretes de reuniões e compromissos agendados',
          colorArgb: 0xFF2563EB,
          threadId: 'controletotal_compromisso',
          bannerAsset: 'assets/images/push_banners/push-banner-compromisso.png',
          webBannerPath: '/icons/push-banner-compromisso.png',
        );
      case 'financeiro':
        return NotificationModuleTheme(
          kind: 'financeiro',
          label: tr('Financeiro'),
          emoji: '💰',
          channelId: 'controletotal_financeiro',
          channelName: '💰 Financeiro e Contas a Pagar',
          channelDescription:
              'Vencimentos de boletos, faturas e alertas financeiros',
          colorArgb: 0xFF0D9488,
          threadId: 'controletotal_financeiro',
          bannerAsset: 'assets/images/push_banners/push-banner-financeiro.png',
          webBannerPath: '/icons/push-banner-financeiro.png',
        );
      case 'folga':
        return NotificationModuleTheme(
          kind: 'folga',
          label: tr('Folga'),
          emoji: '🌴',
          channelId: 'controletotal_folga',
          channelName: '🌴 Folgas (Produtividade)',
          channelDescription: 'Folgas e produtividade — WISDOMAPP',
          colorArgb: 0xFF7C3AED,
          threadId: 'controletotal_folga',
          bannerAsset: 'assets/images/push_banners/push-banner-folga.png',
          webBannerPath: '/icons/push-banner-folga.png',
        );
      default:
        return NotificationModuleTheme(
          kind: 'escala',
          label: tr('Escala'),
          emoji: '⏰',
          channelId: 'controletotal_escala',
          channelName: '⏰ Escalas e Plantões',
          channelDescription: 'Plantões, escalas e banco de horas — WISDOMAPP',
          colorArgb: 0xFFEA580C,
          threadId: 'controletotal_escala',
          bannerAsset: 'assets/images/push_banners/push-banner-escala.png',
          webBannerPath: '/icons/push-banner-escala.png',
        );
    }
  }

  static const allKinds = [
    'escala',
    'compromisso',
    'audiencia',
    'financeiro',
    'folga',
  ];
}
