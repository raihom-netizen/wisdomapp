import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../utils/escolha_lembrada.dart';
import '../constants/currency_formats.dart';
import '../models/finance_account.dart';
import '../models/financial_goal.dart';
import '../models/user_profile.dart';
import '../services/finance_accounts_service.dart';
import '../services/goal_deposit_service.dart';
import '../theme/app_colors.dart';
import '../theme/theme_context.dart';
import '../utils/fifty_two_weeks_plan.dart';
import '../utils/goal_objective_visuals.dart';
import '../utils/keyboard_form_scaffold.dart';
import '../utils/premium_upgrade.dart';
import '../widgets/acoes_card.dart';
import '../widgets/fast_text_field.dart';
import '../widgets/fifty_two_weeks_schedule_sheet.dart';
import '../widgets/finance_bank_brand_thumb.dart';
import '../widgets/goal_deposit_edit_sheet.dart';
import '../widgets/goal_deposit_ui.dart';
import '../widgets/goal_lancamentos_charts.dart';
import '../widgets/keyed_stream_builder.dart';
import '../widgets/registrar_deposito_dialog.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';
import 'package:controle_total_premium/l10n/erro_amigavel.dart';

/// Um depósito da meta (documento de `goals/{id}/contributions`) já lido.
class GoalDepositEntry {
  const GoalDepositEntry({
    required this.id,
    required this.amount,
    required this.date,
    this.weeks = const [],
    this.accountId = '',
    this.note = '',
    this.linkedTransactionId = '',
    this.doc,
  });

  factory GoalDepositEntry.fromDoc(
      QueryDocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data();
    final note = (d['note'] ?? d['observacao'] ?? d['description'] ?? '')
        .toString()
        .trim();
    return GoalDepositEntry(
      id: doc.id,
      amount: (d['amount'] as num?)?.toDouble() ?? 0,
      date: (d['date'] as Timestamp?)?.toDate() ?? DateTime.now(),
      weeks: GoalDepositService.weeksFromContribData(d),
      accountId: (d['financeAccountId'] ?? '').toString().trim(),
      note: note,
      linkedTransactionId: (d['transactionId'] ?? '').toString().trim(),
      doc: doc,
    );
  }

  final String id;
  final double amount;
  final DateTime date;
  final List<int> weeks;
  final String accountId;
  final String note;

  /// Lançamento do Financeiro ligado ao depósito (vazio = só na meta).
  final String linkedTransactionId;
  final QueryDocumentSnapshot<Map<String, dynamic>>? doc;

  String get weekLabel => weeks.isEmpty
      ? ''
      : weeks.length == 1
          ? 'Semana ${weeks.first}'
          : 'Semanas ${weeks.join(', ')}';
}

/// Ações da tela de lançamentos. A padrão chama os MESMOS caminhos de
/// sempre (edição moderna do depósito, exclusão com o lançamento vinculado,
/// fluxo de depósito do card); os testes trocam por um fake.
abstract class GoalLancamentosActions {
  Future<bool> edit(BuildContext context, GoalDepositEntry entry);
  Future<void> delete(GoalDepositEntry entry);
  Future<void> deposit(BuildContext context);
}

class FirestoreGoalLancamentosActions implements GoalLancamentosActions {
  FirestoreGoalLancamentosActions({
    required this.goalDoc,
    required this.uid,
    required this.profile,
    required this.goalTitle,
  });

  final QueryDocumentSnapshot<Map<String, dynamic>> goalDoc;
  final String uid;
  final UserProfile profile;
  final String goalTitle;

  @override
  Future<bool> edit(BuildContext context, GoalDepositEntry entry) async {
    final doc = entry.doc;
    if (doc == null) return false;
    return showGoalDepositEditSheet(
      context: context,
      contribDoc: doc,
      goalDoc: goalDoc,
      uid: uid,
      goalTitle: goalTitle,
      initialAccountId: entry.accountId,
    );
  }

  @override
  Future<void> delete(GoalDepositEntry entry) async {
    final doc = entry.doc;
    if (doc == null) return;
    await GoalDepositService.deleteDeposit(
      uid: uid,
      contribDoc: doc,
      goalRef: goalDoc.reference,
    );
  }

  /// Mesmo fluxo do botão «Depositar» do card da meta.
  @override
  Future<void> deposit(BuildContext context) async {
    if (!profile.hasActiveLicense) {
      mostrarAvisoSeLicencaInativa(context, profile);
      return;
    }
    final data = goalDoc.data();
    if (FiftyTwoWeeksPlan.is52WeeksGoal(data)) {
      await showFiftyTwoWeeksScheduleSheet(
        context: context,
        goalDoc: goalDoc,
        profile: profile,
        uid: uid,
        depositMode: true,
      );
    } else {
      final goalAccountId = (data['financeAccountId'] ?? '').toString().trim();
      await showRegistrarDepositoDialog(
        context: context,
        goalRef: goalDoc.reference,
        goalId: goalDoc.id,
        goalTitle: goalTitle,
        uid: uid,
        profile: profile,
        initialFinanceAccountId: goalAccountId.isEmpty ? null : goalAccountId,
      );
    }
  }
}

enum _Periodo { tudo, mes, tresMeses, dozeMeses, ano }

enum _Ordem { dataDesc, dataAsc, valorDesc, valorAsc }

const _kContaTodas = '__todas__';
const _kSemConta = '__sem__';

/// Lançamentos e gráficos da meta em tela cheia (substitui a folha antiga).
class GoalLancamentosPage extends StatefulWidget {
  const GoalLancamentosPage({
    super.key,
    required this.goalDoc,
    required this.goalTitle,
    required this.uid,
    required this.profile,
    this.initialTab = 0,
    this.actions,
    this.accountsStream,
  });

  final QueryDocumentSnapshot<Map<String, dynamic>> goalDoc;
  final String goalTitle;
  final String uid;
  final UserProfile profile;

  /// 0 = Lançamentos, 1 = Gráficos.
  final int initialTab;
  final GoalLancamentosActions? actions;

  /// Contas do Financeiro (testes injetam; padrão = serviço de contas).
  final Stream<List<FinanceAccount>>? accountsStream;

  @override
  State<GoalLancamentosPage> createState() => _GoalLancamentosPageState();
}

