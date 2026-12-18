import 'dart:async';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../screens/report_preview_screen.dart';
import '../../services/compartilhar_item_service.dart';
import '../../services/cursos_acessos_relatorio.dart';
import '../../services/cursos_acessos_service.dart';
import 'course_yt_palette.dart';
import '../arrasta_e_volta.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';
import 'package:controle_total_premium/l10n/erro_amigavel.dart';

/// Aba «Acessos» do módulo Cursos (29/11/2026): quem está assistindo,
/// reproduções e tempo por dia, por curso/vídeo, progresso médio e a lista
/// de alunos (tocar abre a prévia do aluno). Dados agregados no servidor
/// (`wisdomCursosAcessos`) — só dono e editor de conteúdo.
class CursosAcessosPainel extends StatefulWidget {
  const CursosAcessosPainel({super.key, required this.master});

  /// Dono vê e-mail completo; editor de conteúdo, mascarado (servidor).
  final bool master;

  @override
  State<CursosAcessosPainel> createState() => _CursosAcessosPainelState();
}

const _kAzul = Color(0xFF2563EB);
const _kVermelho = Color(0xFFDC2626);
const _kRoxo = Color(0xFF7C3AED);
const _kVerde = Color(0xFF16A34A);
const _kAmbar = Color(0xFFD97706);

String _pct(double f) => '${(f * 100).round()}%';

String _quando(int ms) {
  if (ms <= 0) return '—';
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  final hoje = DateTime.now();
  final dias = DateTime(hoje.year, hoje.month, hoje.day)
      .difference(DateTime(d.year, d.month, d.day))
      .inDays;
  if (dias == 0) return 'hoje ${DateFormat('HH:mm').format(d)}';
  if (dias == 1) return 'ontem';
  if (dias < 7) return 'há $dias dias';
  return DateFormat('dd/MM/yyyy').format(d);
}

class _CursosAcessosPainelState extends State<CursosAcessosPainel> {
  int _dias = 30;
  CursosAcessosDados? _dados;
  Object? _erro;
  bool _carregando = false;
  bool _graficoTempo = false;

  final _svc = CursosAcessosService.instance;

  @override
  void initState() {
    super.initState();
    // Stale-while-revalidate: o que houver em memória aparece já; o disco
    // logo a seguir; a atualização do servidor corre em segundo plano.
    _dados = _svc.emCache(_dias);
    unawaited(_abrir());
  }

  Future<void> _abrir() async {
    if (_dados == null) {
      await _svc.aquecer();
      final c = _svc.emCache(_dias);
      if (c != null && mounted) setState(() => _dados = c);
    }
    if (!_svc.fresco) await _carregar();
  }

  /// Troca de período: recorte LOCAL da base (sem rede quando está fresca).
  void _trocarPeriodo(int dias) {
    if (dias == _dias) return;
    final c = _svc.emCache(dias);
    setState(() {
      _dias = dias;
      if (c != null) _dados = c;
    });
    if (c == null || !_svc.fresco) unawaited(_carregar());
  }

  Future<void> _carregar({bool forcar = false}) async {
    setState(() {
      _carregando = true;
      _erro = null;
    });
    try {
      final dias = _dias;
      final d = await _svc.carregar(dias: dias, forcar: forcar);
      if (!mounted) return;
      setState(() {
        // O período pode ter mudado durante a carga: recorta o atual.
        _dados = dias == _dias ? d : (_svc.emCache(_dias) ?? d);
        _carregando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _erro = e;
        _carregando = false;
      });
    }
  }

