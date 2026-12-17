import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../theme/app_colors.dart';
import '../theme/theme_context.dart';
import '../utils/admin_load_guard.dart';
import '../widgets/admin/admin_page_shell.dart';
import '../widgets/admin/admin_ui_kit.dart';
import 'admin/admin_assessor_uso_tab.dart';
import 'admin_usuarios_inteligencia_tab.dart' show openAdminUser360Preview;
import '../widgets/arrasta_e_volta.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// Admin — **Uso dos módulos** (porte moderno do Controle Total, 29/11/2026):
/// quantos e quais usuários usam cada parte do WISDOMAPP (Financeiro, Contas
/// fixas, Objetivos, Orçamentos, Agenda, Escalas, Cursos…) e, na aba
/// «Raio ⚡», quem conversa com o Assessor Digital.
///
/// Dados do callable `ctAdminModulosUso` (functions/admin_modulos_uso.js —
/// Admin SDK, cache de 10 min no servidor; ↻ força leitura nova). Cada card
/// abre a lista em tela cheia (busca, filtros em chips, ordenação, copiar CSV);
/// tocar na pessoa abre o 360°.
class AdminUsoModulosTab extends StatefulWidget {
  const AdminUsoModulosTab({super.key, this.abrirRaio = false});

  /// Abre direto na aba «Raio ⚡».
  final bool abrirRaio;

  @override
  State<AdminUsoModulosTab> createState() => _AdminUsoModulosTabState();
}

/// Ícone e cor de cada módulo (id do servidor).
class _Visual {
  const _Visual(this.icone, this.cor);
  final IconData icone;
  final Color cor;
}

const _visuais = <String, _Visual>{
  'financeiro': _Visual(Icons.account_balance_wallet_rounded, Color(0xFF16A34A)),
  'contas_fixas': _Visual(Icons.event_repeat_rounded, Color(0xFF0D9488)),
  'carteiras': _Visual(Icons.account_balance_rounded, Color(0xFF0891B2)),
  'objetivos': _Visual(Icons.flag_rounded, Color(0xFFCA8A04)),
  'orcamentos': _Visual(Icons.request_quote_rounded, Color(0xFF9333EA)),
  'agenda': _Visual(Icons.event_note_rounded, Color(0xFF2563EB)),
  'escalas': _Visual(Icons.calendar_month_rounded, Color(0xFF1D4ED8)),
  'produtividade': _Visual(Icons.military_tech_rounded, Color(0xFFEA580C)),
  'cursos': _Visual(Icons.ondemand_video_rounded, Color(0xFFDB2777)),
  'locais': _Visual(Icons.place_rounded, Color(0xFFDC2626)),
};

_Visual _visual(String id) =>
    _visuais[id] ?? const _Visual(Icons.widgets_rounded, Color(0xFF64748B));

final _moeda = NumberFormat.currency(locale: 'pt_BR', symbol: r'R$');
final _inteiro = NumberFormat.decimalPattern('pt_BR');
final _df = DateFormat('dd/MM/yy HH:mm');
const _verde = Color(0xFF16A34A);
const _vermelho = Color(0xFFDC2626);
const _ambar = Color(0xFFD97706);
const _azul = Color(0xFF2563EB);
const _cinza = Color(0xFF64748B);
const _roxo = Color(0xFF7C3AED);

Map<String, dynamic> _map(Object? v) =>
    v is Map ? Map<String, dynamic>.from(v) : const <String, dynamic>{};
