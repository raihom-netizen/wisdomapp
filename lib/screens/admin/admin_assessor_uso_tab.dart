import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../theme/app_colors.dart';
import '../../theme/theme_context.dart';
import '../../widgets/admin/admin_page_shell.dart';
import '../../widgets/admin/admin_ui_kit.dart';
import '../admin_usuarios_inteligencia_tab.dart' show openAdminUser360Preview;
import 'admin_raio_videos_page.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// 📊 Admin › Uso dos módulos › **Raio ⚡** (porte das estatísticas do
/// Assessor Digital do Controle Total, 29/11/2026): quem usa o Raio, quantas
/// conversas, perguntas à IA e cartões de dados, último uso, gráficos por dia
/// e por hora, ações e IAs mais usadas.
///
/// Lê o que o SERVIDOR grava dentro de `wisdomAssessorIa` /
/// `wisdomAssessorDados` (functions/assessor_uso.js):
///   - `assessor_uso/{uid}` — por pessoa;
///   - `assessor_uso_dias/{AAAA-MM-DD}` — totais do dia (Brasília).
/// As regras deixam só master/admin ler; ninguém grava pelo app.
class AdminAssessorUsoTab extends StatefulWidget {
  const AdminAssessorUsoTab({super.key});

  @override
  State<AdminAssessorUsoTab> createState() => _AdminAssessorUsoTabState();
}

class _Dia {
  _Dia(Map<String, dynamic> m)
      : dia = (m['dia'] ?? '').toString(),
        perguntas = _i(m['perguntas']),
        cartoes = _i(m['cartoes']),
        conversas = _i(m['conversas']),
        anonimos = _i(m['anonimos']),
        falhas = _i(m['falhas']),
        horas = _mapaInt(m['horas']),
        acoes = _mapaInt(m['acoes']),
        provedores = _mapaInt(m['provedores']),
        modulos = _mapaInt(m['modulos']),
        uids = _mapaInt(m['uids']),
        // Raio inteligente (18/12/2026): falhas e o que ele resolveu sozinho
        // (sem dado pessoal — só o código, a origem e o dia).
        raioFalhas = _mapaInt(m['raioFalhas']),
        raioFalhasOrigem = _mapaInt(m['raioFalhasOrigem']),
        raioAutocorrigidas = _i(m['raioAutocorrigidas']),
        raioFalhasPendentes = _i(m['raioFalhasPendentes']);

  final String dia;
  final int perguntas, cartoes, conversas, anonimos, falhas;
  final Map<String, int> horas, acoes, provedores, modulos, uids;
  final Map<String, int> raioFalhas, raioFalhasOrigem;
  final int raioAutocorrigidas, raioFalhasPendentes;
  int get interacoes => perguntas + cartoes;
}

class _Pessoa {
  _Pessoa(this.uid, Map<String, dynamic> m)
      : email = (m['email'] ?? '').toString(),
        nome = (m['nome'] ?? '').toString(),
        perguntas = _i(m['perguntas']),
        cartoes = _i(m['cartoes']),
        conversas = _i(m['conversas']),
        diasAtivos = _i(m['diasAtivos']),
        falhas = _i(m['falhas']),
        ultimaAcao = (m['ultimaAcao'] ?? '').toString(),
        ultimoModulo = (m['ultimoModulo'] ?? '').toString(),
        plataforma = (m['plataforma'] ?? '').toString(),
        primeiroUso = _ts(m['primeiroUso']),
        ultimoUso = _ts(m['ultimoUso']);

  final String uid, email, nome, ultimaAcao, ultimoModulo, plataforma;
  final int perguntas, cartoes, conversas, diasAtivos, falhas;
  final DateTime? primeiroUso, ultimoUso;
  String get rotulo => nome.isNotEmpty ? nome : (email.isNotEmpty ? email : uid);
  int get interacoes => perguntas + cartoes;
}

