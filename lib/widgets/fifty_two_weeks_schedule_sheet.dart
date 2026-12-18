import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../constants/currency_formats.dart';
import '../models/user_profile.dart';
import '../services/goal_52_weeks_pdf_service.dart';
import '../services/compartilhar_item_service.dart'
    show kCompartilharDourado, kCompartilharVerde;
import '../services/goal_deposit_service.dart';
import '../theme/app_colors.dart';
import '../theme/theme_context.dart';
import '../utils/fifty_two_weeks_plan.dart';
import '../utils/goal_objective_visuals.dart';
import '../utils/premium_upgrade.dart';
import '../widgets/goal_deposit_edit_sheet.dart';
import '../widgets/goal_deposit_ui.dart';
import '../widgets/keyed_stream_builder.dart';
import '../widgets/goal_52_weeks_summary_panel.dart';
import '../widgets/goal_finance_account_field.dart';
import '../widgets/registrar_deposito_dialog.dart';
import 'arrasta_e_volta.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';
import 'package:controle_total_premium/l10n/erro_amigavel.dart';

/// Exporta PDF depósitos × semanas (painel Início, módulo ou grade) — com preview.
Future<void> exportFiftyTwoWeeksGoalPdf({
  required BuildContext context,
  required QueryDocumentSnapshot<Map<String, dynamic>> goalDoc,
}) async {
  try {
    await Goal52WeeksPdfService.previewFromGoalDoc(
      context: context,
      goalRef: goalDoc.reference,
      goalData: goalDoc.data(),
    );
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(trv('PDF: ${erroAmigavel(e)}'))),
      );
    }
  }
}

Future<void> showFiftyTwoWeeksScheduleSheet({
  required BuildContext context,
  required QueryDocumentSnapshot<Map<String, dynamic>> goalDoc,
  required UserProfile profile,
  required String uid,
  bool depositMode = false,
}) {
  // PRÉVIA TELA CHEIA com «Retornar» no topo (antes era um sheet arrastável).
  return Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => _FiftyTwoWeeksScheduleRoute(
        goalDoc: goalDoc,
        profile: profile,
        uid: uid,
        depositMode: depositMode,
      ),
    ),
  );
}

/// Tela cheia das 52 semanas: dona do rolamento e do botão verde «subir ao
/// topo».
class _FiftyTwoWeeksScheduleRoute extends StatefulWidget {
  const _FiftyTwoWeeksScheduleRoute({
    required this.goalDoc,
    required this.profile,
    required this.uid,
    required this.depositMode,
  });

  final QueryDocumentSnapshot<Map<String, dynamic>> goalDoc;
  final UserProfile profile;
  final String uid;
  final bool depositMode;

  @override
  State<_FiftyTwoWeeksScheduleRoute> createState() =>
      _FiftyTwoWeeksScheduleRouteState();
}

class _FiftyTwoWeeksScheduleRouteState
    extends State<_FiftyTwoWeeksScheduleRoute> {
  final _scroll = ScrollController();
  bool _mostrarTopo = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      final v = _scroll.hasClients && _scroll.offset > 420;
      if (v != _mostrarTopo) setState(() => _mostrarTopo = v);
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
      backgroundColor:
          context.isDarkMode ? context.appScaffold : const Color(0xFFF8FAFC),
      floatingActionButton: _mostrarTopo
          ? Padding(
              padding: EdgeInsets.only(bottom: widget.depositMode ? 150 : 0),
              child: ArrastaEVolta(
                child: FloatingActionButton.small(
                  heroTag: 'metas_52_topo',
                  backgroundColor: kCompartilharVerde,
                  foregroundColor: Colors.white,
                  tooltip: tr('Subir ao topo'),
                  onPressed: () => _scroll.animateTo(0,
                      duration: const Duration(milliseconds: 320),
                      curve: Curves.easeOut),
                  child: const Icon(Icons.keyboard_arrow_up_rounded),
                ),
              ),
            )
          : null,
      body: _FiftyTwoWeeksScheduleBody(
        goalDoc: widget.goalDoc,
        profile: widget.profile,
        uid: widget.uid,
        scrollController: _scroll,
        depositMode: widget.depositMode,
      ),
    );
  }
}