int _int(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
double _num(Object? v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
DateTime? _data(Object? v) {
  final ms = _int(v);
  return ms > 0 ? DateTime.fromMillisecondsSinceEpoch(ms) : null;
}

/// Uso de UMA pessoa num módulo (linha `porUid` do servidor).
class _Uso {
  _Uso(Map<String, dynamic> m)
      : qtd = _int(m['qtd']),
        ultimos30 = _int(m['ultimos30']),
        ultima = _data(m['ultima']),
        receitas = _num(m['receitas']),
        despesas = _num(m['despesas']),
        saldo = _num(m['saldo']),
        receitasMes = _num(m['receitasMes']),
        despesasMes = _num(m['despesasMes']),
        receitasPendentes = _num(m['receitasPendentes']),
        despesasPendentes = _num(m['despesasPendentes']),
        receitasFuturas = _num(m['receitasFuturas']),
        despesasFuturas = _num(m['despesasFuturas']),
        transferencias = _int(m['transferencias']),
        reservasMeta = _int(m['reservasMeta']),
        qtdReceitas = _int(m['qtdReceitas']),
        qtdDespesas = _int(m['qtdDespesas']),
        ignorados = _int(m['ignorados']);

  final int qtd, ultimos30;
  final DateTime? ultima;
  final double receitas, despesas, saldo, receitasMes, despesasMes;
  final double receitasPendentes, despesasPendentes;
  final double receitasFuturas, despesasFuturas;
  final int transferencias, reservasMeta, qtdReceitas, qtdDespesas, ignorados;
}

class _Pessoa {
  _Pessoa(Map<String, dynamic> m)
      : nome = (m['nome'] ?? '').toString(),
        email = (m['email'] ?? '').toString();
  final String nome, email;
}

class _Modulo {
  _Modulo(Map<String, dynamic> m)
      : id = (m['id'] ?? '').toString(),
        titulo = (m['titulo'] ?? '').toString(),
        descricao = (m['descricao'] ?? '').toString(),
        usuarios = _int(m['usuarios']),
        ativos30 = _int(m['ativos30']),
        registros = _int(m['registros']),
        registros30 = _int(m['registros30']),
        porUid = {
          for (final e in _map(m['porUid']).entries) e.key: _Uso(_map(e.value)),
        };
  final String id, titulo, descricao;
  final int usuarios, ativos30, registros, registros30;
  final Map<String, _Uso> porUid;
}

class _AdminUsoModulosTabState extends State<AdminUsoModulosTab> {
  Map<String, dynamic>? _d;
  Object? _erro;
  bool _carregando = false;
  late int _aba = widget.abrirRaio ? 1 : 0;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar({bool forcar = false}) async {
    if (_carregando) return;
    setState(() {
      _carregando = true;
      _erro = null;
    });
    try {
      final fn = FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable(
        'ctAdminModulosUso',
        options: HttpsCallableOptions(timeout: AdminLoadGuard.callable),
      );
      final res = await AdminLoadGuard.comPrazo(
        fn.call<dynamic>({'forcar': forcar}),
        prazo: AdminLoadGuard.callable + const Duration(seconds: 10),
        oQue: 'o uso dos módulos',
      );
      final data = res.data;
      if (data is! Map) throw StateError('Resposta vazia do servidor.');
      if (!mounted) return;
      setState(() {
        _d = Map<String, dynamic>.from(data);
        _carregando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _erro = e is FirebaseFunctionsException ? (e.message ?? e.code) : e;
        _carregando = false;
      });
    }
  }

  List<_Modulo> get _modulos => [
        for (final m in (_d?['modulos'] is List ? _d!['modulos'] as List : const []))
          _Modulo(_map(m)),
      ];

  Map<String, _Pessoa> get _pessoas => {
        for (final e in _map(_d?['usuarios']).entries) e.key: _Pessoa(_map(e.value)),
      };

  void _abrir(_Modulo m, {bool financeiro = false}) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _GridModuloPage(
          modulo: m,
          pessoas: _pessoas,
          visaoFinanceira: financeiro,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pad = AdminPageShell.listPadding(context, top: 4);
    final seletor = Padding(
      padding: EdgeInsets.fromLTRB(pad.left, 8, pad.right, 0),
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
            icon: Icon(Icons.dashboard_customize_rounded, size: 18),
            label: Text(tr('Módulos'), maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          ButtonSegment(
            value: 1,
            icon: Icon(Icons.bolt_rounded, size: 18),
            label: Text(tr('Raio ⚡'), maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        ],
        selected: {_aba},
        onSelectionChanged: (s) => setState(() => _aba = s.first),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        seletor,
        Expanded(
          child: _aba == 1 ? const AdminAssessorUsoTab() : _abaModulos(pad),
        ),
      ],
    );
  }

  Widget _abaModulos(EdgeInsets pad) {
    final d = _d;
    final geradoEm = _data(d?['geradoEm']);
    return RefreshIndicator(
      onRefresh: () => _carregar(forcar: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: pad.copyWith(bottom: pad.bottom + 32),
        children: [
          AdminHero(
            titulo: tr('Uso dos módulos'),
            subtitulo: d == null
                ? (_carregando
                    ? 'Lendo a base inteira no servidor (pode levar até 1 min)…'
                    : 'Quantos e quais usuários usam cada parte do app')
                : 'Atualizado ${geradoEm == null ? '—' : _df.format(geradoEm)}'
                    '${d['doCache'] == true ? ' (cache de 10 min — ↻ refaz)' : ''}',
            icone: Icons.dashboard_customize_rounded,
            cores: const [AppColors.deepBlueDark, AppColors.deepBlue, Color(0xFF1E3A8A)],
            carregando: _carregando,
            onAtualizar: () => _carregar(forcar: true),
          ),
          if (_erro != null)
            AdminErroCard(
              erro: _erro,
              onTentar: () => _carregar(forcar: true),
              titulo: d == null
                  ? tr('Não foi possível carregar o uso dos módulos')
                  : tr('Não deu para atualizar (mostrando o último resultado)'),
            ),
          if (d == null && _carregando && _erro == null)
            const AdminCarregando(texto: 'Contando registros por módulo…'),
          if (d != null) ..._conteudo(d),
        ],
      ),
    );
  }

  List<Widget> _conteudo(Map<String, dynamic> d) {
    final atv = _map(d['atividade']);
    final total = _int(atv['total']);
    final modulos = _modulos;
    final plataformas = _map(atv['plataformas']).entries.toList()
      ..sort((a, b) => _int(b.value).compareTo(_int(a.value)));
    String pct(int n) => total == 0 ? '0%' : '${(n * 100 / total).round()}%';
    final fin = modulos.where((m) => m.id == 'financeiro').toList();
    return [
      AdminSecao(
        titulo: tr('Atividade (último acesso do app)'),
        cor: AdminUi.verde,
        icone: Icons.insights_rounded,
      ),
      AdminKpiGrid(children: [
        AdminKpi(
          rotulo: tr('Ativos hoje'),
          valor: '${_int(atv['hoje'])}',
          sub: '${pct(_int(atv['hoje']))} dos $total cadastros',
          icone: Icons.today_rounded,
          cor: AdminUi.verde,
        ),
        AdminKpi(
          rotulo: tr('Ativos em 7 dias'),
          valor: '${_int(atv['dias7'])}',
          sub: pct(_int(atv['dias7'])),
          icone: Icons.date_range_rounded,
          cor: AdminUi.teal,
        ),
        AdminKpi(
          rotulo: tr('Ativos em 30 dias'),
          valor: '${_int(atv['dias30'])}',
          sub: pct(_int(atv['dias30'])),
          icone: Icons.calendar_month_rounded,
          cor: AdminUi.azul,
        ),
        AdminKpi(
          rotulo: tr('Sem registro de acesso'),
          valor: '${_int(atv['semRegistro'])}',
          sub: 'Versões antigas ou nunca abriram',
          icone: Icons.help_outline_rounded,
          cor: AdminUi.cinza,
        ),
      ]),
      if (plataformas.isNotEmpty) ...[
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final p in plataformas)
              AdminSelo('${p.key}: ${_int(p.value)} (30 d)',
                  cor: AdminUi.azul, icone: _iconePlataforma(p.key)),
          ],
        ),
      ],
      if (fin.isNotEmpty) ...[
        const SizedBox(height: 14),
        _cardFinanceiro(_map(d['financeiroTotais']), fin.first),
      ],
      AdminSecao(
        titulo: tr('Módulos'),
        cor: AdminUi.teal,
        icone: Icons.apps_rounded,
      ),
      _grade(modulos, total),
      const SizedBox(height: 12),
      _nota(d),
    ];
  }

  IconData _iconePlataforma(String p) {
    final x = p.toLowerCase();
    if (x.contains('android')) return Icons.android_rounded;
    if (x.contains('ios') || x.contains('mac')) return Icons.phone_iphone_rounded;
    if (x.contains('web')) return Icons.public_rounded;
    return Icons.devices_other_rounded;
  }

  Widget _cardFinanceiro(Map<String, dynamic> t, _Modulo m) {
    final cor = _visual('financeiro').cor;
    final mesK = (t['mes'] ?? '').toString();
    final mes = mesK.length == 7 ? '${mesK.substring(5)}/${mesK.substring(0, 4)}' : 'mês atual';
    final receitas = _num(t['receitas']);
    final despesas = _num(t['despesas']);
    final saldo = _num(t['saldo']);
    final saldoMes = _num(t['receitasMes']) - _num(t['despesasMes']);
    Widget valor(String rotulo, double v, Color c, {String? sub}) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(rotulo,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: context.appTextSecondary)),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(_moeda.format(v),
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: c)),
            ),
            if (sub != null)
              Text(sub,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: context.appTextSecondary)),
          ],
        );
    Widget duplo(String rotulo, double rec, double desp) {
      Widget linha(String sinal, double v, Color c) => FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text('$sinal${_moeda.format(v)}',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: c)),
          );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(rotulo,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: context.appTextSecondary)),
          linha('+', rec, _verde),
          linha('−', desp, _vermelho),
        ],
      );
    }

    return Material(
      color: AdminUi.cardOf(context),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _abrir(m, financeiro: true),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: cor.withValues(alpha: 0.35)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 18,
                    backgroundColor: cor.withValues(alpha: 0.14),
                    child: Icon(Icons.swap_vert_rounded, color: cor, size: 20),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      tr('Financeiro — receitas x despesas'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: context.appTextPrimary),
                    ),
                  ),
                  Text('${_int(t['usuarios'])} usuários',
                      style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: context.appTextSecondary)),
                  Icon(Icons.chevron_right_rounded, color: cor),
                ],
              ),
              const SizedBox(height: 12),
              LayoutBuilder(builder: (context, c) {
                final colunas = c.maxWidth >= 900 ? 3 : 2;
                final largura = (c.maxWidth - (colunas - 1) * 12) / colunas;
                final itens = [
                  valor('Recebido até hoje', receitas, _verde,
                      sub: '${_inteiro.format(_int(t['qtdReceitas']))} lançamentos'),
                  valor('Pago até hoje', despesas, _vermelho,
                      sub: '${_inteiro.format(_int(t['qtdDespesas']))} lançamentos'),
                  valor('Saldo realizado', saldo, saldo >= 0 ? _verde : _vermelho,
                      sub: 'recebido − pago'),
                  valor('Mês $mes (realizado)', saldoMes,
                      saldoMes >= 0 ? _verde : _vermelho,
                      sub: '+${_moeda.format(_num(t['receitasMes']))} · '
                          '−${_moeda.format(_num(t['despesasMes']))}'),
                  duplo('Atrasado (venceu e não pagou)',
                      _num(t['receitasPendentes']), _num(t['despesasPendentes'])),
                  duplo('A vencer (meses seguintes)',
                      _num(t['receitasFuturas']), _num(t['despesasFuturas'])),
                ];
                return Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [for (final w in itens) SizedBox(width: largura, child: w)],
                );
              }),
              const SizedBox(height: 10),
              Text(
                'Realizado = pago e com data até hoje. Transferências entre contas e '
                'depósitos em objetivos não entram nas somas'
                '${_int(t['transferencias']) > 0 ? ' (${_inteiro.format(_int(t['transferencias']))} transferências)' : ''}.',
                style: TextStyle(fontSize: 11.5, color: context.appTextSecondary),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _grade(List<_Modulo> modulos, int totalUsuarios) {
    return LayoutBuilder(
      builder: (context, c) {
        final colunas = c.maxWidth >= 1100
            ? 4
            : (c.maxWidth >= 800 ? 3 : (c.maxWidth >= 520 ? 2 : 1));
        final largura = (c.maxWidth - (colunas - 1) * 10) / colunas;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final m in modulos)
              SizedBox(width: largura, child: _cardModulo(m, totalUsuarios)),
          ],
        );
      },
    );
  }

  Widget _cardModulo(_Modulo m, int totalUsuarios) {
    final v = _visual(m.id);
    final cor = v.cor;
    final fracao =
        totalUsuarios > 0 ? (m.usuarios / totalUsuarios).clamp(0.0, 1.0) : 0.0;
    Widget chip(String t) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: cor.withValues(alpha: context.isDarkMode ? 0.22 : 0.10),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(t,
              style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: context.isDarkMode ? context.appTextPrimary : cor)),
        );
    return Material(
      color: AdminUi.cardOf(context),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: m.usuarios == 0 ? null : () => _abrir(m),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: cor.withValues(alpha: 0.30)),
            gradient: LinearGradient(
              colors: [cor.withValues(alpha: 0.08), AdminUi.cardOf(context)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                          colors: [cor, Color.lerp(cor, Colors.black, 0.25)!]),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Icon(v.icone, color: Colors.white, size: 19),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(m.titulo,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                                color: context.appTextPrimary)),
                        Text(m.descricao,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 11, color: context.appTextSecondary)),
                      ],
                    ),
                  ),
                  if (m.usuarios > 0) Icon(Icons.chevron_right_rounded, color: cor),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(_inteiro.format(m.usuarios),
                      style: TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w800,
                          color: cor,
                          height: 1)),
                  const SizedBox(width: 6),
                  Text(m.usuarios == 1 ? tr('usuário') : tr('usuários'),
                      style: TextStyle(fontSize: 12.5, color: context.appTextSecondary)),
                  const Spacer(),
                  Flexible(
                    child: Text(tr('{0}% das contas', [(fracao * 100).round()]),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, color: context.appTextMuted)),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: fracao,
                  minHeight: 5,
                  color: cor,
                  backgroundColor: cor.withValues(alpha: 0.12),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  chip('${m.ativos30} ativos 30 d'),
                  chip('${_inteiro.format(m.registros)} registros'),
                  if (m.registros30 > 0) chip('${_inteiro.format(m.registros30)} em 30 d'),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _nota(Map<String, dynamic> d) {
    final ign = _int(_map(d['financeiroTotais'])['ignorados']);
    return Text(
      'Conta como usuário do módulo quem tem pelo menos um registro nele. '
      '«Ativos 30 d» = criou ou alterou algo nos últimos 30 dias. Escalas não '
      'inclui os compromissos espelhados da Agenda; Cursos conta quem assistiu. '
      'No Financeiro, «realizado» = pago e com data até hoje; atrasado e a vencer '
      'ficam em blocos separados.'
      '${ign > 0 ? ' $ign lançamento(s) com valor fora da realidade (teste/digitação) ficaram fora das somas.' : ''}'
      '${d['parcial'] == true ? ' ⚠ Leitura parcial: alguma coleção passou do teto de leitura.' : ''}',
      style: TextStyle(fontSize: 12, height: 1.4, color: context.appTextSecondary),
    );
  }
}