int _i(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
Map<String, int> _mapaInt(Object? v) => v is Map
    ? {for (final e in v.entries) '${e.key}': _i(e.value)}
    : const <String, int>{};
DateTime? _ts(Object? v) => v is Timestamp ? v.toDate() : null;

const _ouro = AppColors.amber;
const _acoesNomes = <String, String>{
  'resumo': 'Resumo do mês',
  'contas': 'Contas a pagar',
  'receber': 'A receber',
  'gasto': 'Gastos',
  'agenda': 'Agenda',
  'objetivos': 'Objetivos',
  'clima': 'Previsão do tempo',
};

class _AdminAssessorUsoTabState extends State<AdminAssessorUsoTab> {
  final _df = DateFormat('dd/MM/yy HH:mm');
  final _busca = TextEditingController();
  int _periodo = 7;
  String _ordem = 'recente';
  bool _carregando = true;
  Object? _erro;
  List<_Dia> _dias = const [];
  List<_Pessoa> _pessoas = const [];

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  @override
  void dispose() {
    _busca.dispose();
    super.dispose();
  }

  Future<void> _carregar() async {
    setState(() {
      _carregando = true;
      _erro = null;
    });
    try {
      final db = FirebaseFirestore.instance;
      final r = await Future.wait([
        db
            .collection('assessor_uso_dias')
            .orderBy('dia', descending: true)
            .limit(90)
            .get(const GetOptions(source: Source.server)),
        db
            .collection('assessor_uso')
            .orderBy('ultimoUso', descending: true)
            .limit(500)
            .get(const GetOptions(source: Source.server)),
      ]).timeout(const Duration(seconds: 30));
      if (!mounted) return;
      setState(() {
        _dias = [for (final d in r[0].docs) _Dia(d.data())];
        _pessoas = [for (final d in r[1].docs) _Pessoa(d.id, d.data())];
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

  String _hojeK() => DateFormat('yyyy-MM-dd').format(DateTime.now());

  /// Dias dentro do período (o mais recente primeiro).
  List<_Dia> get _diasPeriodo {
    final corte = DateFormat('yyyy-MM-dd')
        .format(DateTime.now().subtract(Duration(days: _periodo - 1)));
    return _dias.where((d) => d.dia.compareTo(corte) >= 0).toList();
  }

  @override
  Widget build(BuildContext context) {
    final pad = AdminPageShell.listPadding(context, top: 4);
    final dias = _diasPeriodo;
    return RefreshIndicator(
      onRefresh: _carregar,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: pad.copyWith(bottom: pad.bottom + 32),
        children: [
          _cabecalho(),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF0C2D6B),
                foregroundColor: const Color(0xFFFFE08A),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => const AdminRaioVideosPage())),
              icon: const Icon(Icons.video_library_rounded),
              label: Text(tr('Vídeos do Raio — como usar')),
            ),
          ),
          const SizedBox(height: 10),
          _seletorPeriodo(),
          if (_erro != null)
            AdminErroCard(
              erro: _erro,
              titulo: tr('Não deu para ler o uso do Raio'),
              onTentar: _carregar,
            ),
          if (_carregando && _dias.isEmpty && _pessoas.isEmpty)
            const AdminCarregando(texto: 'Lendo o uso do Raio…'),
          if (!_carregando && _erro == null && _dias.isEmpty && _pessoas.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: AdminVazio(
                texto: 'Ainda não há uso registrado. O registro começa quando as '
                    'functions wisdomAssessorIa / wisdomAssessorDados novas forem '
                    'publicadas e alguém conversar com o Raio.',
                icone: Icons.bolt_rounded,
              ),
            ),
          if (_dias.isNotEmpty || _pessoas.isNotEmpty) ...[
            _kpis(dias),
            AdminSecao(
                titulo: tr('Interações por dia'), cor: AdminUi.azul, icone: Icons.bar_chart_rounded),
            _graficoDias(dias),
            AdminSecao(
                titulo: tr('Horários de uso'), cor: AdminUi.roxo, icone: Icons.schedule_rounded),
            _graficoHoras(dias),
            AdminSecao(
                titulo: tr('O que mais pedem'), cor: AdminUi.teal, icone: Icons.leaderboard_rounded),
            _rankings(dias),
            AdminSecao(
                titulo: '🛠️ Problemas e autocorreção', cor: AdminUi.vermelho, icone: Icons.build_circle_rounded),
            _autocorrecao(dias),
            AdminSecao(
                titulo: tr('Quem usa o Raio'), cor: AdminUi.ambar, icone: Icons.people_alt_rounded),
            _listaPessoas(),
          ],
        ],
      ),
    );
  }

  Widget _cabecalho() {
    final hoje = _dias.where((d) => d.dia == _hojeK()).toList();
    final hojeN = hoje.isEmpty ? 0 : hoje.first.interacoes;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppColors.deepBlueDark, AppColors.deepBlue, Color(0xFF1E3A8A)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _ouro.withValues(alpha: 0.45)),
      ),
      child: Row(children: [
        // Raio solto (sem bolinha), como no padrão dos apps.
        Image.asset('assets/images/raio_assessor.png',
            width: 48,
            height: 48,
            errorBuilder: (_, __, ___) => const Icon(Icons.bolt_rounded, color: _ouro, size: 40)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr('Uso do Raio ⚡'),
                style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900)),
            Text(
              _carregando
                  ? tr('Lendo…')
                  : tr('{0} pessoa(s) já usaram · {1} interação(ões) hoje', [_pessoas.length, hojeN]),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.82),
                  fontSize: 12,
                  fontWeight: FontWeight.w600),
            ),
          ]),
        ),
        IconButton(
          tooltip: tr('Atualizar'),
          onPressed: _carregando ? null : _carregar,
          icon: _carregando
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Icon(Icons.refresh_rounded, color: Colors.white),
        ),
      ]),
    );
  }

  Widget _seletorPeriodo() => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (final p in const [(1, 'Hoje'), (7, '7 dias'), (30, '30 dias'), (90, '90 dias')])
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                label: Text(p.$2),
                selected: _periodo == p.$1,
                showCheckmark: false,
                selectedColor: context.appNeon,
                labelStyle: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: _periodo == p.$1 ? context.appNeonOn : context.appTextPrimary,
                ),
                onSelected: (_) => setState(() => _periodo = p.$1),
              ),
            ),
        ]),
      );

  Widget _kpis(List<_Dia> dias) {
    var perguntas = 0, cartoes = 0, conversas = 0, anonimos = 0, falhas = 0;
    final pessoas = <String>{};
    for (final d in dias) {
      perguntas += d.perguntas;
      cartoes += d.cartoes;
      conversas += d.conversas;
      anonimos += d.anonimos;
      falhas += d.falhas;
      pessoas.addAll(d.uids.keys);
    }
    final rotulo = _periodo == 1 ? 'hoje' : 'em $_periodo dias';
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: AdminKpiGrid(children: [
        AdminKpi(
            rotulo: tr('Pessoas'),
            valor: '${pessoas.length}',
            sub: 'usaram $rotulo · ${_pessoas.length} no total',
            icone: Icons.people_alt_rounded,
            cor: AdminUi.azul),
        AdminKpi(
            rotulo: tr('Conversas'),
            valor: '$conversas',
            sub: 'nova = 30 min sem usar ou «Nova conversa»',
            icone: Icons.forum_rounded,
            cor: AdminUi.roxo),
        AdminKpi(
            rotulo: tr('Perguntas à IA'),
            valor: '$perguntas',
            sub: anonimos > 0 ? '$anonimos de visitantes sem login' : rotulo,
            icone: Icons.psychology_rounded,
            cor: AdminUi.teal),
        AdminKpi(
            rotulo: tr('Cartões de dados'),
            valor: '$cartoes',
            sub: 'resumo, contas, agenda, tempo…',
            icone: Icons.dashboard_rounded,
            cor: AdminUi.verde),
        AdminKpi(
            rotulo: tr('Sem resposta'),
            valor: '$falhas',
            sub: 'limite atingido ou IA fora do ar',
            icone: Icons.error_outline_rounded,
            cor: falhas > 0 ? AdminUi.vermelho : AdminUi.cinza),
      ]),
    );
  }

  Widget _barras(List<({String rotulo, double v})> pontos, Color cor) {
    if (pontos.every((p) => p.v == 0)) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 18),
        child: Text(tr('Sem uso no período.'), style: TextStyle(color: context.appTextSecondary)),
      );
    }
    final maxV = pontos.fold<double>(1, (a, p) => p.v > a ? p.v : a);
    final passo = pontos.length > 16 ? (pontos.length / 8).ceil() : 1;
    return SizedBox(
      height: 180,
      child: BarChart(BarChartData(
        maxY: maxV * 1.2,
        borderData: FlBorderData(show: false),
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          getDrawingHorizontalLine: (_) => FlLine(color: context.appBorderSubtle, strokeWidth: 1),
        ),
        barTouchData: BarTouchData(
          touchTooltipData: BarTouchTooltipData(
            getTooltipColor: (_) => AppColors.deepBlueDark,
            getTooltipItem: (g, _, rod, __) => BarTooltipItem(
              '${pontos[g.x].rotulo}\n${rod.toY.round()}',
              const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 11.5),
            ),
          ),
        ),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 28,
              getTitlesWidget: (v, _) => Text(v.toInt().toString(),
                  style: TextStyle(fontSize: 10, color: context.appTextSecondary)),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 22,
              getTitlesWidget: (v, _) {
                final i = v.toInt();
                if (i < 0 || i >= pontos.length) return const SizedBox.shrink();
                if (i % passo != 0 && i != pontos.length - 1) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(pontos[i].rotulo,
                      style: TextStyle(fontSize: 9.5, color: context.appTextSecondary)),
                );
              },
            ),
          ),
        ),
        barGroups: [
          for (var i = 0; i < pontos.length; i++)
            BarChartGroupData(x: i, barRods: [
              BarChartRodData(
                toY: pontos[i].v,
                width: pontos.length > 30 ? 4 : (pontos.length > 16 ? 6 : 14),
                gradient: LinearGradient(
                  colors: [cor, Color.lerp(cor, Colors.white, 0.35)!],
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                ),
                borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
              ),
            ]),
        ],
      )),
    );
  }

  Widget _graficoDias(List<_Dia> dias) {
    final porDia = {for (final d in dias) d.dia: d.interacoes};
    final n = _periodo == 1 ? 1 : _periodo;
    final hoje = DateTime.now();
    final pontos = <({String rotulo, double v})>[
      for (var i = n - 1; i >= 0; i--)
        () {
          final dt = hoje.subtract(Duration(days: i));
          final k = DateFormat('yyyy-MM-dd').format(dt);
          return (rotulo: DateFormat('dd/MM').format(dt), v: (porDia[k] ?? 0).toDouble());
        }(),
    ];
    return _barras(pontos, AdminUi.azul);
  }

  Widget _graficoHoras(List<_Dia> dias) {
    final horas = List<double>.filled(24, 0);
    for (final d in dias) {
      for (final e in d.horas.entries) {
        final h = int.tryParse(e.key);
        if (h != null && h >= 0 && h < 24) horas[h] += e.value;
      }
    }
    return _barras([for (var h = 0; h < 24; h++) (rotulo: '${h}h', v: horas[h])], AdminUi.roxo);
  }

  /// Raio inteligente: quantas falhas houve e quantas ele resolveu sozinho
  /// (tentou de novo / trocou de IA). Painel admin — fica em português.
  Widget _autocorrecao(List<_Dia> dias) {
    var resolvidas = 0, pendentes = 0;
    final codigos = <String, int>{};
    final origens = <String, int>{};
    for (final d in dias) {
      resolvidas += d.raioAutocorrigidas;
      pendentes += d.raioFalhasPendentes;
      d.raioFalhas.forEach((k, v) => codigos[k] = (codigos[k] ?? 0) + v);
      d.raioFalhasOrigem.forEach((k, v) => origens[k] = (origens[k] ?? 0) + v);
    }
    const nomes = {
      'rede': '📶 Internet',
      'tempo': '⏳ Demora do servidor',
      'permissao': '🔒 Sem acesso',
      'nao_encontrado': '🔎 Dado não achado',
      'limite': '🚦 Muitas perguntas',
      'ia_fora': '🤖 IAs ocupadas',
      'login': '🔑 Sessão expirada',
      'desconhecido': '⚠️ Outro',
    };
    String linha(Map<String, int> m, String Function(String) nome) {
      final l = m.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
      return l.isEmpty ? '—' : l.take(6).map((e) => '${nome(e.key)}: ${e.value}').join(' · ');
    }

    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        AdminKpiGrid(children: [
          AdminKpi(
              rotulo: 'Resolvidas sozinho',
              valor: '$resolvidas',
              sub: 'tentou de novo ou trocou de IA',
              icone: Icons.auto_fix_high_rounded,
              cor: AdminUi.verde),
          AdminKpi(
              rotulo: 'Falhas que ficaram',
              valor: '$pendentes',
              sub: 'a pessoa viu a mensagem simples',
              icone: Icons.report_gmailerrorred_rounded,
              cor: pendentes > 0 ? AdminUi.vermelho : AdminUi.cinza),
        ]),
        const SizedBox(height: 8),
        Text('Por tipo: ${linha(codigos, (k) => nomes[k] ?? k)}',
            style: TextStyle(color: context.appTextSecondary, fontSize: 12.5)),
        const SizedBox(height: 4),
        Text('Onde: ${linha(origens, (k) => k)}',
            style: TextStyle(color: context.appTextSecondary, fontSize: 12.5)),
      ]),
    );
  }

  Widget _rankings(List<_Dia> dias) {
    final acoes = <String, int>{};
    final provedores = <String, int>{};
    final modulos = <String, int>{};
    for (final d in dias) {
      d.acoes.forEach((k, v) => acoes[k] = (acoes[k] ?? 0) + v);
      d.provedores.forEach((k, v) => provedores[k] = (provedores[k] ?? 0) + v);
      d.modulos.forEach((k, v) => modulos[k] = (modulos[k] ?? 0) + v);
    }
    Widget bloco(String titulo, IconData icone, Color cor, Map<String, int> m,
        String Function(String) nome) {
      final itens = m.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
      final maior = itens.isEmpty ? 1 : itens.first.value;
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AdminUi.cardOf(context),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: cor.withValues(alpha: 0.30)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(icone, size: 18, color: cor),
            const SizedBox(width: 6),
            Expanded(
              child: Text(titulo,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontWeight: FontWeight.w900, color: context.appTextPrimary)),
            ),
          ]),
          const SizedBox(height: 8),
          if (itens.isEmpty)
            Text('—', style: TextStyle(color: context.appTextSecondary))
          else
            for (final e in itens.take(8))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(
                      child: Text(nome(e.key),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12.5, color: context.appTextPrimary)),
                    ),
                    Text('${e.value}',
                        style: TextStyle(fontWeight: FontWeight.w900, color: context.appTextPrimary)),
                  ]),
                  const SizedBox(height: 3),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: e.value / maior,
                      minHeight: 5,
                      color: cor,
                      backgroundColor: cor.withValues(alpha: 0.12),
                    ),
                  ),
                ]),
              ),
        ]),
      );
    }

    return LayoutBuilder(builder: (context, c) {
      final col = c.maxWidth > 900 ? 3 : (c.maxWidth > 560 ? 2 : 1);
      final w = (c.maxWidth - (col - 1) * 10) / col;
      return Wrap(spacing: 10, runSpacing: 10, children: [
        SizedBox(
            width: w,
            child: bloco('Cartões pedidos', Icons.dashboard_rounded, AdminUi.verde, acoes,
                (k) => _acoesNomes[k] ?? k)),
        SizedBox(
            width: w,
            child: bloco('IA que respondeu', Icons.psychology_rounded, AdminUi.teal, provedores,
                (k) => k.isEmpty ? '—' : '${k[0].toUpperCase()}${k.substring(1)}')),
        SizedBox(
            width: w,
            child: bloco('Módulo aberto', Icons.apps_rounded, AdminUi.roxo, modulos,
                (k) => k.replaceAll('_', ' '))),
      ]);
    });
  }

  Widget _listaPessoas() {
    final q = _busca.text.trim().toLowerCase();
    final lista = _pessoas
        .where((p) => q.isEmpty || '${p.nome} ${p.email} ${p.uid}'.toLowerCase().contains(q))
        .toList();
    int ms(DateTime? d) => d?.millisecondsSinceEpoch ?? 0;
    lista.sort((a, b) => switch (_ordem) {
          'conversas' => b.conversas.compareTo(a.conversas),
          'perguntas' => b.interacoes.compareTo(a.interacoes),
          'dias' => b.diasAtivos.compareTo(a.diasAtivos),
          _ => ms(b.ultimoUso).compareTo(ms(a.ultimoUso)),
        });
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      AdminBusca(
        controller: _busca,
        hint: 'Buscar nome ou e-mail…',
        onChanged: (_) => setState(() {}),
      ),
      const SizedBox(height: 8),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (final o in const [
            ('recente', 'Uso mais recente'),
            ('conversas', 'Mais conversas'),
            ('perguntas', 'Mais interações'),
            ('dias', 'Mais dias ativos'),
          ])
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                label: Text(o.$2),
                selected: _ordem == o.$1,
                showCheckmark: false,
                onSelected: (_) => setState(() => _ordem = o.$1),
              ),
            ),
        ]),
      ),
      const SizedBox(height: 8),
      if (lista.isEmpty)
        const AdminVazio(texto: 'Ninguém nesta busca.')
      else
        for (final p in lista.take(300)) _cardPessoa(p),
    ]);
  }

  Widget _cardPessoa(_Pessoa p) {
    final agora = DateTime.now();
    final dias = p.ultimoUso == null ? null : agora.difference(p.ultimoUso!).inDays;
    final cor = dias == null
        ? AdminUi.cinza
        : dias < 7
            ? AdminUi.verde
            : dias < 30
                ? AdminUi.ambar
                : AdminUi.vermelho;
    final quando = dias == null
        ? 'sem data'
        : dias == 0
            ? 'hoje'
            : dias == 1
                ? 'ontem'
                : 'há $dias d';
    Widget tag(String t, Color c, IconData i) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: c.withValues(alpha: context.isDarkMode ? 0.22 : 0.10),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(i, size: 12, color: c),
            const SizedBox(width: 4),
            Flexible(
              child: Text(t,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: context.appTextPrimary)),
            ),
          ]),
        );
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: AdminUi.cardOf(context),
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => openAdminUser360Preview(context,
              uid: p.uid, displayName: p.nome, email: p.email),
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
            decoration: BoxDecoration(border: Border(left: BorderSide(color: cor, width: 4))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                CircleAvatar(
                  radius: 16,
                  backgroundColor: _ouro.withValues(alpha: 0.18),
                  child: Text(p.rotulo.isEmpty ? '?' : p.rotulo[0].toUpperCase(),
                      style: TextStyle(fontWeight: FontWeight.w900, color: context.appTextPrimary)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(p.rotulo,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontWeight: FontWeight.w800, color: context.appTextPrimary)),
                    if (p.email.isNotEmpty && p.email != p.rotulo)
                      Text(p.email,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: context.appTextSecondary)),
                  ]),
                ),
                const Icon(Icons.chevron_right_rounded),
              ]),
              const SizedBox(height: 8),
              Wrap(spacing: 6, runSpacing: 6, children: [
                tag('${p.conversas} conversa(s)', AdminUi.roxo, Icons.forum_rounded),
                tag('${p.perguntas} pergunta(s)', AdminUi.teal, Icons.psychology_rounded),
                tag('${p.cartoes} cartão(ões)', AdminUi.verde, Icons.dashboard_rounded),
                tag('${p.diasAtivos} dia(s) ativo(s)', AdminUi.azul, Icons.event_available_rounded),
                tag(
                    p.ultimoUso == null
                        ? 'Último uso: sem data'
                        : 'Último uso ${_df.format(p.ultimoUso!)} · $quando',
                    cor,
                    Icons.schedule_rounded),
                if (p.primeiroUso != null)
                  tag('Desde ${DateFormat('dd/MM/yy').format(p.primeiroUso!)}', AdminUi.cinza,
                      Icons.flag_rounded),
                if (p.ultimaAcao.isNotEmpty)
                  tag('Último cartão: ${_acoesNomes[p.ultimaAcao] ?? p.ultimaAcao}', AdminUi.verde,
                      Icons.bolt_rounded),
                if (p.falhas > 0)
                  tag('${p.falhas} sem resposta', AdminUi.vermelho, Icons.error_outline_rounded),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}
