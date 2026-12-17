import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../constants/currency_formats.dart';
import '../theme/theme_context.dart';
import '../utils/fifty_two_weeks_plan.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// Um ponto de depósito para os gráficos da Meta (só exibição).
class GoalChartDeposit {
  const GoalChartDeposit({required this.date, required this.amount});
  final DateTime date;
  final double amount;
}

const _kTooltipBg = Color(0xFF0F172A);
const _kPendente = Color(0xFF94A3B8);
const _kSemanaAtual = Color(0xFFF59E0B);

/// Eixo com números redondos (1, 2, 2,5, 5 × 10ⁿ).
({double maxY, double intervalo}) _eixo(double maximo, {int divisoes = 4}) {
  if (maximo <= 0 || maximo.isNaN || maximo.isInfinite) {
    return (maxY: 100, intervalo: 25);
  }
  final bruto = maximo / divisoes;
  final mag = math.pow(10, (math.log(bruto) / math.ln10).floor()).toDouble();
  var passo = mag * 10;
  for (final m in const [1.0, 2.0, 2.5, 5.0, 10.0]) {
    if (mag * m >= bruto) {
      passo = mag * m;
      break;
    }
  }
  var topo = passo * divisoes;
  while (topo < maximo) {
    topo += passo;
  }
  return (maxY: topo, intervalo: passo);
}

/// «R$ 950», «R$ 9,5 mil», «R$ 1,2 mi».
String _rotuloEixo(double v) {
  String n(double x) => (x == x.roundToDouble()
          ? x.toStringAsFixed(0)
          : x.toStringAsFixed(1))
      .replaceAll('.', ',');
  if (v >= 1e6) return 'R\$ ${n(v / 1e6)} mi';
  if (v >= 1e3) return 'R\$ ${n(v / 1e3)} mil';
  return 'R\$ ${v.toStringAsFixed(0)}';
}

String _mesCurto(DateTime d) {
  final s = dataNoIdioma('MMM').format(d).replaceAll('.', '');
  return s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';
}

/// Painel (card) padrão dos gráficos da Meta — mesmo visual do Financeiro.
class GoalChartPanel extends StatelessWidget {
  const GoalChartPanel({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
    this.subtitle,
    this.legend = const [],
    required this.child,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String? subtitle;
  final List<Widget> legend;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: context.appPanelDecoration(
          radius: 20, borderAccent: color, borderAlpha: 0.18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [color, Color.lerp(color, Colors.black, 0.2)!],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: Colors.white, size: 18),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(trv(title),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w900,
                          color: context.appTextPrimary)),
                  if (subtitle != null)
                    Text(trv(subtitle!),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: context.appTextSecondary)),
                ],
              ),
            ),
          ]),
          if (legend.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 6, children: legend),
          ],
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

/// Pílula de legenda «● Rótulo  valor».
class GoalChartLegend extends StatelessWidget {
  const GoalChartLegend({
    super.key,
    required this.color,
    required this.label,
    this.value,
    this.dashed = false,
  });

  final Color color;
  final String label;
  final String? value;
  final bool dashed;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: context.appAccentSurface(color),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        dashed
            ? Container(width: 14, height: 2.5, color: color)
            : Container(
                width: 9,
                height: 9,
                decoration:
                    BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 6),
        Text(trv(value == null ? label : '$label  '),
            style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: context.appTextSecondary)),
        if (value != null)
          Text(trv(value!),
              style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w900,
                  color: context.appTextPrimary)),
      ]),
    );
  }
}

Widget _tituloEixo(BuildContext context, TitleMeta meta, String texto,
        {double fs = 10}) =>
    SideTitleWidget(
      axisSide: meta.axisSide,
      space: 5,
      child: Text(trv(texto),
          maxLines: 1,
          style: TextStyle(
              fontSize: fs,
              fontWeight: FontWeight.w700,
              color: context.appTextSecondary)),
    );

