import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../constants/currency_formats.dart';
import '../constants/date_time_formats.dart';
import '../constants/finance_account_visuals.dart';
import '../constants/finance_category_visuals.dart';
import '../models/finance_account.dart';
import '../models/user_profile.dart';
import '../theme/app_colors.dart';
import '../theme/theme_context.dart';
import 'finance_transaction_sort_bar.dart';
import '../utils/finance_shared_stream.dart';
import '../utils/finance_account_balance_utils.dart';
import '../utils/finance_fatura_transaction_sort.dart';
import '../utils/finance_category_grouping.dart';
import '../utils/finance_line_opening.dart';
import '../utils/finance_transactions_hub.dart';
import '../utils/finance_transactions_realtime.dart';
import '../utils/firestore_user_doc_id.dart';
import '../utils/premium_upgrade.dart';
import '../widgets/app_bar_chart.dart';
import 'finance_category_pie_panel.dart';
import '../widgets/finance_bank_brand_thumb.dart';
import '../widgets/finance_confirm_payment_sheet.dart';
import '../widgets/finance_premium_ui.dart';
import '../widgets/agenda_period_filter_bar.dart' show agendaParseBrDateInput;
import '../widgets/fast_text_field.dart';
import '../widgets/finance_transaction_list_tile.dart';
import '../widgets/skeleton_loader.dart';
import '../screens/report_preview_screen.dart';
import '../services/relatorio_service.dart';
import '../utils/pdf_financeiro_super_extrato.dart';
import 'navy_back_app_bar.dart';
import 'acoes_card.dart' show confirmarExclusaoPadrao;
import 'pdf_financeiro_formato_sheet.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';
import 'package:controle_total_premium/l10n/erro_amigavel.dart';

/// Painel da fatura do cartão: lançamentos, seleção parcial e pagamento pelo banco de débito.
class FinanceCreditCardFaturaSheet extends StatefulWidget {
  final String uid;
  final UserProfile profile;
  final FinanceAccount cardAccount;
  final List<FinanceAccount> allAccounts;
  final Set<String> optimisticPaidIds;
  final Future<void> Function(
    BuildContext context,
    List<String> docIds, {
    required FinanceConfirmPaymentSheetResult result,
    required String cardAccountId,
  }) onConfirmFaturaPayment;
  final Future<void> Function(
    BuildContext context,
    String docId,
    Map<String, dynamic> current,
    String type,
  ) onEditTransaction;
  final Future<void> Function(BuildContext context, String docId) onDeleteTransaction;
  final Future<void> Function(BuildContext context, List<String> docIds) onDeleteBatch;
  final Future<void> Function(BuildContext context, String docId) onAttachReceipt;

  const FinanceCreditCardFaturaSheet({
    super.key,
    required this.uid,
    required this.profile,
    required this.cardAccount,
    required this.allAccounts,
    required this.onConfirmFaturaPayment,
    required this.onEditTransaction,
    required this.onDeleteTransaction,
    required this.onDeleteBatch,
    required this.onAttachReceipt,
    this.optimisticPaidIds = const {},
  });

  static Future<void> show(
    BuildContext context, {
    required String uid,
    required UserProfile profile,
    required FinanceAccount cardAccount,
    required List<FinanceAccount> allAccounts,
    required Set<String> optimisticPaidIds,
    required Future<void> Function(
      BuildContext context,
      List<String> docIds, {
      required FinanceConfirmPaymentSheetResult result,
      required String cardAccountId,
    }) onConfirmFaturaPayment,
    required Future<void> Function(
      BuildContext context,
      String docId,
      Map<String, dynamic> current,
      String type,
    ) onEditTransaction,
    required Future<void> Function(BuildContext context, String docId) onDeleteTransaction,
    required Future<void> Function(BuildContext context, List<String> docIds) onDeleteBatch,
    required Future<void> Function(BuildContext context, String docId) onAttachReceipt,
  }) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => FinanceCreditCardFaturaSheet(
          uid: uid,
          profile: profile,
          cardAccount: cardAccount,
          allAccounts: allAccounts,
          optimisticPaidIds: optimisticPaidIds,
          onConfirmFaturaPayment: onConfirmFaturaPayment,
          onEditTransaction: onEditTransaction,
          onDeleteTransaction: onDeleteTransaction,
          onDeleteBatch: onDeleteBatch,
          onAttachReceipt: onAttachReceipt,
        ),
      ),
    );
  }

  @override
  State<FinanceCreditCardFaturaSheet> createState() => _FinanceCreditCardFaturaSheetState();
}

class _FinanceCreditCardFaturaSheetState extends State<FinanceCreditCardFaturaSheet> {
  bool _selectionMode = false;
  final Set<String> _selectedIds = {};
  bool _confirming = false;
  bool _deleting = false;
  FinanceFaturaTxSortMode _sortMode = FinanceFaturaTxSortMode.dateDesc;

