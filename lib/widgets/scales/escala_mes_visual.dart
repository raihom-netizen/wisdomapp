import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../shared/utils/holiday_helper.dart';
import '../../theme/app_colors.dart';
import '../../theme/theme_context.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// Peças visuais do módulo Agenda/Escala (calendário, resumo do mês, estados
/// vazios). **Só aparência:** nada aqui calcula horas/valores, lê ou grava
/// dados — os números chegam prontos (já formatados) de quem chama.
abstract final class EscalaVisual {
  /// Gradiente de identidade do calendário (mesmo do logo).
  static const List<Color> gradCalendario = [
    Color(0xFF0B1F4B),
    Color(0xFF1E3A8A),
    Color(0xFF2D5BFF),
  ];

  static const List<Color> gradDiurno = [Color(0xFFF59E0B), Color(0xFFF97316)];
  static const List<Color> gradNoturno = [Color(0xFF4338CA), Color(0xFF6366F1)];
  /// «Total de horas» (diurnas + noturnas) — vermelho de destaque (#DC2626).
  static const List<Color> gradTotalHoras = [
    Color(0xFFB91C1C),
    Color(0xFFDC2626)
  ];
  static const List<Color> gradPlantoes = [Color(0xFF1D4ED8), Color(0xFF3B82F6)];
  static const List<Color> gradExtras = [Color(0xFF047857), Color(0xFF10B981)];
  static const List<Color> gradPrevisto = [Color(0xFF0E7490), Color(0xFF06B6D4)];
  static const List<Color> gradRecebido = [Color(0xFF15803D), Color(0xFF22C55E)];
  static const List<Color> gradServicos = [Color(0xFF6D28D9), Color(0xFF8B5CF6)];
  static const List<Color> gradTeto = [Color(0xFF0F766E), Color(0xFF14B8A6)];
  static const List<Color> gradTetoAlerta = [
    Color(0xFFB91C1C),
    Color(0xFFEF4444)
  ];

  static const Duration anim = Duration(milliseconds: 260);

  static Color darken(Color c, [double t = 0.2]) =>
      Color.lerp(c, Colors.black, t) ?? c;
}

/// Cabeçalho do calendário: faixa em gradiente com o mês/ano grande e as
/// setas de navegação. As setas só chamam [onAnterior]/[onProximo] — quem
/// troca a página é o próprio calendário (mesmo fluxo do arrasto).
class EscalaCalendarioHeader extends StatelessWidget {
  const EscalaCalendarioHeader({
    super.key,
    required this.mes,
    required this.onAnterior,
    required this.onProximo,
    this.subtitulo,
    this.compacto = false,
  });

  final DateTime mes;
  final VoidCallback onAnterior;
  final VoidCallback onProximo;
  final String? subtitulo;
  final bool compacto;