  Future<void> _abrirPdf(CursosAcessosDados d) async {
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    messenger.showSnackBar(
      SnackBar(content: Text(tr('Gerando o PDF…')), duration: Duration(seconds: 2)),
    );
    try {
      final bytes = await CursosAcessosRelatorio.pdf(d);
      final nome =
          'acessos_cursos_${DateFormat('yyyy-MM-dd').format(d.geradoEm)}';
      await nav.push(MaterialPageRoute<void>(
        builder: (_) => ReportPreviewScreen(bytes: bytes, filename: nome),
      ));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(tr('Erro ao gerar o PDF: {0}', [erroAmigavel(e)]))));
    }
  }

  Future<void> _abrirTexto(CursosAcessosDados d) {
    return CompartilharItem.abrirPrevia(
      context,
      titulo: tr('Acessos dos Cursos'),
      subtitulo: trv(d.periodoRotulo),
      texto: CursosAcessosRelatorio.texto(d),
      icone: Icons.insights_rounded,
      cor: _kRoxo,
      onPdf: () => _abrirPdf(d),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = _dados;
    return RefreshIndicator(
      onRefresh: () => _carregar(forcar: true),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 32),
        children: [
          _periodos(),
          const SizedBox(height: 10),
          if (_carregando) const LinearProgressIndicator(minHeight: 2),
          if (_erro != null && d == null)
            _caixaErro()
          else if (d == null)
            const _EsqueletoPainel()
          else ...[
            _acoes(d),
            const SizedBox(height: 12),
            _kpis(d),
            const SizedBox(height: 14),
            _graficoDias(d),
            const SizedBox(height: 14),
            _cursos(d),
            const SizedBox(height: 14),
            _alunos(d),
            if (d.parcial)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  tr('Leitura parcial (muitos registros): números aproximados.'),
                  style: TextStyle(color: CourseYt.textMuted(context), fontSize: 12),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _periodos() {
    const opcoes = [(7, '7 dias'), (30, '30 dias'), (90, '90 dias'), (365, '1 ano'), (0, 'Tudo')];
    return SizedBox(
      height: 38,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final o in opcoes)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                label: Text(trv(o.$2)),
                selected: _dias == o.$1,
                selectedColor: _kRoxo,
                labelStyle: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: _dias == o.$1 ? Colors.white : CourseYt.text(context),
                ),
                onSelected: (_) => _trocarPeriodo(o.$1),
              ),
            ),
        ],
      ),
    );
  }

  Widget _caixaErro() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: CourseYt.cardDecoration(context, radius: 16),
      child: Column(
        children: [
          const Icon(Icons.cloud_off_rounded, size: 40, color: _kVermelho),
          const SizedBox(height: 8),
          Text(
            tr('Não foi possível carregar os acessos.\n{0}', [_erro]),
            textAlign: TextAlign.center,
            style: TextStyle(color: CourseYt.textSecondary(context)),
          ),
          const SizedBox(height: 10),
          FilledButton.icon(
            onPressed: () => _carregar(forcar: true),
            icon: const Icon(Icons.refresh_rounded),
            label: Text(tr('Tentar novamente')),
          ),
        ],
      ),
    );
  }

  Widget _acoes(CursosAcessosDados d) {
    Widget botao(String r, IconData i, Color c, VoidCallback f) => FilledButton.icon(
          onPressed: f,
          icon: Icon(i, size: 18),
          label: Text(trv(r), maxLines: 1, overflow: TextOverflow.ellipsis),
          style: FilledButton.styleFrom(
            backgroundColor: c,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        );
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        botao('PDF', Icons.picture_as_pdf_rounded, _kVermelho, () => _abrirPdf(d)),
        botao('Texto / WhatsApp', Icons.chat_rounded, _kVerde, () => _abrirTexto(d)),
        botao('Atualizar', Icons.refresh_rounded, _kAzul,
            _carregando ? () {} : () => _carregar(forcar: true)),
        Text(
          tr('Atualizado {0}', [_quando(d.geradoEm.millisecondsSinceEpoch)]),
          style: TextStyle(fontSize: 12, color: CourseYt.textMuted(context)),
        ),
      ],
    );
  }

  Widget _kpis(CursosAcessosDados d) {
    final itens = [
      _Kpi('Alunos', '${d.alunos}', Icons.groups_rounded, _kAzul,
          () => _abrirAlunos(d, 'Alunos', ordem: _OrdemAlunos.recentes)),
      _Kpi('Reproduções', '${d.reproducoes}', Icons.play_circle_rounded, _kVermelho,
          () => _abrirCursos(d)),
      _Kpi('Tempo assistido', formatarTempoAcesso(d.tempoSeg), Icons.timer_rounded,
          _kRoxo, () => _abrirAlunos(d, 'Mais tempo assistido', ordem: _OrdemAlunos.tempo)),
      _Kpi('Progresso médio', _pct(d.progressoMedio), Icons.trending_up_rounded,
          _kVerde, () => _abrirAlunos(d, 'Maior progresso', ordem: _OrdemAlunos.progresso)),
      _Kpi('Concluídos', '${d.concluidos}', Icons.workspace_premium_rounded, _kAmbar,
          () => _abrirAlunos(d, 'Concluíram curso',
              ordem: _OrdemAlunos.progresso, soConcluidos: true)),
    ];
    return LayoutBuilder(builder: (context, c) {
      final cols = c.maxWidth >= 900 ? 5 : (c.maxWidth >= 560 ? 3 : 2);
      final w = (c.maxWidth - (cols - 1) * 10) / cols;
      return Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [for (final k in itens) SizedBox(width: w, child: _KpiCard(k))],
      );
    });
  }

  /// Gráfico leve: acima de ~4 meses de pontos agrupa por SEMANA (a linha
  /// com 365+ pontos curvos e preenchidos pesava a cada repintura).
  static List<DiaAcesso> _serieLeve(List<DiaAcesso> dias) {
    if (dias.length <= 120) return dias;
    final porSemana = <String, DiaAcesso>{};
    for (final e in dias) {
      final dt = DateTime.tryParse(e.dia);
      if (dt == null) continue;
      final seg = dt.subtract(Duration(days: dt.weekday - 1));
      final k = DateFormat('yyyy-MM-dd').format(seg);
      final s = porSemana.putIfAbsent(k, () => DiaAcesso(k));
      s.reproducoes += e.reproducoes;
      s.tempoSeg += e.tempoSeg;
    }
    return porSemana.values.toList()..sort((a, b) => a.dia.compareTo(b.dia));
  }

  Widget _graficoDias(CursosAcessosDados d) {
    final serie = _serieLeve(d.porDia);
    final semanal = serie.length != d.porDia.length;
    final valores = [
      for (final e in serie)
        _graficoTempo ? e.tempoSeg / 60.0 : e.reproducoes.toDouble(),
    ];
    final maxY = valores.fold<double>(0, (a, b) => a > b ? a : b);
    final cor = _graficoTempo ? _kRoxo : _kVermelho;
    final passo = serie.length <= 8 ? 1 : (serie.length / 6).ceil();
    return _Cartao(
      titulo: trv(semanal ? tr('Por semana') : tr('Por dia')),
      icone: Icons.show_chart_rounded,
      cor: cor,
      acao: SegmentedButton<bool>(
        showSelectedIcon: false,
        style: const ButtonStyle(visualDensity: VisualDensity.compact),
        segments: [
          ButtonSegment(value: false, label: Text(tr('Reprod.'))),
          ButtonSegment(value: true, label: Text(tr('Minutos'))),
        ],
        selected: {_graficoTempo},
        onSelectionChanged: (s) => setState(() => _graficoTempo = s.first),
      ),
      child: serie.isEmpty
          ? Padding(
              padding: const EdgeInsets.all(18),
              child: Text(tr('Sem atividade no período.'),
                  style: TextStyle(color: CourseYt.textMuted(context))),
            )
          : RepaintBoundary(
              child: SizedBox(
                height: 200,
                child: LineChart(
                  LineChartData(
                    minY: 0,
                    maxY: maxY <= 0 ? 1 : maxY * 1.2,
                    gridData: FlGridData(
                      show: true,
                      drawVerticalLine: false,
                      getDrawingHorizontalLine: (_) => FlLine(
                        color: CourseYt.border(context),
                        strokeWidth: 0.6,
                      ),
                    ),
                    borderData: FlBorderData(show: false),
                    titlesData: FlTitlesData(
                      topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                      rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                      leftTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 34,
                          getTitlesWidget: (v, meta) => SideTitleWidget(
                            axisSide: meta.axisSide,
                            child: Text(
                              trv(v.round().toString()),
                              style: TextStyle(
                                  fontSize: 10, color: CourseYt.textMuted(context)),
                            ),
                          ),
                        ),
                      ),
                      bottomTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 22,
                          interval: 1,
                          getTitlesWidget: (v, meta) {
                            final i = v.toInt();
                            if (i < 0 || i >= serie.length) return const SizedBox.shrink();
                            if (i % passo != 0 && i != serie.length - 1) {
                              return const SizedBox.shrink();
                            }
                            final dia = serie[i].dia;
                            return SideTitleWidget(
                              axisSide: meta.axisSide,
                              child: Text(
                                trv(dia.length >= 10
                                    ? '${dia.substring(8, 10)}/${dia.substring(5, 7)}'
                                    : dia),
                                style: TextStyle(
                                    fontSize: 10, color: CourseYt.textMuted(context)),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    lineTouchData: LineTouchData(
                      touchTooltipData: LineTouchTooltipData(
                        getTooltipColor: (_) => const Color(0xFF0F172A),
                        getTooltipItems: (spots) => [
                          for (final s in spots)
                            LineTooltipItem(
                              '${serie[s.x.toInt()].dia.length >= 10 ? '${serie[s.x.toInt()].dia.substring(8, 10)}/${serie[s.x.toInt()].dia.substring(5, 7)}' : serie[s.x.toInt()].dia}\n'
                              '${_graficoTempo ? '${s.y.round()} min' : '${s.y.round()} reprod.'}',
                              const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12),
                            ),
                        ],
                      ),
                    ),
                    lineBarsData: [
                      LineChartBarData(
                        spots: [
                          for (var i = 0; i < valores.length; i++)
                            FlSpot(i.toDouble(), valores[i]),
                        ],
                        isCurved: serie.length <= 60,
                        preventCurveOverShooting: true,
                        barWidth: 3,
                        color: cor,
                        dotData: FlDotData(show: serie.length <= 31),
                        belowBarData: BarAreaData(
                          show: true,
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [cor.withValues(alpha: 0.35), cor.withValues(alpha: 0.02)],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }

  Widget _cursos(CursosAcessosDados d) {
    final top = d.cursos.take(6).toList();
    final maxA = top.fold<int>(1, (a, c) => c.alunos > a ? c.alunos : a);
    return _Cartao(
      titulo: tr('Cursos mais assistidos'),
      icone: Icons.school_rounded,
      cor: _kVermelho,
      acao: d.cursos.length > top.length
          ? TextButton(
              onPressed: () => _abrirCursos(d),
              child: Text(tr('Ver todos ({0})', [d.cursos.length])),
            )
          : null,
      child: top.isEmpty
          ? Padding(
              padding: const EdgeInsets.all(18),
              child: Text(tr('Nenhum curso assistido no período.'),
                  style: TextStyle(color: CourseYt.textMuted(context))),
            )
          : Column(
              children: [
                for (final c in top)
                  _LinhaCurso(
                    curso: c,
                    fracaoBarra: c.alunos / maxA,
                    onTap: () => _abrirCurso(d, c),
                  ),
              ],
            ),
    );
  }

  Widget _alunos(CursosAcessosDados d) {
    final top = d.usuarios.take(8).toList();
    return _Cartao(
      titulo: tr('Quem está assistindo'),
      icone: Icons.people_alt_rounded,
      cor: _kAzul,
      acao: d.usuarios.isEmpty
          ? null
          : TextButton(
              onPressed: () => _abrirAlunos(d, 'Alunos'),
              child: Text(tr('Ver todos ({0})', [d.usuarios.length])),
            ),
      child: top.isEmpty
          ? Padding(
              padding: const EdgeInsets.all(18),
              child: Text(tr('Ninguém assistiu no período.'),
                  style: TextStyle(color: CourseYt.textMuted(context))),
            )
          : Column(
              children: [
                for (final u in top)
                  _LinhaAluno(usuario: u, onTap: () => _abrirAluno(u)),
              ],
            ),
    );
  }

  void _abrirAlunos(
    CursosAcessosDados d,
    String titulo, {
    _OrdemAlunos ordem = _OrdemAlunos.recentes,
    bool soConcluidos = false,
  }) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => _AlunosPage(
        dados: d,
        titulo: titulo,
        ordemInicial: ordem,
        soConcluidos: soConcluidos,
      ),
    ));
  }

  void _abrirAluno(UsuarioAcesso u) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => _AlunoDetalhePage(usuario: u),
    ));
  }

  void _abrirCursos(CursosAcessosDados d) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => _CursosPage(dados: d),
    ));
  }

  void _abrirCurso(CursosAcessosDados d, CursoAcesso c) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => _CursoDetalhePage(dados: d, curso: c),
    ));
  }
}