  /// Filtros internos do preview — não alteram o painel Financeiro.
  String _periodMode = 'Abertos';
  /// all | pending | paid — padrão abertos no modo Abertos; todos nos demais.
  String _statusFilter = 'pending';
  String? _categoryFilter;
  late DateTime _from;
  late DateTime _to;
  List<QueryDocumentSnapshot<Map<String, dynamic>>>? _periodDocs;
  bool _periodLoading = false;
  Object? _periodError;
  late final ScrollController _scrollController;
  late final TextEditingController _startDateCtrl;
  late final TextEditingController _endDateCtrl;

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController();
    final now = DateTime.now();
    _from = DateTime(now.year, now.month, 1);
    _to = DateTime(now.year, now.month + 1, 0, 23, 59, 59);
    _startDateCtrl = TextEditingController(text: DateTimeFormats.formatDate(_from));
    _endDateCtrl = TextEditingController(text: DateTimeFormats.formatDate(_to));
    FinanceTransactionsHub.revision.addListener(_onHubRevision);
    unawaited(_reloadDocs());
  }

  @override
  void dispose() {
    FinanceTransactionsHub.revision.removeListener(_onHubRevision);
    _scrollController.dispose();
    _startDateCtrl.dispose();
    _endDateCtrl.dispose();
    super.dispose();
  }

  void _syncDateFieldsToControllers() {
    _startDateCtrl.text = DateTimeFormats.formatDate(_from);
    _endDateCtrl.text = DateTimeFormats.formatDate(_to);
  }

  void _onHubRevision() {
    unawaited(_reloadDocs());
  }

  bool get _isAbertosMode => _periodMode == 'Abertos';

  bool _isPendingDoc(QueryDocumentSnapshot<Map<String, dynamic>> doc) =>
      (doc.data()['status'] ?? 'paid').toString() == 'pending';

  bool _isPaidDoc(QueryDocumentSnapshot<Map<String, dynamic>> doc) => !_isPendingDoc(doc);

  DateTime get _rangeStart => DateTime(_from.year, _from.month, _from.day);

  DateTime get _rangeEnd => _to;

  /// Pagos entram no período pela data de pagamento (paidAt), não pela compra no cartão.
  bool _docPaidInSelectedPeriod(Map<String, dynamic> d) {
    final paidTs = d['paidAt'];
    if (paidTs is Timestamp) {
      final p = paidTs.toDate();
      return !p.isBefore(_rangeStart) && !p.isAfter(_rangeEnd);
    }
    final eff = FinanceLineOpening.effectiveDateTimeFromMap(d);
    if (eff == null) return false;
    return !eff.isBefore(_rangeStart) && !eff.isAfter(_rangeEnd);
  }

  bool _docPendingInSelectedPeriod(Map<String, dynamic> d) {
    final eff = FinanceLineOpening.effectiveDateTimeFromMap(d);
    if (eff == null) return false;
    return !eff.isBefore(_rangeStart) && !eff.isAfter(_rangeEnd);
  }

  List<QueryDocumentSnapshot<Map<String, dynamic>>> _paidDocsInPeriod(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> periodDocs,
  ) {
    return periodDocs.where((doc) => _isPaidDoc(doc) && _docPaidInSelectedPeriod(doc.data())).toList();
  }

  List<QueryDocumentSnapshot<Map<String, dynamic>>> _pendingDocsForView({
    required List<QueryDocumentSnapshot<Map<String, dynamic>>> periodDocs,
    List<QueryDocumentSnapshot<Map<String, dynamic>>>? pendingDocs,
  }) {
    if (_isAbertosMode) {
      return pendingDocs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[];
    }
    return periodDocs
        .where((doc) => _isPendingDoc(doc) && _docPendingInSelectedPeriod(doc.data()))
        .toList();
  }

  /// Stream de pendentes no modo Abertos (exceto quando só Pagos).
  bool get _needsPendingStream => _isAbertosMode && _statusFilter != 'paid';

  List<QueryDocumentSnapshot<Map<String, dynamic>>> _mergeDocsById(
    Iterable<QueryDocumentSnapshot<Map<String, dynamic>>> a,
    Iterable<QueryDocumentSnapshot<Map<String, dynamic>>> b,
  ) {
    final map = <String, QueryDocumentSnapshot<Map<String, dynamic>>>{};
    for (final d in a) {
      map[d.id] = d;
    }
    for (final d in b) {
      map[d.id] = d;
    }
    return map.values.toList();
  }

  List<QueryDocumentSnapshot<Map<String, dynamic>>> _sourceDocs({
    required List<QueryDocumentSnapshot<Map<String, dynamic>>> periodDocs,
    List<QueryDocumentSnapshot<Map<String, dynamic>>>? pendingDocs,
  }) {
    final paidInPeriod = _paidDocsInPeriod(periodDocs);
    final pending = _pendingDocsForView(periodDocs: periodDocs, pendingDocs: pendingDocs);

    if (_statusFilter == 'pending') return pending;
    if (_statusFilter == 'paid') return paidInPeriod;
    if (_isAbertosMode) return _mergeDocsById(pending, paidInPeriod);
    return periodDocs;
  }

  List<QueryDocumentSnapshot<Map<String, dynamic>>> _applyCategoryFilter(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) {
    final cat = _categoryFilter?.trim();
    if (cat == null || cat.isEmpty) return docs;
    return docs.where((d) => (d.data()['category'] ?? '').toString().trim() == cat).toList();
  }

  List<QueryDocumentSnapshot<Map<String, dynamic>>> _chartDocs({
    required List<QueryDocumentSnapshot<Map<String, dynamic>>> periodDocs,
    List<QueryDocumentSnapshot<Map<String, dynamic>>>? pendingDocs,
  }) {
    final paidInPeriod = _paidDocsInPeriod(periodDocs);
    final pending = _pendingDocsForView(periodDocs: periodDocs, pendingDocs: pendingDocs);

    if (_statusFilter == 'paid') return paidInPeriod;
    if (_statusFilter == 'pending') return pending;
    if (_isAbertosMode) return _mergeDocsById(pending, paidInPeriod);
    return periodDocs;
  }

  List<String> _categoryOptions(List<QueryDocumentSnapshot<Map<String, dynamic>>> docs) {
    final cats = <String>{};
    for (final d in docs) {
      final c = (d.data()['category'] ?? '').toString().trim();
      if (c.isNotEmpty) cats.add(c);
    }
    final list = cats.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return list;
  }

  void _applyPeriodMode(String mode) {
    final now = DateTime.now();
    setState(() {
      _periodMode = mode;
      _selectionMode = false;
      _selectedIds.clear();
      _categoryFilter = null;
      _statusFilter = mode == 'Abertos' ? 'pending' : 'all';
      if (mode == 'Mensal') {
        _from = DateTime(now.year, now.month, 1);
        _to = DateTime(now.year, now.month + 1, 0, 23, 59, 59);
      } else if (mode == 'Anual') {
        _from = DateTime(now.year, 1, 1);
        _to = DateTime(now.year, 12, 31, 23, 59, 59);
      } else if (mode == 'Abertos') {
        _from = DateTime(now.year, now.month, 1);
        _to = DateTime(now.year, now.month + 1, 0, 23, 59, 59);
      } else if (mode == 'Período') {
        // Mantém o intervalo atual; usuário ajusta nos campos ou no calendário.
      }
      _syncDateFieldsToControllers();
    });
    if (mode != 'Período') {
      unawaited(_reloadDocs());
    }
  }

  Future<void> _pickDateForRange({required bool isStart}) async {
    final initial = isStart ? _from : _to;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      helpText: isStart ? 'Data inicial' : 'Data final',
      fieldHintText: 'dd/mm/aaaa',
      fieldLabelText: isStart ? 'Início' : 'Fim',
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (isStart) {
        _from = DateTime(picked.year, picked.month, picked.day);
        if (_to.isBefore(_from)) {
          _to = DateTime(picked.year, picked.month, picked.day, 23, 59, 59);
        }
      } else {
        _to = DateTime(picked.year, picked.month, picked.day, 23, 59, 59);
        if (_to.isBefore(_from)) {
          _from = DateTime(picked.year, picked.month, picked.day);
        }
      }
      _periodMode = 'Período';
      _statusFilter = 'all';
      _selectionMode = false;
      _selectedIds.clear();
      _categoryFilter = null;
      _syncDateFieldsToControllers();
    });
    unawaited(_reloadDocs());
  }

  void _applyManualDateRange() {
    final parsedFrom = agendaParseBrDateInput(_startDateCtrl.text);
    final parsedTo = agendaParseBrDateInput(_endDateCtrl.text);
    if (parsedFrom == null || parsedTo == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr('Data inválida. Use dd/mm/aaaa (ex.: 15/05/2026).')),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    var start = DateTime(parsedFrom.year, parsedFrom.month, parsedFrom.day);
    var end = DateTime(parsedTo.year, parsedTo.month, parsedTo.day, 23, 59, 59);
    if (end.isBefore(start)) {
      final tmp = start;
      start = DateTime(end.year, end.month, end.day);
      end = DateTime(tmp.year, tmp.month, tmp.day, 23, 59, 59);
    }
    setState(() {
      _from = start;
      _to = end;
      _periodMode = 'Período';
      _statusFilter = 'all';
      _selectionMode = false;
      _selectedIds.clear();
      _categoryFilter = null;
      _syncDateFieldsToControllers();
    });
    unawaited(_reloadDocs());
  }

  Widget _faturaDateField({
    required String label,
    required TextEditingController controller,
    required VoidCallback onCalendar,
    required VoidCallback onSubmitted,
  }) {
    return FastTextField(
      controller: controller,
      keyboardType: TextInputType.datetime,
      textInputAction: TextInputAction.done,
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp(r'[\d/]')),
        LengthLimitingTextInputFormatter(10),
      ],
      // Fonte um pouco menor, padding e ícone compactos: «01/10/2026» cabe
      // inteiro mesmo com os dois campos lado a lado (era «01/10/202…»).
      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      decoration: InputDecoration(
        isDense: true,
        labelText: trv(label),
        hintText: tr('dd/mm/aaaa'),
        contentPadding: const EdgeInsets.fromLTRB(10, 12, 0, 12),
        suffixIconConstraints: const BoxConstraints(minWidth: 34, minHeight: 34),
        filled: true,
        fillColor: AppColors.primary.withValues(alpha: 0.06),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: AppColors.primary.withValues(alpha: 0.18)),
        ),
        suffixIcon: IconButton(
          tooltip: tr('Calendário'),
          onPressed: onCalendar,
          padding: EdgeInsets.zero,
          visualDensity: VisualDensity.compact,
          constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
          icon: const Icon(Icons.calendar_month_rounded, size: 18),
        ),
      ),
      onSubmitted: (_) => onSubmitted(),
    );
  }

  Widget _periodDateRangeEditor() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final narrow = constraints.maxWidth < 300;
        final fields = narrow
            ? Column(
                children: [
                  _faturaDateField(
                    label: tr('Data inicial'),
                    controller: _startDateCtrl,
                    onCalendar: () => unawaited(_pickDateForRange(isStart: true)),
                    onSubmitted: _applyManualDateRange,
                  ),
                  const SizedBox(height: 8),
                  _faturaDateField(
                    label: tr('Data final'),
                    controller: _endDateCtrl,
                    onCalendar: () => unawaited(_pickDateForRange(isStart: false)),
                    onSubmitted: _applyManualDateRange,
                  ),
                ],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _faturaDateField(
                      label: tr('Data inicial'),
                      controller: _startDateCtrl,
                      onCalendar: () => unawaited(_pickDateForRange(isStart: true)),
                      onSubmitted: _applyManualDateRange,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _faturaDateField(
                      label: tr('Data final'),
                      controller: _endDateCtrl,
                      onCalendar: () => unawaited(_pickDateForRange(isStart: false)),
                      onSubmitted: _applyManualDateRange,
                    ),
                  ),
                ],
              );
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: context.isDarkMode ? context.appSurface : Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: context.appChipIdleBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.date_range_rounded, size: 18, color: AppColors.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        trv(_isAbertosMode && _statusFilter == 'pending'
                            ? tr('Período (pagos e gráficos) · abertos = todos no cartão')
                            : tr('Período selecionado')),
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                fields,
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton.tonalIcon(
                    onPressed: _periodLoading ? null : _applyManualDateRange,
                    icon: const Icon(Icons.check_rounded, size: 18),
                    label: Text(tr('Aplicar período')),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _reloadDocs() async {
    if (!mounted) return;
    setState(() {
      _periodLoading = true;
      _periodError = null;
    });
    try {
      final raw = await financePeriodMergedDocumentsCollect(
        uid: widget.uid,
        from: _from,
        to: _to,
        statusFilter: 'all',
        typeFilter: 'expense',
        financeAccountId: widget.cardAccount.id,
      );
      if (!mounted) return;
      final docs = raw
          .where((d) => FinanceAccountBalanceUtils.countsForFaturaCartao(d.data()))
          .toList();
      setState(() {
        _periodDocs = docs;
        _periodLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _periodError = e;
        _periodLoading = false;
      });
    }
  }

  Widget _periodFilterBar() {
    const accent = Color(0xFF4F46E5);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final label in const ['Abertos', 'Mensal', 'Anual', 'Período'])
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(trv(label), style: const TextStyle(fontSize: 12)),
                  selected: _periodMode == label,
                  onSelected: (_) => _applyPeriodMode(label),
                  selectedColor: accent.withValues(alpha: 0.18),
                  labelStyle: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: _periodMode == label
                        ? (context.isDarkMode ? const Color(0xFFA5B4FC) : accent)
                        : context.appTextSecondary,
                  ),
                  side: BorderSide(
                    color: accent.withValues(alpha: _periodMode == label ? 0.85 : 0.28),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  String get _periodRangeLabel =>
      '${DateFormat('dd/MM/yyyy').format(_from)} — ${DateFormat('dd/MM/yyyy').format(_to)}';

  CollectionReference<Map<String, dynamic>> get _txCol {
    final fsId = firestoreUserDocIdForAppShell(widget.uid);
    return FirebaseFirestore.instance.collection('users').doc(fsId).collection('transactions');
  }

  Query<Map<String, dynamic>> get _pendingOnCardQuery => _txCol
      .where('financeAccountId', isEqualTo: widget.cardAccount.id)
      .where('type', isEqualTo: 'expense')
      .where('status', isEqualTo: 'pending')
      .orderBy('date', descending: false)
      .limit(500);

  /// Escuta guardada no State (uma só, mesmo com o StreamBuilder sumindo e
  /// voltando ao trocar o filtro). Antes `.snapshots()` era chamado dentro do
  /// `build`: cada redesenho abria/fechava a mesma escuta — na Web é o gatilho
  /// do INTERNAL ASSERTION do Firestore.
  late Stream<QuerySnapshot<Map<String, dynamic>>> _pendingOnCardStream = _abrirPendingOnCard();

  Stream<QuerySnapshot<Map<String, dynamic>>> _abrirPendingOnCard() =>
      FinanceSharedStream<QuerySnapshot<Map<String, dynamic>>>(
        () => _pendingOnCardQuery.snapshots(includeMetadataChanges: false),
        linger: const Duration(seconds: 2),
      ).stream;

  /// Ainda assim o Web pode acusar «Target ID already exists» quando o
  /// StreamBuilder sai e volta (Abertos ↔ Todos/Pagos) rápido demais. Em vez de
  /// mostrar o erro, abre um listener NOVO depois de um instante (até 3 vezes)
  /// — igual ao Controle Total (14/11/2026).
  int _religarFatura = 0;

  bool _tentarReligarFatura(Object? erro) {
    final e = '$erro';
    if (!e.contains('already-exists') && !e.contains('Target ID')) return false;
    if (_religarFatura >= 3) return false;
    _religarFatura++;
    Future<void>.delayed(Duration(milliseconds: 250 * _religarFatura), () {
      if (!mounted) return;
      setState(() => _pendingOnCardStream = _abrirPendingOnCard());
    });
    return true;
  }

  double _sumDocs(Iterable<QueryDocumentSnapshot<Map<String, dynamic>>> docs, {Set<String>? onlyIds}) {
    var s = 0.0;
    for (final doc in docs) {
      if (onlyIds != null && !onlyIds.contains(doc.id)) continue;
      s += (doc.data()['amount'] as num?)?.toDouble().abs() ?? 0;
    }
    return s;
  }

  List<({String category, double total})> _aggregateFaturaByCategory(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) {
    final merger = FinanceCategoryMerger();
    final totals = <String, double>{};
    for (final doc in docs) {
      final d = doc.data();
      final cat = (d['category'] ?? '').toString();
      final amt = (d['amount'] as num?)?.toDouble().abs() ?? 0;
      merger.addAmount(totals, cat, amt);
    }
    final list = totals.entries
        .map((e) => (category: e.key, total: e.value))
        .toList()
      ..sort((a, b) => b.total.compareTo(a.total));
    return list;
  }

  String _shortCategoryLabel(String label, {int max = 11}) {
    final t = label.trim();
    if (t.length <= max) return t;
    return '${t.substring(0, max - 1)}…';
  }

  Widget _categoryChartsSection(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
    double totalFatura, {
    String title = 'Fatura por categoria',
  }) {
    if (docs.isEmpty) return const SizedBox.shrink();
    final entries = _aggregateFaturaByCategory(docs);
    if (entries.isEmpty) return const SizedBox.shrink();

    final topBar = entries.take(6).toList();
    final maxCat = entries.isEmpty ? 0.0 : entries.first.total;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
          decoration: BoxDecoration(
            color: context.isDarkMode ? context.appSurface : Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.primary.withValues(alpha: 0.1)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.04),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.financeDespesa.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(Icons.donut_large_rounded, color: AppColors.financeDespesa, size: 22),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      trv(title),
                      style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 15,
                          color: context.isDarkMode ? context.appTextPrimary : const Color(0xFF0F172A)),
                    ),
                    Text(
                      tr('{0} categoria(s) · {1} no total', [entries.length, CurrencyFormats.formatBRL(totalFatura)]),
                      style: TextStyle(
                          fontSize: 12,
                          color: context.isDarkMode ? context.appTextSecondary : Colors.grey.shade600,
                          fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        FinanceCategoryPiePanel(
          title: tr('Distribuição da fatura'),
          subtitle: tr('{0} categoria(s) · {1}', [entries.length, CurrencyFormats.formatBRL(totalFatura)]),
          isIncome: false,
          entries: collapseFinanceCategoryEntries(
            {for (final e in entries) e.category: e.total},
          ),
        ),
        const SizedBox(height: 12),
        if (topBar.length >= 2)
          AppBarChart(
            title: tr('Maiores categorias'),
            values: topBar.map((e) => e.total).toList(),
            labels: topBar.map((e) => _shortCategoryLabel(e.category)).toList(),
            barColor: AppColors.financeDespesa,
            height: 168,
          ),
        if (topBar.length >= 2) const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: context.isDarkMode ? context.appSurface : Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: context.appChipIdleBorder),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.03),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tr('Detalhe por categoria'),
                style: TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 14,
                    color: context.isDarkMode ? context.appTextPrimary : Colors.grey.shade800),
              ),
              const SizedBox(height: 10),
              ...entries.map((e) {
                final vis = financeCategoryVisualFor(e.category, isIncome: false);
                final ratio = maxCat <= 0 ? 0.0 : (e.total / maxCat).clamp(0.0, 1.0);
                final share = totalFatura <= 0 ? 0.0 : (e.total / totalFatura * 100);
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      financeCategoryLeadingTile(e.category, isIncome: false, size: 36),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              trv(e.category),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                            ),
                            const SizedBox(height: 6),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(99),
                              child: LinearProgressIndicator(
                                value: ratio,
                                minHeight: 6,
                                backgroundColor: context.appInputFill,
                                color: vis.color,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                Text(
                                  CurrencyFormats.formatBRLTight(e.total),
                                  style: TextStyle(
                                    fontWeight: FontWeight.w900,
                                    fontSize: 12.5,
                                    color: vis.color,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  CurrencyFormats.formatPercentBr(share),
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: context.isDarkMode ? context.appTextSecondary : Colors.grey.shade600,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              }),
            ],
          ),
        ),
      ],
    );
  }

  Widget _statusSummaryStrip({
    required double openTotal,
    required double paidTotal,
    required int openCount,
    required int paidCount,
  }) {
    if (openCount == 0 && paidCount == 0) return const SizedBox.shrink();
    return Row(
      children: [
        Expanded(
          child: _StatusKpiCard(
            label: tr('Em aberto'),
            total: openTotal,
            count: openCount,
            color: AppColors.financeDespesa,
            icon: Icons.schedule_rounded,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _StatusKpiCard(
            label: tr('Pagos'),
            total: paidTotal,
            count: paidCount,
            color: const Color(0xFF059669),
            icon: Icons.check_circle_rounded,
          ),
        ),
      ],
    );
  }

  Widget _statusFilterBar() {
    const accent = Color(0xFF4F46E5);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SegmentedButton<String>(
        segments: [
          ButtonSegment(value: 'all', label: Text(tr('Todos')), icon: Icon(Icons.layers_rounded, size: 18)),
          ButtonSegment(value: 'pending', label: Text(tr('Abertos')), icon: Icon(Icons.schedule_rounded, size: 18)),
          ButtonSegment(value: 'paid', label: Text(tr('Pagos')), icon: Icon(Icons.check_circle_rounded, size: 18)),
        ],
        selected: {_statusFilter},
        onSelectionChanged: (s) => setState(() {
          _statusFilter = s.first;
          _selectionMode = false;
          _selectedIds.clear();
          _categoryFilter = null;
        }),
        style: ButtonStyle(
          visualDensity: VisualDensity.compact,
          // Selecionado: texto branco sobre roxo FORTE (o padrão do tema era
          // roxo claro e o rótulo quase sumia na gravação dos vídeos).
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) return accent;
            return null;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) return Colors.white;
            return context.appTextSecondary;
          }),
          iconColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) return Colors.white;
            return context.appTextSecondary;
          }),
        ),
      ),
    );
  }

  Widget _categoryFilterBar(List<String> categories) {
    if (categories.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: context.isDarkMode ? context.appSurface : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.appChipIdleBorder),
      ),
      child: Row(
        children: [
          Icon(Icons.category_rounded, size: 18, color: AppColors.primary),
          const SizedBox(width: 8),
          Text(tr('Categoria'), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
          const SizedBox(width: 10),
          Expanded(
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String?>(
                value: _categoryFilter,
                isExpanded: true,
                hint: Text(tr('Todas'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                items: [
                  DropdownMenuItem<String?>(
                    value: null,
                    child: Text(tr('Todas as categorias'), style: TextStyle(fontWeight: FontWeight.w600)),
                  ),
                  for (final c in categories)
                    DropdownMenuItem<String?>(
                      value: c,
                      child: Text(trv(c), maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (v) => setState(() {
                  _categoryFilter = v;
                  _selectionMode = false;
                  _selectedIds.clear();
                }),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// PDF da fatura (o que está na tela, com os filtros aplicados), com a
  /// mesma escolha analítico/sintético do Financeiro (igual ao Controle Total).
  Future<void> _pdfDaFaturaAqui(List<QueryDocumentSnapshot<Map<String, dynamic>>> docs) async {
    final formato = await escolherFormatoPdfFinanceiro(context, permitirEscolherTipo: false);
    if (formato == null || !mounted) return;
    final nav = Navigator.of(context);
    final msg = ScaffoldMessenger.of(context);
    try {
      DateTime? de, ate;
      var rec = 0.0, desp = 0.0;
      String data(DateTime d) => DateTimeFormats.dateBR.format(d);
      final linhas = <Map<String, dynamic>>[];
      for (final d in docs) {
        final m = d.data();
        final ts = m['date'];
        final dt = ts is Timestamp ? ts.toDate() : null;
        if (dt != null) {
          if (de == null || dt.isBefore(de)) de = dt;
          if (ate == null || dt.isAfter(ate)) ate = dt;
        }
        final receita = '${m['type']}' == 'income';
        final v = ((m['amount'] ?? 0) as num).toDouble().abs();
        if (receita) {
          rec += v;
        } else {
          desp += v;
        }
        final desc = (m['description'] ?? '').toString().trim();
        linhas.add(<String, dynamic>{
          'sortMs': dt?.millisecondsSinceEpoch ?? 0,
          'data': dt == null ? '' : data(dt),
          'categoria': (m['category'] ?? '').toString().trim(),
          'titulo': desc.isNotEmpty ? desc : (receita ? 'Receita' : 'Despesa'),
          'tipo': receita ? 'receita' : 'despesa',
          'valor': v,
          'status': (m['status'] ?? 'paid').toString(),
          'observacao': (m['observacao'] ?? '').toString().trim(),
        });
      }
      final hoje = DateTime.now();
      final logo = await RelatorioService.loadPdfLogoBytesOnce();
      final bytes = await gerarPdfFinanceiroSuperExtrato(
        transacoes: linhas,
        nomeUsuario: widget.profile.name,
        conta: 'Fatura do cartão · ${widget.cardAccount.displayName}',
        periodo: '${data(de ?? hoje)} a ${data(ate ?? hoje)}',
        // Cartão não tem saldo de abertura: o PDF mostra só a fatura.
        saldoAbertura: 0,
        totalReceitas: rec,
        totalDespesas: desp,
        logoPngBytes: logo,
        modo: formato.modo,
        soTipo: formato.soTipo,
      );
      if (!mounted) return;
      await nav.push<void>(MaterialPageRoute<void>(
        builder: (_) => ReportPreviewScreen(
          bytes: bytes,
          filename: RelatorioService.reportFilenameFromPeriod(
            formato.modo == 'sintetico' ? 'fatura_sintetico' : 'fatura_cartao',
            de ?? hoje,
            ate ?? hoje,
            widget.cardAccount.displayName,
          ),
        ),
      ));
    } catch (e) {
      msg.showSnackBar(SnackBar(content: Text(tr('Não consegui gerar o PDF: {0}', [erroAmigavel(e)]))));
    }
  }

  Widget _botaoPdfFatura(List<QueryDocumentSnapshot<Map<String, dynamic>>> docs) {
    return Align(
      alignment: Alignment.centerRight,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [Color(0xFFDC2626), Color(0xFF9333EA)]),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: const ValueKey('fatura_pdf'),
            borderRadius: BorderRadius.circular(12),
            onTap: () => _pdfDaFaturaAqui(docs),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.picture_as_pdf_rounded, color: Colors.white, size: 18),
                SizedBox(width: 6),
                Text(tr('Exportar PDF'), style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 13)),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _lancamentosSectionHeader(int count) {
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 4),
      child: Row(
        children: [
          Icon(Icons.view_list_rounded, size: 20, color: AppColors.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              tr('Lançamentos da fatura'),
              style: TextStyle(
                fontWeight: FontWeight.w900,
                fontSize: 15,
                color: context.isDarkMode ? context.appTextPrimary : Colors.grey.shade900,
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(99),
            ),
            child: Text(
              trv('$count'),
              style: TextStyle(
                fontWeight: FontWeight.w900,
                fontSize: 12,
                color: AppColors.primary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sortBar() {
    return FinanceTransactionSortBar(
      value: _sortMode,
      onChanged: (v) => setState(() => _sortMode = v),
    );
  }

  Widget _groupHeader(String label, {IconData icon = Icons.calendar_today_rounded}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
      child: Align(
        alignment: Alignment.centerLeft,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                AppColors.primary.withValues(alpha: 0.12),
                AppColors.accent.withValues(alpha: 0.08),
              ],
            ),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.primary.withValues(alpha: 0.15)),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 16, color: AppColors.primary),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    trv(label),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: context.appTextPrimary,
                      letterSpacing: 0.2,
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

  List<Widget> _buildGroupedTransactionList(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) {
    if (docs.isEmpty) return const [];
    final groups = FinanceFaturaTransactionSort.groupedForUi(docs, _sortMode);
    final out = <Widget>[];
    for (final group in groups) {
      final isDayGroup = _sortMode == FinanceFaturaTxSortMode.dateDesc ||
          _sortMode == FinanceFaturaTxSortMode.dateAsc;
      final isCategoryGroup = _sortMode == FinanceFaturaTxSortMode.category;
      if (isDayGroup || isCategoryGroup) {
        out.add(
          _groupHeader(
            group.headerLabel,
            icon: isCategoryGroup ? Icons.category_rounded : Icons.calendar_today_rounded,
          ),
        );
      }
      for (final doc in group.docs) {
        final id = doc.id;
        out.add(
          FinanceTransactionListTile(
            doc: doc,
            profile: widget.profile,
            financeAccounts: widget.allAccounts,
            gridSelectionMode: _selectionMode,
            isSelected: _selectedIds.contains(id),
            optimisticPaidIds: widget.optimisticPaidIds,
            onToggleSelection: () {
              setState(() {
                if (_selectedIds.contains(id)) {
                  _selectedIds.remove(id);
                } else {
                  _selectedIds.add(id);
                }
              });
            },
            onEdit: widget.onEditTransaction,
            onDelete: widget.onDeleteTransaction,
            onConfirmPayment: (c, docId) async {
              await _confirmPaymentIds([docId], docs);
            },
            onAttachReceipt: widget.onAttachReceipt,
          ),
        );
      }
    }
    return out;
  }

  void _toggleSelectionMode() {
    setState(() {
      if (_selectionMode) {
        _selectionMode = false;
        _selectedIds.clear();
      } else {
        _selectionMode = true;
      }
    });
  }

  void _selectAll(List<QueryDocumentSnapshot<Map<String, dynamic>>> docs) {
    setState(() {
      _selectionMode = true;
      _selectedIds
        ..clear()
        ..addAll(docs.map((d) => d.id));
    });
  }

  void _clearSelection() {
    setState(() => _selectedIds.clear());
  }

  Future<void> _confirmPaymentIds(
    List<String> ids,
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) async {
    if (!widget.profile.hasActiveLicense) {
      mostrarAvisoSeLicencaInativa(context, widget.profile);
      return;
    }
    final unique = ids.toSet().where((e) => e.trim().isNotEmpty).toList();
    if (unique.isEmpty) return;

    final total = _sumDocs(docs, onlyIds: unique.toSet());

    final debitBanks = FinanceAccountBalanceUtils.debitBankAccounts(widget.allAccounts);
    if (debitBanks.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr('Cadastre uma conta corrente ou poupança para registrar de qual banco saiu o pagamento.'),
          ),
        ),
      );
      return;
    }

    if (!mounted) return;
    final result = await showFinanceConfirmPaymentBatchSheet(
      context: context,
      isIncome: false,
      financeAccounts: debitBanks,
      itemCount: unique.length,
      totalAmountPreview: total,
      creditCardFaturaPayment: true,
      cardDisplayName: widget.cardAccount.displayName,
    );
    if (result == null || !mounted) return;

    setState(() => _confirming = true);
    try {
      await widget.onConfirmFaturaPayment(
        context,
        unique,
        result: result,
        cardAccountId: widget.cardAccount.id,
      );
      if (mounted) {
        setState(() {
          _selectionMode = false;
          _selectedIds.clear();
        });
        if (docs.where((d) => unique.contains(d.id)).length == docs.length) {
          Navigator.of(context).pop();
        }
      }
    } finally {
      if (mounted) setState(() => _confirming = false);
    }
  }

  Future<void> _deleteSelected() async {
    if (_selectedIds.isEmpty) return;
    if (!widget.profile.hasActiveLicense) {
      mostrarAvisoSeLicencaInativa(context, widget.profile);
      return;
    }
    final n = _selectedIds.length;
    // Confirmação ÚNICA (a função de exclusão em lote não pergunta de novo).
    final ok = await confirmarExclusaoPadrao(
      context,
      titulo: tr('Excluir {0} lançamento(s)?', [n]),
      mensagem: 'Esta ação não pode ser desfeita.',
    );
    if (!ok || !mounted) return;
    setState(() => _deleting = true);
    try {
      await widget.onDeleteBatch(context, _selectedIds.toList());
      if (mounted) {
        setState(() {
          _selectionMode = false;
          _selectedIds.clear();
        });
      }
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  void _selectAllPending(List<QueryDocumentSnapshot<Map<String, dynamic>>> docs) {
    final pending = docs.where(_isPendingDoc).map((d) => d.id).toList();
    setState(() {
      _selectionMode = true;
      _selectedIds
        ..clear()
        ..addAll(pending);
    });
  }

  Future<void> _paySelectedPending(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> allPayable,
  ) async {
    final pendingSelected = _selectedIds.where((id) {
      return allPayable.any((d) => d.id == id && _isPendingDoc(d));
    }).toList();
    if (pendingSelected.isEmpty) return;
    await _confirmPaymentIds(pendingSelected, allPayable);
  }

  Widget _toolbar(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs, {
    required List<QueryDocumentSnapshot<Map<String, dynamic>>> payableDocs,
  }) {
    if (docs.isEmpty) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: context.isDarkMode ? context.appSurface : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.12)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.receipt_long_rounded, size: 20, color: AppColors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  tr('{0} lançamento(s) na fatura', [docs.length]),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: context.isDarkMode ? context.appTextPrimary : Colors.grey.shade800,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: _toggleSelectionMode,
                icon: Icon(
                  _selectionMode ? Icons.close_rounded : Icons.checklist_rounded,
                  size: 20,
                ),
                label: Text(trv(_selectionMode ? tr('Fechar') : tr('Selecionar'))),
              ),
            ],
          ),
          if (_selectionMode) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: () => _selectAll(docs),
                  icon: const Icon(Icons.select_all_rounded, size: 18),
                  label: Text(tr('Todos')),
                ),
                OutlinedButton.icon(
                  onPressed: _selectedIds.isEmpty ? null : _clearSelection,
                  icon: const Icon(Icons.deselect_rounded, size: 18),
                  label: Text(tr('Nenhum')),
                ),
                if (_selectedIds.isNotEmpty)
                  OutlinedButton.icon(
                    onPressed: _deleting
                        ? null
                        : () async {
                            HapticFeedback.mediumImpact();
                            await _deleteSelected();
                          },
                    icon: _deleting
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(Icons.delete_outline_rounded, size: 18, color: AppColors.error),
                    label: Text(
                      tr('Excluir ({0})', [_selectedIds.length]),
                      style: TextStyle(color: AppColors.error, fontWeight: FontWeight.w700),
                    ),
                  ),
                if (_selectedIds.isNotEmpty && payableDocs.any((d) => _selectedIds.contains(d.id) && _isPendingDoc(d)))
                  FilledButton.tonalIcon(
                    onPressed: _confirming
                        ? null
                        : () async {
                            HapticFeedback.mediumImpact();
                            await _paySelectedPending(payableDocs);
                          },
                    icon: const Icon(Icons.payments_rounded, size: 18),
                    label: Text(tr('Pagar ({0})', [_selectedIds.where((id) => payableDocs.any((d) => d.id == id && _isPendingDoc(d))).length])),
                  ),
              ],
            ),
            if (_selectedIds.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  tr('Selecionados: {0}', [CurrencyFormats.formatBRL(_sumDocs(docs, onlyIds: _selectedIds))]),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.financeDespesa,
                  ),
                ),
              ),
          ] else ...[
            Text(
              tr('Toque para editar · confirme pagamento no item · use Selecionar para pagar ou excluir em lote.'),
              style: TextStyle(
                  fontSize: 11.5,
                  height: 1.35,
                  color: context.isDarkMode ? context.appTextSecondary : Colors.grey.shade600),
            ),
          ],
        ],
      ),
    );
  }

  Widget _periodRangeCaption() {
    if (_isAbertosMode && _statusFilter == 'pending') return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 0, 0, 8),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(
          trv(_statusFilter == 'paid' ? 'Pagos em $_periodRangeLabel' : _periodRangeLabel),
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: context.isDarkMode ? context.appTextSecondary : Colors.grey.shade700,
          ),
        ),
      ),
    );
  }

  List<Widget> _faturaContentChildren({
    required List<QueryDocumentSnapshot<Map<String, dynamic>>> periodDocs,
    List<QueryDocumentSnapshot<Map<String, dynamic>>>? pendingDocs,
    required FinanceAccountVisual vis,
    required DateTime? nextClose,
    required List<QueryDocumentSnapshot<Map<String, dynamic>>> visibleDocs,
    required List<QueryDocumentSnapshot<Map<String, dynamic>>> payableDocs,
    required List<QueryDocumentSnapshot<Map<String, dynamic>>> openChart,
    required List<QueryDocumentSnapshot<Map<String, dynamic>>> paidChart,
    required double openTotal,
    required double paidTotal,
    required double displayTotal,
    required List<String> categoryOptions,
  }) {
    return [
      _FaturaHeroCard(
        account: widget.cardAccount,
        vis: vis,
        openTotal: openTotal,
        paidTotal: paidTotal,
        openCount: openChart.length,
        paidCount: paidChart.length,
        displayTotal: displayTotal,
        itemCount: visibleDocs.length,
        nextClosing: nextClose,
        periodLabel: _statusFilter == 'pending' && _isAbertosMode
            ? 'Em aberto (todos)'
            : _periodRangeLabel,
      ),
      const SizedBox(height: 14),
      _statusSummaryStrip(
        openTotal: openTotal,
        paidTotal: paidTotal,
        openCount: openChart.length,
        paidCount: paidChart.length,
      ),
      const SizedBox(height: 14),
      if (openChart.isNotEmpty) ...[
        _categoryChartsSection(openChart, openTotal, title: tr('Em aberto por categoria')),
        const SizedBox(height: 14),
      ],
      if (paidChart.isNotEmpty) ...[
        _categoryChartsSection(paidChart, paidTotal, title: tr('Pagos por categoria')),
        const SizedBox(height: 14),
      ],
      _statusFilterBar(),
      const SizedBox(height: 10),
      _categoryFilterBar(categoryOptions),
      if (categoryOptions.isNotEmpty) const SizedBox(height: 10),
      _lancamentosSectionHeader(visibleDocs.length),
      if (visibleDocs.isNotEmpty) ...[
        const SizedBox(height: 6),
        _botaoPdfFatura(visibleDocs),
      ],
      const SizedBox(height: 8),
      _sortBar(),
      const SizedBox(height: 10),
      _toolbar(visibleDocs, payableDocs: payableDocs),
      const SizedBox(height: 12),
      if (visibleDocs.isEmpty)
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: context.isDarkMode ? context.appSurface : Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: context.appChipIdleBorder),
          ),
          child: Text(
            tr('Nenhum lançamento nesta aba para os filtros atuais.'),
            style: TextStyle(
              fontSize: 13,
              color: context.isDarkMode ? context.appTextSecondary : Colors.grey.shade600,
              fontWeight: FontWeight.w600,
            ),
          ),
        )
      else
        ..._buildGroupedTransactionList(visibleDocs),
      const SizedBox(height: 20),
    ];
  }

  Widget _buildPayFooter({
    required bool canPay,
    required int selectedCount,
    required double selectedTotal,
    required List<QueryDocumentSnapshot<Map<String, dynamic>>> payableDocs,
  }) {
    if (!canPay) return const SizedBox.shrink();
    final footerPad = 12 + MediaQuery.paddingOf(context).bottom;
    return Container(
      padding: EdgeInsets.fromLTRB(20, 12, 20, footerPad),
      decoration: BoxDecoration(
        color: context.isDarkMode ? context.appSurface : Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 16,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      trv(_selectionMode ? tr('Total selecionado') : tr('Total em aberto')),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: context.isDarkMode ? context.appTextSecondary : Colors.grey.shade600,
                      ),
                    ),
                    Text(
                      CurrencyFormats.formatBRL(selectedTotal),
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                        color: AppColors.financeDespesa,
                      ),
                    ),
                    Text(
                      tr('{0} lançamento(s)', [selectedCount]),
                      style: TextStyle(
                          fontSize: 12,
                          color: context.isDarkMode ? context.appTextSecondary : Colors.grey.shade600),
                    ),
                  ],
                ),
              ),
              if (!_selectionMode)
                TextButton.icon(
                  onPressed: () => _selectAllPending(payableDocs),
                  icon: const Icon(Icons.checklist_rounded, size: 18),
                  label: Text(tr('Parcial')),
                ),
            ],
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: (_confirming || (_selectionMode && _selectedIds.isEmpty))
                ? null
                : () async {
                    HapticFeedback.mediumImpact();
                    final ids = _selectionMode
                        ? _selectedIds.where((id) => payableDocs.any((d) => d.id == id)).toList()
                        : payableDocs.map((d) => d.id).toList();
                    await _confirmPaymentIds(ids, payableDocs);
                  },
            icon: _confirming
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : const Icon(Icons.payments_rounded),
            label: Text(
              trv(_selectionMode
                  ? tr('Fechamento ({0})', [_selectedIds.length])
                  : tr('Gerar fechamento / Pagar fatura')),
            ),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.deepBlue,
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            tr('Filtros só neste preview — ao voltar, a lista principal não muda.'),
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: 11,
                height: 1.3,
                color: context.isDarkMode ? context.appTextSecondary : Colors.grey.shade600),
          ),
        ],
      ),
    );
  }

  Widget _buildFaturaLayout({
    required List<QueryDocumentSnapshot<Map<String, dynamic>>> periodDocs,
    List<QueryDocumentSnapshot<Map<String, dynamic>>>? pendingDocs,
    required FinanceAccountVisual vis,
    required DateTime? nextClose,
  }) {
    final chartBase = _chartDocs(periodDocs: periodDocs, pendingDocs: pendingDocs);
    final openChart = chartBase.where(_isPendingDoc).toList();
    final paidChart = chartBase.where(_isPaidDoc).toList();
    final openTotal = _sumDocs(openChart);
    final paidTotal = _sumDocs(paidChart);

    final sourceDocs = _sourceDocs(periodDocs: periodDocs, pendingDocs: pendingDocs);
    final categoryOptions = _categoryOptions(sourceDocs);
    final visibleDocs = _applyCategoryFilter(sourceDocs);
    final payableDocs = visibleDocs.where(_isPendingDoc).toList();
    final displayTotal = _sumDocs(visibleDocs);
    final selectedCount = _selectionMode ? _selectedIds.length : payableDocs.length;
    final selectedTotal = _selectionMode
        ? _sumDocs(payableDocs, onlyIds: _selectedIds)
        : _sumDocs(payableDocs);
    final canPay = payableDocs.isNotEmpty;

    return Column(
      children: [
        Expanded(
          child: ListView(
            controller: _scrollController,
            physics: const AlwaysScrollableScrollPhysics(parent: ClampingScrollPhysics()),
            padding: const EdgeInsets.fromLTRB(0, 0, 0, 8),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: FinancePremiumSheetHeader(
                  title: tr('Fatura — {0}', [widget.cardAccount.displayName]),
                  subtitle: tr('Preview isolado · não altera filtros do Financeiro'),
                  icon: Icons.credit_card_rounded,
                  iconGradient: vis.gradient,
                  onBack: () => Navigator.pop(context),
                ),
              ),
              _periodFilterBar(),
              _periodDateRangeEditor(),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: _periodRangeCaption(),
              ),
              if (_periodLoading && periodDocs.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: SkeletonListLoader(itemCount: 3, itemHeight: 88),
                )
              else
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: _faturaContentChildren(
                      periodDocs: periodDocs,
                      pendingDocs: pendingDocs,
                      vis: vis,
                      nextClose: nextClose,
                      visibleDocs: visibleDocs,
                      payableDocs: payableDocs,
                      openChart: openChart,
                      paidChart: paidChart,
                      openTotal: openTotal,
                      paidTotal: paidTotal,
                      displayTotal: displayTotal,
                      categoryOptions: categoryOptions,
                    ),
                  ),
                ),
            ],
          ),
        ),
        _buildPayFooter(
          canPay: canPay,
          selectedCount: selectedCount,
          selectedTotal: selectedTotal,
          payableDocs: payableDocs,
        ),
      ],
    );
  }

  Widget _buildPeriodPane({
    required FinanceAccountVisual vis,
    required DateTime? nextClose,
  }) {
    if (_periodLoading && (_periodDocs == null || _periodDocs!.isEmpty)) {
      return ListView(
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(parent: ClampingScrollPhysics()),
        padding: const EdgeInsets.all(16),
        children: const [
          SkeletonListLoader(itemCount: 6, itemHeight: 88),
        ],
      );
    }
    if (_periodError != null) {
      return ListView(
        controller: _scrollController,
        padding: const EdgeInsets.all(24),
        children: [
          Text(tr('Erro ao carregar período: {0}', [_periodError]), textAlign: TextAlign.center),
        ],
      );
    }
    return _buildFaturaLayout(
      periodDocs: _periodDocs ?? const [],
      vis: vis,
      nextClose: nextClose,
    );
  }

  Widget _buildBody({
    required FinanceAccountVisual vis,
    required DateTime? nextClose,
  }) {
    if (_needsPendingStream) {
      return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _pendingOnCardStream,
        builder: (context, snap) {
          if (snap.hasError && _tentarReligarFatura(snap.error)) {
            return ListView(
              controller: _scrollController,
              padding: const EdgeInsets.all(16),
              children: const [SkeletonListLoader(itemCount: 6, itemHeight: 88)],
            );
          }
          if (snap.hasError) {
            return ListView(
              controller: _scrollController,
              padding: const EdgeInsets.all(24),
              children: [
                Text(
                  tr('Erro ao carregar fatura: {0}', [snap.error]),
                  textAlign: TextAlign.center,
                ),
              ],
            );
          }
          if (snap.connectionState == ConnectionState.waiting &&
              !snap.hasData &&
              (_periodDocs == null || _periodDocs!.isEmpty)) {
            return ListView(
              controller: _scrollController,
              padding: const EdgeInsets.all(16),
              children: const [
                SkeletonListLoader(itemCount: 6, itemHeight: 88),
              ],
            );
          }
          final pendingDocs = List<QueryDocumentSnapshot<Map<String, dynamic>>>.from(
            snap.data?.docs ?? const [],
          )
              .where((doc) => FinanceAccountBalanceUtils.countsForFaturaCartao(doc.data()))
              .toList();
          return _buildFaturaLayout(
            periodDocs: _periodDocs ?? const [],
            pendingDocs: pendingDocs,
            vis: vis,
            nextClose: nextClose,
          );
        },
      );
    }
    return _buildPeriodPane(vis: vis, nextClose: nextClose);
  }

  @override
  Widget build(BuildContext context) {
    final vis = financeAccountVisualFor(widget.cardAccount);
    final closing = widget.cardAccount.statementClosingDay;
    final nextClose = closing != null
        ? FinanceAccount.computeNextStatementClosing(closing)
        : null;

    return Scaffold(
      backgroundColor: context.isDarkMode ? context.appScaffold : Colors.white,
      // Barra azul-marinho + «← Voltar» (antes a fatura em tela cheia não
      // tinha botão de voltar).
      appBar: navyBackAppBar(
        context,
        titleText: 'Fatura · ${widget.cardAccount.displayName}',
      ),
      body: SafeArea(
        top: false,
        child: _buildBody(vis: vis, nextClose: nextClose),
      ),
    );
  }
}