class _GoalLancamentosPageState extends State<GoalLancamentosPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(
    length: 2,
    vsync: this,
    initialIndex: widget.initialTab.clamp(0, 1),
  );
  late final GoalLancamentosActions _actions = widget.actions ??
      FirestoreGoalLancamentosActions(
        goalDoc: widget.goalDoc,
        uid: widget.uid,
        profile: widget.profile,
        goalTitle: widget.goalTitle,
      );
  final _busca = TextEditingController();
  _Periodo _periodo = _Periodo.tudo;
  String _conta = _kContaTodas;
  _Ordem _ordem = _Ordem.dataDesc;
  final Set<String> _selecionados = {};
  bool _selecionando = false;
  bool _ocupado = false;

  DocumentReference<Map<String, dynamic>> get _goalRef =>
      widget.goalDoc.reference;

  @override
  void initState() {
    super.initState();
    EscolhaLembrada.ler('meta_aportes_periodo', _Periodo.values).then((v) {
      if (v != null && mounted) setState(() => _periodo = v);
    });
    EscolhaLembrada.ler('meta_aportes_ordem', _Ordem.values).then((v) {
      if (v != null && mounted) setState(() => _ordem = v);
    });
    _tabs.addListener(() {
      if (!_tabs.indexIsChanging && mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tabs.dispose();
    _busca.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------- ações

  void _snack(String msg) {
    if (!mounted) return;
    // clearSnackBars: tira também avisos VELHOS na fila (ex.: «Aplicação
    // registrada.» de Investimentos aparecia depois de editar o depósito).
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
          content: Text(trv(msg)), behavior: SnackBarBehavior.floating));
  }

  Future<void> _editar(GoalDepositEntry e) async {
    try {
      final saved = await _actions.edit(context, e);
      if (saved) {
        final is52 = FiftyTwoWeeksPlan.is52WeeksGoal(widget.goalDoc.data());
        _snack(is52
            ? 'Depósito atualizado. Semanas recalculadas.'
            : 'Depósito atualizado.');
      }
    } catch (err) {
      _snack('Erro: ${erroAmigavel(err)}');
    }
  }

  Future<bool> _confirmar({
    required String titulo,
    required String texto,
    required String botao,
  }) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.delete_forever_rounded,
            color: AppColors.error, size: 32),
        title: Text(trv(titulo)),
        content: Text(trv(texto)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('Cancelar'))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(trv(botao)),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _excluir(GoalDepositEntry e) async {
    final ok = await _confirmar(
      titulo: tr('Excluir depósito?'),
      texto:
          trv('${CurrencyFormats.formatBRL(e.amount)} de ${DateFormat('dd/MM/yyyy', 'pt_BR').format(e.date)}.\n\n'
          'O valor será descontado da meta e removido do Financeiro, se vinculado.'),
      botao: 'Excluir',
    );
    if (!ok) return;
    setState(() => _ocupado = true);
    try {
      await _actions.delete(e);
      _selecionados.remove(e.id);
      _snack('Lançamento excluído. Semanas recalculadas.');
    } catch (err) {
      _snack('Erro: ${erroAmigavel(err)}');
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Future<void> _excluirSelecionados(List<GoalDepositEntry> todos) async {
    final alvo = todos.where((e) => _selecionados.contains(e.id)).toList();
    if (alvo.isEmpty) return;
    final soma = alvo.fold<double>(0, (a, b) => a + b.amount);
    final n = alvo.length;
    final ok = await _confirmar(
      titulo: trv(n == 1 ? tr('Excluir 1 depósito?') : tr('Excluir {0} depósitos?', [n])),
      texto: trv('Somam ${CurrencyFormats.formatBRL(soma)}.\n\n'
          'Os valores serão descontados da meta e os lançamentos vinculados '
          'serão removidos do Financeiro.'),
      botao: n == 1 ? 'Excluir' : 'Excluir $n',
    );
    if (!ok) return;
    setState(() => _ocupado = true);
    var feitos = 0;
    String? erro;
    // Um por vez: cada exclusão recalcula as semanas com os que sobraram.
    for (final e in alvo) {
      try {
        await _actions.delete(e);
        feitos++;
        _selecionados.remove(e.id);
      } catch (err) {
        erro ??= err.toString().split('\n').first;
      }
    }
    if (!mounted) return;
    setState(() {
      _ocupado = false;
      if (_selecionados.isEmpty) _selecionando = false;
    });
    if (erro != null) {
      _snack('$feitos de $n excluídos. Erro: ${erroAmigavel(erro)}');
    } else {
      _snack(feitos == 1
          ? 'Lançamento excluído. Semanas recalculadas.'
          : '$feitos lançamentos excluídos. Semanas recalculadas.');
    }
  }

  Future<void> _depositar() async {
    try {
      await _actions.deposit(context);
    } catch (err) {
      _snack('Erro: ${erroAmigavel(err)}');
    }
  }

  void _sairSelecao() => setState(() {
        _selecionando = false;
        _selecionados.clear();
      });

  void _alternar(GoalDepositEntry e) => setState(() {
        _selecionando = true;
        if (!_selecionados.remove(e.id)) _selecionados.add(e.id);
      });

  // ---------------------------------------------------------------- filtros

  DateTime? _inicioPeriodo() {
    final now = DateTime.now();
    switch (_periodo) {
      case _Periodo.tudo:
        return null;
      case _Periodo.mes:
        return DateTime(now.year, now.month);
      case _Periodo.tresMeses:
        return DateTime(now.year, now.month - 2);
      case _Periodo.dozeMeses:
        return DateTime(now.year, now.month - 11);
      case _Periodo.ano:
        return DateTime(now.year);
    }
  }

  static String _periodoLabel(_Periodo p) => switch (p) {
        _Periodo.tudo => 'Tudo',
        _Periodo.mes => 'Este mês',
        _Periodo.tresMeses => '3 meses',
        _Periodo.dozeMeses => '12 meses',
        _Periodo.ano => 'Este ano',
      };

  static String _ordemLabel(_Ordem o) => switch (o) {
        _Ordem.dataDesc => 'Mais recentes',
        _Ordem.dataAsc => 'Mais antigos',
        _Ordem.valorDesc => 'Maior valor',
        _Ordem.valorAsc => 'Menor valor',
      };

  String _contaNome(String id, Map<String, FinanceAccount> contas) {
    if (id.isEmpty) return 'Sem conta';
    return contas[id]?.displayName ?? 'Conta removida';
  }

  List<GoalDepositEntry> _filtrar(
    List<GoalDepositEntry> todos,
    Map<String, FinanceAccount> contas,
  ) {
    final ini = _inicioPeriodo();
    final q = _busca.text.trim().toLowerCase();
    final out = todos.where((e) {
      if (ini != null && e.date.isBefore(ini)) return false;
      if (_conta == _kSemConta && e.accountId.isNotEmpty) return false;
      if (_conta != _kContaTodas &&
          _conta != _kSemConta &&
          e.accountId != _conta) {
        return false;
      }
      if (q.isNotEmpty) {
        final alvo = [
          CurrencyFormats.formatBRL(e.amount),
          DateFormat('dd/MM/yyyy').format(e.date),
          _contaNome(e.accountId, contas),
          e.weekLabel,
          e.note,
        ].join(' ').toLowerCase();
        if (!alvo.contains(q)) return false;
      }
      return true;
    }).toList();
    out.sort((a, b) => switch (_ordem) {
          _Ordem.dataDesc => b.date.compareTo(a.date),
          _Ordem.dataAsc => a.date.compareTo(b.date),
          _Ordem.valorDesc => b.amount.compareTo(a.amount),
          _Ordem.valorAsc => a.amount.compareTo(b.amount),
        });
    return out;
  }

  bool get _temFiltro =>
      _periodo != _Periodo.tudo ||
      _conta != _kContaTodas ||
      _busca.text.trim().isNotEmpty;

  void _limparFiltros() => setState(() {
        _periodo = _Periodo.tudo;
        _conta = _kContaTodas;
        _busca.clear();
      });

  // ---------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final contribRef = _goalRef.collection('contributions');
    return KeyedStreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      streamKey: _goalRef.path,
      create: () => _goalRef.snapshots(),
      builder: (context, goalSnap) {
        final goalData = goalSnap.data?.data() ?? widget.goalDoc.data();
        return KeyedStreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          streamKey: contribRef.path,
          create: () => contribRef.snapshots(),
          builder: (context, contribSnap) {
            if (!GoalProgressSources.hasProviders) {
              return _buildPage(context, goalData, contribSnap, const []);
            }
            final segs = _goalRef.path.split('/');
            final ownerDocId = segs.length >= 2 ? segs[1] : '';
            return KeyedStreamBuilder<List<GoalProgressSource>>(
              streamKey: '${_goalRef.path}|${GoalProgressSources.providersKey}',
              create: () => GoalProgressSources.watch(
                  ownerDocId, widget.goalDoc.id, goalData),
              builder: (context, extSnap) => _buildPage(
                  context, goalData, contribSnap, extSnap.data ?? const []),
            );
          },
        );
      },
    );
  }

  Widget _buildPage(
    BuildContext context,
    Map<String, dynamic> goalData,
    AsyncSnapshot<QuerySnapshot<Map<String, dynamic>>> contribSnap,
    List<GoalProgressSource> external,
  ) {
    final visual = goalVisualForData(goalData);
    final title = (goalData['title'] ?? widget.goalTitle).toString();
    final entries = [
      for (final d in contribSnap.data?.docs ??
          const <QueryDocumentSnapshot<Map<String, dynamic>>>[])
        GoalDepositEntry.fromDoc(d),
    ];
    // Mesmas contas do card da meta (nada recalculado de outro jeito).
    final target = (goalData['targetAmount'] as num?)?.toDouble() ?? 0;
    final deposited = entries.fold<double>(0, (a, b) => a + b.amount);
    final externalTotal = goalExternalSourcesTotal(external);
    final current = goalProgressAmount(
        contributionsTotal: deposited, externalSources: external);
    final progress = target > 0 ? (current / target).clamp(0.0, 1.0) : 0.0;
    final faltam = (target - current).clamp(0.0, double.infinity);
    final is52 = FiftyTwoWeeksPlan.is52WeeksGoal(goalData);
    final planStart =
        FiftyTwoWeeksPlan.planStartFromData(goalData) ?? DateTime.now();
    final currentWeek =
        is52 ? FiftyTwoWeeksPlan.currentWeekNumber(planStart) : 0;
    final paidWeeks = FiftyTwoWeeksPlan.paidWeeksFromData(goalData);
    final schedule = is52
        ? FiftyTwoWeeksPlan.buildSchedule(target: target, planStart: planStart)
        : const <FiftyTwoWeeksWeekEntry>[];
    FiftyTwoWeeksWeekEntry? proxima;
    for (final e in schedule) {
      if (e.week >= currentWeek && !paidWeeks.contains(e.week)) {
        proxima = e;
        break;
      }
    }

    final carregando = contribSnap.connectionState == ConnectionState.waiting &&
        !contribSnap.hasData;

    return KeyedStreamBuilder<List<FinanceAccount>>(
      streamKey: 'contas|${widget.uid}',
      create: () =>
          widget.accountsStream ??
          FinanceAccountsService().streamAccounts(widget.uid),
      builder: (context, accSnap) {
        final contas = {
          for (final a in accSnap.data ?? const <FinanceAccount>[]) a.id: a
        };
        return PopScope(
          canPop: !_selecionando,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && _selecionando) _sairSelecao();
          },
          child: AnnotatedRegion<SystemUiOverlayStyle>(
            value: SystemUiOverlayStyle.light,
            child: Scaffold(
              backgroundColor: context.appScaffold,
              resizeToAvoidBottomInset:
                  scaffoldKeyboardResizeToAvoidBottomInset(),
              floatingActionButton: entries.isEmpty || _selecionando
                  ? null
                  : FloatingActionButton.extended(
                      heroTag: 'goal-lancamentos-depositar',
                      onPressed: _ocupado ? null : _depositar,
                      backgroundColor: GoalDepositUi.green,
                      foregroundColor: Colors.white,
                      icon: const Icon(Icons.savings_rounded),
                      label: Text(tr('Depositar'),
                          style: TextStyle(fontWeight: FontWeight.w900)),
                    ),
              body: Column(
                children: [
                  _Header(
                    visual: visual,
                    title: trv(title),
                    is52: is52,
                    currentWeek: currentWeek,
                    deposited: deposited,
                    externalTotal: externalTotal,
                    faltam: faltam,
                    progress: progress,
                    target: target,
                    proxima: proxima,
                    tabs: _tabs,
                    onBack: () => Navigator.maybePop(context),
                  ),
                  if (_ocupado)
                    LinearProgressIndicator(
                      minHeight: 3,
                      color: visual.color,
                      backgroundColor: visual.color.withValues(alpha: 0.15),
                    ),
                  Expanded(
                    child: carregando
                        ? const Center(child: CircularProgressIndicator())
                        : contribSnap.hasError
                            ? _erro(contribSnap.error)
                            : TabBarView(
                                controller: _tabs,
                                children: [
                                  _abaLancamentos(
                                      context, entries, contas, visual),
                                  _abaGraficos(
                                    context,
                                    entries: entries,
                                    visual: visual,
                                    target: target,
                                    deposited: deposited,
                                    externalTotal: externalTotal,
                                    is52: is52,
                                    planStart: planStart,
                                    schedule: schedule,
                                    paidWeeks: paidWeeks,
                                    currentWeek: currentWeek,
                                  ),
                                ],
                              ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _erro(Object? e) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            trv('Não foi possível carregar os lançamentos.\n${erroAmigavel(e)}'),
            textAlign: TextAlign.center,
            style: TextStyle(color: context.appTextSecondary),
          ),
        ),
      );

  /// Largura máxima do conteúdo em telas grandes.
  Widget _limitar(Widget child) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1180),
          child: child,
        ),
      );

  // ---------------------------------------------------------------- aba 1

  Widget _abaLancamentos(
    BuildContext context,
    List<GoalDepositEntry> entries,
    Map<String, FinanceAccount> contas,
    GoalObjectiveVisual visual,
  ) {
    if (entries.isEmpty) {
      return _VazioIlustrado(
        visual: visual,
        titulo: tr('Nenhum depósito ainda'),
        texto: 'Cada depósito aparece aqui para editar ou excluir, '
            'e alimenta os gráficos da meta.',
        onDepositar: _ocupado ? null : _depositar,
      );
    }
    final filtrados = _filtrar(entries, contas);
    final somaFiltrada = filtrados.fold<double>(0, (a, b) => a + b.amount);
    final contasUsadas = <String>{for (final e in entries) e.accountId};

    return LayoutBuilder(builder: (context, c) {
      final largo = c.maxWidth >= 760;
      return _limitar(
        CustomScrollView(
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(largo ? 20 : 12, 12, largo ? 20 : 12, 0),
              sliver: SliverToBoxAdapter(
                child: _filtrosBar(context, largo, contas, contasUsadas, visual),
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(largo ? 20 : 12, 8, largo ? 20 : 12, 6),
              sliver: SliverToBoxAdapter(
                child: _selecionando
                    ? _barraSelecao(context, filtrados, visual)
                    : _resumoLista(context, filtrados.length, somaFiltrada),
              ),
            ),
            if (filtrados.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: _nadaEncontrado(context),
              )
            else if (largo)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 96),
                sliver: SliverToBoxAdapter(
                  child: _tabela(context, filtrados, contas, visual),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 96),
                sliver: SliverList.separated(
                  itemCount: filtrados.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, i) =>
                      _cardDeposito(context, filtrados[i], contas, visual),
                ),
              ),
          ],
        ),
      );
    });
  }

  Widget _filtrosBar(
    BuildContext context,
    bool largo,
    Map<String, FinanceAccount> contas,
    Set<String> contasUsadas,
    GoalObjectiveVisual visual,
  ) {
    final busca = SizedBox(
      height: 44,
      child: FastTextField(
        controller: _busca,
        onChanged: (_) => setState(() {}),
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          isDense: true,
          hintText: tr('Buscar valor, data, conta, semana…'),
          prefixIcon: const Icon(Icons.search_rounded, size: 20),
          suffixIcon: _busca.text.isEmpty
              ? null
              : IconButton(
                  tooltip: tr('Limpar busca'),
                  icon: const Icon(Icons.close_rounded, size: 18),
                  onPressed: () => setState(_busca.clear),
                ),
          filled: true,
          fillColor: context.appInputFill,
          contentPadding: const EdgeInsets.symmetric(vertical: 10),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide.none,
          ),
        ),
      ),
    );

    final chips = <Widget>[
      for (final p in _Periodo.values)
        _FiltroChip(
          label: _periodoLabel(p),
          selected: _periodo == p,
          color: visual.color,
          onTap: () {
            setState(() => _periodo = p);
            EscolhaLembrada.gravar('meta_aportes_periodo', p);
          },
        ),
      _menuConta(context, contas, contasUsadas, visual),
      _menuOrdem(context, visual),
      if (_temFiltro)
        ActionChip(
          avatar: const Icon(Icons.filter_alt_off_rounded, size: 16),
          label: Text(tr('Limpar')),
          onPressed: _limparFiltros,
          visualDensity: VisualDensity.compact,
        ),
    ];

    if (largo) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            SizedBox(width: 340, child: busca),
            const SizedBox(width: 12),
            Expanded(child: Wrap(spacing: 6, runSpacing: 6, children: chips)),
          ]),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        busca,
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final w in chips) ...[w, const SizedBox(width: 6)],
          ]),
        ),
      ],
    );
  }

  Widget _menuConta(
    BuildContext context,
    Map<String, FinanceAccount> contas,
    Set<String> usadas,
    GoalObjectiveVisual visual,
  ) {
    final label = _conta == _kContaTodas
        ? 'Conta: todas'
        : _conta == _kSemConta
            ? 'Sem conta'
            : _contaNome(_conta, contas);
    return PopupMenuButton<String>(
      tooltip: tr('Filtrar por conta'),
      initialValue: _conta,
      onSelected: (v) => setState(() => _conta = v),
      itemBuilder: (_) => [
        PopupMenuItem(value: _kContaTodas, child: Text(tr('Todas as contas'))),
        for (final id in usadas.where((id) => id.isNotEmpty))
          PopupMenuItem(value: id, child: Text(trv(_contaNome(id, contas)))),
        if (usadas.contains(''))
          PopupMenuItem(value: _kSemConta, child: Text(tr('Sem conta'))),
      ],
      child: _FiltroChip(
        label: trv(label),
        icon: Icons.account_balance_rounded,
        trailing: Icons.arrow_drop_down_rounded,
        selected: _conta != _kContaTodas,
        color: visual.color,
      ),
    );
  }

  Widget _menuOrdem(BuildContext context, GoalObjectiveVisual visual) {
    return PopupMenuButton<_Ordem>(
      tooltip: tr('Ordenar'),
      initialValue: _ordem,
      onSelected: (v) {
        setState(() => _ordem = v);
        EscolhaLembrada.gravar('meta_aportes_ordem', v);
      },
      itemBuilder: (_) => [
        for (final o in _Ordem.values)
          PopupMenuItem(value: o, child: Text(trv(_ordemLabel(o)))),
      ],
      child: _FiltroChip(
        label: _ordemLabel(_ordem),
        icon: Icons.sort_rounded,
        trailing: Icons.arrow_drop_down_rounded,
        selected: false,
        color: visual.color,
      ),
    );
  }

  Widget _resumoLista(BuildContext context, int n, double soma) {
    return Row(children: [
      Expanded(
        child: Text(
          trv('$n ${n == 1 ? 'lançamento' : 'lançamentos'} · ${CurrencyFormats.formatBRL(soma)}'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 13,
            color: context.appTextSecondary,
          ),
        ),
      ),
      TextButton.icon(
        onPressed: n == 0 || _ocupado
            ? null
            : () => setState(() => _selecionando = true),
        icon: const Icon(Icons.checklist_rounded, size: 18),
        label: Text(tr('Selecionar')),
      ),
    ]);
  }

  Widget _barraSelecao(
    BuildContext context,
    List<GoalDepositEntry> filtrados,
    GoalObjectiveVisual visual,
  ) {
    final sel = filtrados.where((e) => _selecionados.contains(e.id)).toList();
    final soma = sel.fold<double>(0, (a, b) => a + b.amount);
    final todos = sel.length == filtrados.length && filtrados.isNotEmpty;
    return Container(
      padding: const EdgeInsets.fromLTRB(4, 4, 8, 4),
      decoration: BoxDecoration(
        color: context.appAccentSurface(visual.color),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: visual.color.withValues(alpha: 0.4)),
      ),
      child: Row(children: [
        IconButton(
          tooltip: tr('Cancelar seleção'),
          onPressed: _sairSelecao,
          icon: const Icon(Icons.close_rounded),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                trv('${sel.length} ${sel.length == 1 ? 'selecionado' : 'selecionados'}'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontWeight: FontWeight.w900,
                    color: context.appTextPrimary),
              ),
              Text(
                CurrencyFormats.formatBRL(soma),
                maxLines: 1,
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: context.appTextSecondary),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: trv(todos ? tr('Desmarcar todos') : tr('Selecionar todos')),
          onPressed: () => setState(() {
            if (todos) {
              _selecionados.clear();
            } else {
              _selecionados.addAll(filtrados.map((e) => e.id));
            }
          }),
          icon: Icon(todos ? Icons.deselect_rounded : Icons.select_all_rounded),
        ),
        const SizedBox(width: 4),
        FilledButton.icon(
          key: const ValueKey('goal-lanc-excluir-lote'),
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.error,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            visualDensity: VisualDensity.compact,
          ),
          onPressed: sel.isEmpty || _ocupado
              ? null
              : () => _excluirSelecionados(filtrados),
          icon: const Icon(Icons.delete_outline_rounded, size: 18),
          label: Text(tr('Excluir')),
        ),
      ]),
    );
  }

  Widget _nadaEncontrado(BuildContext context) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.search_off_rounded,
                size: 48, color: context.appTextMuted),
            const SizedBox(height: 10),
            Text(tr('Nada encontrado com esses filtros'),
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: context.appTextSecondary)),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _limparFiltros,
              icon: const Icon(Icons.filter_alt_off_rounded, size: 18),
              label: Text(tr('Limpar filtros')),
            ),
          ],
        ),
      );

  Widget _contaThumb(String id, Map<String, FinanceAccount> contas, double size,
      GoalObjectiveVisual visual) {
    final conta = contas[id];
    if (conta != null) {
      return FinanceBankBrandThumb(preset: conta.preset, size: size);
    }
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: visual.gradient),
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      child: Icon(Icons.savings_rounded, color: Colors.white, size: size * 0.55),
    );
  }

  Widget _obsTexto(BuildContext context, GoalDepositEntry e) {
    final texto = e.note.isNotEmpty
        ? e.note
        : e.linkedTransactionId.isNotEmpty
            ? 'Lançado no Financeiro'
            : 'Só na meta';
    return Row(mainAxisSize: MainAxisSize.min, children: [
      if (e.note.isEmpty)
        Icon(
          e.linkedTransactionId.isNotEmpty
              ? Icons.link_rounded
              : Icons.link_off_rounded,
          size: 14,
          color: context.appTextMuted,
        ),
      if (e.note.isEmpty) const SizedBox(width: 4),
      Flexible(
        child: Text(
          trv(texto),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: context.appTextMuted),
        ),
      ),
    ]);
  }

  Widget _semanaChip(BuildContext context, GoalDepositEntry e, Color cor) {
    if (e.weeks.isEmpty) {
      return Text('—', style: TextStyle(color: context.appTextMuted));
    }
    final txt = e.weeks.length == 1
        ? 'Sem. ${e.weeks.first}'
        : e.weeks.length <= 3
            ? 'Sem. ${e.weeks.join(', ')}'
            : 'Sem. ${e.weeks.first}–${e.weeks.last} (${e.weeks.length})';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: context.appAccentSurface(cor),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        trv(txt),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
            fontSize: 11, fontWeight: FontWeight.w800, color: cor),
      ),
    );
  }

  // espaco 0: cada círculo já ocupa 48 px de toque e a coluna da grade tem 96.
  Widget _acoes(GoalDepositEntry e, Color cor) => LinhaAcoesCard(
        espaco: 0,
        children: [
          AcaoCard.editar(
            key: ValueKey('goal-lanc-editar-${e.id}'),
            onPressed: _ocupado ? null : () => _editar(e),
          ),
          AcaoCard.excluir(
            key: ValueKey('goal-lanc-excluir-${e.id}'),
            onPressed: _ocupado ? null : () => _excluir(e),
          ),
        ],
      );

  /// Celular: card compacto por depósito.
  Widget _cardDeposito(
    BuildContext context,
    GoalDepositEntry e,
    Map<String, FinanceAccount> contas,
    GoalObjectiveVisual visual,
  ) {
    final sel = _selecionados.contains(e.id);
    final cor = context.isDarkMode
        ? Color.lerp(visual.color, Colors.white, 0.25)!
        : visual.color;
    return Material(
      key: ValueKey('goal-lanc-item-${e.id}'),
      color: sel ? context.appAccentSurface(visual.color) : context.appSurface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: _selecionando ? () => _alternar(e) : () => _editar(e),
        onLongPress: () => _alternar(e),
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 10, 4, 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: sel
                  ? visual.color.withValues(alpha: 0.6)
                  : context.appBorderSubtle,
            ),
          ),
          child: Row(children: [
            if (_selecionando)
              Checkbox(
                value: sel,
                onChanged: (_) => _alternar(e),
                visualDensity: VisualDensity.compact,
              )
            else
              _contaThumb(e.accountId, contas, 40, visual),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          CurrencyFormats.formatBRL(e.amount),
                          style: TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 16,
                            color: context.isDarkMode
                                ? const Color(0xFF4ADE80)
                                : GoalDepositUi.greenDark,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    if (e.weeks.isNotEmpty)
                      Flexible(child: _semanaChip(context, e, cor)),
                  ]),
                  const SizedBox(height: 3),
                  Text(
                    trv('${DateFormat('dd/MM/yyyy', 'pt_BR').format(e.date)} · ${_contaNome(e.accountId, contas)}'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: context.appTextSecondary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  _obsTexto(context, e),
                ],
              ),
            ),
            if (!_selecionando) _acoes(e, cor),
          ]),
        ),
      ),
    );
  }

  /// Tela larga: grade/tabela com cabeçalho ordenável.
  Widget _tabela(
    BuildContext context,
    List<GoalDepositEntry> linhas,
    Map<String, FinanceAccount> contas,
    GoalObjectiveVisual visual,
  ) {
    final cor = context.isDarkMode
        ? Color.lerp(visual.color, Colors.white, 0.25)!
        : visual.color;
    final todosSel =
        linhas.isNotEmpty && linhas.every((e) => _selecionados.contains(e.id));
    final algumSel = linhas.any((e) => _selecionados.contains(e.id));
    final estiloCab = TextStyle(
      fontSize: 11.5,
      fontWeight: FontWeight.w900,
      letterSpacing: 0.4,
      color: context.appTextSecondary,
    );

    Widget cabOrdenavel(String t, _Ordem desc, _Ordem asc,
        {TextAlign align = TextAlign.start}) {
      final ativo = _ordem == desc || _ordem == asc;
      return InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: () {
          setState(() => _ordem = _ordem == desc ? asc : desc);
          EscolhaLembrada.gravar('meta_aportes_ordem', _ordem);
        },
        child: Row(
          mainAxisAlignment: align == TextAlign.end
              ? MainAxisAlignment.end
              : MainAxisAlignment.start,
          children: [
            Text(trv(t), style: estiloCab.copyWith(color: ativo ? cor : null)),
            const SizedBox(width: 2),
            Icon(
              !ativo
                  ? Icons.unfold_more_rounded
                  : _ordem == desc
                      ? Icons.arrow_downward_rounded
                      : Icons.arrow_upward_rounded,
              size: 14,
              color: ativo ? cor : context.appTextMuted,
            ),
          ],
        ),
      );
    }

    Widget linha(GoalDepositEntry e, int i) {
      final sel = _selecionados.contains(e.id);
      return Material(
        key: ValueKey('goal-lanc-item-${e.id}'),
        color: sel
            ? context.appAccentSurface(visual.color)
            : i.isOdd
                ? context.appInputFill.withValues(alpha: 0.5)
                : Colors.transparent,
        child: InkWell(
          onTap: _selecionando ? () => _alternar(e) : () => _editar(e),
          onLongPress: () => _alternar(e),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Row(children: [
              SizedBox(
                width: 40,
                child: Checkbox(
                  value: sel,
                  onChanged: (_) => _alternar(e),
                  visualDensity: VisualDensity.compact,
                ),
              ),
              Expanded(
                flex: 2,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(DateFormat('dd/MM/yyyy', 'pt_BR').format(e.date),
                        style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: context.appTextPrimary)),
                    Text(trv(dataNoIdioma('EEEE').format(e.date)),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 11, color: context.appTextMuted)),
                  ],
                ),
              ),
              Expanded(
                flex: 2,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: _semanaChip(context, e, cor),
                ),
              ),
              Expanded(
                flex: 3,
                child: Row(children: [
                  _contaThumb(e.accountId, contas, 26, visual),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(trv(_contaNome(e.accountId, contas)),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: context.appTextPrimary)),
                  ),
                ]),
              ),
              Expanded(
                flex: 2,
                child: Text(
                  CurrencyFormats.formatBRL(e.amount),
                  textAlign: TextAlign.end,
                  maxLines: 1,
                  style: TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 14.5,
                    color: context.isDarkMode
                        ? const Color(0xFF4ADE80)
                        : GoalDepositUi.greenDark,
                  ),
                ),
              ),
              const SizedBox(width: 20),
              Expanded(flex: 3, child: _obsTexto(context, e)),
              SizedBox(width: 96, child: _acoes(e, cor)),
            ]),
          ),
        ),
      );
    }

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: context.appPanelDecoration(
          radius: 18, borderAccent: visual.color, borderAlpha: 0.16),
      child: Column(children: [
        Container(
          color: context.appAccentSurface(visual.color),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Row(children: [
            SizedBox(
              width: 40,
              child: Checkbox(
                tristate: true,
                value: todosSel ? true : (algumSel ? null : false),
                onChanged: (_) => setState(() {
                  if (todosSel) {
                    _selecionados.clear();
                    _selecionando = false;
                  } else {
                    _selecionando = true;
                    _selecionados.addAll(linhas.map((e) => e.id));
                  }
                }),
                visualDensity: VisualDensity.compact,
              ),
            ),
            Expanded(
                flex: 2,
                child: cabOrdenavel('DATA', _Ordem.dataDesc, _Ordem.dataAsc)),
            Expanded(flex: 2, child: Text(tr('SEMANA'), style: estiloCab)),
            Expanded(flex: 3, child: Text(tr('CONTA'), style: estiloCab)),
            Expanded(
                flex: 2,
                child: cabOrdenavel('VALOR', _Ordem.valorDesc, _Ordem.valorAsc,
                    align: TextAlign.end)),
            const SizedBox(width: 20),
            Expanded(flex: 3, child: Text(tr('OBSERVAÇÃO'), style: estiloCab)),
            SizedBox(
                width: 96,
                child: Text(tr('AÇÕES'),
                    textAlign: TextAlign.center, style: estiloCab)),
          ]),
        ),
        for (var i = 0; i < linhas.length; i++) ...[
          if (i > 0) Divider(height: 1, color: context.appBorderSubtle),
          linha(linhas[i], i),
        ],
      ]),
    );
  }

  // ---------------------------------------------------------------- aba 2

  Widget _abaGraficos(
    BuildContext context, {
    required List<GoalDepositEntry> entries,
    required GoalObjectiveVisual visual,
    required double target,
    required double deposited,
    required double externalTotal,
    required bool is52,
    required DateTime planStart,
    required List<FiftyTwoWeeksWeekEntry> schedule,
    required List<int> paidWeeks,
    required int currentWeek,
  }) {
    if (entries.isEmpty) {
      return _VazioIlustrado(
        visual: visual,
        icon: Icons.insights_rounded,
        titulo: tr('Sem dados para os gráficos'),
        texto: 'Faça o primeiro depósito e acompanhe a evolução da meta aqui.',
        onDepositar: _ocupado ? null : _depositar,
      );
    }
    final pontos = [
      for (final e in entries) GoalChartDeposit(date: e.date, amount: e.amount)
    ];
    final cor = context.isDarkMode
        ? Color.lerp(visual.color, Colors.white, 0.2)!
        : visual.color;
    final pagas = paidWeeks.length;
    final pendentes = (52 - pagas).clamp(0, 52);
    final meses = GoalDepositosPorMesChart.agrupar(pontos);
    final mediaMes = meses.isEmpty
        ? 0.0
        : meses.fold<double>(0, (a, b) => a + b.total) / meses.length;

    final evolucao = GoalChartPanel(
      icon: Icons.show_chart_rounded,
      color: cor,
      title: tr('Evolução acumulada × alvo'),
      subtitle: externalTotal > 0
          ? 'Depósitos ao longo do tempo · vinculado de '
              '${CurrencyFormats.formatBRL(externalTotal)} soma no progresso'
          : 'Depósitos somados ao longo do tempo',
      legend: [
        GoalChartLegend(
            color: cor,
            label: tr('Depositado'),
            value: CurrencyFormats.formatBRL(deposited)),
        GoalChartLegend(
            color: context.appTextSecondary,
            label: tr('Alvo'),
            value: CurrencyFormats.formatBRL(target),
            dashed: true),
      ],
      child: GoalEvolucaoChart(
        deposits: pontos,
        target: target,
        color: cor,
        start: is52 ? planStart : null,
      ),
    );
    final porMes = GoalChartPanel(
      icon: Icons.bar_chart_rounded,
      color: GoalDepositUi.green,
      title: tr('Depósitos por mês'),
      subtitle: meses.length >= 12 ? 'Últimos 12 meses' : null,
      legend: [
        GoalChartLegend(
            color: GoalDepositUi.green,
            label: tr('Média/mês'),
            value: CurrencyFormats.formatBRL(mediaMes)),
        GoalChartLegend(
            color: GoalDepositUi.greenDark,
            label: tr('Depósitos'),
            value: '${entries.length}'),
      ],
      child: GoalDepositosPorMesChart(
          deposits: pontos, color: GoalDepositUi.green),
    );
    final semanas = !is52
        ? null
        : GoalChartPanel(
            icon: Icons.calendar_view_week_rounded,
            color: cor,
            title: tr('52 semanas · pagas × pendentes'),
            subtitle: tr('Valor de cada semana do plano · semana atual: {0}', [currentWeek]),
            legend: [
              GoalChartLegend(color: cor, label: tr('Pagas'), value: '$pagas'),
              GoalChartLegend(
                  color: Goal52SemanasChart.corPendente,
                  label: tr('Pendentes'),
                  value: '$pendentes'),
              GoalChartLegend(
                  color: Goal52SemanasChart.corSemanaAtual,
                  label: tr('Semana atual')),
            ],
            child: Goal52SemanasChart(
              schedule: schedule,
              paidWeeks: paidWeeks,
              currentWeek: currentWeek,
              color: cor,
            ),
          );

    return LayoutBuilder(builder: (context, c) {
      final largo = c.maxWidth >= 900;
      final pad = largo ? 20.0 : 12.0;
      final children = largo
          ? [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: evolucao),
                const SizedBox(width: 14),
                Expanded(child: porMes),
              ]),
              if (semanas != null) ...[const SizedBox(height: 14), semanas],
            ]
          : [
              evolucao,
              const SizedBox(height: 12),
              porMes,
              if (semanas != null) ...[const SizedBox(height: 12), semanas],
            ];
      return _limitar(ListView(
        padding: EdgeInsets.fromLTRB(pad, 14, pad, 96),
        children: children,
      ));
    });
  }
}