// ── Peças visuais ──────────────────────────────────────────────────────────

/// Esqueleto do painel na 1.ª carga (sem cache): blocos no formato dos KPIs,
/// do gráfico e das listas — em vez de tela vazia com um círculo girando.
class _EsqueletoPainel extends StatelessWidget {
  const _EsqueletoPainel();

  @override
  Widget build(BuildContext context) {
    final cor = CourseYt.border(context).withValues(alpha: 0.55);
    Widget bloco(double h, {double? w}) => Container(
          height: h,
          width: w,
          decoration: BoxDecoration(
            color: cor,
            borderRadius: BorderRadius.circular(14),
          ),
        );
    return LayoutBuilder(builder: (context, c) {
      final cols = c.maxWidth >= 900 ? 5 : (c.maxWidth >= 560 ? 3 : 2);
      final w = (c.maxWidth - (cols - 1) * 10) / cols;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            bloco(36, w: 90),
            const SizedBox(width: 8),
            bloco(36, w: 140),
            const SizedBox(width: 8),
            bloco(36, w: 100),
          ]),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [for (var i = 0; i < 5; i++) bloco(78, w: w)],
          ),
          const SizedBox(height: 14),
          bloco(240),
          const SizedBox(height: 14),
          for (var i = 0; i < 4; i++) ...[
            bloco(54),
            const SizedBox(height: 8),
          ],
          const SizedBox(height: 6),
          Center(
            child: Text(
              tr('Carregando os acessos…'),
              style: TextStyle(color: CourseYt.textMuted(context), fontSize: 12),
            ),
          ),
        ],
      );
    });
  }
}

