import 'package:flutter/material.dart';

import '../constants/commitment_symbols.dart';
import '../theme/app_colors.dart';
import '../theme/gemini_theme.dart';
import '../theme/theme_context.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// Peças visuais do formulário de **Compromisso particular** (tela cheia
/// [CompromissoFormPage] e sheet «Personalizar datas»). Só aparência: nenhum
/// dado é lido ou gravado aqui.
abstract final class CompromissoVisual {
  /// Texto/ícone legível SOBRE a cor escolhida (branco ou quase preto).
  static Color onColor(Color c) =>
      c.computeLuminance() > 0.55 ? const Color(0xFF0F172A) : Colors.white;

  /// Mesma cor um pouco mais escura (ponta do gradiente).
  static Color darken(Color c, [double t = 0.22]) =>
      Color.lerp(c, Colors.black, t) ?? c;

  /// A cor escolhida usada como TEXTO/ícone sobre o fundo do app: escurece
  /// cores claras no tema claro e clareia cores escuras no tema escuro.
  static Color ink(BuildContext context, Color c) {
    final l = c.computeLuminance();
    if (!context.isDarkMode && l > 0.45) {
      return Color.lerp(c, Colors.black, 0.45) ?? c;
    }
    if (context.isDarkMode && l < 0.10) {
      return Color.lerp(c, Colors.white, 0.55) ?? c;
    }
    return c;
  }

  /// Fundo suave da cor (badges, chips não selecionados).
  static Color soft(BuildContext context, Color c) =>
      c.withValues(alpha: context.isDarkMode ? 0.22 : 0.12);

  static const Duration anim = Duration(milliseconds: 220);
}

/// Card de seção com ícone colorido em gradiente + título.
class CompromissoSectionCard extends StatelessWidget {
  const CompromissoSectionCard({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
    required this.child,
    this.subtitle,
    this.trailing,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: context.appPanelDecoration(
        radius: 18,
        borderAccent: color,
        borderAlpha: 0.22,
      ),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(11),
                  gradient: LinearGradient(
                    colors: [color, CompromissoVisual.darken(color, 0.18)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
                child: Icon(icon,
                    size: 19, color: CompromissoVisual.onColor(color)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      trv(title),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w900,
                        color: context.appTextPrimary,
                        height: 1.1,
                      ),
                    ),
                    if (subtitle != null)
                      Text(
                        trv(subtitle!),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: context.appTextSecondary,
                          height: 1.2,
                        ),
                      ),
                  ],
                ),
              ),
              if (trailing != null) trailing!,
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

/// Cabeçalho com gradiente na cor do compromisso + prévia ao vivo de como o
/// item aparece no calendário (título acompanha a digitação sem `setState`).
class CompromissoHeroPreview extends StatelessWidget {
  const CompromissoHeroPreview({
    super.key,
    required this.color,
    required this.symbol,
    required this.titleListenable,
    required this.heading,
    required this.subtitle,
    required this.dateLabel,
    required this.timeLabel,
    this.badges = const [],
    this.leadingIcon,
    this.placeholderTitle = 'TÍTULO DO COMPROMISSO',
  });

  final Color color;
  final CommitmentSymbol? symbol;
  final ValueNotifier<TextEditingValue> titleListenable;
  final String heading;
  final String subtitle;
  final String dateLabel;
  final String timeLabel;

  /// Etiquetas pequenas (ex.: «Todo ano», «Despertar»).
  final List<(IconData, String)> badges;

  /// Ícone fixo no lugar do símbolo deduzido do título (ex.: plantão).
  final IconData? leadingIcon;

  /// Texto da prévia enquanto o título está vazio.
  final String placeholderTitle;

  Widget _symbol(String title, double size, Color on) {
    final icon = leadingIcon;
    if (icon != null) return Icon(icon, size: size, color: on);
    return commitmentSymbolWidget(
      symbol: symbol,
      title: title,
      size: size,
      color: on,
    );
  }