/// Animação de entrada (0 → 1) para os gráficos crescerem ao abrir.
class _Entrada extends StatelessWidget {
  const _Entrada({required this.builder});
  final Widget Function(double t) builder;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 650),
        curve: Curves.easeOutCubic,
        builder: (context, t, _) => builder(t),
      );
}

/// Evolução acumulada dos depósitos × valor alvo (linha).
///
/// Quando o acumulado ainda é pequeno perto do alvo, a escala abre
/// «ampliada» (só os depósitos) para a linha não ficar colada no zero; o
/// botão alterna entre «Ampliar» e «Ver alvo».
class GoalEvolucaoChart extends StatefulWidget {
  const GoalEvolucaoChart({
    super.key,
    required this.deposits,
    required this.target,
    required this.color,
    this.start,
    this.height = 220,
  });

  final List<GoalChartDeposit> deposits;
  final double target;
  final Color color;

  /// Início do eixo (ex.: início do Projeto 52 semanas).
  final DateTime? start;
  final double height;

  @override
  State<GoalEvolucaoChart> createState() => _GoalEvolucaoChartState();
}

class _GoalEvolucaoChartState extends State<GoalEvolucaoChart> {
  bool? _ampliar;

  @override
  Widget build(BuildContext context) {
    final deposits = widget.deposits;
    final target = widget.target;
    final color = widget.color;
    final start = widget.start;
    final height = widget.height;
    final ordenados = [...deposits]..sort((a, b) => a.date.compareTo(b.date));
    if (ordenados.isEmpty) return SizedBox(height: height);
    final primeiro = DateTime(
        ordenados.first.date.year, ordenados.first.date.month, ordenados.first.date.day);
    var inicio = primeiro.subtract(const Duration(days: 1));
    if (start != null && start.isBefore(inicio)) inicio = start;
    double xDe(DateTime d) => d.difference(inicio).inHours / 24.0;

    final pontos = <({double x, double y, DateTime d})>[
      (x: 0, y: 0, d: inicio),
    ];
    var acumulado = 0.0;
    for (final dep in ordenados) {
      acumulado += dep.amount;
      pontos.add((x: xDe(dep.date), y: acumulado, d: dep.date));
    }
    // Folga de 4% à direita: o último ponto e a última data não colam na borda.
    final maxX = math.max(pontos.last.x, 1.0) * 1.04;
    final podeAmpliar = target > 0 && acumulado > 0 && acumulado < target * 0.3;
    final ampliado = podeAmpliar && (_ampliar ?? true);
    final eixo = _eixo(ampliado ? acumulado : math.max(acumulado, target));
    final fmt = DateFormat('dd/MM', 'pt_BR');
    final intervaloX = maxX / 3;

    final grafico = SizedBox(
      height: height,
      child: _Entrada(
        builder: (t) => LineChart(
          LineChartData(
            minX: 0,
            maxX: maxX,
            minY: 0,
            maxY: eixo.maxY,
            clipData: const FlClipData.all(),
            gridData: FlGridData(
              show: true,
              drawVerticalLine: false,
              horizontalInterval: eixo.intervalo,
              getDrawingHorizontalLine: (_) => FlLine(
                color: context.appBorderSubtle,
                strokeWidth: 1,
                dashArray: const [4, 4],
              ),
            ),
            borderData: FlBorderData(show: false),
            extraLinesData: ExtraLinesData(horizontalLines: [
              if (target > 0 && target <= eixo.maxY)
                HorizontalLine(
                  y: target,
                  color: context.appTextSecondary.withValues(alpha: 0.8),
                  strokeWidth: 1.6,
                  dashArray: const [7, 5],
                  label: HorizontalLineLabel(
                    show: true,
                    alignment: Alignment.topLeft,
                    padding: const EdgeInsets.only(left: 4, bottom: 2),
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: context.appTextSecondary,
                    ),
                    labelResolver: (_) => 'Alvo ${_rotuloEixo(target)}',
                  ),
                ),
            ]),
            titlesData: FlTitlesData(
              leftTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 56,
                  interval: eixo.intervalo,
                  getTitlesWidget: (v, meta) => v > eixo.maxY + 0.01
                      ? const SizedBox.shrink()
                      : _tituloEixo(context, meta, _rotuloEixo(v)),
                ),
              ),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 24,
                  interval: intervaloX <= 0 ? 1 : intervaloX,
                  // Sem rótulo na borda direita (cortava em 360 px).
                  getTitlesWidget: (v, meta) => v >= meta.max - 0.01
                      ? const SizedBox.shrink()
                      : _tituloEixo(
                          context,
                          meta,
                          fmt.format(
                              inicio.add(Duration(hours: (v * 24).round()))),
                        ),
                ),
              ),
              topTitles:
                  const AxisTitles(sideTitles: SideTitles(showTitles: false)),
              rightTitles:
                  const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            ),
            lineBarsData: [
              LineChartBarData(
                spots: [for (final p in pontos) FlSpot(p.x, p.y * t)],
                isCurved: true,
                preventCurveOverShooting: true,
                curveSmoothness: 0.25,
                color: color,
                barWidth: 3,
                isStrokeCapRound: true,
                dotData: FlDotData(
                  show: pontos.length <= 40,
                  getDotPainter: (s, _, __, i) => FlDotCirclePainter(
                    radius: i == 0 ? 0 : 3.4,
                    color: color,
                    strokeWidth: 1.5,
                    strokeColor: context.appSurface,
                  ),
                ),
                belowBarData: BarAreaData(
                  show: true,
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      color.withValues(alpha: 0.28),
                      color.withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            ],
            lineTouchData: LineTouchData(
              touchTooltipData: LineTouchTooltipData(
                getTooltipColor: (_) => _kTooltipBg,
                tooltipRoundedRadius: 10,
                fitInsideHorizontally: true,
                fitInsideVertically: true,
                getTooltipItems: (spots) => spots.map((s) {
                  final i = s.spotIndex.clamp(0, pontos.length - 1);
                  final p = pontos[i];
                  return LineTooltipItem(
                    '${DateFormat('dd/MM/yyyy', 'pt_BR').format(p.d)}\n'
                    'Acumulado ${CurrencyFormats.formatBRL(p.y)}',
                    const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 11,
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
          duration: const Duration(milliseconds: 250),
        ),
      ),
    );
    if (!podeAmpliar) return grafico;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            key: const ValueKey('goal-evolucao-escala'),
            onPressed: () => setState(() => _ampliar = !ampliado),
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              foregroundColor: color,
            ),
            icon: Icon(
                ampliado ? Icons.zoom_out_map_rounded : Icons.zoom_in_rounded,
                size: 16),
            label: Text(trv(ampliado ? tr('Ver alvo no gráfico') : tr('Ampliar depósitos')),
                style: const TextStyle(
                    fontSize: 12, fontWeight: FontWeight.w800)),
          ),
        ),
        grafico,
      ],
    );
  }
}

