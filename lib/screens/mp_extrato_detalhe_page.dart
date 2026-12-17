import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../constants/currency_formats.dart';
import '../constants/date_time_formats.dart';
import '../models/finance_account.dart';
import '../models/user_profile.dart';
import '../services/compartilhar_item_service.dart';
import '../services/mp_extrato_service.dart';
import '../services/relatorio_service.dart';
import '../theme/theme_context.dart';
import '../utils/firestore_user_doc_id.dart';
import '../utils/pdf_financeiro_super_extrato.dart';
import '../widgets/finance/mp_extrato_card.dart';
import '../widgets/finance_graficos_modernos.dart';
import '../widgets/finance_transaction_edit_dialog.dart';
import 'report_preview_screen.dart';
import '../widgets/arrasta_e_volta.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

enum _Filtro { todos, automaticas, despesas, receitas }

/// Detalhamento da conta «Mercado Pago» em tela cheia: resumo (saldo real ×
/// WisdomApp × outros projetos), dados da conta, gráficos, movimentos do
/// Mercado Pago, lançamentos com busca/filtros, PDF e texto para compartilhar.
class MpExtratoDetalhePage extends StatefulWidget {
  const MpExtratoDetalhePage({
    super.key,
    required this.uid,
    required this.account,
    required this.saldoApp,
    this.profile,
  });

  final String uid;
  final FinanceAccount account;
  final double saldoApp;
  final UserProfile? profile;

  @override
  State<MpExtratoDetalhePage> createState() => _MpExtratoDetalhePageState();
}

class _MpExtratoDetalhePageState extends State<MpExtratoDetalhePage> {
  final ScrollController _scroll = ScrollController();
  final TextEditingController _busca = TextEditingController();
  late Stream<DocumentSnapshot<Map<String, dynamic>>> _doc;
  List<QueryDocumentSnapshot<Map<String, dynamic>>> _docs = const [];
  bool _carregando = true;
  String? _erro;
  _Filtro _filtro = _Filtro.todos;
  bool _mostrarTopo = false;
  late DateTime _de;
  late DateTime _ate;

  String get _fsUid => firestoreUserDocIdForAppShell(widget.uid);

  @override
  void initState() {
    super.initState();
    final hoje = DateTime.now();
    _ate = DateTime(hoje.year, hoje.month, hoje.day, 23, 59, 59);
    _de = DateTime(hoje.year, hoje.month - 5, 1);
    _doc = FirebaseFirestore.instance
        .collection('users')
        .doc(_fsUid)
        .collection('finance_accounts')
        .doc(widget.account.id)
        .snapshots();
    _scroll.addListener(() {
      final v = _scroll.offset > 600;
      if (v != _mostrarTopo) setState(() => _mostrarTopo = v);
    });
    _busca.addListener(() => setState(() {}));
    unawaited(_carregar());
  }

  @override
  void dispose() {
    _scroll.dispose();
    _busca.dispose();
    super.dispose();
  }

  Future<void> _carregar() async {
    setState(() {
      _carregando = true;
      _erro = null;
    });
    try {
      final q = await FirebaseFirestore.instance
          .collection('users')
          .doc(_fsUid)
          .collection('transactions')
          .where('financeAccountId', isEqualTo: widget.account.id)
          .where('date', isGreaterThanOrEqualTo: Timestamp.fromDate(_de))
          .orderBy('date')
          .get()
          .timeout(const Duration(seconds: 20));
      if (!mounted) return;
      setState(() {
        _docs = q.docs;
        _carregando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _carregando = false;
        _erro = 'Não consegui carregar os lançamentos desta conta. Verifique a internet e tente de novo.';
      });
    }
  }

  static bool _ehAuto(Map<String, dynamic> m) => m['source'] == 'mercadopago_extrato';
  static bool _ehReceita(Map<String, dynamic> m) => '${m['type']}' == 'income';
  static double _valor(Map<String, dynamic> m) => ((m['amount'] as num?)?.toDouble() ?? 0).abs();
  static DateTime? _data(Map<String, dynamic> m) => m['date'] is Timestamp ? (m['date'] as Timestamp).toDate() : null;

  List<QueryDocumentSnapshot<Map<String, dynamic>>> get _filtrados {
    final b = _busca.text.trim().toLowerCase();
    final out = _docs.where((d) {
      final m = d.data();
      switch (_filtro) {
        case _Filtro.automaticas:
          if (!_ehAuto(m)) return false;
        case _Filtro.despesas:
          if (_ehReceita(m)) return false;
        case _Filtro.receitas:
          if (!_ehReceita(m)) return false;
        case _Filtro.todos:
          break;
      }
      if (b.isEmpty) return true;
      return '${m['description'] ?? ''} ${m['category'] ?? ''}'.toLowerCase().contains(b);
    }).toList();
    out.sort((a, b) => (_data(b.data()) ?? DateTime(2000)).compareTo(_data(a.data()) ?? DateTime(2000)));
    return out;
  }