// ------------------------------------------------------------------ peças

class _FiltroChip extends StatelessWidget {
  const _FiltroChip({
    required this.label,
    required this.selected,
    required this.color,
    this.onTap,
    this.icon,
    this.trailing,
  });

  final String label;
  final bool selected;
  final Color color;
  final VoidCallback? onTap;
  final IconData? icon;
  final IconData? trailing;

  @override
  Widget build(BuildContext context) {
    final fg = selected
        ? Colors.white
        : context.appChipIdleLabel;
    final chip = AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      height: 34,
      padding: EdgeInsets.only(left: 12, right: trailing != null ? 6 : 12),
      decoration: BoxDecoration(
        color: selected ? color : context.appChipIdleBg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
            color: selected ? color : context.appChipIdleBorder),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[
          Icon(icon, size: 15, color: fg),
          const SizedBox(width: 5),
        ],
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 160),
          child: Text(trv(label),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 12.5, fontWeight: FontWeight.w800, color: fg)),
        ),
        if (trailing != null) Icon(trailing, size: 18, color: fg),
      ]),
    );
    if (onTap == null) return chip;
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: chip,
    );
  }
}

/// Cabeçalho em gradiente: Retornar + título + resumo + abas.
class _Header extends StatelessWidget {
  const _Header({
    required this.visual,
    required this.title,
    required this.is52,
    required this.currentWeek,
    required this.deposited,
    required this.externalTotal,
    required this.faltam,
    required this.progress,
    required this.target,
    required this.proxima,
    required this.tabs,
    required this.onBack,
  });

