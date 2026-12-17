// Relatório de usuários PAGANTES — porte do Controle Total (14/11/2026).
// No CT é `part of` da «Previsão & planos»; aqui é uma biblioteca própria com
// os mesmos utilitários, ligada à «Previsão & planos» do WisdomApp.
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../theme/theme_context.dart';
import '../../widgets/acoes_card.dart';
import '../admin_usuarios_inteligencia_tab.dart' show openAdminUser360Preview;
import 'package:controle_total_premium/l10n/traducoes.dart';

// ── Utilitários (os mesmos da «Previsão & planos» do Controle Total) ────────
final _moeda = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
final _data = DateFormat('dd/MM/yyyy');
final _dataCurta = DateFormat('dd/MM');
const _dia = Duration(days: 1);
const _meses = [
  'jan',
  'fev',
  'mar',
  'abr',
  'mai',
  'jun',
  'jul',
  'ago',
  'set',
  'out',
  'nov',
  'dez'
];

const _verde = Color(0xFF16A34A);
const _azul = Color(0xFF2563EB);
const _vermelho = Color(0xFFDC2626);
const _ambar = Color(0xFFD97706);
const _roxo = Color(0xFF7C3AED);
const _cinza = Color(0xFF64748B);
const _teal = Color(0xFF0D9488);

double _d(Object? v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
int _i(Object? v) => _d(v).toInt();
String _dt(Object? v) {
  final n = _i(v);
  return n > 0 ? _data.format(DateTime.fromMillisecondsSinceEpoch(n)) : '—';
}

String _r(Object? v) => _d(v) == 0 ? '—' : _moeda.format(_d(v));
String _mesAno(DateTime d) =>
    '${_meses[d.month - 1]}/${'${d.year}'.substring(2)}';



/// Mesmos rótulos do servidor (ROTULO_PLANO) + os grupos sem pagamento.
const _rotuloPlano = <String, String>{
  'premium_mensal': 'Premium mensal',
  'premium_anual': 'Premium anual',
  'finance_pro_mensal': 'Finance Pro mensal',
  'finance_pro_anual': 'Finance Pro anual',
  'finance_pro_extra': 'Finance Pro — banco extra',
  'consultas': 'Consultas (recargas)',
  'veiculos': 'Relatórios de veículo',
  'outros': 'Outros',
  'convenio': 'Convênio',
  'sem_pagamento': 'Sem pagamento',
};

const _corPlano = <String, Color>{
  'premium_mensal': Color(0xFF16A34A),
  'premium_anual': Color(0xFF0D9488),
  'finance_pro_mensal': Color(0xFF7C3AED),
  'finance_pro_anual': Color(0xFF9333EA),
  'finance_pro_extra': Color(0xFFC026D3),
  'consultas': Color(0xFF2563EB),
  'veiculos': Color(0xFF0EA5E9),
  'outros': Color(0xFF64748B),
  'convenio': Color(0xFF6D28D9),
  'sem_pagamento': Color(0xFF94A3B8),
};

/// Chave do plano para filtro/gráfico: plano pago, convênio ou sem pagamento.
String _chavePlano(Map<String, dynamic> l) {
  final p = '${l['plano'] ?? ''}';
  if (p.isNotEmpty) return p;
  if ('${l['convenio'] ?? ''}'.isNotEmpty) return 'convenio';
  return 'sem_pagamento';
}

/// Texto do plano como a grid antiga mostrava (inclui o plano da conta).
String _textoPlano(Map<String, dynamic> l) {
  final p = '${l['plano'] ?? ''}';
  if (p.isNotEmpty) return _rotuloPlano[p] ?? p.replaceAll('_', ' ');
  final c = '${l['convenio'] ?? ''}';
  if (c.isNotEmpty) return 'Convênio $c';
  final pc = '${l['planoConta'] ?? ''}';
  return pc.isEmpty ? '—' : 'Conta: $pc';
}

Color _corDoPlano(String k) =>
    _corPlano[k] ?? (k.startsWith('finance') ? _roxo : _cinza);

/// Cor do vencimento: vencido vermelho, ≤ 7 dias âmbar, depois azul.
Color _corVence(Map<String, dynamic> l, int agora) {
  final v = _i(l['vence']);
  if (v <= 0) return _cinza;
  if (v < agora) return _vermelho;
  if (v <= agora + 7 * _dia.inMilliseconds) return _ambar;
  return _azul;
}

String _textoVence(Map<String, dynamic> l, int agora) {
  final v = _i(l['vence']);
  if (v <= 0) return 'Sem vencimento';
  final dias = ((v - agora) / _dia.inMilliseconds);
  if (v < agora) {
    final n = (-dias).ceil();
    return 'Venceu ${_dt(v)} (há $n dia${n == 1 ? '' : 's'})';
  }
  final n = dias.floor();
  return n == 0
      ? 'Vence ${_dt(v)} (hoje)'
      : 'Vence ${_dt(v)} (em $n dia${n == 1 ? '' : 's'})';
}

Widget _tag(String t, Color c, {IconData? icone}) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: c.withValues(alpha: 0.25)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icone != null) ...[
          Icon(icone, size: 12, color: c),
          const SizedBox(width: 4)
        ],
        Flexible(
          child: Text(t,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 11, fontWeight: FontWeight.w700, color: c)),
        ),
      ]),
    );