/// Uma linha da grid: usuário + uso dele no módulo.
class _Linha {
  _Linha(this.uid, this.pessoa, this.uso);
  final String uid;
  final _Pessoa? pessoa;
  final _Uso uso;

  String get nome => pessoa?.nome ?? '';
  String get email => pessoa?.email ?? '';
  String get rotulo => nome.isNotEmpty ? nome : (email.isNotEmpty ? email : uid);

  int? diasSemUso(DateTime agora) =>
      uso.ultima == null ? null : agora.difference(uso.ultima!).inDays;
}

/// Informação do usuário no módulo: vira tag no card e coluna no CSV.
class _Coluna {
  const _Coluna(this.titulo, this.texto, {this.cor, this.mostrar});
  final String titulo;
  final String Function(_Linha) texto;
  final Color Function(_Linha)? cor;
  final bool Function(_Linha)? mostrar;
}

const _atividades = <String, (String, Color)>{
  'a7': ('Usou em 7 d', _verde),
  'a30': ('Usou em 30 d', _ambar),
  'parado': ('Parado há 30+ d', _vermelho),
};

const _faixas = <String, (String, int, int)>{
  'f1': ('1–5 registros', 1, 5),
  'f6': ('6–50 registros', 6, 50),
  'f50': ('50+ registros', 51, 1 << 30),
};

