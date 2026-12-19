import '../constants/app_verse.dart';
import 'logos_app_raio.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/theme_context.dart';
import '../utils/url_launcher_helper.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';
import 'package:controle_total_premium/l10n/traducao_conteudo.dart';

/// Diálogo central estilo “push” premium: cantos amplos, sombra, hierarquia clara.
/// O corpo fica em área rolável com altura máxima para o botão inferior e ações sempre visíveis.
/// [onLater] é chamado **antes** do fechamento; não é necessário chamar [Navigator.pop] dentro dele.
Future<T?> showPremiumCenterMessageDialog<T>({
  required BuildContext context,
  required IconData headerIcon,
  required String title,
  String? subtitle,
  required String bodyText,
  String signature = 'Atenciosamente, equipe WISDOMAPP',
  /// Quando preenchido, substitui o corpo de texto (ex.: resumo semanal em cartões).
  Widget? customBody,
  List<Widget> extraActions = const [],
  Widget? primaryButton,
  String laterLabel = 'Depois',
  VoidCallback? onLater,
  /// Se true, não mostra o segundo botão «Depois/OK» no rodapé (usa só o do cabeçalho).
  bool hideFooterLaterButton = false,
  bool barrierDismissible = true,
  /// 📖⚡ Mostra a logo do WisdomApp + Raio no lugar do ícone (igual CT).
  bool logosAppRaio = false,
  /// Selo do tipo abaixo das logos: 🔧 manutenção · 🚀 melhorias/novidades.
  TipoAviso? tipoAviso,
}) {
  return showDialog<T>(
    context: context,
    useRootNavigator: true,
    barrierDismissible: barrierDismissible,
    barrierColor: Colors.black.withValues(alpha: 0.48),
    builder: (ctx) {
      final mq = MediaQuery.of(ctx);
      final maxW = mq.size.width.clamp(0.0, 420.0);
      final maxDialogH = (mq.size.height - mq.padding.vertical) * 0.88;
      final dark = ctx.isDarkMode;

      void dismiss() {
        onLater?.call();
        if (!ctx.mounted) return;
        Navigator.of(ctx, rootNavigator: true).maybePop();
      }

      return Center(
        child: Material(
          color: Colors.transparent,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxW, maxHeight: maxDialogH),
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 20),
              decoration: BoxDecoration(
                color: dark ? ctx.appSurface : Colors.white,
                borderRadius: BorderRadius.circular(28),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.deepBlueDark.withValues(alpha: 0.22),
                    blurRadius: 32,
                    offset: const Offset(0, 16),
                  ),
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.12),
                    blurRadius: 20,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(28),
                child: Column(
                  mainAxisSize: MainAxisSize.max,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      height: 5,
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            AppColors.deepBlueDark,
                            AppColors.deepBlue,
                            AppColors.accent,
                          ],
                          begin: Alignment.centerLeft,
                          end: Alignment.centerRight,
                        ),
                      ),
                    ),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(10, 10, 8, 0),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: dark
                              ? [
                                  AppColors.primary.withValues(alpha: 0.14),
                                  ctx.appSurface,
                                ]
                              : [
                                  const Color(0xFFEFF6FF),
                                  Colors.white,
                                ],
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (logosAppRaio)
                            LogosAppRaio(tamanho: 46, tipo: tipoAviso)
                          else
                          Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: dark ? ctx.appSurfaceHigh : Colors.white,
                              borderRadius: BorderRadius.circular(14),
                              boxShadow: [
                                BoxShadow(
                                  color: AppColors.primary.withValues(alpha: 0.12),
                                  blurRadius: 8,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                              border: Border.all(
                                color: AppColors.primary.withValues(alpha: 0.12),
                              ),
                            ),
                            child: Icon(
                              headerIcon,
                              color: AppColors.primary,
                              size: 26,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  trc(title),
                                  style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w800,
                                    color: dark
                                        ? ctx.appTextPrimary
                                        : const Color(0xFF0F172A),
                                    height: 1.25,
                                    letterSpacing: 0.1,
                                  ),
                                ),
                                if (subtitle != null && subtitle.isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    trc(subtitle),
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: ctx.appTextMuted,
                                      height: 1.3,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          TextButton(
                            onPressed: dismiss,
                            style: TextButton.styleFrom(
                              foregroundColor: AppColors.primary,
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: Text(
                              trc(laterLabel),
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 15,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          return SingleChildScrollView(
                            padding: EdgeInsets.fromLTRB(22, 8, 22, hideFooterLaterButton ? 18 : 8),
                            child: ConstrainedBox(
                              constraints: BoxConstraints(minWidth: constraints.maxWidth),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (customBody != null)
                                    customBody
                                  else
                                    _SelectableLinkBody(
                                      text: bodyText,
                                      baseStyle: TextStyle(
                                        fontSize: 14.5,
                                        height: 1.45,
                                        color: ctx.appTextSecondary,
                                        fontWeight: FontWeight.w500,
                                      ),
                                      linkStyle: TextStyle(
                                        fontSize: 14.5,
                                        height: 1.45,
                                        color: AppColors.primary,
                                        fontWeight: FontWeight.w700,
                                        decoration: TextDecoration.underline,
                                      ),
                                    ),
                                  if (customBody == null && signature.isNotEmpty) ...[
                                    const SizedBox(height: 10),
                                    Text(
                                      trc(signature),
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontStyle: FontStyle.italic,
                                        color: ctx.appTextMuted,
                                        height: 1.35,
                                      ),
                                    ),
                                    // 📖 Versículo do dono nos avisos (igual CT, 13/12/2026).
                                    if (logosAppRaio) ...[
                                      const SizedBox(height: 6),
                                      Text(
                                        '📖 ${AppVerse.fullNoIdioma}',
                                        key: const ValueKey('aviso.versiculo'),
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontStyle: FontStyle.italic,
                                          color: dark ? ctx.appTextMuted : const Color(0xFF0A2540),
                                          height: 1.35,
                                          fontFamilyFallback: const ['Emoji'],
                                        ),
                                      ),
                                    ],
                                  ],
                                  if (extraActions.isNotEmpty) ...[
                                    const SizedBox(height: 12),
                                    Column(
                                      crossAxisAlignment: CrossAxisAlignment.stretch,
                                      children: extraActions,
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    if (primaryButton != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
                        child: primaryButton,
                      ),
                    if (!hideFooterLaterButton)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 14, top: 2),
                        child: Center(
                          child: TextButton(
                            onPressed: dismiss,
                            child: Text(
                              trc(laterLabel),
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                                color: ctx.appTextMuted,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// Corpo com URLs tocáveis (abre no handler externo via [UrlLauncher]).
class _SelectableLinkBody extends StatelessWidget {
  final String text;
  final TextStyle baseStyle;
  final TextStyle linkStyle;

  const _SelectableLinkBody({
    required this.text,
    required this.baseStyle,
    required this.linkStyle,
  });

  static final _urlRe = RegExp(r'https?://[^\s]+', caseSensitive: false);

  @override
  Widget build(BuildContext context) {
    final spans = <InlineSpan>[];
    var start = 0;
    for (final m in _urlRe.allMatches(text)) {
      if (m.start > start) {
        spans.add(TextSpan(text: trc(text.substring(start, m.start)), style: baseStyle));
      }
      final url = m.group(0)!;
      spans.add(
        TextSpan(
          text: trv(url),
          style: linkStyle,
          recognizer: TapGestureRecognizer()
            ..onTap = () async {
              try {
                await openPromoMaintenanceLink(url);
              } catch (_) {}
            },
        ),
      );
      start = m.end;
    }
    if (start < text.length) {
      spans.add(TextSpan(text: trc(text.substring(start)), style: baseStyle));
    }
    if (spans.isEmpty) {
      return SelectableText(trc(text), style: baseStyle);
    }
    return SelectableText.rich(
      TextSpan(children: spans),
    );
  }
}