Color _superficie(BuildContext context) =>
    context.isDarkMode ? context.appDarkModuleSurface : context.appSurface;

Color _escurecer(Color c, double t) => Color.lerp(c, Colors.black, t)!;

/// Avatar do ícone em degradê — mesmo padrão dos gráficos modernos do app.
Widget _iconeGrade(IconData icone, Color cor, {double tamanho = 34}) =>
    Container(
      width: tamanho,
      height: tamanho,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [cor, _escurecer(cor, 0.2)],
        ),
        borderRadius: BorderRadius.circular(tamanho * 0.32),
        boxShadow: [
          BoxShadow(
              color: cor.withValues(alpha: 0.38),
              blurRadius: 8,
              offset: const Offset(0, 3)),
        ],
      ),
      child: Icon(icone, color: Colors.white, size: tamanho * 0.52),
    );


// ════════════════════════════════════════════════════════════════════════════
// Relatório de usuários PAGANTES (Novos · Ativos · Vencidos · Previsão)
//
// Mesma fonte da «Previsão & planos» (callable `ctAdminPrevisaoReceita`):
// a classe de cada usuário (pagante_ativo / pagante_vencido / cortesia / free
// / convênio / equipe) é decidida no servidor pelo pagamento de licença
// aprovado no Mercado Pago — cortesia, free, teste e convênio nunca entram.
// Valor = o que o usuário PAGOU de fato no último pagamento de licença; ciclo
// = os dias que esse pagamento comprou (mensal 30 / anual 365 ou licenseDays).
// ════════════════════════════════════════════════════════════════════════════

/// Ações de editar/excluir que o painel admin já tem (nome, vencimento, plano,
/// exclusão total). Cada uma devolve o novo valor (ou `null` se cancelou) para
/// o relatório atualizar a linha sem baixar tudo de novo.
class AdminPagantesAcoes {
  const AdminPagantesAcoes({
    required this.editarNome,
    required this.editarVencimento,
    required this.editarPlano,
    required this.excluir,
    this.podeEditarPlano = true,
    this.podeMudarVencimento = true,
    this.podeExcluir = false,
  });

  final Future<String?> Function(
      BuildContext context, String uid, String nome, String email) editarNome;
  final Future<DateTime?> Function(BuildContext context, String uid,
      String nome, String email, DateTime? atual) editarVencimento;
  final Future<String?> Function(
      BuildContext context, String uid, String nome, String email) editarPlano;

  /// Exclusão total (só master); `true` quando o usuário foi apagado.
  final Future<bool> Function(
      BuildContext context, String uid, String nome, String email) excluir;

  final bool podeEditarPlano;
  final bool podeMudarVencimento;
  final bool podeExcluir;
}

enum PeriodoPagantes { mesAtual, mesAnterior, dias30, dias90, ano }

const _rotuloPeriodo = <PeriodoPagantes, String>{
  PeriodoPagantes.mesAtual: 'Mês atual',
  PeriodoPagantes.mesAnterior: 'Mês anterior',
  PeriodoPagantes.dias30: '30 dias',
  PeriodoPagantes.dias90: '90 dias',
  PeriodoPagantes.ano: 'Ano',
};

/// Janela do período: [histIni, histFim) para o que JÁ aconteceu (novos,
/// vencidos, recebido) e [prevIni, prevFim) para a previsão (sempre de hoje
/// em diante — mês anterior não tem previsão).
class _Janela {
  const _Janela(this.histIni, this.histFim, this.prevIni, this.prevFim,
      this.descHist, this.descPrev);
  final int histIni, histFim, prevIni, prevFim;
  final String descHist, descPrev;
  bool get temPrevisao => prevFim > prevIni;