/// Lista em tela cheia dos usuários de um módulo — busca, filtros em chips,
/// ordenação, copiar CSV; tocar abre o 360°.
class _GridModuloPage extends StatefulWidget {
  const _GridModuloPage({
    required this.modulo,
    required this.pessoas,
    this.visaoFinanceira = false,
  });

  final _Modulo modulo;
  final Map<String, _Pessoa> pessoas;
  final bool visaoFinanceira;

  @override
  State<_GridModuloPage> createState() => _GridModuloPageState();
}

class _GridModuloPageState extends State<_GridModuloPage> {
  final _busca = TextEditingController();
  final _scroll = ScrollController();
  late final List<_Coluna> _colunas = _montarColunas();
  late final List<_Linha> _todas = [
    for (final e in widget.modulo.porUid.entries)
      _Linha(e.key, widget.pessoas[e.key], e.value),
  ];

  final Set<String> _atv = {};
  final Set<String> _faixa = {};
  String? _saldo; // 'pos' | 'neg'
  bool _comAtraso = false;
  bool _aVencer = false;
  late String _ordem = widget.visaoFinanceira ? 'despesa' : 'registros';
  bool _mostrarFiltros = true;

  bool get _financeiro => widget.modulo.id == 'financeiro';
  Color get _cor => _visual(widget.modulo.id).cor;

