// Gráficos e cards da carteira no padrão visual do Financeiro.
//
// Reaproveita os componentes do Financeiro sem mexer na API deles:
//  - barras: `FinanceBarrasDuplas` (rolagem horizontal quando há muitas faixas);
//  - distribuição: `CategoriasRoscaModerna` (Ícones · Pizza · Barras);
//  - linha: mesmo desenho de `ReportFinanceEvolucaoLineChart` (eixo
//    `reportEixoBonito`/`reportRotuloEixo`, grade tracejada, tooltip escuro),
//    aqui com N séries e eixo que não começa no zero (patrimônio);
//  - card de banco: mesma estrutura do card de conta da fileira do Financeiro
//    (gradiente do banco, logo `FinanceBankBrandThumb`, minigráfico).
//
// Todos recebem números PRONTOS (calculados fora do build).

import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../constants/currency_formats.dart';
import '../../constants/finance_bank_presets.dart';
import '../../theme/theme_context.dart';
import '../../widgets/categorias_rosca_moderna.dart';
import '../../widgets/finance_bank_brand_thumb.dart';
import '../../widgets/finance_barras_duplas.dart';
import '../../widgets/finance_sparkline.dart';
import '../../widgets/report_finance_charts_panel.dart';
import '../../widgets/report_layout_responsive.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

const Color kInvTooltip = Color(0xFF0F172A);

/// Painel com cabeçalho (ícone em degradê + título + subtítulo), igual aos
/// painéis de gráfico dos Relatórios do Financeiro.
class InvPainel extends StatelessWidget {
  const InvPainel({
    super.key,
    required this.icone,
    required this.cor,
    required this.titulo,
    this.subtitulo,
    required this.child,
    this.acao,
  });

  final IconData icone;
  final Color cor;
  final String titulo;
  final String? subtitulo;
  final Widget child;
  final Widget? acao;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final estreito = c.maxWidth < kReportGridBreakpointCompact;
      return Container(
        padding: EdgeInsets.all(estreito ? 12 : 16),
        decoration: context.appPanelDecoration(radius: 20, borderAccent: cor, borderAlpha: 0.18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [cor, Color.lerp(cor, Colors.black, 0.2)!],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icone, color: Colors.white, size: 18),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(trv(titulo),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w900, color: context.appTextPrimary)),
                if (subtitulo != null)
                  Text(trv(subtitulo!),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, height: 1.25, color: context.appTextSecondary)),
              ]),
            ),
            if (acao != null) acao!,
          ]),
          const SizedBox(height: 12),
          child,
        ]),
      );
    });
  }
}

/// Pílula de legenda «● rótulo  valor» (a mesma dos Relatórios).
class InvLegenda extends StatelessWidget {
  const InvLegenda({super.key, required this.cor, required this.rotulo, this.valor, this.tracejado = false});
  final Color cor;
  final String rotulo;
  final String? valor;
  final bool tracejado;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: context.appAccentSurface(cor),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: cor.withValues(alpha: 0.4)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: tracejado ? 14 : 9,
          height: tracejado ? 3 : 9,
          decoration: BoxDecoration(
            color: cor,
            shape: tracejado ? BoxShape.rectangle : BoxShape.circle,
            borderRadius: tracejado ? BorderRadius.circular(2) : null,
          ),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text.rich(
            TextSpan(children: [
              TextSpan(
                  text: trv(valor == null ? rotulo : '$rotulo  '),
                  style: TextStyle(fontWeight: FontWeight.w700, color: context.appTextSecondary)),
              if (valor != null)
                TextSpan(text: trvN(valor), style: TextStyle(fontWeight: FontWeight.w900, color: context.appTextPrimary)),
            ]),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11.5),
          ),
        ),
      ]),
    );
  }
}

/// Uma linha do gráfico.
class InvSerieLinha {
  const InvSerieLinha(this.rotulo, this.cor, this.valores, {this.tracejada = false, this.area = false});
  final String rotulo;
  final Color cor;
  final List<double> valores;
  final bool tracejada, area;
}