class _Kpi {
  const _Kpi(this.rotulo, this.valor, this.icone, this.cor, this.onTap);
  final String rotulo;
  final String valor;
  final IconData icone;
  final Color cor;
  final VoidCallback onTap;
}

class _KpiCard extends StatelessWidget {
  const _KpiCard(this.k);
  final _Kpi k;

  @override
  Widget build(BuildContext context) {
    return Material(
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color.lerp(k.cor, Colors.black, 0.25)!, k.cor],
          ),
        ),
        child: InkWell(
          onTap: k.onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(k.icone, color: Colors.white, size: 20),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        trv(k.rotulo),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.92),
                          fontWeight: FontWeight.w700,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                    Icon(Icons.open_in_full_rounded,
                        color: Colors.white.withValues(alpha: 0.7), size: 14),
                  ],
                ),
                const SizedBox(height: 8),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    trv(k.valor),
                    maxLines: 1,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                      fontSize: 24,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Cartao extends StatelessWidget {
  const _Cartao({
    required this.titulo,
    required this.icone,
    required this.cor,
    required this.child,
    this.acao,
  });

  final String titulo;
  final IconData icone;
  final Color cor;
  final Widget child;
  final Widget? acao;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: CourseYt.cardDecoration(context, radius: 18),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 4,
                  height: 20,
                  decoration: BoxDecoration(
                    color: cor,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                const SizedBox(width: 8),
                Icon(icone, color: cor, size: 20),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    trv(titulo),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 15,
                      color: CourseYt.text(context),
                    ),
                  ),
                ),
                if (acao != null) Flexible(child: acao!),
              ],
            ),
            const SizedBox(height: 10),
            child,
          ],
        ),
      ),
    );
  }
}