  @override
  void dispose() {
    _busca.dispose();
    _scroll.dispose();
    super.dispose();
  }

  List<_Coluna> _montarColunas() {
    String data(DateTime? d) => d == null ? '—' : _df.format(d);
    Color sinal(double v) => v >= 0 ? _verde : _vermelho;
    final base = <_Coluna>[
      _Coluna('Nome', (l) => l.rotulo),
      _Coluna('E-mail', (l) => l.email),
      _Coluna('Registros', (l) => _inteiro.format(l.uso.qtd)),
      _Coluna('Últimos 30 d', (l) => _inteiro.format(l.uso.ultimos30)),
      _Coluna('Último uso', (l) => data(l.uso.ultima)),
    ];
    if (_financeiro) {
      base.addAll([
        _Coluna('Recebido até hoje', (l) => _moeda.format(l.uso.receitas), cor: (_) => _verde),
        _Coluna('Pago até hoje', (l) => _moeda.format(l.uso.despesas), cor: (_) => _vermelho),
        _Coluna('Saldo realizado', (l) => _moeda.format(l.uso.saldo), cor: (l) => sinal(l.uso.saldo)),
        _Coluna('Mês +', (l) => _moeda.format(l.uso.receitasMes), cor: (_) => _verde),
        _Coluna('Mês −', (l) => _moeda.format(l.uso.despesasMes), cor: (_) => _vermelho),
        _Coluna('Atrasado a receber', (l) => _moeda.format(l.uso.receitasPendentes),
            cor: (_) => _ambar, mostrar: (l) => l.uso.receitasPendentes != 0),
        _Coluna('Atrasado a pagar', (l) => _moeda.format(l.uso.despesasPendentes),
            cor: (_) => _vermelho, mostrar: (l) => l.uso.despesasPendentes != 0),
        _Coluna('A vencer +', (l) => _moeda.format(l.uso.receitasFuturas),
            cor: (_) => _roxo, mostrar: (l) => l.uso.receitasFuturas != 0),
        _Coluna('A vencer −', (l) => _moeda.format(l.uso.despesasFuturas),
            cor: (_) => _roxo, mostrar: (l) => l.uso.despesasFuturas != 0),
        _Coluna('Transferências', (l) => '${l.uso.transferencias}',
            cor: (_) => _cinza, mostrar: (l) => l.uso.transferencias != 0),
        _Coluna('Depósitos em objetivos', (l) => '${l.uso.reservasMeta}',
            cor: (_) => _cinza, mostrar: (l) => l.uso.reservasMeta != 0),
        _Coluna('Qtd receitas', (l) => '${l.uso.qtdReceitas}', cor: (_) => _cinza),
        _Coluna('Qtd despesas', (l) => '${l.uso.qtdDespesas}', cor: (_) => _cinza),
        _Coluna('Fora da soma', (l) => l.uso.ignorados == 0 ? '' : '${l.uso.ignorados}',
            cor: (_) => _ambar),
      ]);
    }
    return base;
  }