  @override
  Widget build(BuildContext context) {
    final on = CompromissoVisual.onColor(color);
    final end = CompromissoVisual.darken(color, 0.28);
    return AnimatedContainer(
      duration: CompromissoVisual.anim,
      curve: Curves.easeOut,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(
          colors: [color, end],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: context.isDarkMode ? 0.28 : 0.35),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              AnimatedSwitcher(
                duration: CompromissoVisual.anim,
                transitionBuilder: (c, a) =>
                    ScaleTransition(scale: a, child: c),
                child: Container(
                  key: ValueKey('${symbol?.raw}|${color.toARGB32()}'),
                  width: 50,
                  height: 50,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: on.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: on.withValues(alpha: 0.30)),
                  ),
                  child: ValueListenableBuilder<TextEditingValue>(
                    valueListenable: titleListenable,
                    builder: (_, v, __) => _symbol(v.text, 27, on),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      trv(heading),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w900,
                        color: on,
                        height: 1.1,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      trv(subtitle),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: on.withValues(alpha: 0.86),
                        height: 1.2,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // «Como aparece no calendário»: mini cartão com a cor real.
          Container(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
            decoration: BoxDecoration(
              color: context.isDarkMode
                  ? const Color(0xFF0F172A).withValues(alpha: 0.55)
                  : Colors.white.withValues(alpha: 0.94),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.visibility_rounded,
                        size: 13, color: context.appTextSecondary),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        tr('Prévia no calendário'),
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.3,
                          color: context.appTextSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                AnimatedContainer(
                  duration: CompromissoVisual.anim,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      ValueListenableBuilder<TextEditingValue>(
                        valueListenable: titleListenable,
                        builder: (_, v, __) => _symbol(v.text, 16, on),
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: ValueListenableBuilder<TextEditingValue>(
                          valueListenable: titleListenable,
                          builder: (_, v, __) {
                            final t = v.text.trim();
                            return Text(
                              trv(t.isEmpty ? placeholderTitle : t),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w900,
                                color:
                                    t.isEmpty ? on.withValues(alpha: 0.7) : on,
                                letterSpacing: 0.2,
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        trv(timeLabel),
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: on.withValues(alpha: 0.92),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _heroChip(Icons.calendar_month_rounded, dateLabel, on),
              _heroChip(Icons.schedule_rounded, timeLabel, on),
              for (final b in badges) _heroChip(b.$1, b.$2, on),
            ],
          ),
        ],
      ),
    );
  }

  Widget _heroChip(IconData icon, String label, Color on) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: on.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: on.withValues(alpha: 0.22)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: on),
          const SizedBox(width: 5),
          Text(
            trv(label),
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              color: on,
            ),
          ),
        ],
      ),
    );
  }
}

/// Rodapé do formulário: Cancelar + Salvar grande na cor do compromisso.
class CompromissoSaveFooter extends StatelessWidget {
  const CompromissoSaveFooter({
    super.key,
    required this.color,
    required this.onCancel,
    required this.onSave,
    required this.saveLabel,
    this.isBusy = false,
    this.busyLabel = 'Salvando…',
    this.saveIcon = Icons.check_circle_rounded,
    this.enabled = true,
  });

  final Color color;

  /// null = sem botão Cancelar (Salvar ocupa a largura toda).
  final VoidCallback? onCancel;
  final VoidCallback onSave;
  final String saveLabel;

  /// Gravando: desativa os dois botões e mostra progresso no Salvar.
  final bool isBusy;
  final String busyLabel;
  final IconData saveIcon;

  /// false = Salvar cinza e sem toque (ex.: falta escolher o plantão).
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final ativo = enabled && !isBusy;
    final fill = enabled
        ? color
        : (context.isDarkMode
            ? const Color(0xFF475569)
            : const Color(0xFF94A3B8));
    final on = CompromissoVisual.onColor(fill);
    final radius = BorderRadius.circular(GeminiTheme.buttonRadius);
    return Row(
      children: [
        if (onCancel != null) ...[
          Expanded(
            flex: 2,
            child: OutlinedButton(
              onPressed: isBusy ? null : onCancel,
              style: OutlinedButton.styleFrom(
                foregroundColor: context.appTextSecondary,
                backgroundColor: context.isDarkMode
                    ? context.appInputFill
                    : const Color(0xFFF8FAFC),
                side: BorderSide(
                  color: context.isDarkMode
                      ? context.appBorderSubtle
                      : AppColors.primary.withValues(alpha: 0.25),
                  width: 1.2,
                ),
                minimumSize: const Size(0, 54),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                shape: RoundedRectangleBorder(borderRadius: radius),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.close_rounded, size: 20),
                    SizedBox(width: 6),
                    Text(
                      tr('Cancelar'),
                      style:
                          TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
        ],
        Expanded(
          flex: 3,
          child: AnimatedContainer(
            duration: CompromissoVisual.anim,
            decoration: BoxDecoration(
              borderRadius: radius,
              gradient: LinearGradient(
                colors: [fill, CompromissoVisual.darken(fill, 0.22)],
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
              ),
              border: fill.computeLuminance() > 0.8
                  ? Border.all(color: context.appBorderSubtle)
                  : null,
              boxShadow: [
                if (ativo)
                  BoxShadow(
                    color: fill.withValues(alpha: 0.38),
                    blurRadius: 12,
                    offset: const Offset(0, 5),
                  ),
              ],
            ),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: ativo ? onSave : null,
                borderRadius: radius,
                child: SizedBox(
                  height: 54,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (isBusy)
                              SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.2,
                                  color: on,
                                ),
                              )
                            else
                              Icon(saveIcon, size: 22, color: on),
                            const SizedBox(width: 8),
                            Text(
                              trv(isBusy ? busyLabel : saveLabel),
                              style: TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: 15.5,
                                letterSpacing: 0.2,
                                color: on,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