  final GoalObjectiveVisual visual;
  final String title;
  final bool is52;
  final int currentWeek;
  final double deposited;
  final double externalTotal;
  final double faltam;
  final double progress;
  final double target;
  final FiftyTwoWeeksWeekEntry? proxima;
  final TabController tabs;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final tiles = <Widget>[
      _tile('Depositado', CurrencyFormats.formatBRL(deposited),
          Icons.savings_rounded),
      if (externalTotal > 0)
        _tile('Vinculado', CurrencyFormats.formatBRL(externalTotal),
            Icons.trending_up_rounded),
      _tile('Faltam', CurrencyFormats.formatBRL(faltam), Icons.flag_rounded),
      if (is52 && proxima != null)
        _tile(
          proxima!.week == currentWeek ? 'Esta semana' : 'Próxima semana',
          '${CurrencyFormats.formatBRL(proxima!.amount)} · S${proxima!.week}',
          Icons.event_rounded,
        ),
    ];
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: visual.gradient,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: [
          BoxShadow(
            color: visual.color.withValues(alpha: 0.3),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: SafeArea(
        bottom: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1180),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 4, 12, 0),
                  child: Row(children: [
                    TextButton.icon(
                      key: const ValueKey('goal-lanc-retornar'),
                      onPressed: onBack,
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white,
                        minimumSize: const Size(48, 44),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      icon: const Icon(Icons.arrow_back_rounded, size: 20),
                      label: Text(tr('Retornar'),
                          style: TextStyle(
                              fontWeight: FontWeight.w800, fontSize: 14)),
                    ),
                    const Spacer(),
                    TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: progress),
                      duration: const Duration(milliseconds: 700),
                      curve: Curves.easeOutCubic,
                      builder: (context, v, _) => Text(
                        trv('${(v * 100).round()}%'),
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 26,
                          height: 1,
                        ),
                      ),
                    ),
                  ]),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 2, 16, 0),
                  child: Row(children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(visual.icon, color: Colors.white, size: 20),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            trv(title),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w900,
                              fontSize: 18,
                            ),
                          ),
                          Text(
                            trv(is52
                                ? tr('Lançamentos · semana {0} de 52 · meta {1}', [currentWeek, CurrencyFormats.formatBRL(target)])
                                : tr('Lançamentos · meta {0}', [CurrencyFormats.formatBRL(target)])),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.88),
                              fontWeight: FontWeight.w600,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ]),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: progress),
                      duration: const Duration(milliseconds: 700),
                      curve: Curves.easeOutCubic,
                      builder: (context, v, _) => LinearProgressIndicator(
                        value: v,
                        minHeight: 8,
                        backgroundColor: Colors.white24,
                        valueColor:
                            const AlwaysStoppedAnimation<Color>(Colors.white),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                  child: LayoutBuilder(builder: (context, c) {
                    final cols = c.maxWidth >= 700 ? tiles.length : 2;
                    const gap = 8.0;
                    final w = (c.maxWidth - gap * (cols - 1)) / cols;
                    return Wrap(
                      spacing: gap,
                      runSpacing: gap,
                      children: [
                        for (final t in tiles) SizedBox(width: w, child: t),
                      ],
                    );
                  }),
                ),
                TabBar(
                  controller: tabs,
                  indicatorColor: Colors.white,
                  indicatorWeight: 3,
                  indicatorSize: TabBarIndicatorSize.label,
                  labelColor: Colors.white,
                  unselectedLabelColor: Colors.white70,
                  dividerColor: Colors.transparent,
                  labelStyle: const TextStyle(
                      fontWeight: FontWeight.w900, fontSize: 13.5),
                  tabs: [
                    Tab(
                      height: 42,
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.list_alt_rounded, size: 18),
                        SizedBox(width: 6),
                        Flexible(
                          child: Text(tr('Lançamentos'),
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                        ),
                      ]),
                    ),
                    Tab(
                      height: 42,
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.insights_rounded, size: 18),
                        SizedBox(width: 6),
                        Flexible(
                          child: Text(tr('Gráficos'),
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                        ),
                      ]),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _tile(String label, String value, IconData icon) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.white24),
        ),
        child: Row(children: [
          Icon(icon, color: Colors.white, size: 16),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(trv(label),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.85),
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700)),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(trv(value),
                      maxLines: 1,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w900)),
                ),
              ],
            ),
          ),
        ]),
      );
}