  bool _atividadeOk(_Linha l, String k, DateTime agora) {
    final dias = l.diasSemUso(agora);
    return switch (k) {
      'a7' => dias != null && dias < 7,
      'a30' => l.uso.ultimos30 > 0 || (dias != null && dias < 30),
      _ => l.uso.ultimos30 == 0 && (dias == null || dias >= 30),
    };
  }

  int get _qtdFiltros =>
      _atv.length +
      _faixa.length +
      (_saldo == null ? 0 : 1) +
      (_comAtraso ? 1 : 0) +
      (_aVencer ? 1 : 0);

  void _limparFiltros() {
    _atv.clear();
    _faixa.clear();
    _saldo = null;
    _comAtraso = false;
    _aVencer = false;
  }

  List<_Linha> _filtrar(DateTime agora) {
    final q = _busca.text.trim().toLowerCase();
    final l = _todas.where((x) {
      if (_atv.isNotEmpty && !_atv.any((k) => _atividadeOk(x, k, agora))) return false;
      if (_faixa.isNotEmpty &&
          !_faixa.any((k) {
            final f = _faixas[k]!;
            return x.uso.qtd >= f.$2 && x.uso.qtd <= f.$3;
          })) {
        return false;
      }
      if (_financeiro) {
        if (_saldo == 'pos' && x.uso.saldo < 0) return false;
        if (_saldo == 'neg' && x.uso.saldo >= 0) return false;
        if (_comAtraso && x.uso.receitasPendentes == 0 && x.uso.despesasPendentes == 0) {
          return false;
        }
        if (_aVencer && x.uso.receitasFuturas == 0 && x.uso.despesasFuturas == 0) {
          return false;
        }
      }
      if (q.isNotEmpty && !'${x.nome} ${x.email} ${x.uid}'.toLowerCase().contains(q)) {
        return false;
      }
      return true;
    }).toList();
    int porNome(_Linha a, _Linha b) => a.rotulo.toLowerCase().compareTo(b.rotulo.toLowerCase());
    int ms(_Linha x) => x.uso.ultima?.millisecondsSinceEpoch ?? 0;
    l.sort((a, b) {
      final r = switch (_ordem) {
        'nome' => porNome(a, b),
        'ativos30' => b.uso.ultimos30.compareTo(a.uso.ultimos30),
        'recente' => ms(b).compareTo(ms(a)),
        'receita' => b.uso.receitas.compareTo(a.uso.receitas),
        'despesa' => b.uso.despesas.compareTo(a.uso.despesas),
        'atraso' => b.uso.despesasPendentes.compareTo(a.uso.despesasPendentes),
        'vencer' => b.uso.despesasFuturas.compareTo(a.uso.despesasFuturas),
        'saldo' => b.uso.saldo.compareTo(a.uso.saldo),
        _ => b.uso.qtd.compareTo(a.uso.qtd),
      };
      return r != 0 ? r : porNome(a, b);
    });
    return l;
  }

  Map<String, String> get _ordens => {
        'registros': 'Mais registros',
        'ativos30': 'Mais ativos 30 d',
        'recente': 'Uso mais recente',
        'nome': 'Nome A–Z',
        if (_financeiro) ...{
          'receita': 'Maior receita',
          'despesa': 'Maior despesa',
          'saldo': 'Maior saldo',
          'atraso': 'Mais atrasado',
          'vencer': 'Mais a vencer',
        },
      };