  @override
  Widget build(BuildContext context) {
    final nomeMes = dataNoIdioma('MMMM').format(mes).toUpperCase();
    final agora = DateTime.now();
    final ehMesAtual = agora.year == mes.year && agora.month == mes.month;
    final dark = context.isDarkMode;
    final grad = dark
        ? const [Color(0xFF0A1633), Color(0xFF14295E), Color(0xFF1D4ED8)]
        : EscalaVisual.gradCalendario;
    Widget seta(IconData icon, VoidCallback onTap, String tip) {
      return Tooltip(
        message: trv(tip),
        child: Material(
          color: Colors.white.withValues(alpha: 0.14),
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(
              width: compacto ? 40 : 44,
              height: compacto ? 40 : 44,
              child: Icon(icon, color: Colors.white, size: compacto ? 26 : 28),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: EdgeInsets.fromLTRB(
          compacto ? 6 : 10, compacto ? 8 : 10, compacto ? 6 : 10, compacto ? 8 : 10),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: grad,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(compacto ? 18 : 20),
        boxShadow: [
          BoxShadow(
            color: grad.last.withValues(alpha: dark ? 0.30 : 0.28),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        children: [
          seta(Icons.chevron_left_rounded, onAnterior, 'Mês anterior'),
          Expanded(
            child: AnimatedSwitcher(
              duration: EscalaVisual.anim,
              transitionBuilder: (w, a) => FadeTransition(
                opacity: a,
                child: SlideTransition(
                  position: Tween<Offset>(
                          begin: const Offset(0, 0.25), end: Offset.zero)
                      .animate(a),
                  child: w,
                ),
              ),
              child: Column(
                key: ValueKey('${mes.year}-${mes.month}'),
                mainAxisSize: MainAxisSize.min,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          trv(nomeMes),
                          style: TextStyle(
                            fontSize: compacto ? 19 : 21,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.6,
                            color: Colors.white,
                            height: 1.1,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          trv('${mes.year}'),
                          style: TextStyle(
                            fontSize: compacto ? 15 : 16,
                            fontWeight: FontWeight.w700,
                            color: Colors.white.withValues(alpha: 0.78),
                            height: 1.1,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (subtitulo != null || ehMesAtual) ...[
                    const SizedBox(height: 3),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        trv(subtitulo ?? 'Mês atual'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.3,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          seta(Icons.chevron_right_rounded, onProximo, 'Próximo mês'),
        ],
      ),
    );
  }
}

/// Legenda compacta do calendário (o que cada marca significa).
class EscalaCalendarioLegenda extends StatelessWidget {
  const EscalaCalendarioLegenda({super.key, this.rotuloItem = 'Compromisso / financeiro'});

  /// Texto da amostra colorida (no WisdomApp não há plantão).
  final String rotuloItem;

  @override
  Widget build(BuildContext context) {
    final red = context.appCalendarHoliday;
    final txt = context.appTextSecondary;
    Widget item(Widget marca, String rotulo) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            marca,
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                trv(rotulo),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: txt,
                ),
              ),
            ),
          ],
        );
    Widget quadradinho(List<Color> cores) => Container(
          width: 14,
          height: 14,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(4),
            gradient: LinearGradient(colors: cores),
          ),
        );
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 12,
      runSpacing: 6,
      children: [
        item(
          quadradinho(const [Color(0xFF3F51B5), Color(0xFFE91E63)]),
          rotuloItem,
        ),
        item(
          Row(mainAxisSize: MainAxisSize.min, children: [
            for (final c in const [
              Color(0xFF3F51B5),
              Color(0xFFF59E0B),
              Color(0xFF10B981),
            ])
              Container(
                width: 6,
                height: 6,
                margin: const EdgeInsets.only(right: 2),
                decoration: BoxDecoration(color: c, shape: BoxShape.circle),
              ),
          ]),
          'Itens do dia',
        ),
        item(
          Container(
            width: 14,
            height: 14,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: AppColors.primary, width: 2),
            ),
          ),
          'Hoje',
        ),
        item(
          // Amostra da célula vermelha (fim de semana/feriado). Antes era o
          // texto «31», que parecia um dia do mês e confundia.
          Container(
            width: 14,
            height: 14,
            decoration: BoxDecoration(
              color: red.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: red.withValues(alpha: 0.55), width: 1.4),
            ),
          ),
          'Sáb · Dom · Feriado',
        ),
      ],
    );
  }
}

/// Pontinhos no rodapé da célula do calendário — um por item do dia (até 4),
/// na cor de cada plantão/compromisso, com aro branco para aparecer sobre o
/// fundo colorido da célula.
class EscalaDiaPontos extends StatelessWidget {
  const EscalaDiaPontos({super.key, required this.cores, this.max = 4});

  final List<Color> cores;
  final int max;

  @override
  Widget build(BuildContext context) {
    if (cores.isEmpty) return const SizedBox.shrink();
    final mostrar = cores.take(max).toList();
    final extra = cores.length - mostrar.length;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final c in mostrar)
          Container(
            width: 6,
            height: 6,
            margin: const EdgeInsets.symmetric(horizontal: 1),
            decoration: BoxDecoration(
              color: c,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 1),
            ),
          ),
        if (extra > 0)
          Padding(
            padding: const EdgeInsets.only(left: 1),
            child: Text(
              trv('+$extra'),
              style: const TextStyle(
                fontSize: 7.5,
                fontWeight: FontWeight.w900,
                color: Colors.white,
                height: 1,
                shadows: [Shadow(color: Colors.black54, blurRadius: 2)],
              ),
            ),
          ),
      ],
    );
  }
}

/// Título de seção com ícone em gradiente (mesmo padrão dos módulos já
/// modernizados).
class EscalaSecaoTitulo extends StatelessWidget {
  const EscalaSecaoTitulo({
    super.key,
    required this.icon,
    required this.titulo,
    required this.gradiente,
    this.subtitulo,
    this.trailing,
  });

  final IconData icon;
  final String titulo;
  final List<Color> gradiente;
  final String? subtitulo;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 36,
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            gradient: LinearGradient(
              colors: gradiente,
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            boxShadow: [
              BoxShadow(
                color: gradiente.last.withValues(alpha: 0.30),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Icon(icon, size: 20, color: Colors.white),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                trv(titulo),
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                  color: context.appTextPrimary,
                  height: 1.2,
                ),
              ),
              if (subtitulo != null)
                Text(
                  trv(subtitulo!),
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: context.appTextSecondary,
                    height: 1.3,
                  ),
                ),
            ],
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: 8), trailing!],
      ],
    );
  }
}