/// Cabeçalho em degradê da cor da meta, com «Retornar» no topo.
Widget _cabecalho52(
  BuildContext context, {
  required List<Color> gradient,
  required IconData icone,
  required String titulo,
  required String subtitulo,
  required VoidCallback onRetornar,
  Widget? trailing,
}) {
  return Container(
    padding: EdgeInsets.fromLTRB(8, MediaQuery.paddingOf(context).top + 6, 12, 18),
    decoration: BoxDecoration(
      gradient: LinearGradient(
        colors: [Color.lerp(gradient.first, Colors.black, 0.22)!, ...gradient],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      borderRadius: const BorderRadius.vertical(bottom: Radius.circular(24)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            TextButton.icon(
              onPressed: onRetornar,
              style: TextButton.styleFrom(
                foregroundColor: Colors.white,
                backgroundColor: Colors.white.withValues(alpha: 0.14),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              icon: const Icon(Icons.arrow_back_rounded),
              label: Text(tr('Retornar'),
                  style: TextStyle(fontWeight: FontWeight.w800)),
            ),
            const Spacer(),
            if (trailing != null) trailing,
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 0, 0),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                      color: kCompartilharDourado.withValues(alpha: 0.7),
                      width: 1.2),
                ),
                child: Icon(icone, color: Colors.white, size: 26),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      trv(titulo),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w900),
                    ),
                    if (subtitulo.isNotEmpty)
                      Text(
                        trv(subtitulo),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.88),
                            fontSize: 12.5,
                            height: 1.25),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

enum _DepositFlowStep { selectWeeks, depositForm }

class _FiftyTwoWeeksScheduleBody extends StatefulWidget {
  const _FiftyTwoWeeksScheduleBody({
    required this.goalDoc,
    required this.profile,
    required this.uid,
    required this.scrollController,
    required this.depositMode,
  });

  final QueryDocumentSnapshot<Map<String, dynamic>> goalDoc;
  final UserProfile profile;
  final String uid;
  final ScrollController scrollController;
  final bool depositMode;

  @override
  State<_FiftyTwoWeeksScheduleBody> createState() =>
      _FiftyTwoWeeksScheduleBodyState();
}

class _FiftyTwoWeeksScheduleBodyState extends State<_FiftyTwoWeeksScheduleBody> {
  final Set<int> _selectedWeeks = {};
  /// Depósitos da meta (última leitura da escuta) — para achar o depósito que
  /// pagou uma semana.
  List<QueryDocumentSnapshot<Map<String, dynamic>>> _contribDocs = const [];
  final TextEditingController _amountCtrl = TextEditingController();
  String? _financeAccountId;
  double? _accountBalance;
  bool _saving = false;
  bool _pdfLoading = false;
  bool _syncingAmountFromSelection = false;
  _DepositFlowStep _depositStep = _DepositFlowStep.selectWeeks;

  @override
  void initState() {
    super.initState();
    final stored = (widget.goalDoc.data()['financeAccountId'] ?? '').toString().trim();
    if (stored.isNotEmpty) _financeAccountId = stored;
    _amountCtrl.addListener(_onAmountFieldChanged);
  }

  @override
  void dispose() {
    _amountCtrl.removeListener(_onAmountFieldChanged);
    _amountCtrl.dispose();
    super.dispose();
  }

  List<int> _paidWeeks(Map<String, dynamic> data) =>
      FiftyTwoWeeksPlan.paidWeeksFromData(data);

  void _onAmountFieldChanged() {
    if (!widget.depositMode || _syncingAmountFromSelection) return;
    final data = widget.goalDoc.data();
    final target = (data['targetAmount'] as num?)?.toDouble() ?? 0;
    final planStart =
        FiftyTwoWeeksPlan.planStartFromData(data) ?? DateTime.now();
    final schedule =
        FiftyTwoWeeksPlan.buildSchedule(target: target, planStart: planStart);
    final amount = CurrencyFormats.parseBRLInput(_amountCtrl.text) ?? 0;
    if (amount <= 0) {
      if (_selectedWeeks.isNotEmpty) {
        setState(() => _selectedWeeks.clear());
      }
      return;
    }
    final auto = FiftyTwoWeeksPlan.weeksForDepositAmount(
      amount: amount,
      schedule: schedule,
      paidWeeks: _paidWeeks(data),
    );
    setState(() {
      _selectedWeeks
        ..clear()
        ..addAll(auto);
    });
  }