/// Soma dos depósitos por mês (barras) — últimos [maxMeses] meses com dados.
class GoalDepositosPorMesChart extends StatelessWidget {
  const GoalDepositosPorMesChart({
    super.key,
    required this.deposits,
    required this.color,
    this.maxMeses = 12,
    this.height = 220,
  });

  final List<GoalChartDeposit> deposits;
  final Color color;
  final int maxMeses;
  final double height;

  /// Meses (do primeiro ao último depósito, sem buracos) e totais — exposto
  /// para teste.
  static List<({DateTime mes, double total, int qtd})> agrupar(
    List<GoalChartDeposit> deposits, {
    int maxMeses = 12,
  }) {
    if (deposits.isEmpty) return const [];
    final porMes = <String, ({double total, int qtd})>{};
    DateTime? min;
    DateTime? max;
    for (final d in deposits) {
      final m = DateTime(d.date.year, d.date.month);
      final k = '${m.year}-${m.month}';
      final atual = porMes[k];
      porMes[k] = (
        total: (atual?.total ?? 0) + d.amount,
        qtd: (atual?.qtd ?? 0) + 1,
      );
      if (min == null || m.isBefore(min)) min = m;
      if (max == null || m.isAfter(max)) max = m;
    }
    final out = <({DateTime mes, double total, int qtd})>[];
    var m = min!;
    while (!m.isAfter(max!)) {
      final v = porMes['${m.year}-${m.month}'];
      out.add((mes: m, total: v?.total ?? 0, qtd: v?.qtd ?? 0));
      m = DateTime(m.year, m.month + 1);
    }
    return out.length > maxMeses ? out.sublist(out.length - maxMeses) : out;
  }