  static _Janela de(PeriodoPagantes p, DateTime agora) {
    final n = agora.millisecondsSinceEpoch;
    final ate = n + 1;
    String dm(int v) =>
        _dataCurta.format(DateTime.fromMillisecondsSinceEpoch(v));
    String dmFim(int v) => dm(v - 1);
    switch (p) {
      case PeriodoPagantes.mesAtual:
        final ini = DateTime(agora.year, agora.month).millisecondsSinceEpoch;
        final fim =
            DateTime(agora.year, agora.month + 1).millisecondsSinceEpoch;
        return _Janela(ini, ate, n, fim, 'de ${dm(ini)} até hoje',
            'de hoje até ${dmFim(fim)}');
      case PeriodoPagantes.mesAnterior:
        final ini =
            DateTime(agora.year, agora.month - 1).millisecondsSinceEpoch;
        final fim = DateTime(agora.year, agora.month).millisecondsSinceEpoch;
        return _Janela(ini, fim, n, n,
            'em ${_mesAno(DateTime(agora.year, agora.month - 1))}', '');
      case PeriodoPagantes.dias30:
      case PeriodoPagantes.dias90:
        final d = p == PeriodoPagantes.dias30 ? 30 : 90;
        final ms = d * _dia.inMilliseconds;
        return _Janela(n - ms, ate, n, n + ms, 'nos últimos $d dias',
            'nos próximos $d dias (até ${dmFim(n + ms)})');
      case PeriodoPagantes.ano:
        final ini = DateTime(agora.year).millisecondsSinceEpoch;
        final fim = DateTime(agora.year + 1).millisecondsSinceEpoch;
        return _Janela(ini, ate, n, fim, 'em ${agora.year} até hoje',
            'de hoje até 31/12/${agora.year}');
    }
  }
}

bool _ehPagante(Map<String, dynamic> l) =>
    l['classe'] == 'pagante_ativo' || l['classe'] == 'pagante_vencido';

/// Dias que o último pagamento comprou (servidor novo manda `cicloDias`;
/// no antigo sai de valor ÷ valor mensal, e por fim do nome do plano).
int _cicloDias(Map<String, dynamic> l) {
  final c = _i(l['cicloDias']);
  if (c > 0) return c;
  final v = _d(l['ultimoValor']), m = _d(l['mensalEquivalente']);
  if (v > 0 && m > 0) {
    final x = (v * 30 / m).round();
    if (x > 0) return x;
  }
  return '${l['plano'] ?? ''}'.endsWith('anual') ? 365 : 30;
}

String _textoCiclo(Map<String, dynamic> l) {
  final c = _cicloDias(l);
  if (c >= 360) return '/ano';
  if (c >= 28 && c <= 31) return '/mês';
  return '/$c dias';
}

/// Datas das cobranças previstas de um pagante ATIVO dentro de [ini, fim):
/// o vencimento atual e, se o período for maior que o ciclo, as renovações
/// seguintes (mensal em 90 dias = 3 cobranças). Valor = último pago.
List<int> _cobrancas(Map<String, dynamic> l, int ini, int fim) {
  final out = <int>[];
  if (l['classe'] != 'pagante_ativo' || fim <= ini) return out;
  if (_d(l['ultimoValor']) <= 0) return out;
  var t = _i(l['vence']);
  if (t <= 0) return out;
  final passo = _cicloDias(l) * _dia.inMilliseconds;
  for (var k = 0; t < fim && k < 400; k++, t += passo) {
    if (t >= ini) out.add(t);
  }
  return out;
}

/// Pagamentos de licença (data, valor). Servidor antigo: só o último.
List<(int, double)> _pagamentosLic(Map<String, dynamic> l) {
  final h = l['pagamentosLic'];
  if (h is List) {
    return [
      for (final p in h.whereType<Map>()) (_i(p['q']), _d(p['v'])),
    ];
  }
  final u = _i(l['ultimoPagamento']);
  return u > 0 ? [(u, _d(l['ultimoValor']))] : const [];
}

/// Quando virou pagante (1º pagamento de licença).
int _primeiroPagamento(Map<String, dynamic> l) {
  final p = _i(l['primeiroPagamento']);
  if (p > 0) return p;
  final h = l['pagamentosLic'];
  if (h is List && h.isNotEmpty) {
    return _pagamentosLic(l).map((e) => e.$1).reduce(math.min);
  }
  // Servidor antigo: só dá para afirmar quando houve um único pagamento.
  return _i(l['pagamentos']) <= 1 ? _i(l['ultimoPagamento']) : 0;
}