/// Linha no padrão do Financeiro, com N séries. O eixo Y não começa no zero:
/// patrimônio de R$ 50 mil que rende R$ 400 viraria uma reta.
class InvLinhaChart extends StatelessWidget {
  const InvLinhaChart({super.key, required this.rotulos, required this.series, this.altura});
  final List<String> rotulos;
  final List<InvSerieLinha> series;
  final double? altura;

  @override
  Widget build(BuildContext context) {
    final n = rotulos.length;
    if (n == 0 || series.isEmpty) return const SizedBox.shrink();
    var lo = double.infinity, hi = -double.infinity;
    for (final s in series) {
      for (final v in s.valores) {
        lo = math.min(lo, v);
        hi = math.max(hi, v);
      }
    }
    if (!lo.isFinite || !hi.isFinite) return const SizedBox.shrink();
    final faixa = hi - lo;
    final eixo = reportEixoBonito(faixa <= 0 ? (hi.abs() <= 0 ? 100 : hi.abs() * 0.1) : faixa * 1.25);
    final passo = eixo.intervalo;
    var minY = (lo / passo).floorToDouble() * passo;
    if (lo >= 0 && minY < 0) minY = 0;
    var maxY = minY + passo;
    while (maxY < hi) {
      maxY += passo;
    }
    if (maxY - hi < passo * 0.15) maxY += passo;

    return LayoutBuilder(builder: (context, c) {
      final estreito = c.maxWidth < kReportGridBreakpointCompact;
      final labelFs = estreito ? 9.5 : 10.5;
      final maxRotulos = estreito ? 5 : 10;
      final intervaloX = n > maxRotulos ? (n / maxRotulos).ceilToDouble() : 1.0;
      final pontos = n <= 24;
      LineChartBarData linha(InvSerieLinha s) => LineChartBarData(
            spots: List.generate(n, (i) => FlSpot(i.toDouble(), i < s.valores.length ? s.valores[i] : 0)),
            isCurved: true,
            curveSmoothness: 0.2,
            preventCurveOverShooting: true,
            color: s.cor,
            barWidth: s.tracejada ? 2.2 : 2.8,
            isStrokeCapRound: true,
            dashArray: s.tracejada ? const [6, 4] : null,
            dotData: FlDotData(
              show: pontos && !s.tracejada,
              getDotPainter: (spot, p, b, i) => FlDotCirclePainter(
                radius: 2.6,
                color: s.cor,
                strokeWidth: 1.4,
                strokeColor: context.appSurface,
              ),
            ),
            belowBarData: BarAreaData(
              show: s.area,
              applyCutOffY: true,
              cutOffY: minY,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [s.cor.withValues(alpha: 0.22), s.cor.withValues(alpha: 0)],
              ),
            ),
          );
      return SizedBox(
        height: altura ?? (estreito ? 200 : 240),
        child: LineChart(
          LineChartData(
            minY: minY,
            maxY: maxY,
            minX: 0,
            maxX: n - 1 <= 0 ? 1 : (n - 1).toDouble(),
            clipData: const FlClipData.all(),
            gridData: FlGridData(
              show: true,
              drawVerticalLine: false,
              horizontalInterval: passo,
              getDrawingHorizontalLine: (_) =>
                  FlLine(color: context.appBorderSubtle, strokeWidth: 1, dashArray: const [4, 4]),
            ),
            borderData: FlBorderData(show: false),
            titlesData: FlTitlesData(
              leftTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: estreito ? 54 : 66,
                  interval: passo,
                  getTitlesWidget: (v, meta) {
                    if (v > maxY + 0.01 || v < minY - 0.01) return const SizedBox.shrink();
                    return SideTitleWidget(
                      axisSide: meta.axisSide,
                      space: 6,
                      child: Text(trv(reportRotuloEixo(v)),
                          maxLines: 1,
                          style: TextStyle(
                              fontSize: labelFs, fontWeight: FontWeight.w600, color: context.appTextSecondary)),
                    );
                  },
                ),
              ),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 24,
                  interval: intervaloX,
                  getTitlesWidget: (v, meta) {
                    final i = v.toInt();
                    // Só nos múltiplos do intervalo (o fl_chart também chama no
                    // fim do eixo e os dois rótulos encavalavam).
                    if (i < 0 || i >= n || v != i.toDouble() || i % intervaloX.toInt() != 0) {
                      return const SizedBox.shrink();
                    }
                    return SideTitleWidget(
                      axisSide: meta.axisSide,
                      space: 5,
                      child: Text(trv(rotulos[i]),
                          style: TextStyle(
                              fontSize: labelFs, fontWeight: FontWeight.w700, color: context.appTextSecondary)),
                    );
                  },
                ),
              ),
              topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
              rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            ),
            lineBarsData: [for (final s in series) linha(s)],
            lineTouchData: LineTouchData(
              enabled: true,
              touchTooltipData: LineTouchTooltipData(
                getTooltipColor: (_) => kInvTooltip,
                tooltipRoundedRadius: 10,
                fitInsideHorizontally: true,
                fitInsideVertically: true,
                getTooltipItems: (spots) => spots.map((t) {
                  final i = t.x.toInt();
                  if (i < 0 || i >= n || t.barIndex >= series.length) return null;
                  final s = series[t.barIndex];
                  final primeiro = t == spots.first;
                  return LineTooltipItem(
                    '${primeiro ? '${rotulos[i]}\n' : ''}${s.rotulo}: ${CurrencyFormats.formatBRL(t.y)}',
                    TextStyle(
                        color: Color.lerp(s.cor, Colors.white, 0.45), fontWeight: FontWeight.w800, fontSize: 11),
                  );
                }).toList(),
              ),
            ),
          ),
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic,
        ),
      );
    });
  }
}