  @override
  Widget build(BuildContext context) {
    final meses = agrupar(deposits, maxMeses: maxMeses);
    if (meses.isEmpty) return SizedBox(height: height);
    final maxV = meses.fold<double>(0, (a, b) => math.max(a, b.total));
    final eixo = _eixo(maxV);
    return SizedBox(
      height: height,
      child: LayoutBuilder(builder: (context, c) {
        final largura = ((c.maxWidth - 64) / meses.length) * 0.55;
        final barW = largura.clamp(6.0, 34.0);
        return _Entrada(
          builder: (t) => BarChart(
            BarChartData(
              maxY: eixo.maxY,
              minY: 0,
              alignment: BarChartAlignment.spaceAround,
              gridData: FlGridData(
                show: true,
                drawVerticalLine: false,
                horizontalInterval: eixo.intervalo,
                getDrawingHorizontalLine: (_) => FlLine(
                  color: context.appBorderSubtle,
                  strokeWidth: 1,
                  dashArray: const [4, 4],
                ),
              ),
              borderData: FlBorderData(show: false),
              titlesData: FlTitlesData(
                leftTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 56,
                    interval: eixo.intervalo,
                    getTitlesWidget: (v, meta) => v > eixo.maxY + 0.01
                        ? const SizedBox.shrink()
                        : _tituloEixo(context, meta, _rotuloEixo(v)),
                  ),
                ),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 24,
                    getTitlesWidget: (v, meta) {
                      final i = v.toInt();
                      if (i < 0 || i >= meses.length) {
                        return const SizedBox.shrink();
                      }
                      // Celular com muitos meses: rótulo em meses alternados.
                      if (meses.length > 7 && c.maxWidth < 520 && i.isOdd) {
                        return const SizedBox.shrink();
                      }
                      return _tituloEixo(context, meta, _mesCurto(meses[i].mes));
                    },
                  ),
                ),
                topTitles:
                    const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                rightTitles:
                    const AxisTitles(sideTitles: SideTitles(showTitles: false)),
              ),
              barGroups: [
                for (var i = 0; i < meses.length; i++)
                  BarChartGroupData(x: i, barRods: [
                    BarChartRodData(
                      toY: meses[i].total * t,
                      width: barW,
                      borderRadius:
                          const BorderRadius.vertical(top: Radius.circular(6)),
                      gradient: LinearGradient(
                        begin: Alignment.bottomCenter,
                        end: Alignment.topCenter,
                        colors: [color.withValues(alpha: 0.65), color],
                      ),
                    ),
                  ]),
              ],
              barTouchData: BarTouchData(
                touchTooltipData: BarTouchTooltipData(
                  getTooltipColor: (_) => _kTooltipBg,
                  tooltipRoundedRadius: 10,
                  fitInsideHorizontally: true,
                  fitInsideVertically: true,
                  getTooltipItem: (g, _, __, ___) {
                    final m = meses[g.x];
                    final nome = dataNoIdioma('MMMM yyyy').format(m.mes);
                    return BarTooltipItem(
                      '${nome[0].toUpperCase()}${nome.substring(1)}\n'
                      '${CurrencyFormats.formatBRL(m.total)} · '
                      '${m.qtd} ${m.qtd == 1 ? 'depósito' : 'depósitos'}',
                      const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 11,
                      ),
                    );
                  },
                ),
              ),
            ),
            duration: const Duration(milliseconds: 250),
          ),
        );
      }),
    );
  }
}