class _ResumoPagantes {
  _ResumoPagantes({
    required this.novos,
    required this.ativos,
    required this.vencidosPeriodo,
    required this.vencidosTodos,
    required this.previsao,
    required this.recebidos,
    required this.valorPrevisao,
    required this.cobrancas,
    required this.recebidoPeriodo,
    required this.recebidoMes,
    required this.mrr,
    required this.historicoCompleto,
  });

  final List<Map<String, dynamic>> novos;
  final List<Map<String, dynamic>> ativos;
  final List<Map<String, dynamic>> vencidosPeriodo;
  final List<Map<String, dynamic>> vencidosTodos;
  final List<Map<String, dynamic>> previsao;

  /// Pagantes com pagamento de licença dentro do período (histórico).
  final List<Map<String, dynamic>> recebidos;
  final double valorPrevisao;
  final int cobrancas;
  final double recebidoPeriodo;
  final double recebidoMes;
  final double mrr;

  /// `false` = servidor ainda sem o histórico de pagamentos (valores aprox.).
  final bool historicoCompleto;

  List<Map<String, dynamic>> grupo(String g, {bool vencidosTodos = false}) =>
      switch (g) {
        'novos' => novos,
        'ativos' => ativos,
        'vencidos' => vencidosTodos ? this.vencidosTodos : vencidosPeriodo,
        'recebidos' => recebidos,
        _ => previsao,
      };

  static _ResumoPagantes calcular(List<Map<String, dynamic>> us, _Janela j,
      Map<String, dynamic> resumoServidor, DateTime agora) {
    final completo = us.any((l) => l.containsKey('pagamentosLic'));
    final pagantes = us.where(_ehPagante).toList(growable: false);
    final mes = _Janela.de(PeriodoPagantes.mesAtual, agora);

    final novos = <Map<String, dynamic>>[];
    final ativos = <Map<String, dynamic>>[];
    final vencP = <Map<String, dynamic>>[];
    final vencT = <Map<String, dynamic>>[];
    final prev = <Map<String, dynamic>>[];
    final receb = <Map<String, dynamic>>[];
    var valorPrev = 0.0, cobr = 0, recP = 0.0, recM = 0.0, mrr = 0.0;
    for (final l in pagantes) {
      final p1 = _primeiroPagamento(l);
      if (p1 >= j.histIni && p1 < j.histFim) novos.add(l);
      final vence = _i(l['vence']);
      if (l['classe'] == 'pagante_ativo') {
        ativos.add(l);
        mrr += _d(l['mensalEquivalente']);
        final c = _cobrancas(l, j.prevIni, j.prevFim);
        if (c.isNotEmpty) {
          prev.add(l);
          cobr += c.length;
          valorPrev += c.length * _d(l['ultimoValor']);
        }
      } else {
        vencT.add(l);
        if (vence >= j.histIni && vence < j.histFim) vencP.add(l);
      }
      var pagouNoPeriodo = false;
      for (final pg in _pagamentosLic(l)) {
        if (pg.$1 >= j.histIni && pg.$1 < j.histFim) {
          recP += pg.$2;
          pagouNoPeriodo = true;
        }
        if (pg.$1 >= mes.histIni && pg.$1 < mes.histFim) recM += pg.$2;
      }
      if (pagouNoPeriodo) receb.add(l);
    }
    // Servidor antigo: o recebido do mês vem pronto do resumo.
    if (!completo) recM = _d(resumoServidor['pagoMesLicenca']);

    int nomeCmp(Map<String, dynamic> a, Map<String, dynamic> b) =>
        '${a['nome']}${a['email']}'
            .toLowerCase()
            .compareTo('${b['nome']}${b['email']}'.toLowerCase());
    novos
        .sort((a, b) => _primeiroPagamento(b).compareTo(_primeiroPagamento(a)));
    ativos.sort((a, b) {
      final c = _i(a['vence']).compareTo(_i(b['vence']));
      return c != 0 ? c : nomeCmp(a, b);
    });
    vencP.sort((a, b) => _i(b['vence']).compareTo(_i(a['vence'])));
    vencT.sort((a, b) => _i(b['vence']).compareTo(_i(a['vence'])));
    prev.sort((a, b) => _i(a['vence']).compareTo(_i(b['vence'])));
    receb.sort(
        (a, b) => _i(b['ultimoPagamento']).compareTo(_i(a['ultimoPagamento'])));
    return _ResumoPagantes(
      novos: novos,
      ativos: ativos,
      vencidosPeriodo: vencP,
      vencidosTodos: vencT,
      previsao: prev,
      recebidos: receb,
      valorPrevisao: valorPrev,
      cobrancas: cobr,
      recebidoPeriodo: recP,
      recebidoMes: recM,
      mrr: mrr,
      historicoCompleto: completo,
    );
  }
}