  Future<void> _copiar(List<_Linha> linhas) async {
    final b = StringBuffer('${_colunas.map((c) => c.titulo).join(';')}\n');
    for (final l in linhas) {
      b.writeln(_colunas.map((c) => c.texto(l)).join(';'));
    }
    await Clipboard.setData(ClipboardData(text: b.toString()));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(tr('{0} linha(s) copiadas — cole no Excel/Planilhas.', [linhas.length])),
    ));
  }

  Color _texto(Color c) => context.isDarkMode ? Color.lerp(c, Colors.white, 0.35)! : c;

  Widget _tag(String t, Color c, {IconData? icone}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: c.withValues(alpha: context.isDarkMode ? 0.22 : 0.11),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icone != null) ...[
              Icon(icone, size: 12, color: _texto(c)),
              const SizedBox(width: 4),
            ],
            Flexible(
              child: Text(t,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: _texto(c))),
            ),
          ],
        ),
      );

  Widget _chip(String rotulo, bool sel, Color cor, VoidCallback onTap) => FilterChip(
        selected: sel,
        showCheckmark: false,
        visualDensity: VisualDensity.compact,
        label: Text(rotulo),
        labelStyle: TextStyle(
            fontSize: 12, fontWeight: FontWeight.w700, color: sel ? Colors.white : _texto(cor)),
        selectedColor: cor,
        backgroundColor: cor.withValues(alpha: context.isDarkMode ? 0.18 : 0.08),
        side: BorderSide(color: cor.withValues(alpha: 0.40)),
        onSelected: (_) => setState(onTap),
      );

  Widget _grupo(String titulo, List<Widget> chips) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(titulo,
                style: TextStyle(
                    fontSize: 11.5, fontWeight: FontWeight.w800, color: context.appTextSecondary)),
            const SizedBox(height: 4),
            Wrap(spacing: 6, runSpacing: 6, children: chips),
          ],
        ),
      );

  void _alternar(Set<String> s, String k) => s.contains(k) ? s.remove(k) : s.add(k);

  Widget _ordenacao() {
    final ordens = _ordens;
    final atual = ordens.containsKey(_ordem) ? _ordem : 'registros';
    return DropdownButton<String>(
      value: atual,
      isExpanded: true,
      isDense: true,
      underline: const SizedBox.shrink(),
      icon: Icon(Icons.sort_rounded, color: _cor),
      items: [
        for (final e in ordens.entries)
          DropdownMenuItem(
            value: e.key,
            child: Text(e.value, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
          ),
      ],
      onChanged: (v) => setState(() => _ordem = v ?? 'registros'),
    );
  }

  Widget _barraBusca() {
    final campo = TextField(
      controller: _busca,
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(
        hintText: tr('Buscar por nome, e-mail ou UID…'),
        prefixIcon: Icon(Icons.search_rounded, color: _cor),
        suffixIcon: _busca.text.isEmpty
            ? null
            : IconButton(
                tooltip: tr('Limpar busca'),
                icon: const Icon(Icons.close_rounded, size: 18),
                onPressed: () => setState(_busca.clear),
              ),
        isDense: true,
        filled: true,
        fillColor: _cor.withValues(alpha: context.isDarkMode ? 0.10 : 0.05),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: _cor.withValues(alpha: 0.30)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: _cor, width: 1.6),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
      child: LayoutBuilder(builder: (context, c) {
        if (c.maxWidth < 520) {
          return Column(children: [
            campo,
            const SizedBox(height: 4),
            Row(children: [
              Text(tr('Ordenar:'), style: TextStyle(fontSize: 12, color: context.appTextSecondary)),
              const SizedBox(width: 8),
              Expanded(child: _ordenacao()),
            ]),
          ]);
        }
        return Row(children: [
          Expanded(child: campo),
          const SizedBox(width: 10),
          SizedBox(width: 190, child: _ordenacao()),
        ]);
      }),
    );
  }

  Widget _filtros() {
    final n = _qtdFiltros;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.38),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _grupo('ATIVIDADE', [
              for (final e in _atividades.entries)
                _chip(e.value.$1, _atv.contains(e.key), e.value.$2, () => _alternar(_atv, e.key)),
            ]),
            _grupo('REGISTROS', [
              for (final e in _faixas.entries)
                _chip(e.value.$1, _faixa.contains(e.key), _azul, () => _alternar(_faixa, e.key)),
            ]),
            if (_financeiro)
              _grupo('FINANCEIRO', [
                _chip('Saldo positivo', _saldo == 'pos', _verde,
                    () => _saldo = _saldo == 'pos' ? null : 'pos'),
                _chip('Saldo negativo', _saldo == 'neg', _vermelho,
                    () => _saldo = _saldo == 'neg' ? null : 'neg'),
                _chip('Com atraso', _comAtraso, _ambar, () => _comAtraso = !_comAtraso),
                _chip('Com contas a vencer', _aVencer, _roxo, () => _aVencer = !_aVencer),
              ]),
            if (n > 0)
              TextButton.icon(
                onPressed: () => setState(_limparFiltros),
                icon: const Icon(Icons.filter_alt_off_rounded, size: 18),
                label: Text(tr('Limpar filtros ({0})', [n])),
              ),
          ],
        ),
      ),
    );
  }

  Widget _resumo(List<_Linha> linhas) {
    var registros = 0, recentes = 0;
    var rec = 0.0, desp = 0.0, atraso = 0.0;
    for (final l in linhas) {
      registros += l.uso.qtd;
      recentes += l.uso.ultimos30;
      rec += l.uso.receitas;
      desp += l.uso.despesas;
      atraso += l.uso.despesasPendentes;
    }
    final saldo = rec - desp;
    Widget bloco(String rotulo, String valor, Color c, IconData icone) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: c.withValues(alpha: context.isDarkMode ? 0.18 : 0.08),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: c.withValues(alpha: 0.30)),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icone, size: 16, color: _texto(c)),
            const SizedBox(width: 6),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(rotulo,
                      style: TextStyle(
                          fontSize: 10.5, fontWeight: FontWeight.w700, color: context.appTextSecondary)),
                  Text(valor,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: _texto(c))),
                ],
              ),
            ),
          ]),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Wrap(spacing: 8, runSpacing: 8, children: [
        bloco('Usuários', _inteiro.format(linhas.length), _cor, Icons.people_alt_rounded),
        bloco('Registros', _inteiro.format(registros), _azul, Icons.inventory_2_rounded),
        bloco('Em 30 d', _inteiro.format(recentes), _ambar, Icons.bolt_rounded),
        if (_financeiro) ...[
          bloco('Recebido até hoje', _moeda.format(rec), _verde, Icons.trending_up_rounded),
          bloco('Pago até hoje', _moeda.format(desp), _vermelho, Icons.trending_down_rounded),
          bloco('Saldo realizado', _moeda.format(saldo), saldo >= 0 ? _verde : _vermelho,
              Icons.balance_rounded),
          if (atraso > 0)
            bloco('Atrasado a pagar', _moeda.format(atraso), _ambar, Icons.warning_amber_rounded),
        ],
      ]),
    );
  }

  Widget _card(_Linha l, DateTime agora) {
    final cor = _cor;
    final dias = l.diasSemUso(agora);
    final corUso = dias == null
        ? _cinza
        : dias < 7
            ? _verde
            : dias < 30
                ? _ambar
                : _vermelho;
    final quando = dias == null
        ? 'sem data'
        : dias == 0
            ? 'hoje'
            : dias == 1
                ? 'ontem'
                : 'há $dias d';
    final inicial = l.rotulo.isEmpty ? '?' : l.rotulo[0].toUpperCase();
    return Material(
      color: AdminUi.cardOf(context),
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      elevation: context.isDarkMode ? 0 : 0.6,
      child: InkWell(
        onTap: () => openAdminUser360Preview(context,
            uid: l.uid, displayName: l.nome, email: l.email),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
          decoration: BoxDecoration(border: Border(left: BorderSide(color: cor, width: 4))),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                CircleAvatar(
                  radius: 16,
                  backgroundColor: cor.withValues(alpha: context.isDarkMode ? 0.28 : 0.14),
                  child: Text(inicial,
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _texto(cor))),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(l.rotulo,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontWeight: FontWeight.w800, color: context.appTextPrimary)),
                      if (l.email.isNotEmpty && l.email != l.rotulo)
                        Text(l.email,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, color: context.appTextSecondary)),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: cor),
              ]),
              const SizedBox(height: 8),
              Wrap(spacing: 6, runSpacing: 6, children: [
                _tag('${_inteiro.format(l.uso.qtd)} registros', cor, icone: Icons.inventory_2_rounded),
                _tag('${_inteiro.format(l.uso.ultimos30)} em 30 d',
                    l.uso.ultimos30 > 0 ? _azul : _cinza,
                    icone: Icons.bolt_rounded),
                _tag(
                    l.uso.ultima == null
                        ? 'Último uso: sem data'
                        : 'Último uso ${_df.format(l.uso.ultima!)} · $quando',
                    corUso,
                    icone: Icons.schedule_rounded),
                for (final c in _colunas.skip(5))
                  if (c.texto(l).isNotEmpty && (c.mostrar?.call(l) ?? true))
                    _tag('${c.titulo} ${c.texto(l)}', c.cor?.call(l) ?? cor),
              ]),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final agora = DateTime.now();
    final linhas = _filtrar(agora);
    final titulo = widget.visaoFinanceira ? 'Receitas x despesas' : widget.modulo.titulo;
    final n = _qtdFiltros;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: tr('Retornar'),
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Text('$titulo · ${linhas.length}', maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: _mostrarFiltros ? tr('Esconder filtros') : tr('Mostrar filtros'),
            onPressed: () => setState(() => _mostrarFiltros = !_mostrarFiltros),
            icon: Badge(isLabelVisible: n > 0, label: Text('$n'), child: const Icon(Icons.tune_rounded)),
          ),
          IconButton(
            tooltip: tr('Copiar relatório (CSV)'),
            onPressed: linhas.isEmpty ? null : () => _copiar(linhas),
            icon: const Icon(Icons.copy_all_rounded),
          ),
        ],
      ),
      floatingActionButton: ArrastaEVolta(
        child: FloatingActionButton.small(
          tooltip: tr('Subir ao topo'),
          backgroundColor: _verde,
          foregroundColor: Colors.white,
          onPressed: () {
            if (_scroll.hasClients) {
              _scroll.animateTo(0, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
            }
          },
          child: const Icon(Icons.keyboard_arrow_up_rounded),
        ),
      ),
      body: Column(children: [
        _barraBusca(),
        if (_mostrarFiltros) _filtros(),
        _resumo(linhas),
        const Divider(height: 1),
        Expanded(
          child: linhas.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.search_off_rounded, size: 40, color: context.appTextMuted),
                      const SizedBox(height: 8),
                      Text(_todas.isEmpty ? tr('Ninguém nesta lista.') : tr('Ninguém com esses filtros.'),
                          style: TextStyle(color: context.appTextSecondary)),
                      if (n > 0 || _busca.text.isNotEmpty)
                        TextButton.icon(
                          onPressed: () => setState(() {
                            _limparFiltros();
                            _busca.clear();
                          }),
                          icon: const Icon(Icons.filter_alt_off_rounded, size: 18),
                          label: Text(tr('Limpar filtros e busca')),
                        ),
                    ]),
                  ),
                )
              : Scrollbar(
                  controller: _scroll,
                  child: ListView.separated(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 80),
                    itemCount: linhas.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, i) => _card(linhas[i], agora),
                  ),
                ),
        ),
      ]),
    );
  }
}