class _FaturaHeroCard extends StatelessWidget {
  const _FaturaHeroCard({
    required this.account,
    required this.vis,
    required this.openTotal,
    required this.paidTotal,
    required this.openCount,
    required this.paidCount,
    required this.displayTotal,
    required this.itemCount,
    this.nextClosing,
    this.periodLabel,
  });

  final FinanceAccount account;
  final FinanceAccountVisual vis;
  final double openTotal;
  final double paidTotal;
  final int openCount;
  final int paidCount;
  final double displayTotal;
  final int itemCount;
  final DateTime? nextClosing;
  final String? periodLabel;

  @override
  Widget build(BuildContext context) {
    final df = DateFormat('dd/MM/yyyy', 'pt_BR');
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: LinearGradient(
          colors: vis.gradient,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: [
          BoxShadow(
            color: vis.gradient.first.withValues(alpha: 0.35),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Stack(
        clipBehavior: Clip.hardEdge,
        children: [
          const Positioned.fill(child: FinanceCreditCardPattern()),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  FinanceBankBrandThumb(
                    preset: account.preset,
                    size: 32,
                    onBrandGradient: true,
                    fallbackIcon: vis.icon,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      trv(account.displayName),
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        fontSize: 16,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFBBF24).withValues(alpha: 0.9),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      tr('CRÉDITO'),
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w900,
                        color: Color(0xFF1E1B4B),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              if (periodLabel != null) ...[
                Text(
                  trv(periodLabel!),
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.9),
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
              ],
              Text(
                tr('Em aberto'),
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.85),
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              // Valor inteiro mesmo em tela estreita (encolhe, nunca corta).
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  CurrencyFormats.formatBRL(openTotal),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 28,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.5,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      tr('{0} aberto(s) · {1} pago(s)', [openCount, paidCount]),
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.88),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              if (paidTotal > 0) ...[
                const SizedBox(height: 4),
                Text(
                  tr('Pagos: {0}', [CurrencyFormats.formatBRL(paidTotal)]),
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.88),
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
              if (itemCount > 0 && displayTotal != openTotal) ...[
                const SizedBox(height: 4),
                Text(
                  tr('Lista filtrada: {0} · {1} item(ns)', [CurrencyFormats.formatBRL(displayTotal), itemCount]),
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.75),
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              if (nextClosing != null) ...[
                const SizedBox(height: 4),
                Text(
                  tr('Fecha {0}', [df.format(nextClosing!)]),
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.8),
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              // Dados completos do cartão (igual ao Controle Total):
              // fechamento, vencimento, melhor dia de compra e a origem.
              const SizedBox(height: 10),
              _DadosCompletosDoCartao(account: account),
            ],
          ),
        ],
      ),
    );
  }
}

/// Ficha completa do cartão: fechamento, vencimento, melhor dia de compra e a
/// origem de cada um (detectado pelo banco × digitado no cadastro).
class _DadosCompletosDoCartao extends StatelessWidget {
  const _DadosCompletosDoCartao({required this.account});
  final FinanceAccount account;

  @override
  Widget build(BuildContext context) {
    final automatico = account.isOpenFinanceLinked && account.cicloInferidoDoBanco;
    final itens = <({IconData icone, String rotulo, String valor})>[
      if (account.statementClosingDay != null)
        (icone: Icons.event_repeat_rounded, rotulo: tr('Fechamento'), valor: 'Dia ${account.statementClosingDay}'),
      if (account.cardDueDay != null)
        (icone: Icons.event_available_rounded, rotulo: tr('Vencimento'), valor: 'Dia ${account.cardDueDay}'),
      if (account.melhorDiaCompra != null)
        (icone: Icons.shopping_bag_rounded, rotulo: tr('Melhor dia de compra'), valor: 'Dia ${account.melhorDiaCompra}'),
    ];
    if (itens.isEmpty) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.badge_rounded, color: Colors.white, size: 15),
          const SizedBox(width: 6),
          Text(tr('Dados do cartão'),
              style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800)),
        ]),
        const SizedBox(height: 8),
        Wrap(spacing: 14, runSpacing: 6, children: [
          for (final item in itens)
            Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(item.icone, size: 14, color: Colors.white.withValues(alpha: 0.85)),
              const SizedBox(width: 4),
              Text(trv('${item.rotulo}: '),
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.75), fontSize: 11.5, fontWeight: FontWeight.w600)),
              Text(trv(item.valor),
                  style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w800)),
            ]),
        ]),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: (automatico ? const Color(0xFF10B981) : Colors.white).withValues(alpha: 0.18),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(automatico ? Icons.sync_rounded : Icons.edit_rounded,
                size: 13, color: automatico ? const Color(0xFF86EFAC) : Colors.white),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
              trv(automatico
                  ? 'Detectado automaticamente pelo banco'
                  : (account.isOpenFinanceLinked ? 'Sincronizado com o banco · datas digitadas' : 'Cadastro manual')),
              style: TextStyle(
                  color: automatico ? const Color(0xFF86EFAC) : Colors.white,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800),
            ),
            ),
          ]),
        ),
      ]),
    );
  }
}

class _StatusKpiCard extends StatelessWidget {
  const _StatusKpiCard({
    required this.label,
    required this.total,
    required this.count,
    required this.color,
    required this.icon,
  });

  final String label;
  final double total;
  final int count;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.isDarkMode ? context.appSurface : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.22)),
        boxShadow: [
          BoxShadow(color: color.withValues(alpha: 0.06), blurRadius: 10, offset: const Offset(0, 3)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  trv(label),
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12, color: color),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            CurrencyFormats.formatBRL(total),
            style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17, color: color),
          ),
          Text(
            tr('{0} lançamento(s)', [count]),
            style: TextStyle(
                fontSize: 11,
                color: context.isDarkMode ? context.appTextSecondary : Colors.grey.shade600,
                fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}