  void _syncAmountFromSelection(List<FiftyTwoWeeksWeekEntry> schedule) {
    if (!widget.depositMode || _selectedWeeks.isEmpty) return;
    _syncingAmountFromSelection = true;
    final total = FiftyTwoWeeksPlan.sumWeekAmounts(schedule, _selectedWeeks);
    _amountCtrl.text = CurrencyFormats.formatBRLInput(total);
    _syncingAmountFromSelection = false;
  }

  Future<void> _loadBalance(String? accountId) async {
    if (accountId == null || accountId.isEmpty) {
      if (mounted) setState(() => _accountBalance = null);
      return;
    }
    final bal = await GoalDepositService.accountBalanceAllTime(
      uid: widget.uid,
      financeAccountId: accountId,
    );
    if (mounted) setState(() => _accountBalance = bal);
  }

  Future<void> _toggleWeekPaid(
    int week,
    double amount,
    Map<String, dynamic> data,
  ) async {
    if (widget.depositMode) return;
    if (!widget.profile.hasActiveLicense) {
      mostrarAvisoSeLicencaInativa(context, widget.profile);
      return;
    }
    final paid = List<int>.from(_paidWeeks(data));
    if (paid.contains(week)) {
      await _onPaidWeekTapped(week, paid, data);
      return;
    }
    final title = (data['title'] ?? 'Objetivo').toString();
    final goalAccountId = (data['financeAccountId'] ?? '').toString().trim();
    await showRegistrarDepositoDialog(
      context: context,
      goalRef: widget.goalDoc.reference,
      goalId: widget.goalDoc.id,
      goalTitle: title,
      uid: widget.uid,
      profile: widget.profile,
      initialAmount: amount,
      weekNumbers: [week],
      initialFinanceAccountId: goalAccountId.isEmpty ? null : goalAccountId,
    );
  }