const _corGrupo = <String, Color>{
  'novos': _teal,
  'ativos': _verde,
  'vencidos': _vermelho,
  'previsao': _azul,
  'recebidos': _azul,
};

const _iconeGrupo = <String, IconData>{
  'novos': Icons.person_add_alt_1_rounded,
  'ativos': Icons.verified_rounded,
  'vencidos': Icons.event_busy_rounded,
  'previsao': Icons.trending_up_rounded,
  'recebidos': Icons.payments_rounded,
};

// ── Bloco do topo (período + 4 cards) ──────────────────────────────────────

class AdminPagantesRelatorio extends StatefulWidget {
  const AdminPagantesRelatorio({
    super.key,
    required this.usuarios,
    required this.resumo,
    required this.onPatch,
    this.acoes,
  });

  /// Linhas do `ctAdminPrevisaoReceita` (atualiza sem nova leitura ao editar).
  final ValueListenable<List<Map<String, dynamic>>> usuarios;
  final Map<String, dynamic> resumo;

  /// Patch local de uma linha (`null` = usuário excluído).
  final void Function(String uid, Map<String, dynamic>? patch) onPatch;
  final AdminPagantesAcoes? acoes;

  @override
  State<AdminPagantesRelatorio> createState() => _AdminPagantesRelatorioState();
}

class _AdminPagantesRelatorioState extends State<AdminPagantesRelatorio> {
  PeriodoPagantes _periodo = PeriodoPagantes.mesAtual;

  // Memo: só recalcula quando muda a lista ou o período.
  List<Map<String, dynamic>>? _memoLista;
  PeriodoPagantes? _memoPeriodo;
  _ResumoPagantes? _memo;

  _ResumoPagantes _calc(List<Map<String, dynamic>> us) {
    if (_memo != null &&
        identical(_memoLista, us) &&
        _memoPeriodo == _periodo) {
      return _memo!;
    }
    final agora = DateTime.now();
    _memoLista = us;
    _memoPeriodo = _periodo;
    return _memo = _ResumoPagantes.calcular(
        us, _Janela.de(_periodo, agora), widget.resumo, agora);
  }