class _Barra extends StatelessWidget {
  const _Barra({required this.fracao, required this.cor, this.altura = 8});
  final double fracao;
  final Color cor;
  final double altura;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: SizedBox(
        height: altura,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: cor.withValues(alpha: 0.14)),
            FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: fracao.clamp(0.0, 1.0),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Color.lerp(cor, Colors.black, 0.15)!, cor],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LinhaCurso extends StatelessWidget {
  const _LinhaCurso({required this.curso, required this.fracaoBarra, required this.onTap});
  final CursoAcesso curso;
  final double fracaoBarra;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = curso;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    trv(c.titulo),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: CourseYt.text(context),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  tr('{0} aluno(s)', [c.alunos]),
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                    color: CourseYt.textSecondary(context),
                  ),
                ),
                Icon(Icons.chevron_right_rounded,
                    color: CourseYt.textMuted(context), size: 18),
              ],
            ),
            const SizedBox(height: 6),
            _Barra(fracao: fracaoBarra, cor: _kVermelho),
            const SizedBox(height: 4),
            Text(
              tr('{0} reprod. · {1} · '
              'progresso {2} · {3} concluído(s)', [c.reproducoesPeriodo, formatarTempoAcesso(c.tempoPeriodoSeg), _pct(c.progressoMedio), c.concluidos]),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, color: CourseYt.textMuted(context)),
            ),
          ],
        ),
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar(this.nome, {this.tamanho = 40});
  final String nome;
  final double tamanho;

  static const _cores = [_kAzul, _kRoxo, _kVerde, _kAmbar, _kVermelho, Color(0xFF0EA5E9)];

  @override
  Widget build(BuildContext context) {
    final t = nome.trim();
    final ini = t.isEmpty ? '?' : String.fromCharCode(t.runes.first).toUpperCase();
    final cor = _cores[t.hashCode.abs() % _cores.length];
    return Container(
      width: tamanho,
      height: tamanho,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(tamanho * 0.32),
        gradient: LinearGradient(colors: [Color.lerp(cor, Colors.black, 0.2)!, cor]),
      ),
      child: Text(
        trv(ini),
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w900,
          fontSize: tamanho * 0.42,
        ),
      ),
    );
  }
}

