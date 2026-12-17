import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../services/admin_usuarios_painel_service.dart';
import '../../theme/app_colors.dart';
import '../../theme/theme_context.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// Cabeçalho moderno do Admin › Usuários com números do SERVIDOR (porte do
/// Controle Total, 29/11/2026 — cores WISDOMAPP azul-marinho/dourado):
/// base real (documentos, titulares, sub-logins, sem e-mail, removidos,
/// equipe), KPIs de cadastros, gráfico de novos cadastros, os mais recentes e
/// receita × taxas reais do mês. Toque num KPI = filtro na lista ([onFiltro]).
class AdminUsuariosCadastrosPanel extends StatefulWidget {
  const AdminUsuariosCadastrosPanel({
    super.key,
    required this.future,
    required this.onRecarregar,
    required this.onFiltro,
    required this.onAbrirUsuario,
  });

  final Future<AdminUsuariosPainel>? future;
  final VoidCallback onRecarregar;

  /// Id do filtro rápido (mesmos ids dos presets da lista).
  final ValueChanged<String> onFiltro;
  final ValueChanged<AdminUsuarioRecente> onAbrirUsuario;

  @override
  State<AdminUsuariosCadastrosPanel> createState() =>
      _AdminUsuariosCadastrosPanelState();
}

class _AdminUsuariosCadastrosPanelState
    extends State<AdminUsuariosCadastrosPanel> {
  static const _navy = AppColors.deepBlueDark;
  static const _azul = AppColors.deepBlue;
  static const _teal = Color(0xFF1E3A8A);
  static const _ouro = AppColors.amber;
  static const _corReceita = Color(0xFF2563EB);
  static const _corDespesa = Color(0xFFEA580C);

  final _moeda = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
  final _dataHora = DateFormat('dd/MM/yy HH:mm');

  /// 0 = cadastros, 1 = novos cadastros, 2 = lucro × despesas.
  int _aba = 0;
  bool _porMes = false;

  /// Mês do financeiro (null = mês atual, que vem junto com o painel).
  String? _mesFin;

  String _brl(double v) => _moeda.format(v);

  String _mesLegivel(String k) {
    final p = k.split('-');
    if (p.length != 2) return k;
    const nomes = [
      'jan', 'fev', 'mar', 'abr', 'mai', 'jun',
      'jul', 'ago', 'set', 'out', 'nov', 'dez',
    ];
    final m = int.tryParse(p[1]) ?? 1;
    return '${nomes[(m - 1).clamp(0, 11)]}/${p[0].substring(2)}';
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: context.appPanelDecoration(
          radius: 20, borderAccent: context.appNeon, borderAlpha: 0.22),
      clipBehavior: Clip.antiAlias,
      child: FutureBuilder<AdminUsuariosPainel>(
        future: widget.future,
        builder: (context, snap) {
          final p = snap.data;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _cabecalho(p, carregando: !snap.hasData && !snap.hasError),
              if (snap.hasError && p == null)
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(children: [
                    const Icon(Icons.cloud_off_rounded, color: AppColors.error),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        tr('Não deu para ler os números do servidor '
                        '({0}). A lista abaixo continua funcionando.', [snap.error]),
                        style: TextStyle(
                            fontSize: 12.5, color: context.appTextSecondary),
                      ),
                    ),
                    TextButton(
                        onPressed: widget.onRecarregar,
                        child: Text(tr('Tentar de novo'))),
                  ]),
                ),
              if (p != null) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                  child: SegmentedButton<int>(
                    showSelectedIcon: false,
                    expandedInsets: EdgeInsets.zero,
                    style: const ButtonStyle(
                      visualDensity: VisualDensity.compact,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    segments: [
                      ButtonSegment(
                          value: 0,
                          icon: Icon(Icons.groups_rounded, size: 18),
                          label: Text(tr('Cadastros'),
                              maxLines: 1, overflow: TextOverflow.ellipsis)),
                      ButtonSegment(
                          value: 1,
                          icon: Icon(Icons.person_add_alt_1_rounded, size: 18),
                          label: Text(tr('Novos'),
                              maxLines: 1, overflow: TextOverflow.ellipsis)),
                      ButtonSegment(
                          value: 2,
                          icon: Icon(Icons.payments_rounded, size: 18),
                          label: Text(tr('Lucro'),
                              maxLines: 1, overflow: TextOverflow.ellipsis)),
                    ],
                    selected: {_aba},
                    onSelectionChanged: (s) => setState(() => _aba = s.first),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: switch (_aba) {
                    1 => _abaNovos(p),
                    2 => _abaLucro(p),
                    _ => _abaCadastros(p),
                  },
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  // ── Cabeçalho ──────────────────────────────────────────────────────────────

  Widget _cabecalho(AdminUsuariosPainel? p, {required bool carregando}) {
    final c = p?.contagem;
    Widget base(String rotulo, String valor, IconData icone, {String? dica}) =>
        Tooltip(
          message: dica ?? rotulo,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icone, size: 14, color: Colors.white),
              const SizedBox(width: 6),
              Text('$rotulo ',
                  style: TextStyle(
                      fontSize: 11.5,
                      color: Colors.white.withValues(alpha: 0.85))),
              Text(valor,
                  style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w900,
                      color: Colors.white)),
            ]),
          ),
        );
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [_navy, _azul, _teal],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
              ),
              child: const Icon(Icons.people_alt_rounded,
                  color: _ouro, size: 24),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tr('Usuários'),
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w900)),
                  Text(
                    c == null
                        ? (carregando
                            ? 'Contando a base no servidor…'
                            : 'Planos, licenças, recebimentos e cadastros')
                        : '${c.titulares} titular(es) na base real · '
                            'atualizado ${p!.geradoEm == null ? '' : _dataHora.format(p.geradoEm!)}'
                            '${p.doCache ? ' (cache 10 min)' : ''}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.82),
                        fontSize: 12,
                        fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: tr('Atualizar números do servidor'),
              onPressed: widget.onRecarregar,
              icon: carregando
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.refresh_rounded, color: Colors.white),
            ),
          ]),
          if (c != null) ...[
            const SizedBox(height: 10),
            Wrap(spacing: 6, runSpacing: 6, children: [
              base('Documentos', '${c.totalDocs}', Icons.storage_rounded,
                  dica: tr('Documentos em users (contagem do servidor)')),
              base('Titulares', '${c.titulares}', Icons.person_rounded,
                  dica: tr('Com e-mail válido e que não são sub-login')),
              base('Sub-logins', '${c.sublogins}',
                  Icons.supervisor_account_rounded),
              base('Sem e-mail', '${c.fantasmas}', Icons.no_accounts_rounded,
                  dica: tr('Perfis fantasma (não entram na lista)')),
              base('Removidos', '${c.removidos}', Icons.person_off_rounded),
              base('Equipe', '${c.equipe}', Icons.admin_panel_settings_rounded,
                  dica: tr('Admin / master')),
            ]),
            for (final a in p!.avisos)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('⚠ $a',
                    style: TextStyle(
                        fontSize: 11,
                        color: Colors.white.withValues(alpha: 0.85))),
              ),
          ],
        ],
      ),
    );
  }

  // ── Pílula de KPI ─────────────────────────────────────────────────────────

  Widget _pilula({
    required String rotulo,
    required String valor,
    required IconData icone,
    required Color cor,
    String? dica,
    VoidCallback? onTap,
  }) {
    final dark = context.isDarkMode;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
          decoration: BoxDecoration(
            color: context.appAccentSurface(cor),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: cor.withValues(alpha: dark ? 0.45 : 0.28)),
          ),
          child: Row(children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                    colors: [cor, Color.lerp(cor, Colors.black, 0.2)!]),
                borderRadius: BorderRadius.circular(9),
              ),
              child: Icon(icone, size: 17, color: Colors.white),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(rotulo,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: context.appTextSecondary)),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(valor,
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                            color: context.appTextPrimary)),
                  ),
                  if (dica != null)
                    Text(dica,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 10, color: context.appTextMuted)),
                ],
              ),
            ),
            if (onTap != null)
              Icon(Icons.filter_alt_rounded,
                  size: 14, color: cor.withValues(alpha: 0.7)),
          ]),
        ),
      ),
    );
  }

  Widget _grade(List<Widget> itens) => LayoutBuilder(builder: (context, k) {
        final col = k.maxWidth > 900 ? 4 : (k.maxWidth > 520 ? 3 : 2);
        final w = (k.maxWidth - (col - 1) * 8) / col;
        return Wrap(spacing: 8, runSpacing: 8, children: [
          for (final i in itens) SizedBox(width: w, child: i),
        ]);
      });

  Widget _titulo(String t, IconData icone, {String? sub}) => Padding(
        padding: const EdgeInsets.only(bottom: 8, top: 4),
        child: Row(children: [
          Icon(icone, size: 18, color: context.appNeon),
          const SizedBox(width: 6),
          Expanded(
            child: Text(t,
                style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w900,
                    color: context.appTextPrimary)),
          ),
          if (sub != null)
            Text(sub,
                style: TextStyle(fontSize: 11, color: context.appTextMuted)),
        ]),
      );

  // ── Aba Cadastros ──────────────────────────────────────────────────────────

  Widget _abaCadastros(AdminUsuariosPainel p) {
    final c = p.contagem;
    final pl = c.plataforma;
    final variacao = c.novosMes - c.novosMesAnterior;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _titulo('Novos cadastros', Icons.person_add_alt_1_rounded),
        _grade([
          _pilula(
              rotulo: tr('Hoje'),
              valor: '${c.novosHoje}',
              icone: Icons.today_rounded,
              cor: const Color(0xFF0EA5E9),
              onTap: () => widget.onFiltro('ultimos_10')),
          _pilula(
              rotulo: tr('Últimos 7 dias'),
              valor: '${c.novos7}',
              icone: Icons.date_range_rounded,
              cor: const Color(0xFF6366F1),
              onTap: () => widget.onFiltro('novos_7')),
          _pilula(
              rotulo: tr('Últimos 30 dias'),
              valor: '${c.novos30}',
              icone: Icons.calendar_month_rounded,
              cor: const Color(0xFF8B5CF6),
              onTap: () => widget.onFiltro('novos_30')),
          _pilula(
              rotulo: tr('No mês'),
              valor: '${c.novosMes}',
              icone: Icons.insights_rounded,
              cor: const Color(0xFF0D9488),
              dica:
                  '${variacao >= 0 ? '+' : ''}$variacao vs mês anterior (${c.novosMesAnterior})'),
        ]),
        const SizedBox(height: 12),
        _titulo('Licença e plano', Icons.verified_rounded),
        _grade([
          _pilula(
              rotulo: tr('Licença ativa'),
              valor: '${c.ativos}',
              icone: Icons.verified_user_rounded,
              cor: const Color(0xFF16A34A),
              onTap: () => widget.onFiltro('ativos')),
          _pilula(
              rotulo: tr('Pagantes ativos'),
              valor: '${c.pagantesAtivos}',
              icone: Icons.workspace_premium_rounded,
              cor: const Color(0xFF15803D),
              dica: tr('{0} pagante(s) vencido(s)', [c.pagantesVencidos])),
          _pilula(
              rotulo: tr('Cortesia'),
              valor: '${c.cortesia}',
              icone: Icons.card_giftcard_rounded,
              cor: const Color(0xFFDB2777),
              dica: tr('Premium sem pagamento')),
          _pilula(
              rotulo: tr('Free'),
              valor: '${c.free}',
              icone: Icons.lock_open_rounded,
              cor: const Color(0xFF64748B),
              onTap: () => widget.onFiltro('free')),
          _pilula(
              rotulo: tr('Convênio'),
              valor: '${c.convenio}',
              icone: Icons.handshake_rounded,
              cor: const Color(0xFF4F46E5),
              onTap: () => widget.onFiltro('convenio')),
          _pilula(
              rotulo: tr('Vencem em 7 dias'),
              valor: '${c.vencendo7}',
              icone: Icons.schedule_rounded,
              cor: const Color(0xFFF59E0B),
              onTap: () => widget.onFiltro('vencendo_7')),
          _pilula(
              rotulo: tr('Vencem em 30 dias'),
              valor: '${c.vencendo30}',
              icone: Icons.event_rounded,
              cor: const Color(0xFFD97706),
              onTap: () => widget.onFiltro('vencendo_30')),
          _pilula(
              rotulo: tr('Vencidos'),
              valor: '${c.vencidos}',
              icone: Icons.event_busy_rounded,
              cor: AppColors.error,
              dica: tr('{0} sem data de licença', [c.semLicenca]),
              onTap: () => widget.onFiltro('vencidos')),
        ]),
        const SizedBox(height: 12),
        _titulo('Onde usam o app', Icons.devices_rounded,
            sub: '${c.ativos7Ping} abriram em 7 dias · ${c.ativos30Ping} em 30'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          _chipPlataforma('Android', pl['android'] ?? 0, Icons.android_rounded,
              'plataforma_android'),
          _chipPlataforma('iPhone', pl['ios'] ?? 0, Icons.phone_iphone_rounded,
              'plataforma_ios'),
          _chipPlataforma(
              'Web', pl['web'] ?? 0, Icons.language_rounded, 'plataforma_web'),
          if ((pl['outra'] ?? 0) > 0)
            _chipPlataforma('Outra', pl['outra'] ?? 0, Icons.devices_other_rounded,
                'plataforma_outra'),
          _chipPlataforma('Sem ping', pl['sem_ping'] ?? 0,
              Icons.signal_wifi_off_rounded, 'plataforma_sem_ping'),
        ]),
        if (c.semCreatedAt > 0)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              tr('{0} cadastro(s) antigo(s) sem «createdAt»: a data usada é a '
              'de criação do documento no servidor.', [c.semCreatedAt]),
              style: TextStyle(fontSize: 11, color: context.appTextMuted),
            ),
          ),
      ],
    );
  }

  Widget _chipPlataforma(String rotulo, int n, IconData icone, String filtro) {
    final neon = context.appNeon;
    return ActionChip(
      avatar: Icon(icone, size: 16, color: neon),
      label: Text('$rotulo · $n',
          style: TextStyle(
              fontWeight: FontWeight.w800, color: context.appTextPrimary)),
      side: BorderSide(color: neon.withValues(alpha: 0.45)),
      backgroundColor: context.appAccentSurface(neon),
      onPressed: () => widget.onFiltro(filtro),
    );
  }

  // ── Aba Novos ──────────────────────────────────────────────────────────────

  Widget _abaNovos(AdminUsuariosPainel p) {
    final pontos = _porMes
        ? [for (final m in p.serieMensal) (rotulo: _mesLegivel(m.mes), v: m.novos)]
        : [
            for (final d in p.serieDiaria.skip(p.serieDiaria.length > 30
                ? p.serieDiaria.length - 30
                : 0))
              (rotulo: '${d.dia.substring(8)}/${d.dia.substring(5, 7)}', v: d.novos),
          ];
    final total = pontos.fold<int>(0, (a, x) => a + x.v);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          Expanded(
            child: Text(
              _porMes
                  ? tr('Novos perfis por mês (12 meses) · {0}', [total])
                  : tr('Novos perfis por dia (30 dias) · {0}', [total]),
              style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w900,
                  color: context.appTextPrimary),
            ),
          ),
          SegmentedButton<bool>(
            showSelectedIcon: false,
            style: const ButtonStyle(
              visualDensity: VisualDensity.compact,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            segments: [
              ButtonSegment(value: false, label: Text(tr('Dia'))),
              ButtonSegment(value: true, label: Text(tr('Mês'))),
            ],
            selected: {_porMes},
            onSelectionChanged: (s) => setState(() => _porMes = s.first),
          ),
        ]),
        const SizedBox(height: 10),
        SizedBox(height: 180, child: _graficoNovos(pontos)),
        const SizedBox(height: 14),
        _titulo('Cadastros mais recentes', Icons.fiber_new_rounded,
            sub: 'por data real de criação'),
        for (final r in p.recentes.take(12)) _linhaRecente(r),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: () => widget.onFiltro('ultimos_10'),
            icon: const Icon(Icons.filter_list_rounded, size: 18),
            label: Text(tr('Filtrar a lista: últimos 10')),
          ),
        ),
      ],
    );
  }

  Widget _graficoNovos(List<({String rotulo, int v})> pontos) {
    final maxV = pontos.fold<int>(1, (a, x) => x.v > a ? x.v : a).toDouble();
    final cor = context.appNeon;
    final passo = pontos.length > 16 ? 5 : 1;
    return BarChart(
      BarChartData(
        maxY: maxV * 1.2,
        alignment: BarChartAlignment.spaceBetween,
        borderData: FlBorderData(show: false),
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          horizontalInterval: maxV > 8 ? (maxV / 4).ceilToDouble() : 1,
          getDrawingHorizontalLine: (_) =>
              FlLine(color: context.appBorderSubtle, strokeWidth: 1),
        ),
        barTouchData: BarTouchData(
          touchTooltipData: BarTouchTooltipData(
            getTooltipColor: (_) => const Color(0xFF0F172A),
            getTooltipItem: (g, _, rod, __) => BarTooltipItem(
              '${pontos[g.x].rotulo}\n${rod.toY.round()} cadastro(s)',
              const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 11.5),
            ),
          ),
        ),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles:
              const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 26,
              interval: maxV > 8 ? (maxV / 4).ceilToDouble() : 1,
              getTitlesWidget: (v, _) => Text(v.toInt().toString(),
                  style:
                      TextStyle(fontSize: 10, color: context.appTextSecondary)),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 22,
              getTitlesWidget: (v, _) {
                final i = v.toInt();
                if (i < 0 || i >= pontos.length) return const SizedBox.shrink();
                if (i % passo != 0 && i != pontos.length - 1) {
                  return const SizedBox.shrink();
                }
                return Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(pontos[i].rotulo,
                      style: TextStyle(
                          fontSize: 9.5, color: context.appTextSecondary)),
                );
              },
            ),
          ),
        ),
        barGroups: [
          for (var i = 0; i < pontos.length; i++)
            BarChartGroupData(x: i, barRods: [
              BarChartRodData(
                toY: pontos[i].v.toDouble(),
                width: pontos.length > 16 ? 6 : 14,
                color: cor,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(4)),
              ),
            ]),
        ],
      ),
    );
  }

  Widget _linhaRecente(AdminUsuarioRecente r) {
    final (icone, plat) = switch (r.plataforma) {
      'android' => (Icons.android_rounded, 'Android'),
      'ios' => (Icons.phone_iphone_rounded, 'iPhone'),
      'web' => (Icons.language_rounded, 'Web'),
      _ => (Icons.help_outline_rounded, 'Sem ping'),
    };
    final (rotuloClasse, corClasse) = switch (r.comercial) {
      'pagante_ativo' => ('Pagante', const Color(0xFF16A34A)),
      'pagante_vencido' => ('Pagou (vencido)', const Color(0xFFF59E0B)),
      'convenio' => ('Convênio', const Color(0xFF4F46E5)),
      'free' => ('Free', const Color(0xFF64748B)),
      'equipe' => ('Equipe', const Color(0xFF0EA5E9)),
      'subconta' => ('Sub-login', const Color(0xFF0891B2)),
      _ => ('Cortesia', const Color(0xFFDB2777)),
    };
    final nome = r.nome.isNotEmpty ? r.nome : r.email;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => widget.onAbrirUsuario(r),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        child: Row(children: [
          CircleAvatar(
            radius: 16,
            backgroundColor: context.appAccentSurface(context.appNeon),
            child: Text(
              nome.isEmpty ? '?' : nome.characters.first.toUpperCase(),
              style: TextStyle(
                  fontWeight: FontWeight.w900, color: context.appTextPrimary),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(nome,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                        color: context.appTextPrimary)),
                Text(
                  '${r.criado == null ? '—' : _dataHora.format(r.criado!)}'
                  '${r.criadoPeloServidor ? ' (servidor)' : ''} · ${r.email}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style:
                      TextStyle(fontSize: 11, color: context.appTextSecondary),
                ),
              ],
            ),
          ),
          Tooltip(
              message: plat,
              child: Icon(icone, size: 18, color: context.appTextSecondary)),
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: corClasse.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: corClasse.withValues(alpha: 0.4)),
            ),
            child: Text(rotuloClasse,
                style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: context.appTextPrimary)),
          ),
        ]),
      ),
    );
  }

  // ── Aba Lucro ──────────────────────────────────────────────────────────────

  Widget _abaLucro(AdminUsuariosPainel p) {
    final meses = p.historico.map((h) => h.mes).toList().reversed.toList();
    final atual = _mesFin ?? p.mesAtual;
    final f = p.historico.firstWhere((h) => h.mes == atual,
        orElse: () => p.financeiro);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final m in meses)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  label: Text(_mesLegivel(m)),
                  selected: m == atual,
                  showCheckmark: false,
                  selectedColor: context.appNeon,
                  labelStyle: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: m == atual ? context.appNeonOn : context.appTextPrimary,
                  ),
                  onSelected: (_) =>
                      setState(() => _mesFin = m == p.mesAtual ? null : m),
                ),
              ),
          ]),
        ),
        const SizedBox(height: 10),
        _resultado(f),
        const SizedBox(height: 14),
        _titulo('Últimos 6 meses', Icons.bar_chart_rounded),
        Row(children: [
          _legenda(_corReceita, 'Receita'),
          const SizedBox(width: 14),
          Flexible(child: _legenda(_corDespesa, 'Taxas + estornos')),
        ]),
        const SizedBox(height: 8),
        SizedBox(height: 180, child: _graficoHistorico(p)),
        const SizedBox(height: 6),
        for (final h in p.historico.reversed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(children: [
              SizedBox(
                  width: 56,
                  child: Text(_mesLegivel(h.mes),
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: context.appTextSecondary))),
              Expanded(
                child: Text('${_brl(h.receitaBruta)} − ${_brl(h.totalDespesas)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 12, color: context.appTextSecondary)),
              ),
              Icon(
                  h.lucro >= 0
                      ? Icons.trending_up_rounded
                      : Icons.trending_down_rounded,
                  size: 16,
                  color: h.lucro >= 0 ? AppColors.success : AppColors.error),
              const SizedBox(width: 4),
              Text(_brl(h.lucro),
                  style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w900,
                      color: context.appTextPrimary)),
            ]),
          ),
      ],
    );
  }

  Widget _legenda(Color cor, String t) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
                color: cor, borderRadius: BorderRadius.circular(3))),
        const SizedBox(width: 6),
        Flexible(
          child: Text(t,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, color: context.appTextSecondary)),
        ),
      ]);

  Widget _resultado(AdminUsuariosFinanceiro f) {
    final lucro = f.lucro;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: [_navy, _azul, _teal]),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: _ouro.withValues(alpha: 0.45)),
          ),
          child: Row(children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tr('Resultado de {0}', [_mesLegivel(f.mes)]),
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Colors.white.withValues(alpha: 0.85))),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(_brl(lucro),
                        style: const TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w900,
                            color: Colors.white)),
                  ),
                  Text(
                    f.margem == null
                        ? tr('{0} pagamento(s)', [f.pagamentos])
                        : tr('margem {0}% · {1} pagamento(s)', [f.margem!.toStringAsFixed(1), f.pagamentos]),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 11.5,
                        color: Colors.white.withValues(alpha: 0.8)),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: (lucro >= 0 ? AppColors.success : AppColors.error)
                    .withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(lucro >= 0 ? tr('LUCRO') : tr('PREJUÍZO'),
                  style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                      fontSize: 11)),
            ),
          ]),
        ),
        const SizedBox(height: 10),
        _grade([
          _pilula(
              rotulo: tr('Receita bruta'),
              valor: _brl(f.receitaBruta),
              icone: Icons.south_west_rounded,
              cor: _corReceita),
          _pilula(
              rotulo: tr('Líquido recebido'),
              valor: _brl(f.receitaLiquida),
              icone: Icons.account_balance_wallet_rounded,
              cor: const Color(0xFF16A34A)),
          _pilula(
              rotulo: tr('Taxa Mercado Pago'),
              valor: _brl(f.taxaMp),
              icone: Icons.percent_rounded,
              cor: const Color(0xFFF59E0B)),
          _pilula(
              rotulo: tr('Estornos'),
              valor: _brl(f.estornos),
              icone: Icons.undo_rounded,
              cor: AppColors.error),
        ]),
        const SizedBox(height: 8),
        Text(
          tr('Receita: pagamentos aprovados do Mercado Pago no mês (sem saídas). '
          'Despesas aqui = taxa do Mercado Pago + estornos. O resultado completo '
          '(Google Cloud e outras despesas) fica em «Receitas & Despesas».'),
          style: TextStyle(
              fontSize: 10.5, height: 1.35, color: context.appTextMuted),
        ),
      ],
    );
  }

  Widget _graficoHistorico(AdminUsuariosPainel p) {
    final h = p.historico;
    final maxV = h.fold<double>(
        1,
        (a, x) => [a, x.receitaBruta, x.totalDespesas]
            .reduce((m, v) => v > m ? v : m));
    return BarChart(
      BarChartData(
        maxY: maxV * 1.2,
        borderData: FlBorderData(show: false),
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          getDrawingHorizontalLine: (_) =>
              FlLine(color: context.appBorderSubtle, strokeWidth: 1),
        ),
        barTouchData: BarTouchData(
          touchTooltipData: BarTouchTooltipData(
            getTooltipColor: (_) => _navy,
            getTooltipItem: (g, _, rod, ri) => BarTooltipItem(
              '${_mesLegivel(h[g.x].mes)} · ${ri == 0 ? 'Receita' : 'Taxas'}\n${_brl(rod.toY)}'
              '${ri == 1 ? '\nResultado ${_brl(h[g.x].lucro)}' : ''}',
              const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 11.5),
            ),
          ),
        ),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles:
              const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 40,
              getTitlesWidget: (v, _) => Text(
                  v >= 1000
                      ? '${(v / 1000).toStringAsFixed(1)}k'
                      : v.toInt().toString(),
                  style:
                      TextStyle(fontSize: 10, color: context.appTextSecondary)),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 22,
              getTitlesWidget: (v, _) {
                final i = v.toInt();
                if (i < 0 || i >= h.length) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(_mesLegivel(h[i].mes),
                      style: TextStyle(
                          fontSize: 10, color: context.appTextSecondary)),
                );
              },
            ),
          ),
        ),
        barGroups: [
          for (var i = 0; i < h.length; i++)
            BarChartGroupData(x: i, barsSpace: 2, barRods: [
              BarChartRodData(
                  toY: h[i].receitaBruta,
                  width: 12,
                  color: _corReceita,
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(4))),
              BarChartRodData(
                  toY: h[i].totalDespesas,
                  width: 12,
                  color: _corDespesa,
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(4))),
            ]),
        ],
      ),
    );
  }
}