/// Projeto 52 semanas: valor de cada semana, pagas × pendentes.
class Goal52SemanasChart extends StatelessWidget {
  const Goal52SemanasChart({
    super.key,
    required this.schedule,
    required this.paidWeeks,
    required this.currentWeek,
    required this.color,
    this.height = 200,
  });

  final List<FiftyTwoWeeksWeekEntry> schedule;
  final List<int> paidWeeks;
  final int currentWeek;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) {
    if (schedule.isEmpty) return SizedBox(height: height);
    final maxV = schedule.fold<double>(0, (a, b) => math.max(a, b.amount));
    final eixo = _eixo(maxV, divisoes: 3);
    final pagas = paidWeeks.toSet();
    final fmt = DateFormat('dd/MM', 'pt_BR');
    return SizedBox(
      height: height,
      child: LayoutBuilder(builder: (context, c) {
        final barW = (((c.maxWidth - 60) / schedule.length) * 0.62)
            .clamp(2.0, 14.0);
        return _Entrada(
          builder: (t) => BarChart(
            BarChartData(
              maxY: eixo.maxY,
              minY: 0,
              alignment: BarChartAlignment.spaceBetween,
              gridData: FlGridData(
                show: true,
                drawVerticalLine: false,
                horizontalInterval: eixo.intervalo,
                getDrawingHorizontalLine: (_) => FlLine(
                  color: context.appBorderSubtle,
                  strokeWidth: 1,
                  dashArray: const [4, 4],
                ),
              ),
              borderData: FlBorderData(show: false),
              titlesData: FlTitlesData(
                leftTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 52,
                    interval: eixo.intervalo,
                    getTitlesWidget: (v, meta) => v > eixo.maxY + 0.01
                        ? const SizedBox.shrink()
                        : _tituloEixo(context, meta, _rotuloEixo(v)),
                  ),
                ),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 22,
                    getTitlesWidget: (v, meta) {
                      final w = v.toInt();
                      if (w != 1 && w % 13 != 0) return const SizedBox.shrink();
                      return _tituloEixo(context, meta, 'S$w', fs: 9.5);
                    },
                  ),
                ),
                topTitles:
                    const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                rightTitles:
                    const AxisTitles(sideTitles: SideTitles(showTitles: false)),
              ),
              barGroups: [
                for (final e in schedule)
                  BarChartGroupData(x: e.week, barRods: [
                    BarChartRodData(
                      toY: e.amount * t,
                      width: barW,
                      borderRadius:
                          const BorderRadius.vertical(top: Radius.circular(3)),
                      color: pagas.contains(e.week)
                          ? color
                          : e.week == currentWeek
                              ? _kSemanaAtual
                              : _kPendente.withValues(
                                  alpha: context.isDarkMode ? 0.35 : 0.45),
                    ),
                  ]),
              ],
              barTouchData: BarTouchData(
                touchTooltipData: BarTouchTooltipData(
                  getTooltipColor: (_) => _kTooltipBg,
                  tooltipRoundedRadius: 10,
                  fitInsideHorizontally: true,
                  fitInsideVertically: true,
                  getTooltipItem: (g, _, __, ___) {
                    final e = schedule.firstWhere((s) => s.week == g.x,
                        orElse: () => schedule.first);
                    final status = pagas.contains(e.week)
                        ? 'Paga'
                        : e.week == currentWeek
                            ? 'Semana atual'
                            : 'Pendente';
                    return BarTooltipItem(
                      'Semana ${e.week} · ${fmt.format(e.dueDate)}\n'
                      '${CurrencyFormats.formatBRL(e.amount)} · $status',
                      const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 11,
                      ),
                    );
                  },
                ),
              ),
            ),
            duration: const Duration(milliseconds: 250),
          ),
        );
      }),
    );
  }

  static const Color corPendente = _kPendente;
  static const Color corSemanaAtual = _kSemanaAtual;
}