class _LinhaAluno extends StatelessWidget {
  const _LinhaAluno({required this.usuario, required this.onTap});
  final UsuarioAcesso usuario;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final u = usuario;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
        child: Row(
          children: [
            _Avatar(u.nome),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    trv(u.nome),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: CourseYt.text(context),
                    ),
                  ),
                  Text(
                    tr('{0} curso(s) · {1} · {2}', [u.cursos.length, formatarTempoAcesso(u.tempoSeg), _quando(u.ultimoAcessoMs)]),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: CourseYt.textMuted(context)),
                  ),
                  const SizedBox(height: 4),
                  _Barra(fracao: u.progressoMedio, cor: _kVerde, altura: 6),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              trv(_pct(u.progressoMedio)),
              style: const TextStyle(fontWeight: FontWeight.w900, color: _kVerde),
            ),
            Icon(Icons.chevron_right_rounded, color: CourseYt.textMuted(context)),
          ],
        ),
      ),
    );
  }
}

/// Tela cheia com «Retornar» e botão verde de subir ao topo.
class _PaginaPrevia extends StatefulWidget {
  const _PaginaPrevia({
    required this.titulo,
    required this.icone,
    required this.cor,
    required this.filhos,
    this.subtitulo,
    this.trailing,
    this.topoFixo,
  });

  final String titulo;
  final String? subtitulo;
  final IconData icone;
  final Color cor;
  final List<Widget> filhos;
  final Widget? trailing;

  /// Fica entre o cabeçalho e a lista (busca/filtros).
  final Widget? topoFixo;

  @override
  State<_PaginaPrevia> createState() => _PaginaPreviaState();
}

class _PaginaPreviaState extends State<_PaginaPrevia> {
  final _scroll = ScrollController();
  bool _mostrarTopo = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      final m = _scroll.hasClients && _scroll.offset > 500;
      if (m != _mostrarTopo) setState(() => _mostrarTopo = m);
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: CourseYt.background(context),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PreviaCabecalho(
            titulo: trv(widget.titulo),
            subtitulo: trvN(widget.subtitulo),
            icone: widget.icone,
            cor: widget.cor,
            topo: MediaQuery.paddingOf(context).top,
            trailing: widget.trailing,
          ),
          if (widget.topoFixo != null) widget.topoFixo!,
          Expanded(
            child: ListView(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 90),
              children: widget.filhos,
            ),
          ),
        ],
      ),
      floatingActionButton: _mostrarTopo
          ? ArrastaEVolta(
              child: FloatingActionButton.small(
                backgroundColor: _kVerde,
                foregroundColor: Colors.white,
                tooltip: tr('Subir ao topo'),
                onPressed: () => _scroll.animateTo(0,
                    duration: const Duration(milliseconds: 350), curve: Curves.easeOut),
                child: const Icon(Icons.keyboard_arrow_up_rounded),
              ),
            )
          : null,
    );
  }
}

enum _OrdemAlunos { recentes, tempo, progresso, nome }

class _AlunosPage extends StatefulWidget {
  const _AlunosPage({
    required this.dados,
    required this.titulo,
    this.ordemInicial = _OrdemAlunos.recentes,
    this.soConcluidos = false,
  });

  final CursosAcessosDados dados;
  final String titulo;
  final _OrdemAlunos ordemInicial;
  final bool soConcluidos;

  @override
  State<_AlunosPage> createState() => _AlunosPageState();
}

class _AlunosPageState extends State<_AlunosPage> {
  late _OrdemAlunos _ordem = widget.ordemInicial;
  String _busca = '';

  String _fold(String s) {
    const de = 'áàâãäéèêëíìîïóòôõöúùûüç';
    const para = 'aaaaaeeeeiiiiooooouuuuc';
    final b = StringBuffer();
    for (final ch in s.toLowerCase().split('')) {
      final i = de.indexOf(ch);
      b.write(i >= 0 ? para[i] : ch);
    }
    return b.toString();
  }