/// Barras do rendimento por faixa — `FinanceBarrasDuplas` (carteira × CDI
/// 100%). Com muitas faixas (22 dias úteis) rola na horizontal, aberto no
/// fim (o mais recente).
class InvBarrasRendimento extends StatelessWidget {
  const InvBarrasRendimento({super.key, required this.serie, this.rotuloA = 'Sua carteira', this.rotuloB = 'No CDI 100%'});
  final List<FinanceBarraPonto> serie;
  final String rotuloA, rotuloB;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final precisa = serie.length * (serie.length > 12 ? 38.0 : 30.0);
      final grafico = FinanceBarrasDuplas(
        serie: serie,
        rotuloA: rotuloA,
        rotuloB: rotuloB,
        gradienteA: const [Color(0xFF1D4ED8), Color(0xFF60A5FA)],
        gradienteB: const [Color(0xFF0F766E), Color(0xFF2DD4BF)],
        textoVazio: 'Sem rendimento no período.',
      );
      if (precisa <= c.maxWidth) return SizedBox(height: 210, child: grafico);
      return SizedBox(
        height: 210,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          reverse: true,
          child: SizedBox(width: precisa, child: grafico),
        ),
      );
    });
  }
}

/// Distribuição (por banco / por tipo / por aplicação) no componente único de
/// categorias do Financeiro.
class InvDistribuicao extends StatelessWidget {
  const InvDistribuicao({super.key, required this.titulo, required this.itens, this.onAbrir});
  final String titulo;
  final List<({String nome, double valor, int qtd})> itens;
  final void Function(String nome)? onAbrir;

  @override
  Widget build(BuildContext context) {
    final fatias = [
      for (final i in itens)
        if (i.valor > 0.004) CategoriaFatia(nome: i.nome, valor: i.valor, qtd: i.qtd),
    ]..sort((a, b) => b.valor.compareTo(a.valor));
    return CategoriasRoscaModerna(
      fatias: fatias,
      titulo: titulo,
      textoVazio: 'Nenhuma aplicação com saldo.',
      onAbrir: onAbrir == null ? null : (f) => onAbrir!(f.nome),
    );
  }
}

/// Card de banco no MESMO desenho do card de conta da fileira do Financeiro
/// (164 × 144, degradê do banco, logo, etiqueta, nome, valor, linha de
/// informação e minigráfico).
class InvBancoCard extends StatelessWidget {
  const InvBancoCard({
    super.key,
    required this.titulo,
    required this.valor,
    required this.info,
    required this.gradiente,
    required this.icone,
    this.preset,
    this.etiqueta,
    this.selecionado = false,
    this.sparkline = const [],
    required this.onTap,
  });