  void _abrir(String grupo, String titulo) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => _PagantesPreviaPage(
        titulo: titulo,
        grupo: grupo,
        periodo: _periodo,
        usuarios: widget.usuarios,
        resumoServidor: widget.resumo,
        onPatch: widget.onPatch,
        acoes: widget.acoes,
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<Map<String, dynamic>>>(
      valueListenable: widget.usuarios,
      builder: (context, us, _) {
        final r = _calc(us);
        final j = _Janela.de(_periodo, DateTime.now());
        final rotulo = _rotuloPeriodo[_periodo]!;
        final cards = <Widget>[
          _cardRel(
            'Novos pagantes',
            '${r.novos.length}',
            '1º pagamento ${j.descHist}'
                '${r.historicoCompleto ? '' : ' (aprox.)'}',
            'novos',
            () => _abrir('novos', 'Novos pagantes · $rotulo'),
          ),
          _cardRel(
            'Ativos',
            '${r.ativos.length}',
            'Plano pago vigente hoje · ${_moeda.format(r.mrr)}/mês',
            'ativos',
            () => _abrir('ativos', 'Pagantes ativos'),
          ),
          _cardRel(
            'Vencidos',
            '${r.vencidosPeriodo.length}',
            'Venceram ${j.descHist} sem renovar · ${r.vencidosTodos.length} no total',
            'vencidos',
            () => _abrir('vencidos', 'Vencidos · $rotulo'),
          ),
          j.temPrevisao
              ? _cardRel(
                  'Previsão de receita',
                  _moeda.format(r.valorPrevisao),
                  '${r.cobrancas} cobrança(s) de ${r.previsao.length} pagante(s) ${j.descPrev}\n'
                      'Já recebido no mês: ${_moeda.format(r.recebidoMes)}'
                      '${_periodo == PeriodoPagantes.mesAtual ? ' · mês fecha em ≈ ${_moeda.format(r.recebidoMes + r.valorPrevisao)}' : ''}',
                  'previsao',
                  () => _abrir('previsao', 'Previsão de receita · $rotulo'),
                )
              : _cardRel(
                  'Receita recebida',
                  _moeda.format(r.recebidoPeriodo),
                  'Licenças pagas ${j.descHist}'
                      '${r.historicoCompleto ? '' : ' (aprox.: só o último pagamento de cada um)'}',
                  'recebidos',
                  () => _abrir('recebidos', 'Receita recebida · $rotulo'),
                ),
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final p in PeriodoPagantes.values)
                ChoiceChip(
                  label: Text(_rotuloPeriodo[p]!),
                  selected: _periodo == p,
                  showCheckmark: false,
                  visualDensity: VisualDensity.compact,
                  labelStyle: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: _periodo == p ? Colors.white : _azul),
                  selectedColor: _azul,
                  backgroundColor: _azul.withValues(alpha: 0.08),
                  side: BorderSide(color: _azul.withValues(alpha: 0.35)),
                  onSelected: (_) => setState(() => _periodo = p),
                ),
            ]),
            const SizedBox(height: 10),
            LayoutBuilder(builder: (context, c) {
              final col = c.maxWidth >= 1000 ? 4 : (c.maxWidth >= 560 ? 2 : 1);
              final w = ((c.maxWidth - (col - 1) * 10) / col).floorToDouble();
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [for (final x in cards) SizedBox(width: w, child: x)],
              );
            }),
            if (j.temPrevisao && r.recebidoPeriodo > 0) ...[
              const SizedBox(height: 6),
              Text(
                'Recebido em licenças ${j.descHist}: ${_moeda.format(r.recebidoPeriodo)}'
                '${r.historicoCompleto ? '' : ' (aprox.)'}',
                style: TextStyle(fontSize: 12, color: context.appTextSecondary),
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _cardRel(String titulo, String valor, String sub, String grupo,
      VoidCallback abrir) {
    final cor = _corGrupo[grupo]!;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: abrir,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: _superficie(context),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: cor.withValues(alpha: 0.28)),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                cor.withValues(alpha: 0.12),
                cor.withValues(alpha: 0.02)
              ],
            ),
            boxShadow: [
              BoxShadow(
                  color: cor.withValues(alpha: 0.14),
                  blurRadius: 12,
                  offset: const Offset(0, 5)),
            ],
          ),
          child: Row(children: [
            _iconeGrade(_iconeGrupo[grupo]!, cor),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(titulo,
                      style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: context.appTextSecondary)),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(valor,
                        style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            color: cor)),
                  ),
                  Text(sub,
                      softWrap: true,
                      style: TextStyle(
                          fontSize: 11.5, color: context.appTextSecondary)),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: cor),
          ]),
        ),
      ),
    );
  }
}

// ── Prévia em tela cheia ───────────────────────────────────────────────────

class _PagantesPreviaPage extends StatefulWidget {
  const _PagantesPreviaPage({
    required this.titulo,
    required this.grupo,
    required this.periodo,
    required this.usuarios,
    required this.resumoServidor,
    required this.onPatch,
    this.acoes,
  });

  final String titulo;
  final String grupo;
  final PeriodoPagantes periodo;
  final ValueListenable<List<Map<String, dynamic>>> usuarios;
  final Map<String, dynamic> resumoServidor;
  final void Function(String uid, Map<String, dynamic>? patch) onPatch;
  final AdminPagantesAcoes? acoes;

  @override
  State<_PagantesPreviaPage> createState() => _PagantesPreviaPageState();
}

class _PagantesPreviaPageState extends State<_PagantesPreviaPage> {
  final _busca = TextEditingController();
  bool _vencidosTodos = false;

  List<Map<String, dynamic>>? _memoLista;
  String? _memoChave;
  List<Map<String, dynamic>> _memo = const [];

  @override
  void dispose() {
    _busca.dispose();
    super.dispose();
  }

  _Janela get _janela => _Janela.de(widget.periodo, DateTime.now());

  List<Map<String, dynamic>> _linhas(List<Map<String, dynamic>> us) {
    final q = _busca.text.trim().toLowerCase();
    final chave = '$q|$_vencidosTodos';
    if (identical(_memoLista, us) && _memoChave == chave) return _memo;
    final base = _ResumoPagantes.calcular(
            us, _janela, widget.resumoServidor, DateTime.now())
        .grupo(widget.grupo, vencidosTodos: _vencidosTodos);
    _memoLista = us;
    _memoChave = chave;
    return _memo = q.isEmpty
        ? base
        : base
            .where((l) => '${l['nome'] ?? ''} ${l['email'] ?? ''}'
                .toLowerCase()
                .contains(q))
            .toList(growable: false);
  }