  @override
  Widget build(BuildContext context) {
    var lista = widget.dados.usuarios.where((u) {
      if (widget.soConcluidos && u.concluidos == 0) return false;
      if (_busca.isEmpty) return true;
      return _fold('${u.nome} ${u.email}').contains(_fold(_busca));
    }).toList();
    switch (_ordem) {
      case _OrdemAlunos.recentes:
        lista.sort((a, b) => b.ultimoAcessoMs.compareTo(a.ultimoAcessoMs));
      case _OrdemAlunos.tempo:
        lista.sort((a, b) => b.tempoSeg.compareTo(a.tempoSeg));
      case _OrdemAlunos.progresso:
        lista.sort((a, b) => b.progressoMedio.compareTo(a.progressoMedio));
      case _OrdemAlunos.nome:
        lista.sort((a, b) => _fold(a.nome).compareTo(_fold(b.nome)));
    }
    const rotulos = {
      _OrdemAlunos.recentes: 'Recentes',
      _OrdemAlunos.tempo: 'Mais tempo',
      _OrdemAlunos.progresso: 'Progresso',
      _OrdemAlunos.nome: 'Nome',
    };
    return _PaginaPrevia(
      titulo: trv(widget.titulo),
      subtitulo: tr('{0} aluno(s) · {1}', [lista.length, widget.dados.periodoRotulo]),
      icone: Icons.people_alt_rounded,
      cor: _kAzul,
      topoFixo: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              onChanged: (v) => setState(() => _busca = v.trim()),
              decoration: InputDecoration(
                isDense: true,
                filled: true,
                fillColor: CourseYt.card(context),
                prefixIcon: const Icon(Icons.search_rounded),
                hintText: tr('Buscar aluno…'),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 36,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final o in _OrdemAlunos.values)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(trv(rotulos[o]!)),
                        selected: _ordem == o,
                        selectedColor: _kAzul,
                        labelStyle: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: _ordem == o ? Colors.white : CourseYt.text(context),
                        ),
                        onSelected: (_) => setState(() => _ordem = o),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      filhos: [
        if (lista.isEmpty)
          Padding(
            padding: const EdgeInsets.all(30),
            child: Center(
              child: Text(tr('Nenhum aluno.'),
                  style: TextStyle(color: CourseYt.textMuted(context))),
            ),
          ),
        for (final u in lista)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: DecoratedBox(
              decoration: CourseYt.cardDecoration(context, radius: 14),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                child: _LinhaAluno(
                  usuario: u,
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => _AlunoDetalhePage(usuario: u),
                  )),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _AlunoDetalhePage extends StatelessWidget {
  const _AlunoDetalhePage({required this.usuario});
  final UsuarioAcesso usuario;

  @override
  Widget build(BuildContext context) {
    final u = usuario;
    return _PaginaPrevia(
      titulo: trv(u.nome),
      subtitulo: trvN(u.email.isEmpty ? null : u.email),
      icone: Icons.person_rounded,
      cor: _kRoxo,
      trailing: IconButton(
        tooltip: tr('Compartilhar'),
        icon: const Icon(Icons.share_rounded, color: Colors.white),
        onPressed: () => CompartilharItem.abrirPrevia(
          context,
          titulo: trv(u.nome),
          texto: CursosAcessosRelatorio.textoUsuario(u),
          icone: Icons.person_rounded,
          cor: _kRoxo,
        ),
      ),
      filhos: [
        Row(
          children: [
            _Avatar(u.nome, tamanho: 54),
            const SizedBox(width: 12),
            Expanded(
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _Selo(Icons.school_rounded, '${u.cursos.length} curso(s)', _kVermelho),
                  _Selo(Icons.timer_rounded, formatarTempoAcesso(u.tempoSeg), _kRoxo),
                  _Selo(Icons.trending_up_rounded, _pct(u.progressoMedio), _kVerde),
                  _Selo(Icons.schedule_rounded, _quando(u.ultimoAcessoMs), _kAzul),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        for (final c in u.cursos)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _CartaoCursoDoAluno(c),
          ),
      ],
    );
  }
}

class _Selo extends StatelessWidget {
  const _Selo(this.icone, this.texto, this.cor);
  final IconData icone;
  final String texto;
  final Color cor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: cor.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: cor.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icone, size: 15, color: cor),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              trv(texto),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontWeight: FontWeight.w800, color: cor, fontSize: 12.5),
            ),
          ),
        ],
      ),
    );
  }
}

class _CartaoCursoDoAluno extends StatelessWidget {
  const _CartaoCursoDoAluno(this.c);
  final UsuarioCursoAcesso c;