  final String titulo, valor, info;
  final String? etiqueta;
  final List<Color> gradiente;
  final IconData icone;
  final FinanceBankPreset? preset;
  final bool selecionado;
  final List<double> sparkline;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final g = gradiente.isEmpty ? const [Color(0xFF1E3A5F)] : gradiente;
    return Padding(
      padding: const EdgeInsets.only(right: 10),
      child: Align(
        alignment: Alignment.topCenter,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(20),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 164,
              height: 144,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                gradient: LinearGradient(
                  colors: [
                    Color.lerp(g.first, Colors.white, 0.10)!,
                    g.first,
                    g.length > 1 ? g.last : Color.lerp(g.first, Colors.black, 0.25)!,
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                border: Border.all(
                    color: selecionado ? Colors.white : Colors.white.withValues(alpha: 0.18),
                    width: selecionado ? 2.4 : 1),
                boxShadow: [
                  BoxShadow(
                    color: g.first.withValues(alpha: selecionado ? 0.50 : 0.30),
                    blurRadius: selecionado ? 16 : 10,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              clipBehavior: Clip.antiAlias,
              child: Stack(children: [
                Positioned(
                  top: -40,
                  right: -30,
                  child: Container(
                    width: 110,
                    height: 110,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                          colors: [Colors.white.withValues(alpha: 0.22), Colors.white.withValues(alpha: 0.0)]),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(11, 10, 10, 8),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(9),
                        ),
                        alignment: Alignment.center,
                        child: preset != null
                            ? FinanceBankBrandThumb(preset: preset, size: 24, onBrandGradient: true, fallbackIcon: icone)
                            : Icon(icone, color: Colors.white, size: 18),
                      ),
                      const Spacer(),
                      if (sparkline.length >= 2)
                        FinanceSparkline(values: sparkline, color: Colors.white.withValues(alpha: 0.92)),
                      if (selecionado) ...[
                        const SizedBox(width: 4),
                        const Icon(Icons.check_circle_rounded, color: Colors.white, size: 18),
                      ],
                    ]),
                    const SizedBox(height: 6),
                    SizedBox(
                      height: 16,
                      child: etiqueta == null
                          ? null
                          : Align(
                              alignment: Alignment.centerLeft,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.18),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(trv(etiqueta!.toUpperCase()),
                                    style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w900,
                                        fontSize: 8.5,
                                        letterSpacing: 0.6)),
                              ),
                            ),
                    ),
                    const SizedBox(height: 3),
                    Text(trv(titulo),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 12)),
                    const Spacer(),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(trv(valor),
                          style: const TextStyle(
                              color: Colors.white, fontWeight: FontWeight.w900, fontSize: 15, letterSpacing: -0.2)),
                    ),
                    SizedBox(
                      height: 14,
                      width: double.infinity,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(trv(info),
                            maxLines: 1,
                            style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.88),
                                fontWeight: FontWeight.w700,
                                fontSize: 10.5)),
                      ),
                    ),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Seletor Dia · Semana · Mês · Ano (pílulas).
class InvSeletorPeriodo<T> extends StatelessWidget {
  const InvSeletorPeriodo({super.key, required this.opcoes, required this.rotulo, required this.valor, required this.onMudar});
  final List<T> opcoes;
  final String Function(T) rotulo;
  final T valor;
  final ValueChanged<T> onMudar;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: context.appChipIdleBg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: context.appBorderSubtle),
      ),
      child: Row(children: [
        for (final o in opcoes)
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onMudar(o),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  gradient: o == valor
                      ? const LinearGradient(colors: [Color(0xFF2D5BFF), Color(0xFF122B6B)])
                      : null,
                ),
                alignment: Alignment.center,
                child: Text(trv(rotulo(o)),
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                      color: o == valor ? Colors.white : context.appChipIdleLabel,
                    )),
              ),
            ),
          ),
      ]),
    );
  }
}