/// Um indicador do resumo do mês: card em gradiente com ícone, rótulo,
/// valor principal e linha de apoio. [valor]/[detalhe] chegam formatados.
class EscalaKpiCard extends StatelessWidget {
  const EscalaKpiCard({
    super.key,
    required this.icon,
    required this.rotulo,
    required this.valor,
    required this.gradiente,
    this.detalhe,
    this.onTap,
    this.progresso,
    this.progressoRotulo,
  });

  final IconData icon;
  final String rotulo;
  final String valor;
  final String? detalhe;
  final List<Color> gradiente;
  final VoidCallback? onTap;

  /// 0..1 (pode passar de 1: a barra enche e fica no limite). Só exibe.
  final double? progresso;
  final String? progressoRotulo;

  @override
  Widget build(BuildContext context) {
    final dark = context.isDarkMode;
    final base = gradiente.last;
    final card = Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: dark
              ? [
                  EscalaVisual.darken(gradiente.first, 0.35),
                  EscalaVisual.darken(base, 0.45),
                ]
              : gradiente,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: dark
              ? base.withValues(alpha: 0.55)
              : Colors.white.withValues(alpha: 0.25),
        ),
        boxShadow: [
          BoxShadow(
            color: base.withValues(alpha: dark ? 0.22 : 0.30),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            right: -6,
            top: -8,
            child: Icon(icon,
                size: 54, color: Colors.white.withValues(alpha: 0.12)),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.20),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Icon(icon, size: 15, color: Colors.white),
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      trv(rotulo.toUpperCase()),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.5,
                        height: 1.15,
                        color: Colors.white.withValues(alpha: 0.92),
                      ),
                    ),
                  ),
                  if (onTap != null)
                    Icon(Icons.chevron_right_rounded,
                        size: 18, color: Colors.white.withValues(alpha: 0.8)),
                ],
              ),
              const SizedBox(height: 8),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  trv(valor),
                  maxLines: 1,
                  style: const TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w900,
                    color: Colors.white,
                    height: 1.1,
                  ),
                ),
              ),
              if (detalhe != null) ...[
                const SizedBox(height: 3),
                Text(
                  trv(detalhe!),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    height: 1.25,
                    color: Colors.white.withValues(alpha: 0.86),
                  ),
                ),
              ],
              if (progresso != null) ...[
                const SizedBox(height: 8),
                EscalaBarraProgresso(
                  fracao: progresso!,
                  rotulo: progressoRotulo,
                ),
              ],
            ],
          ),
        ],
      ),
    );
    if (onTap == null) return card;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: card,
      ),
    );
  }
}

/// Barra de progresso branca (para usar sobre gradiente) que anima até
/// [fracao] ao montar e quando o valor muda.
class EscalaBarraProgresso extends StatelessWidget {
  const EscalaBarraProgresso({super.key, required this.fracao, this.rotulo});

  final double fracao;
  final String? rotulo;

  @override
  Widget build(BuildContext context) {
    final alvo = fracao.isNaN ? 0.0 : fracao.clamp(0.0, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: SizedBox(
            height: 8,
            child: Stack(
              children: [
                Positioned.fill(
                  child: ColoredBox(
                      color: Colors.white.withValues(alpha: 0.22)),
                ),
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: alvo),
                  duration: const Duration(milliseconds: 900),
                  curve: Curves.easeOutCubic,
                  builder: (_, v, __) => FractionallySizedBox(
                    widthFactor: v,
                    heightFactor: 1,
                    alignment: Alignment.centerLeft,
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(99),
                        gradient: LinearGradient(colors: [
                          Colors.white.withValues(alpha: 0.75),
                          Colors.white,
                        ]),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (rotulo != null) ...[
          const SizedBox(height: 3),
          Text(
            trv(rotulo!),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w800,
              color: Colors.white.withValues(alpha: 0.88),
            ),
          ),
        ],
      ],
    );
  }
}

/// Grade responsiva de KPIs: 2 colunas no celular, 3 a partir de 560 px e
/// 4 a partir de 820 px. Altura natural de cada card (sem cortar texto).
class EscalaKpiGrid extends StatelessWidget {
  const EscalaKpiGrid({super.key, required this.cards, this.maxColunas = 4});

  final List<Widget> cards;
  final int maxColunas;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      var cols = c.maxWidth >= 820 ? 4 : (c.maxWidth >= 560 ? 3 : 2);
      if (cols > maxColunas) cols = maxColunas;
      const gap = 10.0;
      // Linhas com a mesma altura (o card mais alto da linha manda).
      final linhas = <Widget>[];
      for (var i = 0; i < cards.length; i += cols) {
        if (linhas.isNotEmpty) linhas.add(const SizedBox(height: gap));
        linhas.add(IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var j = 0; j < cols; j++) ...[
                if (j > 0) const SizedBox(width: gap),
                Expanded(
                  child: i + j < cards.length
                      ? _Entrada(index: i + j, child: cards[i + j])
                      : const SizedBox.shrink(),
                ),
              ],
            ],
          ),
        ));
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: linhas,
      );
    });
  }
}