  // ── Ações ────────────────────────────────────────────────────────────────

  String _nome(Map<String, dynamic> l) => '${l['nome'] ?? ''}'.trim();
  String _email(Map<String, dynamic> l) => '${l['email'] ?? ''}'.trim();

  void _ver(Map<String, dynamic> l) => openAdminUser360Preview(
        context,
        uid: '${l['uid']}',
        displayName: _nome(l),
        email: _email(l),
      );

  Future<void> _editar(Map<String, dynamic> l) async {
    final a = widget.acoes;
    if (a == null) return;
    final uid = '${l['uid']}';
    final escolha = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
              _nome(l).isEmpty ? _email(l) : _nome(l),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
            ),
          ),
          ListTile(
            leading:
                const Icon(Icons.badge_rounded, color: AcaoCardCores.editar),
            title: Text(tr('Editar nome')),
            onTap: () => Navigator.pop(ctx, 'nome'),
          ),
          ListTile(
            leading:
                const Icon(Icons.event_rounded, color: AcaoCardCores.editar),
            title: Text(tr('Editar vencimento')),
            subtitle: a.podeMudarVencimento ? null : Text(tr('Só master')),
            enabled: a.podeMudarVencimento,
            onTap: () => Navigator.pop(ctx, 'vencimento'),
          ),
          ListTile(
            leading: const Icon(Icons.workspace_premium_rounded,
                color: AcaoCardCores.editar),
            title: Text(tr('Editar plano')),
            subtitle: a.podeEditarPlano ? null : Text(tr('Sem permissão')),
            enabled: a.podeEditarPlano,
            onTap: () => Navigator.pop(ctx, 'plano'),
          ),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (escolha == null || !mounted) return;
    switch (escolha) {
      case 'nome':
        final n = await a.editarNome(context, uid, _nome(l), _email(l));
        if (n != null && n.isNotEmpty) widget.onPatch(uid, {'nome': n});
      case 'vencimento':
        final v = _i(l['vence']);
        final d = await a.editarVencimento(context, uid, _nome(l), _email(l),
            v > 0 ? DateTime.fromMillisecondsSinceEpoch(v) : null);
        if (d != null) {
          widget.onPatch(uid, {'vence': d.millisecondsSinceEpoch});
        }
      case 'plano':
        final p = await a.editarPlano(context, uid, _nome(l), _email(l));
        if (p != null) {
          widget.onPatch(uid, {
            'planoConta': p,
            // Virar Free apaga a validade da licença (mesma regra do painel).
            if (p == 'free') 'vence': 0,
          });
        }
    }
  }

  Future<void> _excluir(Map<String, dynamic> l) async {
    final a = widget.acoes;
    if (a == null) return;
    final uid = '${l['uid']}';
    final ok = await a.excluir(context, uid, _nome(l), _email(l));
    if (ok) widget.onPatch(uid, null);
  }

  // ── UI ───────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final cor = _corGrupo[widget.grupo] ?? _azul;
    final j = _janela;
    return Scaffold(
      appBar: AppBar(
        leadingWidth: 104,
        leading: TextButton.icon(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back_rounded),
          label: Text(tr('Voltar')),
        ),
        title: Text(widget.titulo, overflow: TextOverflow.ellipsis),
      ),
      body: ValueListenableBuilder<List<Map<String, dynamic>>>(
        valueListenable: widget.usuarios,
        builder: (context, us, _) {
          final l = _linhas(us);
          final agora = DateTime.now().millisecondsSinceEpoch;
          var total = 0.0;
          var nCobr = 0;
          if (widget.grupo == 'previsao') {
            for (final x in l) {
              final c = _cobrancas(x, j.prevIni, j.prevFim).length;
              nCobr += c;
              total += c * _d(x['ultimoValor']);
            }
          } else if (widget.grupo == 'recebidos') {
            for (final x in l) {
              for (final pg in _pagamentosLic(x)) {
                if (pg.$1 >= j.histIni && pg.$1 < j.histFim) total += pg.$2;
              }
            }
          } else {
            for (final x in l) {
              total += _d(x['ultimoValor']);
            }
          }
          return CustomScrollView(slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: _busca,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        hintText: tr('Buscar por nome ou e-mail…'),
                        prefixIcon: const Icon(Icons.search_rounded),
                        suffixIcon: _busca.text.isEmpty
                            ? null
                            : IconButton(
                                tooltip: tr('Limpar busca'),
                                icon: const Icon(Icons.close_rounded),
                                onPressed: () => setState(_busca.clear),
                              ),
                        isDense: true,
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                    if (widget.grupo == 'vencidos') ...[
                      const SizedBox(height: 8),
                      Wrap(spacing: 6, children: [
                        ChoiceChip(
                          label: Text(tr('Venceram {0}', [j.descHist])),
                          selected: !_vencidosTodos,
                          onSelected: (_) =>
                              setState(() => _vencidosTodos = false),
                        ),
                        ChoiceChip(
                          label: Text(tr('Todos os vencidos')),
                          selected: _vencidosTodos,
                          onSelected: (_) =>
                              setState(() => _vencidosTodos = true),
                        ),
                      ]),
                    ],
                    const SizedBox(height: 8),
                    Wrap(spacing: 6, runSpacing: 6, children: [
                      _tag('${l.length} usuário(s)', cor,
                          icone: Icons.people_alt_rounded),
                      if (widget.grupo == 'previsao')
                        _tag(
                            '$nCobr cobrança(s) · ${_moeda.format(total)} ${j.descPrev}',
                            _azul,
                            icone: Icons.trending_up_rounded)
                      else if (widget.grupo == 'recebidos')
                        _tag('Recebido ${j.descHist}: ${_moeda.format(total)}',
                            _verde, icone: Icons.payments_rounded)
                      else
                        _tag(
                            'Soma do último valor pago: ${_moeda.format(total)}',
                            _verde,
                            icone: Icons.payments_rounded),
                    ]),
                  ],
                ),
              ),
            ),
            if (l.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(tr('Ninguém neste grupo.'),
                        style: TextStyle(color: context.appTextSecondary)),
                  ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
                sliver: SliverList.separated(
                  itemCount: l.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (context, i) => _linhaUsuario(l[i], agora, j),
                ),
              ),
          ]);
        },
      ),
    );
  }

  Widget _linhaUsuario(Map<String, dynamic> l, int agora, _Janela j) {
    final ativo = l['classe'] == 'pagante_ativo';
    final cor = ativo ? _verde : _vermelho;
    final nome = _nome(l), email = _email(l);
    final corV = _corVence(l, agora);
    final a = widget.acoes;
    final cobr = widget.grupo == 'previsao'
        ? _cobrancas(l, j.prevIni, j.prevFim)
        : const <int>[];
    final p1 = _primeiroPagamento(l);
    return DecoratedBox(
      decoration: context.appPanelDecoration(radius: 14),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => _ver(l),
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
              decoration: BoxDecoration(
                border: Border(left: BorderSide(color: cor, width: 5)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    nome.isEmpty
                        ? (email.isEmpty ? '(sem nome)' : email)
                        : nome,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: context.appTextPrimary),
                  ),
                  if (email.isNotEmpty && nome.isNotEmpty)
                    Text(email,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 12, color: context.appTextSecondary)),
                  const SizedBox(height: 8),
                  Wrap(spacing: 6, runSpacing: 6, children: [
                    _tag(_textoPlano(l), _corDoPlano(_chavePlano(l)),
                        icone: Icons.workspace_premium_rounded),
                    _tag('${_r(l['ultimoValor'])}${_textoCiclo(l)}', _verde,
                        icone: Icons.payments_rounded),
                    _tag(_textoVence(l, agora), corV,
                        icone: corV == _vermelho
                            ? Icons.error_rounded
                            : corV == _ambar
                                ? Icons.warning_amber_rounded
                                : Icons.event_rounded),
                    if (cobr.isNotEmpty)
                      _tag(
                          '${cobr.length} cobrança(s) · ${_moeda.format(cobr.length * _d(l['ultimoValor']))}',
                          _azul,
                          icone: Icons.trending_up_rounded),
                    if (widget.grupo == 'novos' && p1 > 0)
                      _tag('Pagante desde ${_dt(p1)}', _teal,
                          icone: Icons.person_add_alt_1_rounded),
                  ]),
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerRight,
                    child: LinhaAcoesCard(children: [
                      AcaoCard.ver(onPressed: () => _ver(l)),
                      if (a != null)
                        AcaoCard.editar(onPressed: () => _editar(l)),
                      if (a != null && a.podeExcluir)
                        AcaoCard.excluir(
                            dica: tr('Excluir usuário (só master)'),
                            onPressed: () => _excluir(l)),
                    ]),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