/// Estado vazio ilustrado com «Depositar».
class _VazioIlustrado extends StatelessWidget {
  const _VazioIlustrado({
    required this.visual,
    required this.titulo,
    required this.texto,
    required this.onDepositar,
    this.icon = Icons.savings_rounded,
  });

  final GoalObjectiveVisual visual;
  final String titulo;
  final String texto;
  final VoidCallback? onDepositar;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: c.maxHeight - 52),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 150,
                    height: 130,
                    child: Stack(alignment: Alignment.center, children: [
                      Container(
                        width: 130,
                        height: 130,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: context.appAccentSurface(visual.color,
                              lightAlpha: 0.12, darkAlpha: 0.25),
                        ),
                      ),
                      Positioned(
                        right: 6,
                        top: 10,
                        child: _bolha(context, 26, Icons.attach_money_rounded),
                      ),
                      Positioned(
                        left: 8,
                        bottom: 14,
                        child: _bolha(context, 22, Icons.trending_up_rounded),
                      ),
                      Container(
                        width: 76,
                        height: 76,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: visual.gradient,
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(24),
                          boxShadow: [
                            BoxShadow(
                              color: visual.color.withValues(alpha: 0.35),
                              blurRadius: 16,
                              offset: const Offset(0, 6),
                            ),
                          ],
                        ),
                        child: Icon(icon, color: Colors.white, size: 40),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 18),
                  Text(trv(titulo),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                          color: context.appTextPrimary)),
                  const SizedBox(height: 6),
                  Text(trv(texto),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: context.appTextSecondary)),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: 240,
                    child: GoalDepositUi.depositPrimaryButton(
                      onPressed: onDepositar,
                      label: tr('Depositar'),
                      icon: Icons.savings_rounded,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    });
  }

  Widget _bolha(BuildContext context, double s, IconData i) => Container(
        width: s,
        height: s,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: context.appSurface,
          border: Border.all(color: visual.color.withValues(alpha: 0.4)),
        ),
        child: Icon(i, size: s * 0.6, color: visual.color),
      );
}