  @override
  Widget build(BuildContext context) {
    final cor = c.concluido ? _kVerde : _kAzul;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: CourseYt.card(context),
        borderRadius: BorderRadius.circular(14),
        border: Border(left: BorderSide(color: cor, width: 4)),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 12),
          childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          title: Text(
            trv(c.titulo),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontWeight: FontWeight.w800, color: CourseYt.text(context)),
          ),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Barra(fracao: c.progresso, cor: cor),
                const SizedBox(height: 4),
                Text(
                  trv('${_pct(c.progresso)} · ${c.aulasConcluidas}/${c.aulasTotal} aulas · '
                  '${formatarTempoAcesso(c.tempoSeg)} · ${_quando(c.ultimoAcessoMs)}'
                  '${c.curtiu ? ' · curtiu' : ''}'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: CourseYt.textMuted(context)),
                ),
              ],
            ),
          ),
          children: [
            for (final a in c.aulas)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Icon(
                      a.done ? Icons.check_circle_rounded : Icons.play_circle_outline_rounded,
                      size: 18,
                      color: a.done ? _kVerde : CourseYt.textMuted(context),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        trv(a.titulo),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: CourseYt.text(context), fontSize: 13),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(width: 60, child: _Barra(fracao: a.fracao, cor: cor, altura: 6)),
                    const SizedBox(width: 6),
                    SizedBox(
                      width: 38,
                      child: Text(
                        trv(_pct(a.fracao)),
                        textAlign: TextAlign.right,
                        style: TextStyle(fontSize: 12, color: CourseYt.textSecondary(context)),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _CursosPage extends StatelessWidget {
  const _CursosPage({required this.dados});
  final CursosAcessosDados dados;

  @override
  Widget build(BuildContext context) {
    final maxA = dados.cursos.fold<int>(1, (a, c) => c.alunos > a ? c.alunos : a);
    return _PaginaPrevia(
      titulo: tr('Cursos'),
      subtitulo: tr('{0} conteúdo(s) · {1}', [dados.cursos.length, dados.periodoRotulo]),
      icone: Icons.school_rounded,
      cor: _kVermelho,
      filhos: [
        for (final c in dados.cursos)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: DecoratedBox(
              decoration: CourseYt.cardDecoration(context, radius: 14),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: _LinhaCurso(
                  curso: c,
                  fracaoBarra: c.alunos / maxA,
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => _CursoDetalhePage(dados: dados, curso: c),
                  )),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _CursoDetalhePage extends StatelessWidget {
  const _CursoDetalhePage({required this.dados, required this.curso});
  final CursosAcessosDados dados;
  final CursoAcesso curso;

  @override
  Widget build(BuildContext context) {
    final c = curso;
    final alunos = dados.usuarios
        .where((u) => u.cursos.any((x) => x.cursoId == c.id))
        .toList();
    final maxAula = c.aulas.fold<int>(1, (a, x) => x.alunos > a ? x.alunos : a);
    return _PaginaPrevia(
      titulo: trv(c.titulo),
      subtitulo: trv(dados.periodoRotulo),
      icone: Icons.ondemand_video_rounded,
      cor: _kVermelho,
      filhos: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _Selo(Icons.groups_rounded, '${c.alunos} aluno(s)', _kAzul),
            _Selo(Icons.play_circle_rounded, '${c.reproducoesPeriodo} reprod.', _kVermelho),
            _Selo(Icons.timer_rounded, formatarTempoAcesso(c.tempoPeriodoSeg), _kRoxo),
            _Selo(Icons.trending_up_rounded, 'média ${_pct(c.progressoMedio)}', _kVerde),
            _Selo(Icons.workspace_premium_rounded, '${c.concluidos} concluído(s)', _kAmbar),
            _Selo(Icons.thumb_up_alt_rounded, '${c.curtidas} curtida(s)', _kAzul),
          ],
        ),
        const SizedBox(height: 14),
        if (c.aulas.isNotEmpty)
          _Cartao(
            titulo: tr('Vídeos (aulas)'),
            icone: Icons.video_library_rounded,
            cor: _kRoxo,
            child: Column(
              children: [
                for (final a in c.aulas)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                trv(a.titulo),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: CourseYt.text(context),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              tr('{0} assistiram · {1} concluíram', [a.alunos, a.concluidos]),
                              style: TextStyle(
                                  fontSize: 12, color: CourseYt.textMuted(context)),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        _Barra(fracao: a.alunos / maxAula, cor: _kRoxo, altura: 7),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 14),
        _Cartao(
          titulo: tr('Alunos deste curso'),
          icone: Icons.people_alt_rounded,
          cor: _kAzul,
          child: alunos.isEmpty
              ? Text(tr('Ninguém no período.'),
                  style: TextStyle(color: CourseYt.textMuted(context)))
              : Column(
                  children: [
                    for (final u in alunos)
                      _LinhaAluno(
                        usuario: u,
                        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                          builder: (_) => _AlunoDetalhePage(usuario: u),
                        )),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}