  String get _periodo => '${DateTimeFormats.dateBR.format(_de)} a ${DateTimeFormats.dateBR.format(_ate)}';

  ({double rec, double desp, double auto, int qAuto}) get _totais {
    var rec = 0.0, desp = 0.0, auto = 0.0;
    var qAuto = 0;
    for (final d in _docs) {
      final m = d.data();
      if ('${m['status']}' != 'paid') continue;
      final v = _valor(m);
      if (_ehReceita(m)) {
        rec += v;
      } else {
        desp += v;
        if (_ehAuto(m)) {
          auto += v;
          qAuto++;
        }
      }
    }
    return (rec: rec, desp: desp, auto: auto, qAuto: qAuto);
  }

  Future<void> _pdf() async {
    final nav = Navigator.of(context);
    final msg = ScaffoldMessenger.of(context);
    try {
      final t = _totais;
      final linhas = <Map<String, dynamic>>[];
      for (final d in _docs) {
        final m = d.data();
        final dt = _data(m);
        linhas.add({
          'sortMs': dt?.millisecondsSinceEpoch ?? 0,
          'data': dt == null ? '' : DateTimeFormats.dateBR.format(dt),
          'categoria': (m['category'] ?? '').toString(),
          'titulo': [(m['description'] ?? '').toString(), if (_ehAuto(m)) '(automático)'].join(' '),
          'tipo': _ehReceita(m) ? 'receita' : 'despesa',
          'valor': _valor(m),
          'observacao': (m['observacao'] ?? '').toString(),
        });
      }
      final logo = await RelatorioService.loadPdfLogoBytesOnce();
      final bytes = await gerarPdfFinanceiroSuperExtrato(
        transacoes: linhas,
        nomeUsuario: widget.profile?.name ?? '',
        conta: '${widget.account.displayName} (Mercado Pago)',
        periodo: _periodo,
        saldoAbertura: 0,
        totalReceitas: t.rec,
        totalDespesas: t.desp,
        logoPngBytes: logo,
      );
      if (!mounted) return;
      await nav.push<void>(MaterialPageRoute<void>(
        builder: (_) => ReportPreviewScreen(
          bytes: bytes,
          filename: RelatorioService.reportFilenameFromPeriod('extrato_mercado_pago', _de, _ate),
        ),
      ));
    } catch (_) {
      msg.showSnackBar(SnackBar(content: Text(tr('Não consegui gerar o PDF agora. Tente de novo.'))));
    }
  }

  String _texto(MpExtratoResumo? r) {
    final t = _totais;
    final b = StringBuffer()
      ..writeln('💳 *${widget.account.displayName} — Mercado Pago*')
      ..writeln('📅 $_periodo')
      ..writeln()
      ..writeln(r == null ? '🏦 Saldo real: conecte o Mercado Pago' : '🏦 ${mpSaldoRealTexto(r)}')
      ..writeln('🟢 Recebido/lançado no WisdomApp: ${CurrencyFormats.formatBRL(widget.saldoApp)}');
    if (r != null) {
      b
        ..writeln('🛒 Vendas WisdomApp (35 dias): ${CurrencyFormats.formatBRL(r.conc('entradasWisdom'))} (${r.concQtd('qtdWisdom')})')
        ..writeln('⚪ Outros projetos — não lançados: ${CurrencyFormats.formatBRL(r.conc('entradasOutras'))} (${r.concQtd('qtdOutras')})');
    }
    b
      ..writeln()
      ..writeln('➕ Receitas no período: ${CurrencyFormats.formatBRL(t.rec)}')
      ..writeln('➖ Despesas no período: ${CurrencyFormats.formatBRL(t.desp)}')
      ..writeln('🤖 Despesas automáticas do Mercado Pago: ${CurrencyFormats.formatBRL(t.auto)} (${t.qAuto})')
      ..writeln()
      ..writeln('Gerado pelo WisdomApp');
    return b.toString();
  }