class _Entrada extends StatelessWidget {
  const _Entrada({required this.child, this.index = 0});
  final Widget child;
  final int index;

  @override
  Widget build(BuildContext context) {
    final ms = 240 + (index.clamp(0, 8) * 45);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: ms),
      curve: Curves.easeOutCubic,
      builder: (_, t, c) => Opacity(
        opacity: t,
        child: Transform.translate(offset: Offset(0, (1 - t) * 10), child: c),
      ),
      child: child,
    );
  }
}

/// Estado vazio ilustrado (círculos concêntricos + ícone em gradiente).
class EscalaEstadoVazio extends StatelessWidget {
  const EscalaEstadoVazio({
    super.key,
    required this.icon,
    required this.titulo,
    required this.mensagem,
    this.gradiente = EscalaVisual.gradCalendario,
    this.compacto = false,
  });

  final IconData icon;
  final String titulo;
  final String mensagem;
  final List<Color> gradiente;
  final bool compacto;

  @override
  Widget build(BuildContext context) {
    final c = gradiente.last;
    final dark = context.isDarkMode;
    final tam = compacto ? 76.0 : 96.0;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
          horizontal: 16, vertical: compacto ? 16 : 22),
      decoration: BoxDecoration(
        color: c.withValues(alpha: dark ? 0.08 : 0.04),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: c.withValues(alpha: dark ? 0.28 : 0.16)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: tam,
            height: tam,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: c.withValues(alpha: dark ? 0.10 : 0.07),
                  ),
                ),
                Container(
                  width: tam * 0.76,
                  height: tam * 0.76,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: c.withValues(alpha: dark ? 0.16 : 0.11),
                  ),
                ),
                Container(
                  width: tam * 0.54,
                  height: tam * 0.54,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      colors: gradiente,
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: c.withValues(alpha: 0.35),
                        blurRadius: 12,
                        offset: const Offset(0, 5),
                      ),
                    ],
                  ),
                  child:
                      Icon(icon, color: Colors.white, size: tam * 0.28),
                ),
                Positioned(
                  right: tam * 0.08,
                  top: tam * 0.12,
                  child: Icon(Icons.auto_awesome_rounded,
                      size: 14, color: c.withValues(alpha: 0.7)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(
            trv(titulo),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w900,
              color: context.appTextPrimary,
              height: 1.25,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            trv(mensagem),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.35,
              color: context.appTextSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

/// Faixa de topo de um card de resumo: gradiente com selo da data e título.
class EscalaCardTopo extends StatelessWidget {
  const EscalaCardTopo({
    super.key,
    required this.titulo,
    required this.icon,
    this.subtitulo,
    this.data,
    this.gradiente = EscalaVisual.gradCalendario,
  });

  final String titulo;
  final IconData icon;
  final String? subtitulo;
  final DateTime? data;
  final List<Color> gradiente;

  @override
  Widget build(BuildContext context) {
    final dark = context.isDarkMode;
    final d = data;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: dark
              ? gradiente.map((c) => EscalaVisual.darken(c, 0.25)).toList()
              : gradiente,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Row(
        children: [
          if (d != null)
            Container(
              width: 46,
              padding: const EdgeInsets.symmetric(vertical: 4),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.18),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    trv(dataNoIdioma('EEE')
                        .format(d)
                        .replaceAll('.', '')
                        .toUpperCase()),
                    style: TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.4,
                      color: _vermelho(d)
                          ? const Color(0xFFE53935)
                          : const Color(0xFF475569),
                    ),
                  ),
                  Text(
                    trv(d.day.toString().padLeft(2, '0')),
                    style: TextStyle(
                      fontSize: 19,
                      height: 1.05,
                      fontWeight: FontWeight.w900,
                      color: _vermelho(d)
                          ? const Color(0xFFE53935)
                          : const Color(0xFF0B1F4B),
                    ),
                  ),
                ],
              ),
            )
          else
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: Colors.white, size: 20),
            ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    if (d != null) ...[
                      Icon(icon, size: 15, color: Colors.white),
                      const SizedBox(width: 5),
                    ],
                    Flexible(
                      child: Text(
                        trv(titulo),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w900,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
                if (subtitulo != null)
                  Text(
                    trv(subtitulo!),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: Colors.white.withValues(alpha: 0.85),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // Mesmo critério do calendário: sábado, domingo ou feriado nacional.
  static bool _vermelho(DateTime d) =>
      HolidayHelper.isWeekend(d) || HolidayHelper.isBrazilNationalHoliday(d);
}