  /// Semana paga tocada: antes só tirava a semana de `weeksPaid` e o dinheiro
  /// continuava contado (progresso incoerente). Agora a semana só sai junto
  /// com o depósito que a pagou — o usuário escolhe editar ou excluir esse
  /// depósito (o lançamento do Financeiro ligado acompanha) e as semanas são
  /// recalculadas. Semana marcada sem depósito (dado antigo) pode ser
  /// desmarcada direto.
  Future<void> _onPaidWeekTapped(
    int week,
    List<int> paid,
    Map<String, dynamic> data,
  ) async {
    QueryDocumentSnapshot<Map<String, dynamic>>? owner;
    for (final c in _contribDocs) {
      if (GoalDepositService.weeksFromContribData(c.data()).contains(week)) {
        owner = c;
        break;
      }
    }
    if (owner == null) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr('Desmarcar semana {0}?', [week])),
          content: Text(
            tr('Nenhum depósito registrado cobre esta semana. Ela será só '
            'desmarcada — nenhum valor muda.'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('Voltar')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr('Desmarcar')),
            ),
          ],
        ),
      );
      if (ok != true) return;
      paid.remove(week);
      await widget.goalDoc.reference.update({'weeksPaid': paid});
      return;
    }
    final c = owner.data();
    final amount = ((c['amount'] as num?) ?? 0).toDouble().abs();
    final ts = c['date'];
    final when = ts is Timestamp
        ? DateFormat('dd/MM/yyyy', 'pt_BR').format(ts.toDate())
        : '';
    final weeks = GoalDepositService.weeksFromContribData(c);
    final linked = (c['transactionId'] ?? '').toString().trim().isNotEmpty;
    if (!mounted) return;
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Semana {0} já está paga', [week])),
        content: Text(
          trv('Ela foi paga pelo depósito de ${CurrencyFormats.formatBRL(amount)}'
          '${when.isEmpty ? '' : ' em $when'}'
          '${weeks.length > 1 ? ' (semanas ${weeks.join(', ')})' : ''}.\n\n'
          'Para desmarcar, edite o valor ou exclua esse depósito'
          '${linked ? ' — o lançamento ligado no Financeiro acompanha' : ''}. '
          'As semanas são recalculadas em seguida.'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr('Voltar')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'edit'),
            child: Text(tr('Editar depósito')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () => Navigator.pop(ctx, 'delete'),
            child: Text(tr('Excluir depósito')),
          ),
        ],
      ),
    );
    if (!mounted || action == null) return;
    try {
      if (action == 'edit') {
        final salvo = await showGoalDepositEditSheet(
          context: context,
          contribDoc: owner,
          goalDoc: widget.goalDoc,
          uid: widget.uid,
          goalTitle: (data['title'] ?? 'Objetivo').toString(),
          initialAccountId: (c['financeAccountId'] ?? '').toString(),
        );
        if (salvo && mounted) {
          ScaffoldMessenger.of(context)
            ..clearSnackBars()
            ..showSnackBar(SnackBar(
                content: Text(tr('Depósito atualizado. Semanas recalculadas.'))));
        }
      } else if (action == 'delete') {
        await GoalDepositService.deleteDeposit(
          uid: widget.uid,
          contribDoc: owner,
          goalRef: widget.goalDoc.reference,
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(tr('Depósito excluído e semanas recalculadas.'))),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(trv('Erro: ${erroAmigavel(e)}'))),
        );
      }
    }
  }

  void _toggleSelection(int week, List<FiftyTwoWeeksWeekEntry> schedule, List<int> paid) {
    if (paid.contains(week)) return;
    setState(() {
      if (_selectedWeeks.contains(week)) {
        _selectedWeeks.remove(week);
      } else {
        _selectedWeeks.add(week);
      }
      _syncAmountFromSelection(schedule);
    });
  }

  void _selectAllPending(List<FiftyTwoWeeksWeekEntry> schedule, List<int> paid) {
    setState(() {
      _selectedWeeks
        ..clear()
        ..addAll(
          schedule.map((e) => e.week).where((w) => !paid.contains(w)),
        );
      _syncAmountFromSelection(schedule);
    });
  }

  void _clearSelection() {
    setState(() {
      _selectedWeeks.clear();
      _syncingAmountFromSelection = true;
      _amountCtrl.clear();
      _syncingAmountFromSelection = false;
    });
  }

  void _openDepositForm({bool fromDirectAmount = false}) {
    if (!fromDirectAmount && _selectedWeeks.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Selecione ao menos uma semana na lista.'))),
      );
      return;
    }
    setState(() => _depositStep = _DepositFlowStep.depositForm);
  }

  void _backToWeekSelection() {
    setState(() => _depositStep = _DepositFlowStep.selectWeeks);
  }

  Future<void> _exportPdf() async {
    setState(() => _pdfLoading = true);
    try {
      await Goal52WeeksPdfService.previewFromGoalDoc(
        context: context,
        goalRef: widget.goalDoc.reference,
        goalData: widget.goalDoc.data(),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(trv('PDF: ${erroAmigavel(e)}'))),
        );
      }
    } finally {
      if (mounted) setState(() => _pdfLoading = false);
    }
  }

  Future<void> _registrarDepositoSelecionado(
    List<FiftyTwoWeeksWeekEntry> schedule,
    Map<String, dynamic> data,
  ) async {
    if (!widget.profile.hasActiveLicense) {
      mostrarAvisoSeLicencaInativa(context, widget.profile);
      return;
    }
    final amount = CurrencyFormats.parseBRLInput(_amountCtrl.text) ?? 0;
    if (amount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Informe um valor maior que zero.'))),
      );
      return;
    }
    // Sem semana selecionada (valor menor que a próxima semana) o depósito
    // vale mesmo assim: o dinheiro fica guardado e completa a semana depois.
    setState(() => _saving = true);
    try {
      final title = (data['title'] ?? 'Objetivo').toString();
      final weekCount = _selectedWeeks.length;
      await GoalDepositService.saveDeposit(
        uid: widget.uid,
        goalRef: widget.goalDoc.reference,
        goalId: widget.goalDoc.id,
        goalTitle: title,
        amount: amount,
        date: DateTime.now(),
        financeAccountId: _financeAccountId,
        weekNumbers: _selectedWeeks.toList()..sort(),
      );
      if (!mounted) return;
      setState(() {
        _selectedWeeks.clear();
        _amountCtrl.clear();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            trv(weekCount == 0
                ? 'Depósito de ${CurrencyFormats.formatBRL(amount)} guardado — '
                    'completa a próxima semana quando somar o valor dela.'
                : 'Depósito de ${CurrencyFormats.formatBRL(amount)} registrado '
                    '($weekCount semana${weekCount == 1 ? '' : 's'}).'),
          ),
        ),
      );
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(trv('Erro: ${erroAmigavel(e)}'))),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _weekListTile({
    required FiftyTwoWeeksWeekEntry entry,
    required bool isPaid,
    required bool isSelected,
    required bool isCurrent,
    required bool isPast,
    required Color accent,
    required List<Color> gradient,
    required List<FiftyTwoWeeksWeekEntry> schedule,
    required List<int> paid,
  }) {
    final dateLabel = DateFormat('dd/MM/yyyy', 'pt_BR').format(entry.dueDate);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: widget.depositMode
              ? () => _toggleSelection(entry.week, schedule, paid)
              : () => _toggleWeekPaid(entry.week, entry.amount, widget.goalDoc.data()),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: isPaid
                  ? AppColors.success.withValues(alpha: 0.1)
                  : isSelected
                      ? accent.withValues(alpha: 0.12)
                      : (context.isDarkMode
                          ? context.appSurface
                          : Colors.white),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isPaid
                    ? AppColors.success.withValues(alpha: 0.65)
                    : isSelected
                        ? accent
                        : isCurrent
                            ? accent.withValues(alpha: 0.55)
                            : isPast && !isPaid
                                ? AppColors.error.withValues(alpha: 0.35)
                                : context.appChipIdleBorder,
                width: isSelected || isCurrent ? 2 : 1,
              ),
              boxShadow: [
                BoxShadow(
                  color: (isSelected ? accent : Colors.black).withValues(alpha: isSelected ? 0.12 : 0.04),
                  blurRadius: isSelected ? 10 : 6,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: isPaid
                          ? [AppColors.success, AppColors.success.withValues(alpha: 0.75)]
                          : gradient,
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    trv('S${entry.week}'),
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                      fontSize: 14,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('Semana {0}', [entry.week]),
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 14,
                          color: isPaid
                              ? AppColors.success
                              : (context.isDarkMode
                                  ? context.appTextPrimary
                                  : const Color(0xFF0B1B4B)),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        trv(dateLabel),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: context.isDarkMode
                              ? context.appTextSecondary
                              : Colors.grey.shade600,
                        ),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      CurrencyFormats.formatBRL(entry.amount),
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 15,
                        color: isPaid ? AppColors.success : accent,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Icon(
                      isPaid
                          ? Icons.check_circle_rounded
                          : isSelected
                              ? Icons.check_box_rounded
                              : isCurrent
                                  ? Icons.radio_button_checked_rounded
                                  : Icons.circle_outlined,
                      size: 20,
                      color: isPaid
                          ? AppColors.success
                          : isSelected
                              ? accent
                              : isCurrent
                                  ? accent.withValues(alpha: 0.7)
                                  : (context.isDarkMode
                                      ? context.appTextMuted
                                      : Colors.grey.shade400),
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

  static const Color _depositGreen = Color(0xFF16A34A);
  static const List<Color> _depositGradient = [
    Color(0xFF22C55E),
    Color(0xFF16A34A),
  ];

  Widget _selectionStickyBar({
    required List<FiftyTwoWeeksWeekEntry> schedule,
    required Color accent,
    required List<Color> gradient,
  }) {
    final selectedTotal =
        FiftyTwoWeeksPlan.sumWeekAmounts(schedule, _selectedWeeks);
    final count = _selectedWeeks.length;
    final navBottom = MediaQuery.viewPaddingOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: navBottom > 0 ? navBottom + 4 : 10),
      child: Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: BoxDecoration(
        color: context.isDarkMode ? context.appSurface : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        boxShadow: [
          BoxShadow(
            color: _depositGreen.withValues(alpha: 0.22),
            blurRadius: 20,
            offset: const Offset(0, -6),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: _depositGradient),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        trv(count == 0
                            ? 'Nenhuma semana para depositar'
                            : '$count semana${count == 1 ? '' : 's'} para depositar'),
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        trv(count == 0
                            ? tr('Toque nas semanas da lista acima')
                            : tr('Total para depositar')),
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.88),
                          fontWeight: FontWeight.w600,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  CurrencyFormats.formatBRL(selectedTotal),
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 20,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          GoalDepositUi.depositPrimaryButton(
            onPressed: count == 0 ? null : () => _openDepositForm(),
            label: tr('Depositar'),
            icon: Icons.savings_rounded,
          ),
        ],
      ),
    ),
    );
  }

  Widget _depositFormPage({
    required List<FiftyTwoWeeksWeekEntry> schedule,
    required Map<String, dynamic> data,
    required Color accent,
    required List<Color> gradient,
  }) {
    final selectedTotal =
        FiftyTwoWeeksPlan.sumWeekAmounts(schedule, _selectedWeeks);
    return SingleChildScrollView(
      controller: widget.scrollController,
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: gradient),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('Registrar depósito'),
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  tr('{0} semana(s) - {1}', [_selectedWeeks.length, CurrencyFormats.formatBRL(selectedTotal)]),
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.9),
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          GoalDepositAmountField(
            controller: _amountCtrl,
            label: tr('Valor do depósito'),
            hint: 'Digite o valor',
            onChanged: (_) => _onAmountFieldChanged(),
          ),
          const SizedBox(height: 6),
          Text(
            tr('Digite o valor depositado — o app ajusta as semanas automaticamente.'),
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: context.isDarkMode
                  ? context.appTextSecondary
                  : Colors.grey.shade700,
            ),
          ),
          const SizedBox(height: 14),
          GoalFinanceAccountField(
            uid: widget.uid,
            selectedAccountId: _financeAccountId,
            onChanged: (v) {
              setState(() => _financeAccountId = v);
              _loadBalance(v);
            },
          ),
          if (_accountBalance != null) ...[
            const SizedBox(height: 8),
            Text(
              tr('Saldo atual: {0}', [CurrencyFormats.formatBRL(_accountBalance!)]),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: Colors.teal.shade700,
              ),
            ),
          ],
          const SizedBox(height: 18),
          GoalDepositUi.depositPrimaryButton(
            onPressed: _saving ? null : () => _registrarDepositoSelecionado(schedule, data),
            label: trv(_saving ? tr('Registrando...') : tr('Depositar')),
            icon: Icons.savings_rounded,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Escutas guardadas no estado: rebuild (digitar valor, marcar semana) não
    // reabre a consulta no Firestore.
    final goalRef = widget.goalDoc.reference;
    return KeyedStreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      streamKey: goalRef.path,
      create: () => goalRef.snapshots(),
      builder: (context, goalSnap) {
        final data = goalSnap.data?.data() ?? widget.goalDoc.data();
        return KeyedStreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          streamKey: '${goalRef.path}/contributions',
          create: () => goalRef.collection('contributions').snapshots(),
          builder: (context, contribSnap) {
            _contribDocs = contribSnap.data?.docs ?? const [];
            var deposited = 0.0;
            for (final d in _contribDocs) {
              deposited += (d.data()['amount'] as num?)?.toDouble() ?? 0;
            }
            return _buildScheduleContent(data, deposited);
          },
        );
      },
    );
  }

  Widget _buildScheduleContent(Map<String, dynamic> data, double deposited) {
        final title = (data['title'] ?? 'Objetivo').toString();
        final target = (data['targetAmount'] as num?)?.toDouble() ?? 0;
        final visual = goalVisualForData(data);
        final planStart =
            FiftyTwoWeeksPlan.planStartFromData(data) ?? DateTime.now();
        final schedule =
            FiftyTwoWeeksPlan.buildSchedule(target: target, planStart: planStart);
        final monthGroups = FiftyTwoWeeksPlan.groupScheduleByMonth(schedule);
        final currentWeek = FiftyTwoWeeksPlan.currentWeekNumber(planStart);
        final paid = _paidWeeks(data);
        final paidCount = paid.length;
        final inDepositForm = widget.depositMode &&
            _depositStep == _DepositFlowStep.depositForm;
        final inWeekSelection = widget.depositMode &&
            _depositStep == _DepositFlowStep.selectWeeks;
        final navBottom = MediaQuery.viewPaddingOf(context).bottom;
        final bottomPad = inWeekSelection ? 168.0 + navBottom : 24.0;

        if (inDepositForm) {
          return Container(
            color: context.isDarkMode
                ? context.appScaffold
                : const Color(0xFFF8FAFC),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // «Retornar» aqui volta às semanas (não fecha a tela).
                _cabecalho52(
                  context,
                  gradient: visual.gradient,
                  icone: Icons.savings_rounded,
                  titulo: tr('Registrar depósito'),
                  subtitulo: trv(title),
                  onRetornar: _backToWeekSelection,
                ),
                Expanded(
                  child: _depositFormPage(
                    schedule: schedule,
                    data: data,
                    accent: visual.color,
                    gradient: visual.gradient,
                  ),
                ),
              ],
            ),
          );
        }

        return Container(
          color: context.isDarkMode
              ? context.appScaffold
              : const Color(0xFFF8FAFC),
          child: Stack(
            children: [
              CustomScrollView(
                controller: widget.scrollController,
                slivers: [
                  SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _cabecalho52(
                          context,
                          gradient: visual.gradient,
                          icone: visual.icon,
                          titulo: trv(widget.depositMode
                              ? tr('Semanas para depositar')
                              : tr('Projeto 52 semanas')),
                          subtitulo: trv(title),
                          onRetornar: () => Navigator.of(context).maybePop(),
                          trailing: _pdfLoading
                              ? const Padding(
                                  padding: EdgeInsets.all(10),
                                  child: SizedBox(
                                    width: 22,
                                    height: 22,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2, color: Colors.white),
                                  ),
                                )
                              : IconButton(
                                  tooltip: tr('Exportar PDF'),
                                  onPressed: _exportPdf,
                                  style: IconButton.styleFrom(
                                    backgroundColor:
                                        Colors.white.withValues(alpha: 0.14),
                                    foregroundColor: Colors.white,
                                  ),
                                  icon: const Icon(
                                      Icons.picture_as_pdf_rounded),
                                ),
                        ),
                        const SizedBox(height: 14),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 18),
                          child: Goal52WeeksSummaryPanel(
                            target: target,
                            deposited: deposited,
                            paidWeeks: paidCount,
                            currentWeek: currentWeek,
                            gradient: visual.gradient,
                          ),
                        ),
                        if (inWeekSelection) ...[
                          const SizedBox(height: 10),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 18),
                            child: GoalDepositUi.depositPrimaryButton(
                              onPressed: () => _openDepositForm(fromDirectAmount: true),
                              label: tr('Informar valor direto'),
                              icon: Icons.payments_rounded,
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(18, 10, 18, 0),
                            child: Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton.icon(
                                    onPressed: () => _selectAllPending(schedule, paid),
                                    icon: const Icon(Icons.select_all_rounded, size: 18),
                                    label: Text(tr('Todas pendentes')),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: OutlinedButton.icon(
                                    onPressed: _clearSelection,
                                    icon: const Icon(Icons.clear_all_rounded, size: 18),
                                    label: Text(tr('Limpar')),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
                            child: Text(
                              tr('Toque nas semanas para marcar. O total aparece embaixo.'),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: context.isDarkMode
                                    ? context.appTextSecondary
                                    : Colors.grey.shade700,
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 8),
                      ],
                    ),
                  ),
                  for (final group in monthGroups) ...[
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(18, 10, 18, 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                              trv(group.label),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: 14,
                                color: context.isDarkMode
                                    ? context.appTextPrimary
                                    : const Color(0xFF0B1B4B),
                              ),
                            ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              tr('{0} sem. - {1}', [group.weeks.length, CurrencyFormats.formatBRL(group.weeks.fold<double>(0, (s, e) => s + e.amount))]),
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 11,
                                color: context.isDarkMode
                                    ? context.appTextSecondary
                                    : Colors.grey.shade700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      sliver: SliverList(
                        delegate: SliverChildBuilderDelegate(
                          (context, i) {
                            final entry = group.weeks[i];
                            final isPaid = paid.contains(entry.week);
                            final isSelected = _selectedWeeks.contains(entry.week);
                            final isCurrent = entry.week == currentWeek;
                            final isPast = entry.week < currentWeek;
                            return _weekListTile(
                              entry: entry,
                              isPaid: isPaid,
                              isSelected: isSelected,
                              isCurrent: isCurrent,
                              isPast: isPast,
                              accent: visual.color,
                              gradient: visual.gradient,
                              schedule: schedule,
                              paid: paid,
                            );
                          },
                          childCount: group.weeks.length,
                        ),
                      ),
                    ),
                  ],
                  SliverToBoxAdapter(child: SizedBox(height: bottomPad)),
                ],
              ),
              if (inWeekSelection)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: _selectionStickyBar(
                    schedule: schedule,
                    accent: visual.color,
                    gradient: visual.gradient,
                  ),
                ),
            ],
          ),
        );
  }
}