  Future<void> _editar(QueryDocumentSnapshot<Map<String, dynamic>> d) async {
    final p = widget.profile;
    if (p == null) return;
    final ok = await showFinanceTransactionEditDialog(
      context: context,
      uid: widget.uid,
      profile: p,
      docId: d.id,
      current: d.data(),
      type: '${d.data()['type']}' == 'income' ? 'income' : 'expense',
    );
    if (ok && mounted) unawaited(_carregar());
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _doc,
      builder: (context, snap) {
        final r = MpExtratoResumo.de(snap.data?.data());
        return Scaffold(
          backgroundColor: context.appScaffold,
          floatingActionButton: _mostrarTopo
              ? ArrastaEVolta(
                  child: FloatingActionButton.small(
                    backgroundColor: kMpVerde,
                    foregroundColor: Colors.white,
                    onPressed: () => _scroll.animateTo(0, duration: const Duration(milliseconds: 400), curve: Curves.easeOut),
                    child: const Icon(Icons.keyboard_arrow_up_rounded),
                  ),
                )
              : null,
          body: Column(children: [
            MpTopoTelaCheia(
              titulo: tr('Mercado Pago · detalhamento'),
              subtitulo: widget.account.displayName,
              acoes: [
                IconButton(
                  tooltip: 'PDF',
                  onPressed: _carregando ? null : _pdf,
                  icon: const Icon(Icons.picture_as_pdf_rounded, color: Colors.white),
                ),
                IconButton(
                  tooltip: tr('Compartilhar'),
                  onPressed: _carregando
                      ? null
                      : () => CompartilharItem.abrirPrevia(
                            context,
                            titulo: tr('Mercado Pago · resumo'),
                            texto: _texto(r),
                            cor: kMpAzulEscuro,
                            icone: Icons.account_balance_wallet_rounded,
                            onPdf: _pdf,
                          ),
                  icon: const Icon(Icons.share_rounded, color: Colors.white),
                ),
              ],
            ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: _carregar,
                child: ListView(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 80),
                  children: [
                    _resumo(context, r),
                    const SizedBox(height: 14),
                    _dadosConta(context, r),
                    const SizedBox(height: 14),
                    _titulo(context, 'Gráficos', Icons.bar_chart_rounded),
                    const SizedBox(height: 8),
                    if (_carregando)
                      const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
                    else if (_docs.isEmpty)
                      _vazio(context, 'Ainda não há lançamentos nesta conta nos últimos 6 meses.')
                    else
                      FinanceGraficosModernos(docs: _docs),
                    // Só o que é DESTA conta (vendas WisdomApp e despesas);
                    // os de outros projetos vão para a seção recolhida no fim.
                    if (r != null && r.movimentosRecentes.any((m) => m['origem'] != 'outros')) ...[
                      const SizedBox(height: 14),
                      _titulo(context, 'Movimentos do Mercado Pago (35 dias)', Icons.swap_vert_rounded),
                      const SizedBox(height: 6),
                      ...r.movimentosRecentes
                          .where((m) => m['origem'] != 'outros')
                          .take(15)
                          .map((m) => _movimento(context, m)),
                    ],
                    const SizedBox(height: 14),
                    _titulo(context, 'Lançamentos desta conta', Icons.receipt_long_rounded),
                    const SizedBox(height: 8),
                    _barraBusca(context),
                    const SizedBox(height: 8),
                    if (_erro != null)
                      _vazio(context, _erro!)
                    else if (!_carregando && _filtrados.isEmpty)
                      _vazio(context, 'Nada encontrado com esse filtro.')
                    else
                      ..._filtrados.map((d) => _lancamento(context, d)),
                    if (r != null) ...[
                      const SizedBox(height: 14),
                      _outrosProjetos(context, r),
                    ],
                  ],
                ),
              ),
            ),
          ]),
        );
      },
    );
  }

  Widget _titulo(BuildContext context, String t, IconData i) => Row(children: [
        Icon(i, color: kMpAzulEscuro, size: 20),
        const SizedBox(width: 6),
        Expanded(
          child: Text(trv(t),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16, color: context.appDeepTitle)),
        ),
      ]);

  Widget _vazio(BuildContext context, String t) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: context.appChipIdleBg, borderRadius: BorderRadius.circular(14)),
        child: Text(trv(t), style: TextStyle(color: context.appTextSecondary, fontWeight: FontWeight.w600)),
      );

  Widget _resumo(BuildContext context, MpExtratoResumo? r) {
    final t = _totais;
    // Em destaque (29/11/2026): o saldo do app desta conta e as receitas/
    // despesas do período; «outros projetos» foi para a seção recolhida.
    final real = r?.saldoRealValor;
    final realEm = r?.saldoRealEm;
    final cards = <(String, String, String, Color, IconData)>[
      if (r != null)
        (
          'Saldo real no Mercado Pago',
          real == null ? (r.saldoRealGerando ? 'Gerando…' : '—') : CurrencyFormats.formatBRL(real),
          real == null
              ? (r.saldoRealGerando ? 'Relatório em geração' : 'Toque em «Sincronizar»')
              : (r.saldoRealGerando ? 'Atualizando…' : (realEm == null ? 'Saldo disponível' : 'Atualizado às ${mpHoraSaldo(realEm)}')),
          kMpVerde,
          Icons.account_balance_rounded,
        ),
      ('Saldo da conta no app', CurrencyFormats.formatBRL(widget.saldoApp), 'Lançamentos pagos no app', kMpAzulEscuro, Icons.account_balance_wallet_rounded),
      ('Receitas', CurrencyFormats.formatBRL(t.rec), _periodo, kMpVerde, Icons.trending_up_rounded),
      ('Despesas', CurrencyFormats.formatBRL(t.desp), _periodo, kMpVermelho, Icons.trending_down_rounded),
      if (r != null)
        ('Vendas WisdomApp', CurrencyFormats.formatBRL(r.conc('entradasWisdom')), '${r.concQtd('qtdWisdom')} nos últimos 35 dias', kMpAzul, Icons.shopping_bag_rounded),
      ('Despesas automáticas', CurrencyFormats.formatBRL(t.auto), '${t.qAuto} em 6 meses', Colors.deepOrange, Icons.smart_toy_rounded),
    ];
    return LayoutBuilder(builder: (context, c) {
      final col = c.maxWidth >= 720 ? 3 : (c.maxWidth >= 360 ? 2 : 1);
      final w = (c.maxWidth - (col - 1) * 8) / col;
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: cards
            .map((x) => SizedBox(
                  width: w,
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(colors: [x.$4, Color.lerp(x.$4, Colors.black, 0.25)!]),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Icon(x.$5, color: Colors.white, size: 18),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(trv(x.$1),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12.5)),
                        ),
                      ]),
                      const SizedBox(height: 6),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(trv(x.$2), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 19)),
                      ),
                      Text(trv(x.$3),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 11)),
                    ]),
                  ),
                ))
            .toList(),
      );
    });
  }

  Widget _dadosConta(BuildContext context, MpExtratoResumo? r) {
    final a = widget.account;
    String mascara(String? s) {
      final d = (s ?? '').replaceAll(RegExp(r'[^0-9A-Za-z]'), '');
      if (d.isEmpty) return '—';
      return d.length <= 4 ? '••••$d' : '••••${d.substring(d.length - 4)}';
    }

    final linhas = <(String, String)>[
      ('Instituição', 'Mercado Pago (COMPE ${a.bankCompeCode ?? '323'})'),
      ('Tipo', a.productTypeLabel),
      if ((a.bankBranchCode ?? '').isNotEmpty) ('Agência', a.bankBranchCode!),
      ('Conta', mascara(a.bankAccountNumber)),
      if (r != null && r.nome.isNotEmpty) ('Titular', r.nome),
      if (r != null && r.email.isNotEmpty) ('E-mail no Mercado Pago', r.email),
      (
        'Saldo real no Mercado Pago',
        r == null
            ? 'Conecte o Mercado Pago'
            : (r.saldoRealValor == null
                ? mpSaldoRealTexto(r).replaceFirst('Saldo real: ', '')
                : mpSaldoRealTexto(r).replaceFirst('Saldo real no Mercado Pago: ', '')),
      ),
      (
        'Última sincronização',
        r?.sincronizadoEm == null ? 'Não conectado' : DateTimeFormats.dateTimeBR.format(r!.sincronizadoEm!)
      ),
      if (r != null && r.viaDivisao) ('Autorização', 'A mesma da divisão automática'),
    ];
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.appSurface,
        borderRadius: BorderRadius.circular(16),
        border: const Border(left: BorderSide(color: kMpAzul, width: 4)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _titulo(context, 'Dados da conta', Icons.badge_rounded),
        const SizedBox(height: 8),
        ...linhas.map((l) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(
                  width: 150,
                  child: Text(trv(l.$1), style: TextStyle(color: context.appTextMuted, fontWeight: FontWeight.w700, fontSize: 12.5)),
                ),
                Expanded(
                  child: Text(trv(l.$2), style: TextStyle(color: context.appTextPrimary, fontWeight: FontWeight.w800, fontSize: 13)),
                ),
              ]),
            )),
      ]),
    );
  }

  /// Entradas de OUTROS projetos no mesmo Mercado Pago: não entram no
  /// Financeiro; ficam recolhidas no fim para não poluir a tela.
  Widget _outrosProjetos(BuildContext context, MpExtratoResumo r) {
    final outros = r.movimentosRecentes.where((m) => m['origem'] == 'outros').toList();
    return Container(
      decoration: BoxDecoration(
        color: context.appSurface,
        borderRadius: BorderRadius.circular(14),
        border: const Border(left: BorderSide(color: Colors.blueGrey, width: 4)),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: false,
          tilePadding: const EdgeInsets.symmetric(horizontal: 12),
          childrenPadding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
          leading: const Icon(Icons.hub_rounded, color: Colors.blueGrey),
          title: Text(tr('Outros projetos (não lançados)'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: context.appTextPrimary)),
          subtitle: Text(
              trv('${CurrencyFormats.formatBRL(r.conc('entradasOutras'))} · ${r.concQtd('qtdOutras')} em 35 dias — não entram no Financeiro'),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, color: context.appTextSecondary)),
          children: outros.isEmpty
              ? [_vazio(context, 'Nenhum movimento de outros projetos nos últimos 35 dias.')]
              : outros.take(30).map((m) => _movimento(context, m)).toList(),
        ),
      ),
    );
  }

  Widget _movimento(BuildContext context, Map<String, dynamic> m) {
    final entrada = m['tipo'] == 'entrada';
    final origem = (m['origem'] ?? '').toString();
    final (rotulo, cor) = switch (origem) {
      'wisdom' => ('Venda WisdomApp', kMpVerde),
      'outros' => ('Outro projeto · não lançado', Colors.blueGrey),
      _ => ('Despesa', kMpVermelho),
    };
    final ms = m['ms'] is num ? (m['ms'] as num).toInt() : 0;
    final v = m['valor'] is num ? (m['valor'] as num).toDouble() : 0.0;
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: context.appSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border(left: BorderSide(color: cor, width: 4)),
      ),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(trv((m['descricao'] ?? '').toString()),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: FontWeight.w800, color: context.appTextPrimary, fontSize: 13)),
            Text(trv('${ms > 0 ? DateTimeFormats.dateBR.format(DateTime.fromMillisecondsSinceEpoch(ms)) : ''} · $rotulo'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: cor, fontWeight: FontWeight.w700, fontSize: 11.5)),
          ]),
        ),
        const SizedBox(width: 8),
        Text(trv('${entrada ? '+' : '−'} ${CurrencyFormats.formatBRL(v)}'),
            style: TextStyle(fontWeight: FontWeight.w900, color: entrada ? kMpVerde : kMpVermelho)),
      ]),
    );
  }

  Widget _barraBusca(BuildContext context) {
    Widget chip(_Filtro f, String t) => ChoiceChip(
          label: Text(trv(t)),
          selected: _filtro == f,
          onSelected: (_) => setState(() => _filtro = f),
          selectedColor: kMpAzul.withValues(alpha: 0.2),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(
        controller: _busca,
        decoration: InputDecoration(
          prefixIcon: const Icon(Icons.search_rounded),
          hintText: tr('Buscar descrição ou categoria'),
          isDense: true,
          filled: true,
          fillColor: context.appInputFill,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
        ),
      ),
      const SizedBox(height: 8),
      Wrap(spacing: 6, runSpacing: 6, children: [
        chip(_Filtro.todos, 'Todos'),
        chip(_Filtro.automaticas, '🤖 Automáticas'),
        chip(_Filtro.despesas, 'Despesas'),
        chip(_Filtro.receitas, 'Receitas'),
      ]),
    ]);
  }

  Widget _lancamento(BuildContext context, QueryDocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data();
    final rec = _ehReceita(m);
    final dt = _data(m);
    final cor = rec ? kMpVerde : kMpVermelho;
    return Card(
      margin: const EdgeInsets.only(bottom: 6),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: ListTile(
        onTap: widget.profile == null ? null : () => _editar(d),
        leading: CircleAvatar(
          backgroundColor: cor.withValues(alpha: 0.12),
          child: Icon(_ehAuto(m) ? Icons.smart_toy_rounded : (rec ? Icons.south_west_rounded : Icons.north_east_rounded),
              color: cor, size: 20),
        ),
        title: Text(trv((m['description'] ?? '').toString().isEmpty ? (m['category'] ?? '').toString() : '${m['description']}'),
            maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)),
        subtitle: Text(
          trv('${dt == null ? '' : DateTimeFormats.dateBR.format(dt)} · ${m['category'] ?? ''}${_ehAuto(m) ? ' · automático' : ''}'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Text(trv('${rec ? '+' : '−'} ${CurrencyFormats.formatBRL(_valor(m))}'),
            style: TextStyle(fontWeight: FontWeight.w900, color: cor)),
      ),
    );
  }
}
