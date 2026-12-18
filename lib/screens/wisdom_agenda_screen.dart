import 'dart:async';
import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:table_calendar/table_calendar.dart';

import '../models/user_profile.dart';
import '../screens/compromisso_form_page.dart';
import '../constants/currency_formats.dart';
import '../models/finance_account.dart';
import '../services/compromisso_reminder_service.dart';
import '../services/finance_accounts_service.dart';
import '../services/finance_instant_prefetch_service.dart';
import '../services/finance_month_cache.dart';
import '../services/fixed_expense_preferences_service.dart';
import '../services/fixed_income_preferences_service.dart';
import '../services/apple_calendar_sync_service.dart';
import '../services/agenda_calendar_week_start_preferences.dart';
import '../services/external_calendar_bidirectional_sync.dart';
import '../services/external_calendar_scheduled_sync.dart';
import '../services/google_calendar_sync_service.dart';
import '../services/relatorio_service.dart';
import 'report_preview_screen.dart';
import '../shared/utils/holiday_helper.dart';
import '../theme/agenda_modern_ui.dart';
import '../theme/app_colors.dart';
import '../theme/theme_context.dart';
import '../utils/agenda_finance_pending_utils.dart';
import '../utils/finance_account_balance_utils.dart';
import '../utils/finance_transactions_hub.dart';
import '../utils/finance_transactions_realtime.dart';
import '../widgets/finance_transfer_bottom_sheet.dart';
import '../utils/firestore_user_doc_id.dart';
import '../utils/premium_upgrade.dart';
import '../widgets/finance_transaction_edit_dialog.dart';
import '../widgets/agenda_pdf_export_sheet.dart';
import '../widgets/modern_pdf_export_button.dart';
import '../widgets/external_calendar_integration_panel.dart';
import '../services/yearly_commitment_repeat_service.dart';
import '../services/agenda_reminder_delete_helper.dart';
import '../widgets/scales/escala_mes_visual.dart';
import '../widgets/agenda/agenda_bulk_clear_preview.dart';
import '../widgets/agenda/agenda_bulk_clear_period_dialog.dart';
import '../widgets/agenda/agenda_bulk_clear_toolbar.dart';
import '../widgets/shell_keyboard_bottom_pad.dart';
import '../constants/commitment_symbols.dart';
import '../utils/compromisso_share.dart';
import '../services/compartilhar_item_service.dart';
import '../widgets/previa_lista_tela_cheia.dart';
import 'agenda_lixeira_page.dart';
import '../widgets/escolha_tela_cheia.dart';
import '../widgets/color_palette_tabs_dialog.dart';
import '../widgets/agenda_dia_resumo_card.dart';
import '../utils/finance_shared_stream.dart';
import '../utils/home_shell_layout.dart' show homeShellScrollBottomPadding;
import 'package:controle_total_premium/l10n/traducoes.dart';
import 'package:controle_total_premium/l10n/erro_amigavel.dart';

enum _AgendaMesAba { todos, financeiro, particular }

/// Divide a célula do dia em N cores (padrão Controle Total):
/// 1 cor = preenchimento total · 2 cores = diagonal · 3+ = fatias em leque.
class _CalendarDayNPartsPainter extends CustomPainter {
  final List<Color> colors;

  _CalendarDayNPartsPainter({required this.colors});

  @override
  void paint(Canvas canvas, Size size) {
    if (colors.isEmpty) return;
    if (colors.length == 1) {
      canvas.drawRect(Offset.zero & size, Paint()..color = colors.first);
      return;
    }
    if (colors.length == 2) {
      // Diagonal: topo-esquerda / base-direita
      final pathTopLeft = Path()
        ..moveTo(0, 0)
        ..lineTo(size.width, 0)
        ..lineTo(0, size.height)
        ..close();
      canvas.drawPath(pathTopLeft, Paint()..color = colors[0]);
      final pathBottomRight = Path()
        ..moveTo(size.width, 0)
        ..lineTo(size.width, size.height)
        ..lineTo(0, size.height)
        ..close();
      canvas.drawPath(pathBottomRight, Paint()..color = colors[1]);
      return;
    }
    // 3+ cores: fatias angulares a partir do centro (fracionamento em leque)
    final cx = size.width / 2;
    final cy = size.height / 2;
    final n = colors.length;
    const startAngle = -math.pi / 2; // topo (-90°)
    for (var i = 0; i < n; i++) {
      final angle1 = startAngle + (i * 2 * math.pi / n);
      final angle2 = startAngle + ((i + 1) * 2 * math.pi / n);
      final p1 = _rayRectIntersection(cx, cy, angle1, size.width, size.height);
      final p2 = _rayRectIntersection(cx, cy, angle2, size.width, size.height);
      final path = Path()
        ..moveTo(cx, cy)
        ..lineTo(cx + p1.dx, cy + p1.dy)
        ..lineTo(cx + p2.dx, cy + p2.dy)
        ..close();
      canvas.save();
      canvas.clipRect(Offset.zero & size);
      canvas.drawPath(path, Paint()..color = colors[i]);
      canvas.restore();
    }
  }

  /// Interseção do raio (centro cx,cy + ângulo) com a borda do retângulo [0,w]x[0,h].
  Offset _rayRectIntersection(
      double cx, double cy, double angle, double w, double h) {
    final dx = math.cos(angle);
    final dy = math.sin(angle);
    double t = double.infinity;
    if (dx > 1e-6) {
      final tRight = (w - cx) / dx;
      if (tRight > 0 && (cy + tRight * dy) >= 0 && (cy + tRight * dy) <= h) {
        t = math.min(t, tRight);
      }
    }
    if (dx < -1e-6) {
      final tLeft = -cx / dx;
      if (tLeft > 0 && (cy + tLeft * dy) >= 0 && (cy + tLeft * dy) <= h) {
        t = math.min(t, tLeft);
      }
    }
    if (dy > 1e-6) {
      final tBottom = (h - cy) / dy;
      if (tBottom > 0 && (cx + tBottom * dx) >= 0 && (cx + tBottom * dx) <= w) {
        t = math.min(t, tBottom);
      }
    }
    if (dy < -1e-6) {
      final tTop = -cy / dy;
      if (tTop > 0 && (cx + tTop * dx) >= 0 && (cx + tTop * dx) <= w) {
        t = math.min(t, tTop);
      }
    }
    if (t == double.infinity || t <= 0) t = 1;
    return Offset(dx * t, dy * t);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Módulo **Agenda** WISDOMAPP — calendário premium (padrão Controle Total),
/// resumo do dia, feriados e grid de compromissos com edição/exclusão.
class WisdomAgendaScreen extends StatefulWidget {
  const WisdomAgendaScreen({
    super.key,
    required this.uid,
    required this.profile,
    this.isShellVisible = true,
    this.shellScrollController,
    this.onNavigateTo,
  });

  final String uid;
  final UserProfile profile;
  final bool isShellVisible;
  final ScrollController? shellScrollController;
  final void Function(int index)? onNavigateTo;

  @override
  State<WisdomAgendaScreen> createState() => _WisdomAgendaScreenState();
}

class _WisdomAgendaScreenState extends State<WisdomAgendaScreen> {
  static const _corCompromisso = Color(0xFF12B5A5);

  DateTime _focusedDay = DateTime.now();
  DateTime? _selectedDay;
  // 1º toque em dia preenchido mostra o resumo; 2º toque abre inclusão (CT).
  DateTime? _filledDayPrimedForAdd;
  Set<DateTime> _googleBusyDays = {};
  Set<DateTime> _appleBusyDays = {};
  Map<DateTime, List<GoogleCalendarEventItem>> _googleEventsByDay = {};
  Map<DateTime, List<AppleCalendarEventItem>> _appleEventsByDay = {};
  bool _googleSyncLoading = false;
  bool _googleEnabled = false;
  bool _appleEnabled = false;
  bool _calendarExtSyncBusy = false;
  StreamSubscription<bool>? _googleEnabledSub;
  int _streamGeneration = 0;
  int _mesAbaIndex = 0;
  bool _bulkClearLoading = false;
  // Barra «FUNÇÕES CALENDÁRIO» recolhível (padrão Controle Total). Só layout.
  bool _funcoesExpanded = false;

  /// Modo seleção (padrão CT): «Selecionar» ou pressionar e segurar um dia.
  bool _modoSelecao = false;
  final Set<DateTime> _diasSel = <DateTime>{};
  StartingDayOfWeek _calendarWeekStart =
      AgendaCalendarWeekStartPreferences.defaultValue;

  /// Seed instantâneo do financeiro (cache) enquanto os streams Firestore aquecem.
  Map<DateTime, List<AgendaFinancePendingItem>> _seedFinanceByDay = const {};

  _AgendaMesAba get _mesAba => _AgendaMesAba.values[_mesAbaIndex];

  String get _userDocId => firestoreUserDocIdForAppShell(widget.uid);

  @override
  void initState() {
    super.initState();
    _selectedDay = _dayKey(DateTime.now());
    unawaited(_loadCalendarWeekStart());
    unawaited(GoogleCalendarSyncService.completeWebOAuthReturnIfNeeded());
    unawaited(_bootstrapGoogleCalendar());
    unawaited(_bootstrapAppleCalendar());
    unawaited(_warmFinanceForAgenda());
    if (_userDocId.isNotEmpty) {
      unawaited(ExternalCalendarScheduledSync.ensureStarted(_userDocId));
    }
    FinanceTransactionsHub.revision.addListener(_onFinanceHubForAgendaSeed);
    _googleEnabledSub =
        GoogleCalendarSyncService.enabledStream(_userDocId).listen(
      (enabled) {
        if (!mounted) return;
        if (_googleEnabled != enabled) {
          setState(() => _googleEnabled = enabled);
          if (enabled) {
            _refreshGoogleDays();
          } else {
            // Desconectou (aqui ou em outro aparelho): some da tela e o
            // timer 00h/12h para se não sobrou calendário conectado.
            setState(() {
              _googleBusyDays = {};
              _googleEventsByDay = {};
            });
            unawaited(ExternalCalendarScheduledSync.reavaliar(_userDocId));
          }
        }
      },
      onError: (_) {},
    );
  }

  @override
  void didUpdateWidget(covariant WisdomAgendaScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Padrão Controle Total: sempre que o usuário entra novamente no módulo,
    // hoje fica selecionado e o resumo do dia já aparece abaixo do calendário.
    if (!oldWidget.isShellVisible && widget.isShellVisible) {
      _filledDayPrimedForAdd = null;
      _applyTodaySelection();
      unawaited(_warmFinanceForAgenda());
      if (_userDocId.isNotEmpty) {
        unawaited(
          ExternalCalendarScheduledSync.runCatchUpIfNeeded(_userDocId)
              .then((_) {
            if (!mounted) return;
            unawaited(_refreshGoogleDays());
            unawaited(_refreshAppleDays());
          }),
        );
      }
    }
    if (oldWidget.uid != widget.uid) {
      _calendarWeekStart = AgendaCalendarWeekStartPreferences.defaultValue;
      unawaited(_loadCalendarWeekStart());
      unawaited(_warmFinanceForAgenda());
    }
  }

  @override
  void dispose() {
    FinanceTransactionsHub.revision.removeListener(_onFinanceHubForAgendaSeed);
    _googleEnabledSub?.cancel();
    super.dispose();
  }

  void _onFinanceHubForAgendaSeed() {
    if (!mounted) return;
    // Invalida seed e recarrega do cache/servidor — streams também atualizam.
    unawaited(_warmFinanceForAgenda(forceServer: true));
  }

  Future<void> _warmFinanceForAgenda({bool forceServer = false}) async {
    final uid = _userDocId;
    if (uid.isEmpty) return;
    unawaited(
      FinanceInstantPrefetchService.warmUpForAgenda(uid, _focusedDay),
    );
    try {
      final data = await FinanceMonthCache.fetchMonth(
        uid,
        _focusedDay,
        forceServer: forceServer,
      );
      if (!mounted) return;
      final byDay = <DateTime, List<AgendaFinancePendingItem>>{};
      for (final e in data.entries) {
        final day = agendaFinanceDayKey(e.date);
        byDay.putIfAbsent(day, () => []).add(
              AgendaFinancePendingItem(
                docId: e.id,
                type: e.type,
                data: {
                  'date': Timestamp.fromDate(e.date),
                  'amount': e.amount,
                  'type': e.type,
                  'description': e.description,
                  'category': e.category,
                  'status': e.status,
                  if (e.financeAccountId != null)
                    'financeAccountId': e.financeAccountId,
                  if (e.calendarColorHex != null)
                    'calendarColorHex': e.calendarColorHex,
                },
              ),
            );
      }
      setState(() => _seedFinanceByDay = byDay);
      unawaited(FinanceMonthCache.prefetchAdjacentMonths(uid, _focusedDay));
    } catch (_) {}
  }

  void _retryStream() => setState(() => _streamGeneration++);

  // ── Streams guardados no State ────────────────────────────────────────────
  // Antes eram criados dentro do build(): cada setState (tocar num dia, trocar
  // aba) cancelava e reabria 6 listeners — inclusive a consulta de até 2500
  // lembretes. Agora só recriam ao trocar de usuário, de ANO focado ou em
  // «Tentar novamente».
  String? _streamsUid;
  int? _streamsGeneration;
  int? _remindersStreamYear;
  Stream<QuerySnapshot<Map<String, dynamic>>>? _incomePendingStream;
  Stream<QuerySnapshot<Map<String, dynamic>>>? _expensePendingStream;
  Stream<Map<String, dynamic>>? _incomePrefsStream;
  Stream<Map<String, dynamic>>? _expensePrefsStream;
  Stream<List<FinanceAccount>>? _accountsStream;
  Stream<QuerySnapshot<Map<String, dynamic>>>? _remindersStream;

  void _ensureAgendaStreams() {
    final uid = _userDocId;
    final gen = _streamGeneration;
    final all = _streamsUid != uid ||
        _streamsGeneration != gen ||
        _incomePendingStream == null;
    if (all) {
      _streamsUid = uid;
      _streamsGeneration = gen;
      _incomePendingStream =
          financeTransactionsPendingSnapshots(uid: uid, type: 'income');
      _expensePendingStream =
          financeTransactionsPendingSnapshots(uid: uid, type: 'expense');
      _incomePrefsStream = FixedIncomePreferencesService().watch(uid);
      _expensePrefsStream = FixedExpensePreferencesService().watch(uid);
      _accountsStream = FinanceAccountsService().streamAccounts(uid);
    }
    final year = _focusedDay.year;
    if (all || _remindersStreamYear != year || _remindersStream == null) {
      _remindersStreamYear = year;
      _remindersStream = _remindersPeriodStream();
    }
  }

  Future<void> _loadCalendarWeekStart() async {
    final value = await AgendaCalendarWeekStartPreferences.load(_userDocId);
    if (!mounted || value == _calendarWeekStart) return;
    setState(() => _calendarWeekStart = value);
  }

  Future<void> _bootstrapGoogleCalendar() async {
    if (_userDocId.isEmpty) return;
    await GoogleCalendarSyncService.warmUpIfEnabled(_userDocId);
    if (mounted) await _refreshGoogleDays();
  }

  Future<void> _bootstrapAppleCalendar() async {
    if (_userDocId.isEmpty || !AppleCalendarSyncService.isPlatformSupported) {
      return;
    }
    await AppleCalendarSyncService.warmUpIfEnabled(_userDocId);
    if (mounted) await _refreshAppleDays();
  }

  Future<void> _refreshAppleDays() async {
    if (_userDocId.isEmpty || !AppleCalendarSyncService.isPlatformSupported) {
      return;
    }
    if (!await AppleCalendarSyncService.isEnabled(_userDocId)) {
      if (mounted) {
        setState(() {
          _appleBusyDays = {};
          _appleEventsByDay = {};
          _appleEnabled = false;
        });
      }
      return;
    }
    final events = await AppleCalendarSyncService.fetchEventsForMonth(
      _focusedDay,
      userDocId: _userDocId,
    );
    final byDay = AppleCalendarSyncService.groupEventsByDay(events);
    if (mounted) {
      setState(() {
        _appleEventsByDay = byDay;
        _appleBusyDays = byDay.keys.toSet();
        _appleEnabled = true;
      });
    }
  }

  Future<void> _refreshGoogleDays() async {
    if (_userDocId.isEmpty) return;
    if (!await GoogleCalendarSyncService.isEnabled(_userDocId)) {
      if (mounted) {
        setState(() {
          _googleBusyDays = {};
          _googleEventsByDay = {};
        });
      }
      return;
    }
    setState(() => _googleSyncLoading = true);
    try {
      final events = await GoogleCalendarSyncService.fetchEventsForMonth(
        _focusedDay,
        userDocId: _userDocId,
      );
      await GoogleCalendarSyncService.syncBidirectional(
        userDocId: _userDocId,
        googleEvents: events,
      );
      final freshEvents = await GoogleCalendarSyncService.fetchEventsForMonth(
        _focusedDay,
        userDocId: _userDocId,
      );
      final byDay = GoogleCalendarSyncService.groupEventsByDay(freshEvents);
      if (mounted) {
        setState(() {
          _googleEventsByDay = byDay;
          _googleBusyDays = byDay.keys.toSet();
        });
      }
    } finally {
      if (mounted) setState(() => _googleSyncLoading = false);
    }
  }

  Set<String> _linkedGoogleEventIds(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) {
    return docs
        .map((d) => (d.data()['googleEventId'] ?? '').toString().trim())
        .where((id) => id.isNotEmpty)
        .toSet();
  }

  bool _isSameDay(DateTime? a, DateTime b) {
    if (a == null) return false;
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }

  Color _colorFromHex(String? raw) {
    if (raw == null || raw.trim().isEmpty) return _corCompromisso;
    var c = raw.trim().replaceAll('#', '');
    if (c.length == 6) c = 'FF$c';
    final v = int.tryParse(c, radix: 16);
    if (v == null) return _corCompromisso;
    return Color(v);
  }

  DateTime _dayKey(DateTime d) => DateTime(d.year, d.month, d.day);

  void _alternarModoSelecao() {
    setState(() {
      _modoSelecao = !_modoSelecao;
      _diasSel.clear();
      if (_modoSelecao && _selectedDay != null) {
        _diasSel.add(_dayKey(_selectedDay!));
      }
    });
  }

  /// Toque longo num dia ou compromisso: entra na seleção com ele marcado.
  void _entrarSelecaoCom(DateTime dia) {
    final k = _dayKey(dia);
    setState(() {
      if (!_modoSelecao) {
        _modoSelecao = true;
        _diasSel.clear();
      }
      if (!_diasSel.remove(k)) _diasSel.add(k);
    });
  }

  (DateTime, DateTime) _weekBounds(DateTime anchor) {
    final d = _dayKey(anchor);
    final offset = _calendarWeekStart == StartingDayOfWeek.sunday
        ? d.weekday % 7
        : d.weekday - 1;
    final start = d.subtract(Duration(days: offset));
    final end = start.add(const Duration(days: 6));
    return (start, end);
  }

  (DateTime, DateTime) _monthBounds(DateTime anchor) {
    final start = DateTime(anchor.year, anchor.month, 1);
    final end = DateTime(anchor.year, anchor.month + 1, 0);
    return (start, end);
  }

  Future<void> _runBulkClear({
    required DateTime start,
    required DateTime end,
    required String title,
    required String periodLabel,
    required Color accent,
    required Color accent2,
    IconData icon = Icons.delete_sweep_rounded,
  }) async {
    if (_userDocId.isEmpty || _bulkClearLoading || !mounted) return;

    setState(() => _bulkClearLoading = true);
    try {
      // Prévia completa (dono 02/10/2026): compromissos do app/Google/Apple/anuais
      // + lançamentos financeiros que aparecem no calendário.
      final res =
          await Future.wait<List<QueryDocumentSnapshot<Map<String, dynamic>>>>([
        CompromissoReminderService.fetchCompromissosInRange(
          userDocId: _userDocId,
          start: start,
          end: end,
        ).timeout(const Duration(seconds: 25)),
        CompromissoReminderService.fetchFinanceiroNoCalendarioInRange(
          userDocId: _userDocId,
          start: start,
          end: end,
        ).catchError(
            (Object _) => <QueryDocumentSnapshot<Map<String, dynamic>>>[]),
      ]);
      final docs = res[0];
      final finDocs = res[1];
      if (!mounted) return;

      DateTime? dt(Object? raw) => raw is Timestamp ? raw.toDate() : null;
      final itens = <AgendaBulkClearPreviewItem>[
        for (final d in docs)
          AgendaBulkClearPreviewItem(
            date: dt(d.data()['date']),
            title: (d.data()['title'] ?? '').toString(),
            origem: YearlyCommitmentRepeatService.isYearlyRepeatEntry(d.data())
                ? 'anual'
                : (d.data()['googleEventId'] ?? '').toString().trim().isNotEmpty
                    ? 'google'
                    : (d.data()['appleEventId'] ?? '')
                            .toString()
                            .trim()
                            .isNotEmpty
                        ? 'apple'
                        : 'app',
          ),
        for (final d in finDocs)
          AgendaBulkClearPreviewItem(
            date: dt(d.data()['date']),
            title: (d.data()['description'] ?? d.data()['category'] ?? '')
                .toString(),
            origem: 'financeiro',
          ),
      ];

      final ok = await showAgendaBulkClearPreview(
        context,
        title: title,
        periodLabel: periodLabel,
        accent: accent,
        accent2: accent2,
        icon: icon,
        itens: itens,
      );
      if (!ok || !mounted) return;

      final removed = await CompromissoReminderService.clearCompromissosBulk(
        userDocId: _userDocId,
        docs: docs,
      );
      final tirados = finDocs.isEmpty
          ? 0
          : await CompromissoReminderService.tirarFinanceiroDoCalendario(
              finDocs);
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            trv(removed == 0 && tirados == 0
                ? 'Nada foi removido.'
                : [
                    if (removed > 0)
                      '$removed compromisso${removed == 1 ? '' : 's'} removido${removed == 1 ? '' : 's'}',
                    if (tirados > 0)
                      '$tirados lançamento${tirados == 1 ? '' : 's'} fora do calendário',
                  ].join(' · ')),
          ),
        ),
      );
      unawaited(_refreshGoogleDays());
      setState(() => _streamGeneration++);
    } finally {
      if (mounted) setState(() => _bulkClearLoading = false);
    }
  }

  Future<void> _onClearWeek() async {
    final anchor = _selectedDay ?? _focusedDay;
    final (start, end) = _weekBounds(anchor);
    final fmt = DateFormat('dd/MM', 'pt_BR');
    await _runBulkClear(
      start: start,
      end: end,
      title: tr('Limpar semana'),
      periodLabel: '${fmt.format(start)} — ${fmt.format(end)}',
      accent: const Color(0xFF0EA5E9),
      accent2: const Color(0xFF2563EB),
      icon: Icons.view_week_rounded,
    );
  }

  Future<void> _onClearMonth() async {
    final (start, end) = _monthBounds(_focusedDay);
    await _runBulkClear(
      start: start,
      end: end,
      title: tr('Limpar mês'),
      periodLabel: _focusedMonthTitle(),
      accent: const Color(0xFFF59E0B),
      accent2: const Color(0xFFEA580C),
      icon: Icons.calendar_month_rounded,
    );
  }

  Future<void> _onClearPeriod() async {
    final anchor = _selectedDay ?? _focusedDay;
    final picked = await showAgendaBulkClearPeriodDialog(
      context,
      initialRef: anchor,
    );
    if (picked == null || !mounted) return;

    final start = _dayKey(picked.start);
    final end = _dayKey(picked.end);
    final fmt = DateFormat('dd/MM/yyyy', 'pt_BR');
    await _runBulkClear(
      start: start,
      end: end,
      title: tr('Limpar por período'),
      periodLabel: '${fmt.format(start)} — ${fmt.format(end)}',
      accent: const Color(0xFFA855F7),
      accent2: const Color(0xFF7C3AED),
      icon: Icons.date_range_rounded,
    );
  }

  /// Janela de lembretes: ano focado ± repetições anuais (evita stream sem filtro).
  (DateTime, DateTime) _remindersQueryBounds() {
    final y = _focusedDay.year;
    final start = DateTime(y - 1, 1, 1);
    final end = DateTime(y + 6, 12, 31, 23, 59, 59);
    return (start, end);
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> _remindersPeriodStream() {
    final (start, end) = _remindersQueryBounds();
    // Escuta única compartilhada por usuário+ano, que só fecha 20 s depois de
    // sair da Agenda: entrar/sair da Agenda (ou o Início com a mesma consulta)
    // abria e fechava o MESMO alvo do Firestore em sequência — gatilho do
    // INTERNAL ASSERTION ca9/b815 na web. «Tentar novamente» descarta a antiga.
    final key = '$_userDocId|${_focusedDay.year}';
    if (_lastRemindersGen != _streamGeneration) {
      _remindersShared.descartar(key);
      _lastRemindersGen = _streamGeneration;
    }
    return _remindersShared
        .obter(
          key,
          () => FirebaseFirestore.instance
              .collection('users')
              .doc(_userDocId)
              .collection('reminders')
              .where('date', isGreaterThanOrEqualTo: Timestamp.fromDate(start))
              .where('date', isLessThanOrEqualTo: Timestamp.fromDate(end))
              .orderBy('date')
              .limit(2500)
              .snapshots(),
        )
        .stream;
  }

  static final FinanceSharedStreamCache<QuerySnapshot<Map<String, dynamic>>>
      _remindersShared =
      FinanceSharedStreamCache<QuerySnapshot<Map<String, dynamic>>>();
  int _lastRemindersGen = 0;

  String _focusedMonthTitle() {
    final raw = dataNoIdioma("MMMM 'de' y").format(_focusedDay);
    return raw[0].toUpperCase() + raw.substring(1);
  }

  List<Map<String, dynamic>> _itemsForFocusedMonth(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) {
    final start = DateTime(_focusedDay.year, _focusedDay.month, 1);
    final end =
        DateTime(_focusedDay.year, _focusedDay.month + 1, 0, 23, 59, 59);
    final items = <Map<String, dynamic>>[];
    for (final doc in docs) {
      final data = doc.data();
      final date = CompromissoReminderService.dateFromDoc(data);
      if (date == null) continue;
      if (date.isBefore(start) || date.isAfter(end)) continue;
      items.add({...data, 'id': doc.id});
    }
    items.sort((a, b) {
      final da = CompromissoReminderService.dateFromDoc(a);
      final db = CompromissoReminderService.dateFromDoc(b);
      if (da == null || db == null) return 0;
      final cmp = da.compareTo(db);
      if (cmp != 0) return cmp;
      return (a['time'] ?? '')
          .toString()
          .compareTo((b['time'] ?? '').toString());
    });
    return items;
  }

  List<Map<String, dynamic>> _itemsForDateRange(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
    DateTime start,
    DateTime end,
  ) {
    final startDay = _dayKey(start);
    final endDay = DateTime(end.year, end.month, end.day, 23, 59, 59);
    final items = <Map<String, dynamic>>[];
    for (final doc in docs) {
      final data = doc.data();
      final date = CompromissoReminderService.dateFromDoc(data);
      if (date == null) continue;
      if (date.isBefore(startDay) || date.isAfter(endDay)) continue;
      items.add({...data, 'id': doc.id});
    }
    items.sort((a, b) {
      final da = CompromissoReminderService.dateFromDoc(a);
      final db = CompromissoReminderService.dateFromDoc(b);
      if (da == null || db == null) return 0;
      final cmp = da.compareTo(db);
      if (cmp != 0) return cmp;
      return (a['time'] ?? '')
          .toString()
          .compareTo((b['time'] ?? '').toString());
    });
    return items;
  }

  List<Map<String, dynamic>> _financeItemsForDateRange(
    Map<DateTime, List<AgendaFinancePendingItem>> financeByDay,
    DateTime start,
    DateTime end,
  ) {
    final out = <Map<String, dynamic>>[];
    final endDay = _dayKey(end);
    for (final entry in financeByDay.entries) {
      final day = entry.key;
      if (day.isBefore(_dayKey(start)) || day.isAfter(endDay)) continue;
      for (final item in entry.value) {
        out.add({
          'agendaRowKind': 'finance',
          'financeType': item.type,
          ...item.data,
        });
      }
    }
    out.sort((a, b) {
      final da = agendaFinanceEffectiveDay(a);
      final db = agendaFinanceEffectiveDay(b);
      if (da == null || db == null) return 0;
      final cmp = da.compareTo(db);
      if (cmp != 0) return cmp;
      final ta = (a['description'] ?? a['category'] ?? '').toString();
      final tb = (b['description'] ?? b['category'] ?? '').toString();
      return ta.compareTo(tb);
    });
    return out;
  }

  List<Map<String, dynamic>> _googleItemsForDateRange(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
    DateTime start,
    DateTime end,
  ) {
    final linked = _linkedGoogleEventIds(docs);
    final startDay = _dayKey(start);
    final endDay = _dayKey(end);
    final out = <Map<String, dynamic>>[];
    for (final entry in _googleEventsByDay.entries) {
      final day = entry.key;
      if (day.isBefore(startDay) || day.isAfter(endDay)) continue;
      for (final e in entry.value) {
        if (linked.contains(e.id)) continue;
        out.add({
          'agendaRowKind': 'google',
          'title': e.title,
          'date': Timestamp.fromDate(e.day),
          'time': e.timeStart,
          'endTime': e.timeEnd,
          'notes': e.notes,
        });
      }
    }
    out.sort((a, b) {
      final da = (a['date'] as Timestamp?)?.toDate();
      final db = (b['date'] as Timestamp?)?.toDate();
      if (da == null || db == null) return 0;
      final cmp = da.compareTo(db);
      if (cmp != 0) return cmp;
      return (a['time'] ?? '')
          .toString()
          .compareTo((b['time'] ?? '').toString());
    });
    return out;
  }

  String _periodoLabel(DateTime start, DateTime end) {
    final sameMonth =
        start.year == end.year && start.month == end.month && start.day == 1;
    if (sameMonth && end.day == DateTime(end.year, end.month + 1, 0).day) {
      final raw = dataNoIdioma("MMMM 'de' y").format(start);
      return raw[0].toUpperCase() + raw.substring(1);
    }
    final a = DateFormat('dd/MM/y', 'pt_BR').format(start);
    final b = DateFormat('dd/MM/y', 'pt_BR').format(end);
    return '$a — $b';
  }

  List<GoogleCalendarEventItem> _googleParticularForMonth(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) {
    final linked = _linkedGoogleEventIds(docs);
    final out = <GoogleCalendarEventItem>[];
    for (final entry in _googleEventsByDay.entries) {
      final day = entry.key;
      if (day.year != _focusedDay.year || day.month != _focusedDay.month) {
        continue;
      }
      for (final e in entry.value) {
        if (!linked.contains(e.id)) out.add(e);
      }
    }
    out.sort((a, b) {
      final c = a.day.compareTo(b.day);
      if (c != 0) return c;
      return a.timeStart.compareTo(b.timeStart);
    });
    return out;
  }

  ({List<Color> colors, bool googleOnly}) _dayVisualCombined(
    DateTime day,
    Map<DateTime, List<QueryDocumentSnapshot<Map<String, dynamic>>>> byDay,
    Map<DateTime, List<AgendaFinancePendingItem>> financeByDay,
  ) {
    final key = _dayKey(day);
    // Todas as cores do dia (cada compromisso + financeiro), sem repetir —
    // dias com mais de um compromisso dividem as cores (padrão Controle Total).
    final colors = <Color>[];
    for (final doc in byDay[key] ?? const []) {
      final c = _colorFromHex(doc.data()['colorHex']?.toString());
      if (!colors.any((x) => x.toARGB32() == c.toARGB32())) {
        colors.add(c);
      }
    }
    final financeColor = _financeMarkerColor(day, financeByDay);
    if (financeColor != null &&
        !colors.any((x) => x.toARGB32() == financeColor.toARGB32())) {
      colors.add(financeColor);
    }
    if (colors.isNotEmpty) {
      return (colors: colors, googleOnly: false);
    }
    if (_googleBusyDays.contains(key) || _appleBusyDays.contains(key)) {
      return (colors: const [], googleOnly: true);
    }
    return (colors: const [], googleOnly: false);
  }

  Widget _buildModernMesAbas({required bool isNarrow}) {
    const todosColor = Color(0xFF6366F1);
    const financeColor = Color(0xFFF97316);
    const particularColor = Color(0xFF12B5A5);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: context.appInputFill,
            borderRadius: BorderRadius.circular(16),
            border:
                Border.all(color: AppColors.deepBlue.withValues(alpha: 0.08)),
          ),
          child: Row(
            children: [
              Expanded(
                child: _mesAbaChip(
                  label: tr('Todos'),
                  icon: Icons.dashboard_rounded,
                  selected: _mesAba == _AgendaMesAba.todos,
                  color: todosColor,
                  compact: isNarrow,
                  onTap: () => setState(() => _mesAbaIndex = 0),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: _mesAbaChip(
                  label: tr('Financeiros'),
                  icon: Icons.payments_outlined,
                  selected: _mesAba == _AgendaMesAba.financeiro,
                  color: financeColor,
                  compact: isNarrow,
                  onTap: () => setState(() => _mesAbaIndex = 1),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: _mesAbaChip(
                  label: tr('Particulares'),
                  icon: Icons.event_available_rounded,
                  selected: _mesAba == _AgendaMesAba.particular,
                  color: particularColor,
                  compact: isNarrow,
                  onTap: () => setState(() => _mesAbaIndex = 2),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 6, bottom: 4, left: 4),
          child: Text(
            tr('Filtra o resumo do dia e o resumo do mês (todos, financeiro ou particular).'),
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: context.isDarkMode
                  ? context.appTextMuted
                  : Colors.grey.shade600,
            ),
          ),
        ),
      ],
    );
  }

  Widget _mesAbaChip({
    required String label,
    required IconData icon,
    required bool selected,
    required Color color,
    required bool compact,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          padding: EdgeInsets.symmetric(
            vertical: compact ? 10 : 12,
            horizontal: compact ? 8 : 12,
          ),
          decoration: BoxDecoration(
            gradient: selected
                ? LinearGradient(
                    colors: [color, color.withValues(alpha: 0.82)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  )
                : null,
            color: selected ? null : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: color.withValues(alpha: 0.28),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: compact ? 16 : 18,
                color: selected ? Colors.white : color,
              ),
              SizedBox(width: compact ? 4 : 8),
              Flexible(
                child: Text(
                  trv(label),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: compact ? 11.5 : 13,
                    color: selected ? Colors.white : context.appTextPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openExportPdfSheet(
    BuildContext context,
    List<QueryDocumentSnapshot<Map<String, dynamic>>> allDocs, {
    required Map<DateTime, List<AgendaFinancePendingItem>> financeByDay,
  }) async {
    if (!widget.profile.hasActiveLicense) {
      mostrarAvisoSeLicencaInativa(context, widget.profile);
      return;
    }
    final opts = await AgendaPdfExportSheet.show(
      context,
      focusedDay: _focusedDay,
      initialFilter: switch (_mesAba) {
        _AgendaMesAba.todos => AgendaPdfContentFilter.todos,
        _AgendaMesAba.financeiro => AgendaPdfContentFilter.financeiro,
        _AgendaMesAba.particular => AgendaPdfContentFilter.particular,
      },
    );
    if (opts == null || !context.mounted) return;
    await _exportarPdf(context, allDocs,
        financeByDay: financeByDay, opts: opts);
  }

  Future<void> _exportarPdf(
    BuildContext context,
    List<QueryDocumentSnapshot<Map<String, dynamic>>> allDocs, {
    required Map<DateTime, List<AgendaFinancePendingItem>> financeByDay,
    required AgendaPdfExportOptions opts,
  }) async {
    if (!context.mounted) return;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => PopScope(
        canPop: false,
        child: Center(
          child: Card(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 28, vertical: 22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 14),
                  Text(tr('A gerar o PDF…')),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    try {
      final start = opts.rangeStart;
      final end = opts.rangeEnd;
      final items = _itemsForDateRange(allDocs, start, end);
      final financeItems = _financeItemsForDateRange(financeByDay, start, end);
      final googleItems = _googleItemsForDateRange(allDocs, start, end);
      final periodo = _periodoLabel(start, end);
      final filterSuffix = switch (opts.contentFilter) {
        AgendaPdfContentFilter.financeiro => '_financeiro',
        AgendaPdfContentFilter.particular => '_particular',
        AgendaPdfContentFilter.todos => '_completo',
      };
      final filename = RelatorioService.reportFilenameFromPeriod(
        'agenda$filterSuffix',
        start,
        end,
      );
      final (bytes, _) =
          await RelatorioService.buildRelatorioCompromissosAudienciaBytes(
        periodo: periodo,
        items: items,
        financeItems: financeItems,
        googleItems: googleItems,
        contentFilter: opts.contentFilter,
        suggestedFilename: filename,
      );
      if (!context.mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => ReportPreviewScreen(bytes: bytes, filename: filename),
        ),
      );
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              trv('Erro ao gerar PDF: ${erroAmigavel(e)}'),
            ),
            backgroundColor: AppColors.error,
          ),
        );
      }
    } finally {
      if (context.mounted) {
        Navigator.of(context, rootNavigator: true).pop();
      }
    }
  }

  double _dayNumFontSize(bool isNarrow) => isNarrow ? 26 : 24;

  double _dayRowHeight(bool isNarrow) => isNarrow ? 68 : 64;

  List<QueryDocumentSnapshot<Map<String, dynamic>>> _filterCompromissos(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) {
    // Cópias idênticas (série anual duplicada) aparecem uma vez só.
    return YearlyCommitmentRepeatService.semCompromissosRepetidos(docs
        .where((d) => CompromissoReminderService.isCompromissoDoc(d.data()))
        .toList());
  }

  Map<DateTime, List<QueryDocumentSnapshot<Map<String, dynamic>>>> _groupByDay(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) {
    final map = <DateTime, List<QueryDocumentSnapshot<Map<String, dynamic>>>>{};
    for (final doc in docs) {
      final date = CompromissoReminderService.dateFromDoc(doc.data());
      if (date == null) continue;
      final key = _dayKey(date);
      map.putIfAbsent(key, () => []).add(doc);
    }
    for (final list in map.values) {
      list.sort((a, b) {
        final ta = (a.data()['time'] ?? '').toString();
        final tb = (b.data()['time'] ?? '').toString();
        return ta.compareTo(tb);
      });
    }
    return map;
  }

  bool _isHolidayDay(DateTime day, Set<String> holidayKeys) {
    final k = DateFormat('yyyy-MM-dd').format(day);
    return holidayKeys.contains(k);
  }

  bool _isWeekend(DateTime day) =>
      day.weekday == DateTime.saturday || day.weekday == DateTime.sunday;

  Future<void> _openCompromissoForm({
    required BuildContext context,
    DateTime? initialDate,
    List<DateTime>? initialDates,
    QueryDocumentSnapshot<Map<String, dynamic>>? existing,
    GoogleCalendarEventItem? googleEvent,
  }) async {
    if (!widget.profile.hasActiveLicense) {
      mostrarAvisoSeLicencaInativa(context, widget.profile);
      return;
    }
    final result = await Navigator.of(context).push<CompromissoFormResult?>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => CompromissoFormPage(
          profile: widget.profile,
          hasActiveLicense: widget.profile.hasActiveLicense,
          existingDoc: existing,
          initialDate: initialDate,
          initialDates: initialDates,
          googleEventSeed: googleEvent,
        ),
      ),
    );
    if (result == null || !context.mounted) return;

    try {
      if (googleEvent != null && existing == null) {
        await CompromissoReminderService.upsertFromGoogleEvent(
          userDocId: _userDocId,
          googleEventId: googleEvent.id,
          result: result,
        );
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(tr('Compromisso atualizado no Google Calendar.')),
            ),
          );
        }
      } else if (existing != null) {
        final res = await CompromissoReminderService.update(
          userDocId: _userDocId,
          doc: existing,
          result: result,
        );
        if (context.mounted) {
          final gcal = _googleEnabled
              ? (res.googleSynced
                  ? ' Sincronizado com Google Calendar.'
                  : ' Não foi possível sincronizar com Google Calendar — verifique a conexão.')
              : '';
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(trv('${res.message}$gcal'))),
          );
        }
      } else {
        final res = await CompromissoReminderService.create(
          userDocId: _userDocId,
          result: result,
        );
        if (context.mounted) {
          final count = res.created;
          final base = count > 1
              ? '$count compromissos gravados.'
              : 'Compromisso salvo.';
          final gcal = _googleEnabled
              ? (res.googleSynced
                  ? ' Sincronizado(s) com Google Calendar.'
                  : ' Salvo localmente; Google Calendar não sincronizou todos — verifique a conexão.')
              : '';
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(trv('$base$gcal'))),
          );
        }
      }
      if (mounted) {
        setState(() => _selectedDay = _dayKey(result.date));
      }
      if (_googleEnabled) unawaited(_refreshGoogleDays());
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              trv('Erro ao gravar: ${erroAmigavel(e)}'),
            ),
          ),
        );
      }
    }
  }

  Future<void> _openAgendaReminderByDoc({
    required BuildContext context,
    required QueryDocumentSnapshot<Map<String, dynamic>> doc,
  }) async {
    await _openCompromissoForm(context: context, existing: doc);
  }

  /// Abre formulário direto na data (sem segundo seletor).
  Future<void> _adicionarNaData(DateTime day) async {
    if (!widget.profile.hasActiveLicense) {
      mostrarAvisoSeLicencaInativa(context, widget.profile);
      return;
    }
    setState(() => _selectedDay = _dayKey(day));
    if (!mounted) return;
    await _openCompromissoForm(context: context, initialDate: day);
  }

  Future<QueryDocumentSnapshot<Map<String, dynamic>>?> _selecionarCompromisso(
    BuildContext context,
    List<QueryDocumentSnapshot<Map<String, dynamic>>> items, {
    String sheetTitle = 'Qual compromisso?',
  }) async {
    if (items.isEmpty) return null;
    if (items.length == 1) return items.first;
    return showModalBottomSheet<QueryDocumentSnapshot<Map<String, dynamic>>>(
      context: context,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                trv(sheetTitle),
                style: TextStyle(
                  fontWeight: FontWeight.w900,
                  fontSize: 17,
                  color: ctx.appTextPrimary,
                ),
              ),
              const SizedBox(height: 12),
              ...items.map((doc) {
                final data = doc.data();
                final title = (data['title'] ?? 'Compromisso').toString();
                final time = (data['time'] ?? '').toString();
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(
                        color: AppColors.primary.withValues(alpha: 0.2),
                      ),
                    ),
                    leading:
                        Icon(Icons.event_rounded, color: AppColors.primary),
                    title: Text(
                      trv(title),
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    subtitle: time.isNotEmpty ? Text(trv(time)) : null,
                    onTap: () => Navigator.pop(ctx, doc),
                  ),
                );
              }),
            ],
          ),
        ),
      ),
    );
  }

  Future<AgendaFinancePendingItem?> _selecionarFinancePending(
    BuildContext context,
    List<AgendaFinancePendingItem> items,
  ) async {
    if (items.isEmpty) return null;
    if (items.length == 1) return items.first;
    return showModalBottomSheet<AgendaFinancePendingItem>(
      context: context,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tr('Qual lançamento financeiro?'),
                style: TextStyle(
                  fontWeight: FontWeight.w900,
                  fontSize: 17,
                  color: ctx.appTextPrimary,
                ),
              ),
              const SizedBox(height: 12),
              ...items.map((item) {
                final data = item.data;
                final desc =
                    (data['description'] ?? data['category'] ?? 'Lançamento')
                        .toString()
                        .trim();
                final amount = ((data['amount'] ?? 0) as num).toDouble().abs();
                final label = item.isIncome ? 'Receita' : 'Despesa';
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(
                        color: (item.isIncome
                                ? const Color(0xFF0EA5E9)
                                : const Color(0xFFF97316))
                            .withValues(alpha: 0.35),
                      ),
                    ),
                    leading: Icon(
                      item.isIncome
                          ? Icons.arrow_downward_rounded
                          : Icons.arrow_upward_rounded,
                      color: item.isIncome
                          ? const Color(0xFF0EA5E9)
                          : const Color(0xFFF97316),
                    ),
                    title: Text(
                      trv(desc.isEmpty ? label : desc),
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    subtitle: Text(trv('$label · R\$ ${amount.toStringAsFixed(2)}')),
                    onTap: () => Navigator.pop(ctx, item),
                  ),
                );
              }),
            ],
          ),
        ),
      ),
    );
  }

  Future<GoogleCalendarEventItem?> _selecionarGoogleEvent(
    BuildContext context,
    List<GoogleCalendarEventItem> items, {
    String sheetTitle = 'Qual evento Google?',
  }) async {
    if (items.isEmpty) return null;
    if (items.length == 1) return items.first;
    return showModalBottomSheet<GoogleCalendarEventItem>(
      context: context,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                trv(sheetTitle),
                style: TextStyle(
                  fontWeight: FontWeight.w900,
                  fontSize: 17,
                  color: ctx.appTextPrimary,
                ),
              ),
              const SizedBox(height: 12),
              ...items.map((event) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(
                        color: GoogleCalendarSyncService.googleEventColor
                            .withValues(alpha: 0.35),
                      ),
                    ),
                    leading: const Icon(
                      Icons.event_rounded,
                      color: GoogleCalendarSyncService.googleEventColor,
                    ),
                    title: Text(
                      trv(event.title),
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    subtitle: Text(trv(event.horarioLabel)),
                    onTap: () => Navigator.pop(ctx, event),
                  ),
                );
              }),
            ],
          ),
        ),
      ),
    );
  }

  List<GoogleCalendarEventItem> _externalGoogleEventsForDay(
    DateTime day,
    Iterable<QueryDocumentSnapshot<Map<String, dynamic>>> allDocs,
  ) {
    if (!_googleEnabled) return const [];
    return GoogleCalendarSyncService.externalEventsForDay(
      day: day,
      googleEvents: _googleEventsByDay.values.expand((e) => e).toList(),
      linkedGoogleEventIds: _linkedGoogleEventIds(allDocs.toList()),
    );
  }

  Future<void> _editarItemDoDia({
    required List<QueryDocumentSnapshot<Map<String, dynamic>>> items,
    required List<AgendaFinancePendingItem> financePending,
    List<GoogleCalendarEventItem> googleEvents = const [],
  }) async {
    if (items.isEmpty && financePending.isEmpty && googleEvents.isEmpty) return;

    final onlyLocal =
        items.isNotEmpty && financePending.isEmpty && googleEvents.isEmpty;
    final onlyFinance =
        financePending.isNotEmpty && items.isEmpty && googleEvents.isEmpty;
    final onlyGoogle =
        googleEvents.isNotEmpty && items.isEmpty && financePending.isEmpty;

    if (onlyLocal) {
      final doc = await _selecionarCompromisso(context, items);
      if (doc == null || !mounted) return;
      await _openAgendaReminderByDoc(context: context, doc: doc);
      return;
    }
    if (onlyFinance) {
      final item = await _selecionarFinancePending(context, financePending);
      if (item == null || !mounted) return;
      await _editFinancePending(item);
      return;
    }
    if (onlyGoogle) {
      final event = await _selecionarGoogleEvent(context, googleEvents);
      if (event == null || !mounted) return;
      await _openCompromissoForm(context: context, googleEvent: event);
      return;
    }
    if (!mounted) return;
    final choice = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tr('O que deseja editar?'),
                style: TextStyle(
                  fontWeight: FontWeight.w900,
                  fontSize: 17,
                ),
              ),
              const SizedBox(height: 12),
              ListTile(
                leading:
                    const Icon(Icons.event_rounded, color: AppColors.primary),
                title: Text(tr('Compromisso particular')),
                onTap: () => Navigator.pop(ctx, 'compromisso'),
              ),
              if (googleEvents.isNotEmpty)
                ListTile(
                  leading: const Icon(Icons.event_rounded,
                      color: GoogleCalendarSyncService.googleEventColor),
                  title: Text(tr('Evento Google Calendar')),
                  onTap: () => Navigator.pop(ctx, 'google'),
                ),
              ListTile(
                leading: const Icon(Icons.account_balance_wallet_rounded,
                    color: Color(0xFFF97316)),
                title: Text(tr('Receita ou despesa (Financeiro)')),
                onTap: () => Navigator.pop(ctx, 'financeiro'),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'compromisso') {
      final doc = await _selecionarCompromisso(context, items);
      if (doc == null || !mounted) return;
      await _openAgendaReminderByDoc(context: context, doc: doc);
    } else if (choice == 'google') {
      final event = await _selecionarGoogleEvent(context, googleEvents);
      if (event == null || !mounted) return;
      await _openCompromissoForm(context: context, googleEvent: event);
    } else {
      final item = await _selecionarFinancePending(context, financePending);
      if (item == null || !mounted) return;
      await _editFinancePending(item);
    }
  }

  Future<void> _confirmRemoverCompromissoLocal(
    QueryDocumentSnapshot<Map<String, dynamic>> doc,
  ) async {
    // Igual ao Controle Total: prévia da série («Somente este dia», «A partir
    // desta data», «Todos») e apaga também no Google Agenda. Antes só o
    // documento do dia saía e a série anual o recriava.
    final removeu = await deleteAgendaReminder(
      context: context,
      userDocId: _userDocId,
      reminderDocId: doc.id,
      isAudiencia: false,
      reminderData: doc.data(),
    );
    if (removeu && mounted && _googleEnabled) unawaited(_refreshGoogleDays());
  }

  Future<void> _confirmRemoverGoogleEvent(GoogleCalendarEventItem event) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Remover evento Google?')),
        content: Text(
          tr('Remove "{0}" da Agenda neste dia '
          '(e do Google Calendar, se sincronizado).', [event.title]),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('Cancelar')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            child: Text(tr('Remover')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await CompromissoReminderService.deleteGoogleOnlyEvent(
      userDocId: _userDocId,
      googleEventId: event.id,
      recurringEventId: event.recurringEventId,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(tr('Evento "{0}" removido.', [event.title]))),
    );
    if (_googleEnabled) unawaited(_refreshGoogleDays());
  }

  Future<void> _removerUmCompromissoDoDia(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> items,
    List<GoogleCalendarEventItem> googleEvents,
  ) async {
    if (items.isEmpty && googleEvents.isEmpty) return;

    final onlyLocal = items.isNotEmpty && googleEvents.isEmpty;
    final onlyGoogle = googleEvents.isNotEmpty && items.isEmpty;

    if (onlyLocal) {
      final doc = await _selecionarCompromisso(
        context,
        items,
        sheetTitle: items.length == 1
            ? 'Remover compromisso'
            : 'Qual compromisso remover?',
      );
      if (doc == null || !mounted) return;
      await _confirmRemoverCompromissoLocal(doc);
      return;
    }
    if (onlyGoogle) {
      final event = await _selecionarGoogleEvent(
        context,
        googleEvents,
        sheetTitle: googleEvents.length == 1
            ? 'Remover evento Google'
            : 'Qual evento Google remover?',
      );
      if (event == null || !mounted) return;
      await _confirmRemoverGoogleEvent(event);
      return;
    }

    if (!mounted) return;
    final choice = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tr('O que deseja remover?'),
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17),
              ),
              const SizedBox(height: 12),
              ListTile(
                leading:
                    const Icon(Icons.event_rounded, color: AppColors.primary),
                title: Text(tr('Compromisso particular')),
                onTap: () => Navigator.pop(ctx, 'compromisso'),
              ),
              ListTile(
                leading: const Icon(
                  Icons.event_rounded,
                  color: GoogleCalendarSyncService.googleEventColor,
                ),
                title: Text(tr('Evento Google Calendar')),
                onTap: () => Navigator.pop(ctx, 'google'),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'compromisso') {
      final doc = await _selecionarCompromisso(
        context,
        items,
        sheetTitle: 'Qual compromisso remover?',
      );
      if (doc == null || !mounted) return;
      await _confirmRemoverCompromissoLocal(doc);
    } else if (choice == 'google') {
      final event = await _selecionarGoogleEvent(
        context,
        googleEvents,
        sheetTitle: 'Qual evento Google remover?',
      );
      if (event == null || !mounted) return;
      await _confirmRemoverGoogleEvent(event);
    }
  }

  Future<void> _limparDiaAgenda(
    DateTime day,
    List<QueryDocumentSnapshot<Map<String, dynamic>>> items, {
    List<AgendaFinancePendingItem> financePending = const [],
    List<GoogleCalendarEventItem> googleEvents = const [],
    bool selective = false,
  }) async {
    if (items.isEmpty && financePending.isEmpty && googleEvents.isEmpty) return;

    if (selective) {
      await _limparCompromissosSeletivo(day, items, googleEvents);
      return;
    }

    var removedCompromissos = 0;
    var removedGoogle = 0;
    if (items.isNotEmpty || googleEvents.isNotEmpty) {
      final total = items.length + googleEvents.length;
      final ok = await confirmarTelaCheia(
        context,
        titulo: tr('Limpar compromissos do dia?'),
        icone: Icons.delete_sweep_rounded,
        mensagem: trv(total == 1
            ? 'Remove 1 compromisso da Agenda neste dia (inclui Google Calendar se aplicável). Lançamentos do Financeiro não são alterados nesta etapa.'
            : 'Remove $total compromissos da Agenda neste dia (inclui Google Calendar se aplicável). Lançamentos do Financeiro não são alterados nesta etapa.'),
        rotuloConfirmar: 'Limpar compromissos',
        subConfirmar: 'Os compromissos do app vão para a Lixeira (30 dias).',
        iconeConfirmar: Icons.delete_sweep_rounded,
      );
      if (ok != true || !mounted) return;
      if (items.isNotEmpty) {
        removedCompromissos = await CompromissoReminderService.clearDay(
          context: context,
          userDocId: _userDocId,
          day: day,
          docs: items,
          skipConfirm: true,
        );
      }
      for (final event in googleEvents) {
        await CompromissoReminderService.deleteGoogleOnlyEvent(
          userDocId: _userDocId,
          googleEventId: event.id,
          recurringEventId: event.recurringEventId,
        );
        removedGoogle++;
      }
    }

    var removedFinance = 0;
    if (financePending.isNotEmpty && mounted) {
      final deleteFinance = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr('Lançamentos do Financeiro')),
          content: Text(
            trv(financePending.length == 1
                ? 'Este dia tem 1 conta a pagar/receber no Financeiro. '
                    'Deseja excluir o lançamento do módulo Financeiro?\n\n'
                    'Se escolher «Manter», o dia continua colorido na Agenda '
                    'até quitar ou excluir no Financeiro.'
                : 'Este dia tem ${financePending.length} lançamentos pendentes no Financeiro. '
                    'Deseja excluí-los do módulo Financeiro?\n\n'
                    'Se escolher «Manter», os dias continuam coloridos na Agenda '
                    'até quitar ou excluir no Financeiro.'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('Manter no Financeiro')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: FilledButton.styleFrom(backgroundColor: Colors.red),
              child: Text(tr('Excluir do Financeiro')),
            ),
          ],
        ),
      );
      if (deleteFinance == true) {
        removedFinance = await _deleteFinancePendingBatch(financePending);
      }
    }

    if (!mounted) return;
    if (removedCompromissos > 0 || removedGoogle > 0 || removedFinance > 0) {
      final parts = <String>[];
      if (removedCompromissos > 0) {
        parts.add(
          '$removedCompromissos compromisso${removedCompromissos == 1 ? '' : 's'} removido${removedCompromissos == 1 ? '' : 's'}',
        );
      }
      if (removedGoogle > 0) {
        parts.add(
          '$removedGoogle evento${removedGoogle == 1 ? '' : 's'} Google removido${removedGoogle == 1 ? '' : 's'}',
        );
      }
      if (removedFinance > 0) {
        parts.add(
          '$removedFinance lançamento${removedFinance == 1 ? '' : 's'} excluído${removedFinance == 1 ? '' : 's'} do Financeiro',
        );
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(trv('Dia atualizado (${parts.join(' · ')}).'))),
      );
      if (_googleEnabled) unawaited(_refreshGoogleDays());
    } else if (items.isEmpty &&
        googleEvents.isEmpty &&
        financePending.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr('Lançamentos mantidos no Financeiro.')),
        ),
      );
    }
  }

  Future<int> _deleteFinancePendingBatch(
      List<AgendaFinancePendingItem> items) async {
    if (items.isEmpty) return 0;
    final col = FirebaseFirestore.instance
        .collection('users')
        .doc(_userDocId)
        .collection('transactions');
    var removed = 0;
    for (final item in items) {
      try {
        final pairId = (item.data['transferPairId'] ?? '').toString().trim();
        if (pairId.isNotEmpty) {
          final pairSnap =
              await col.where('transferPairId', isEqualTo: pairId).get();
          for (final pairDoc in pairSnap.docs) {
            await pairDoc.reference.delete();
            removed++;
          }
        } else {
          await col.doc(item.docId).delete();
          removed++;
        }
      } catch (_) {}
    }
    if (removed > 0) {
      FinanceTransactionsHub.notifyMutated(uid: _userDocId);
    }
    return removed;
  }

  Future<void> _editFinancePending(AgendaFinancePendingItem item) async {
    if (!widget.profile.hasActiveLicense) {
      mostrarAvisoSeLicencaInativa(context, widget.profile);
      return;
    }
    final pairId = (item.data['transferPairId'] ?? '').toString().trim();
    if (pairId.isNotEmpty) {
      final accounts = await FinanceAccountsService().listOnce(_userDocId);
      if (!mounted) return;
      final saved = await FinanceTransferBottomSheet.showEdit(
        context,
        uid: widget.uid,
        profile: widget.profile,
        pairId: pairId,
        accounts: accounts,
        logModulo: 'Agenda',
      );
      if (saved && mounted) {
        FinanceTransactionsHub.notifyMutated(uid: _userDocId);
      }
      return;
    }
    final saved = await showFinanceTransactionEditDialog(
      context: context,
      uid: widget.uid,
      profile: widget.profile,
      docId: item.docId,
      current: item.data,
      type: item.type,
      logModulo: 'Agenda',
    );
    if (saved && mounted) {
      FinanceTransactionsHub.notifyMutated(uid: _userDocId);
    }
  }

  Future<void> _deleteFinancePending(AgendaFinancePendingItem item) async {
    if (!widget.profile.hasActiveLicense) {
      mostrarAvisoSeLicencaInativa(context, widget.profile);
      return;
    }
    final desc =
        (item.data['description'] ?? item.data['category'] ?? 'Lançamento')
            .toString()
            .trim();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Excluir lançamento?')),
        content: Text(
          trv(desc.isEmpty
              ? tr('Remover este lançamento pendente do Financeiro?')
              : tr('Remover «{0}» do Financeiro?', [desc])),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('Cancelar')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            child: Text(tr('Excluir')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final n = await _deleteFinancePendingBatch([item]);
    if (!mounted || n <= 0) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(tr('Lançamento excluído do Financeiro.'))),
    );
  }

  Widget _menuActionButton({
    required IconData icon,
    required String label,
    required Color color,
    List<Color>? iconGradient,
    required VoidCallback onTap,
    bool fullWidth = false,
  }) {
    final ig = iconGradient ??
        <Color>[
          color,
          Color.lerp(color, Colors.black, 0.22) ?? color,
        ];
    final menuBase = context.isDarkMode ? context.appSurface : Colors.white;
    final bgA = Color.lerp(menuBase, color, context.isDarkMode ? 0.10 : 0.05)!;
    final bgB = Color.lerp(menuBase, color, context.isDarkMode ? 0.18 : 0.11)!;
    final btn = Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [bgA, bgB],
            ),
            border: Border.all(color: color.withValues(alpha: 0.34)),
            boxShadow: [
              BoxShadow(
                color: AppColors.deepBlueDark.withValues(alpha: 0.06),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
              BoxShadow(
                color: color.withValues(alpha: 0.1),
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 58),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(colors: ig),
                      borderRadius: BorderRadius.circular(10),
                      boxShadow: [
                        BoxShadow(
                          color: color.withValues(alpha: 0.28),
                          blurRadius: 5,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Icon(icon, color: Colors.white, size: 19),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    trv(label),
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      height: 1.12,
                      color: context.isDarkMode
                          ? Color.lerp(color, Colors.white, 0.55)
                          : Color.lerp(color, const Color(0xFF0F172A), 0.38),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return fullWidth ? btn : Expanded(child: btn);
  }

  String _resumoDiaSubtitle(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> items,
    List<AgendaFinancePendingItem> financePending, {
    List<GoogleCalendarEventItem> googleEvents = const [],
  }) {
    final parts = <String>[];
    if (items.isNotEmpty) {
      parts.add(
        '${items.length} compromisso${items.length == 1 ? '' : 's'}',
      );
    }
    if (googleEvents.isNotEmpty) {
      parts.add(
        '${googleEvents.length} Google',
      );
    }
    if (financePending.isNotEmpty) {
      parts.add(
        '${financePending.length} lançamento${financePending.length == 1 ? '' : 's'} financeiro${financePending.length == 1 ? '' : 's'}',
      );
    }
    return parts.join(' · ');
  }

  void _mostrarMenuDiaAgenda(
    BuildContext context,
    DateTime day,
    List<QueryDocumentSnapshot<Map<String, dynamic>>> items, {
    List<AgendaFinancePendingItem> financePending = const [],
    List<GoogleCalendarEventItem> googleEvents = const [],
  }) {
    final dayStart = _dayKey(day);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      useRootNavigator: true,
      barrierColor: Colors.black54,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        final safeBottom = MediaQuery.viewPaddingOf(ctx).bottom;
        return SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.fromLTRB(20, 16, 20, 16 + safeBottom),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      IconButton(
                        onPressed: () => Navigator.pop(ctx),
                        icon: const Icon(Icons.arrow_back_ios_new_rounded,
                            size: 18),
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: Text(
                          tr('Cancelar'),
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ],
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        vertical: 12, horizontal: 14),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          AppColors.primary.withValues(alpha: 0.08),
                          AppColors.accent.withValues(alpha: 0.05),
                        ],
                      ),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: AppColors.primary.withValues(alpha: 0.14),
                      ),
                    ),
                    child: Text(
                      trv(dataNoIdioma("EEEE, d 'de' MMMM 'de' yyyy")
                          .format(dayStart)),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 15,
                        color: ctx.isDarkMode
                            ? ctx.appDeepTitle
                            : AppColors.deepBlue,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      _menuActionButton(
                        icon: Icons.add_circle_rounded,
                        label: tr('Adicionar compromisso'),
                        color: const Color(0xFF10B981),
                        iconGradient: const [
                          Color(0xFF10B981),
                          Color(0xFF059669),
                        ],
                        onTap: () {
                          Navigator.pop(ctx);
                          unawaited(_adicionarNaData(dayStart));
                        },
                      ),
                      const SizedBox(width: 8),
                      _menuActionButton(
                        icon: Icons.edit_rounded,
                        label: trv(items.isNotEmpty &&
                                financePending.isEmpty &&
                                googleEvents.isEmpty
                            ? 'Editar compromisso'
                            : financePending.isNotEmpty &&
                                    items.isEmpty &&
                                    googleEvents.isEmpty
                                ? 'Editar lançamento'
                                : googleEvents.isNotEmpty &&
                                        items.isEmpty &&
                                        financePending.isEmpty
                                    ? tr('Editar Google')
                                    : tr('Editar')),
                        color: const Color(0xFF0EA5E9),
                        iconGradient: const [
                          Color(0xFF0EA5E9),
                          Color(0xFF2563EB),
                        ],
                        onTap: () async {
                          Navigator.pop(ctx);
                          if (!mounted) return;
                          await _editarItemDoDia(
                            items: items,
                            financePending: financePending,
                            googleEvents: googleEvents,
                          );
                        },
                      ),
                    ],
                  ),
                  if (items.isNotEmpty || googleEvents.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    _menuActionButton(
                      icon: Icons.delete_outline_rounded,
                      label: tr('Remover compromisso'),
                      color: const Color(0xFFE11D48),
                      iconGradient: const [
                        Color(0xFFF43F5E),
                        Color(0xFFE11D48),
                      ],
                      fullWidth: true,
                      onTap: () {
                        Navigator.pop(ctx);
                        unawaited(
                            _removerUmCompromissoDoDia(items, googleEvents));
                      },
                    ),
                  ],
                  const SizedBox(height: 8),
                  _menuActionButton(
                    icon: Icons.delete_sweep_rounded,
                    label: tr('Limpar dia'),
                    color: const Color(0xFFEF4444),
                    iconGradient: const [
                      Color(0xFFF43F5E),
                      Color(0xFFDC2626),
                    ],
                    fullWidth: true,
                    onTap: () {
                      Navigator.pop(ctx);
                      unawaited(_mostrarOpcoesLimparDia(
                        dayStart,
                        items,
                        financePending: financePending,
                        googleEvents: googleEvents,
                      ));
                    },
                  ),
                  if (items.isNotEmpty ||
                      googleEvents.isNotEmpty ||
                      financePending.isNotEmpty) ...[
                    const SizedBox(height: 20),
                    const Divider(height: 1),
                    const SizedBox(height: 14),
                    AgendaModernUI.sectionHeaderOf(
                      ctx,
                      title: tr('Resumo do dia'),
                      subtitle: _resumoDiaSubtitle(
                        items,
                        financePending,
                        googleEvents: googleEvents,
                      ),
                      icon: Icons.summarize_rounded,
                      color: AppColors.primary,
                    ),
                    if (items.isNotEmpty)
                      ...items.map((doc) {
                        final data = doc.data();
                        final color =
                            _colorFromHex(data['colorHex']?.toString());
                        final title =
                            (data['title'] ?? 'Compromisso').toString();
                        final time = (data['time'] ?? '').toString();
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Material(
                            color: Colors.transparent,
                            borderRadius: BorderRadius.circular(12),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () async {
                                Navigator.pop(ctx);
                                await _openAgendaReminderByDoc(
                                  context: context,
                                  doc: doc,
                                );
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 8,
                                  horizontal: 4,
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 5,
                                      height: 44,
                                      decoration: BoxDecoration(
                                        color: color,
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            trv(title),
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w900,
                                              fontSize: 15,
                                            ),
                                          ),
                                          if (time.isNotEmpty)
                                            Text(
                                              trv(time),
                                              style: TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w700,
                                                color: AppColors.primary,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: tr('Remover'),
                                      visualDensity: VisualDensity.compact,
                                      icon: Icon(
                                        Icons.delete_outline_rounded,
                                        color: Colors.red.shade700,
                                        size: 22,
                                      ),
                                      onPressed: () {
                                        Navigator.pop(ctx);
                                        unawaited(
                                            _confirmRemoverCompromissoLocal(
                                                doc));
                                      },
                                    ),
                                    Icon(
                                      Icons.chevron_right_rounded,
                                      color: Colors.grey.shade500,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      }),
                    if (googleEvents.isNotEmpty)
                      ...googleEvents.map((event) {
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Material(
                            color: Colors.transparent,
                            borderRadius: BorderRadius.circular(12),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () async {
                                Navigator.pop(ctx);
                                await _openCompromissoForm(
                                  context: context,
                                  googleEvent: event,
                                );
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 8,
                                  horizontal: 4,
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 5,
                                      height: 44,
                                      decoration: BoxDecoration(
                                        color: GoogleCalendarSyncService
                                            .googleEventColor,
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            trv(event.title),
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w900,
                                              fontSize: 15,
                                            ),
                                          ),
                                          Text(
                                            tr('{0} · Google', [event.horarioLabel]),
                                            style: const TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w700,
                                              color: GoogleCalendarSyncService
                                                  .googleEventColor,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: tr('Remover'),
                                      visualDensity: VisualDensity.compact,
                                      icon: Icon(
                                        Icons.delete_outline_rounded,
                                        color: Colors.red.shade700,
                                        size: 22,
                                      ),
                                      onPressed: () {
                                        Navigator.pop(ctx);
                                        unawaited(
                                            _confirmRemoverGoogleEvent(event));
                                      },
                                    ),
                                    Icon(
                                      Icons.chevron_right_rounded,
                                      color: Colors.grey.shade500,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      }),
                    if (financePending.isNotEmpty)
                      ...financePending.map((item) {
                        final data = item.data;
                        final desc = (data['description'] ??
                                data['category'] ??
                                'Lançamento')
                            .toString()
                            .trim();
                        final amount =
                            ((data['amount'] ?? 0) as num).toDouble().abs();
                        final label = item.isIncome ? 'Receita' : 'Despesa';
                        final color = item.isIncome
                            ? const Color(0xFF0EA5E9)
                            : const Color(0xFFF97316);
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Material(
                            color: Colors.transparent,
                            borderRadius: BorderRadius.circular(12),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () async {
                                Navigator.pop(ctx);
                                if (!mounted) return;
                                await _editFinancePending(item);
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 8,
                                  horizontal: 4,
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 5,
                                      height: 44,
                                      decoration: BoxDecoration(
                                        color: color,
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            trv(desc.isEmpty ? label : desc),
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w900,
                                              fontSize: 15,
                                            ),
                                          ),
                                          Text(
                                            tr('{0} · R\$ {1} · Financeiro', [label, amount.toStringAsFixed(2)]),
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w700,
                                              color: color,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Icon(
                                      Icons.chevron_right_rounded,
                                      color: Colors.grey.shade500,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      }),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _confirmDelete(
    QueryDocumentSnapshot<Map<String, dynamic>> doc,
  ) async {
    // Igual ao Controle Total: prévia da série («Somente este dia», «A partir
    // desta data», «Todos») e apaga também no Google Agenda. Antes só o
    // documento do dia saía e a série anual o recriava.
    final removeu = await deleteAgendaReminder(
      context: context,
      userDocId: _userDocId,
      reminderDocId: doc.id,
      isAudiencia: false,
      reminderData: doc.data(),
    );
    if (removeu && mounted && _googleEnabled) unawaited(_refreshGoogleDays());
  }

  Future<void> _confirmDeleteGoogleEvent(GoogleCalendarEventItem event) async {
    final isRecurring =
        event.isRecurringInstance || event.isLikelyReadOnlyGoogleEvent;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Excluir evento Google?')),
        content: Text(
          trv(isRecurring
              ? 'Remover «${event.title}»?\n\n'
                  'Compromissos anuais/recorrentes serão excluídos da série no Google '
                  'quando possível. Se o Google bloquear (ex.: aniversário de contatos), '
                  'o evento será ocultado da Agenda WISDOMAPP.'
              : 'Remover «${event.title}» do Google Calendar?\n\n'
                  'Esta ação também remove da Agenda WISDOMAPP.'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('Cancelar')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            child: Text(tr('Excluir')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final deletedOnGoogle =
        await CompromissoReminderService.deleteGoogleOnlyEvent(
      userDocId: _userDocId,
      googleEventId: event.id,
      recurringEventId: event.recurringEventId,
    );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            trv(deletedOnGoogle
                ? 'Evento excluído do Google Calendar.'
                : 'Removido da Agenda WISDOMAPP. '
                    '(O Google não permitiu apagar na nuvem — comum em aniversários fixos.)'),
          ),
        ),
      );
    }
    if (_googleEnabled) unawaited(_refreshGoogleDays());
  }

  Future<void> _limparCompromissosSeletivo(
    DateTime day,
    List<QueryDocumentSnapshot<Map<String, dynamic>>> items,
    List<GoogleCalendarEventItem> googleEvents,
  ) async {
    if (items.isEmpty && googleEvents.isEmpty) return;

    final selectedLocal = <String>{};
    final selectedGoogle = <String>{};

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final safeBottom = MediaQuery.viewPaddingOf(ctx).bottom;
            final anySelected =
                selectedLocal.isNotEmpty || selectedGoogle.isNotEmpty;
            return SafeArea(
              top: false,
              child: Padding(
                padding: EdgeInsets.fromLTRB(20, 16, 20, 16 + safeBottom),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      tr('Selecionar para remover'),
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 17,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      trv(dataNoIdioma("d 'de' MMMM").format(day)),
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: ctx.isDarkMode
                            ? ctx.appTextSecondary
                            : Colors.grey.shade700,
                      ),
                    ),
                    const SizedBox(height: 12),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: MediaQuery.sizeOf(ctx).height * 0.45,
                      ),
                      child: SingleChildScrollView(
                        child: Column(
                          children: [
                            ...items.map((doc) {
                              final data = doc.data();
                              final title =
                                  (data['title'] ?? 'Compromisso').toString();
                              final time = (data['time'] ?? '').toString();
                              return CheckboxListTile(
                                value: selectedLocal.contains(doc.id),
                                onChanged: (v) {
                                  setSheetState(() {
                                    if (v == true) {
                                      selectedLocal.add(doc.id);
                                    } else {
                                      selectedLocal.remove(doc.id);
                                    }
                                  });
                                },
                                title: Text(trv(title)),
                                subtitle: time.isNotEmpty ? Text(trv(time)) : null,
                                secondary: const Icon(Icons.event_rounded),
                              );
                            }),
                            ...googleEvents.map((event) {
                              return CheckboxListTile(
                                value: selectedGoogle.contains(event.id),
                                onChanged: (v) {
                                  setSheetState(() {
                                    if (v == true) {
                                      selectedGoogle.add(event.id);
                                    } else {
                                      selectedGoogle.remove(event.id);
                                    }
                                  });
                                },
                                title: Text(trv(event.title)),
                                subtitle:
                                    Text(tr('{0} · Google', [event.horarioLabel])),
                                secondary: const Icon(
                                  Icons.event_rounded,
                                  color: GoogleCalendarSyncService
                                      .googleEventColor,
                                ),
                              );
                            }),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    FilledButton(
                      onPressed:
                          anySelected ? () => Navigator.pop(ctx, true) : null,
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.red,
                        minimumSize: const Size(double.infinity, 48),
                      ),
                      child: Text(tr('Remover selecionados')),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    if (confirmed != true || !mounted) return;

    var removedLocal = 0;
    var removedGoogle = 0;

    for (final doc in items.where((d) => selectedLocal.contains(d.id))) {
      try {
        final data = doc.data();
        await CompromissoReminderService.deleteOne(
          userDocId: _userDocId,
          reminderDocId: doc.id,
          googleEventId: (data['googleEventId'] ?? '').toString(),
        );
        removedLocal++;
      } catch (_) {}
    }

    for (final event
        in googleEvents.where((e) => selectedGoogle.contains(e.id))) {
      await CompromissoReminderService.deleteGoogleOnlyEvent(
        userDocId: _userDocId,
        googleEventId: event.id,
        recurringEventId: event.recurringEventId,
      );
      removedGoogle++;
    }

    if (!mounted) return;
    if (removedLocal > 0 || removedGoogle > 0) {
      final parts = <String>[];
      if (removedLocal > 0) {
        parts.add('$removedLocal compromisso${removedLocal == 1 ? '' : 's'}');
      }
      if (removedGoogle > 0) {
        parts.add('$removedGoogle Google');
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(
                trv('Removido${parts.length == 1 && removedLocal + removedGoogle == 1 ? '' : 's'}: ${parts.join(' · ')}.'))),
      );
      if (_googleEnabled) unawaited(_refreshGoogleDays());
    }
  }

  Future<void> _mostrarOpcoesLimparDia(
    DateTime day,
    List<QueryDocumentSnapshot<Map<String, dynamic>>> items, {
    List<AgendaFinancePendingItem> financePending = const [],
    List<GoogleCalendarEventItem> googleEvents = const [],
  }) async {
    if (items.isEmpty && googleEvents.isEmpty && financePending.isEmpty) return;

    final choice = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tr('Limpar compromissos'),
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17),
              ),
              const SizedBox(height: 12),
              if (items.isNotEmpty || googleEvents.isNotEmpty) ...[
                ListTile(
                  leading:
                      const Icon(Icons.delete_sweep_rounded, color: Colors.red),
                  title: Text(tr('Remover todos do dia')),
                  subtitle: Text(tr('Compromissos locais e Google Calendar')),
                  onTap: () => Navigator.pop(ctx, 'all'),
                ),
                ListTile(
                  leading: const Icon(Icons.checklist_rounded,
                      color: AppColors.primary),
                  title: Text(tr('Selecionar quais remover')),
                  onTap: () => Navigator.pop(ctx, 'select'),
                ),
              ],
              if (financePending.isNotEmpty)
                ListTile(
                  leading: const Icon(Icons.account_balance_wallet_rounded,
                      color: Color(0xFFF97316)),
                  title: Text(tr('Limpar lançamentos financeiros')),
                  onTap: () => Navigator.pop(ctx, 'finance'),
                ),
            ],
          ),
        ),
      ),
    );

    if (!mounted || choice == null) return;
    switch (choice) {
      case 'all':
        await _limparDiaAgenda(
          day,
          items,
          financePending: financePending,
          googleEvents: googleEvents,
        );
      case 'select':
        await _limparCompromissosSeletivo(day, items, googleEvents);
        if (financePending.isNotEmpty && mounted) {
          await _limparDiaAgenda(
            day,
            const [],
            financePending: financePending,
            googleEvents: const [],
          );
        }
      case 'finance':
        await _limparDiaAgenda(
          day,
          const [],
          financePending: financePending,
          googleEvents: const [],
        );
    }
  }

  Widget _premiumCardShell({required Widget child}) {
    return Container(
      width: double.infinity,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: context.isDarkMode ? context.appSurface : Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: context.isDarkMode
              ? context.appChipIdleBorder
              : AppColors.deepBlue.withValues(alpha: 0.12),
        ),
        boxShadow: [
          BoxShadow(
            color: (context.isDarkMode ? Colors.black : AppColors.deepBlueDark)
                .withValues(alpha: context.isDarkMode ? 0.4 : 0.1),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
          BoxShadow(
            color: AppColors.accent.withValues(alpha: 0.05),
            blurRadius: 14,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            height: 4,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: AppColors.logoGradient,
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }

  /// Pequeno selo "HOJE" acima do dia atual — destaque garantido mesmo com
  /// célula colorida (padrão Controle Total).
  Widget _todayBadge() {
    return Positioned(
      top: -4,
      right: -2,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF6366F1), Color(0xFF8B5CF6)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: Colors.white, width: 1.4),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF6366F1).withValues(alpha: 0.55),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Text(
          tr('HOJE'),
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w900,
            fontSize: 8.5,
            letterSpacing: 0.6,
            height: 1.0,
          ),
        ),
      ),
    );
  }

  /// Envolve a célula do dia atual com o selo "HOJE" acima (Controle Total).
  Widget _withTodayBadge(Widget cell) {
    return Stack(
      alignment: Alignment.center,
      clipBehavior: Clip.none,
      children: [cell, _todayBadge()],
    );
  }

  /// Controle do PageView do calendário (setas do cabeçalho do CT).
  PageController? _calPageController;

  /// Dia sem nada (padrão Controle Total): quadradinho claro; sábado,
  /// domingo e feriado em vermelho clarinho.
  Widget _diaVazioCaixa(DateTime day,
      {required bool isHoliday, required bool isNarrow}) {
    final red = isHoliday || _isWeekend(day);
    final corRed = context.appCalendarHoliday;
    final dark = context.isDarkMode;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 1, vertical: 2),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: red
            ? corRed.withValues(alpha: dark ? 0.16 : 0.08)
            : (dark ? context.appSurface : Colors.white),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: red
              ? corRed.withValues(alpha: 0.35)
              : (dark ? context.appChipIdleBorder : const Color(0xFFE2E8F0)),
          width: 1.1,
        ),
      ),
      child: Text(
        trv('${day.day}'),
        style: TextStyle(
          fontSize: _dayNumFontSize(isNarrow),
          fontWeight: red ? FontWeight.w900 : FontWeight.w700,
          color: red
              ? corRed
              : (dark ? context.appTextPrimary : const Color(0xFF0F172A)),
        ),
      ),
    );
  }

  Widget _dayCell({
    required DateTime day,
    required bool isToday,
    required bool isSelected,
    required bool isHoliday,
    required List<Color> fillColors,
    required bool googleOnly,
    required bool isNarrow,
  }) {
    final base = _dayCellBase(
      day: day,
      isToday: isToday,
      isSelected: isSelected,
      isHoliday: isHoliday,
      fillColors: fillColors,
      googleOnly: googleOnly,
      isNarrow: isNarrow,
    );
    // Pontinhos no rodapé (um por cor do dia), como no Controle Total.
    if (fillColors.isEmpty) return base;
    return Stack(
      fit: StackFit.expand,
      children: [
        base,
        Positioned(
          left: 0,
          right: 0,
          bottom: 6,
          child: Center(child: EscalaDiaPontos(cores: fillColors)),
        ),
      ],
    );
  }

  Widget _dayCellBase({
    required DateTime day,
    required bool isToday,
    required bool isSelected,
    required bool isHoliday,
    required List<Color> fillColors,
    required bool googleOnly,
    required bool isNarrow,
  }) {
    final numSize = _dayNumFontSize(isNarrow);
    final redDay = isHoliday || _isWeekend(day);
    final hasFill = fillColors.isNotEmpty || googleOnly;
    final borderColor = fillColors.isNotEmpty
        ? fillColors.first
        : (googleOnly
            ? GoogleCalendarSyncService.googleEventColor
            : AppColors.primary);

    if (isSelected && !hasFill) {
      final cell = AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        margin: const EdgeInsets.symmetric(horizontal: 1, vertical: 2),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          gradient: const LinearGradient(
            colors: AppColors.logoGradient,
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          boxShadow: [
            BoxShadow(
              color: AppColors.primary.withValues(alpha: 0.35),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        padding: const EdgeInsets.all(2.5),
        child: Container(
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: context.isDarkMode ? context.appSurface : Colors.white,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            trv('${day.day}'),
            style: TextStyle(
              color: redDay ? const Color(0xFFE53935) : AppColors.primary,
              fontWeight: FontWeight.w900,
              fontSize: numSize,
            ),
          ),
        ),
      );
      return isToday ? _withTodayBadge(cell) : cell;
    }

    if (isToday && !hasFill) {
      return _withTodayBadge(
        AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          margin: const EdgeInsets.symmetric(horizontal: 1, vertical: 2),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: context.isDarkMode ? context.appSurface : Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.primary, width: 2.5),
            boxShadow: [
              BoxShadow(
                color: AppColors.primary.withValues(alpha: 0.18),
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                trv('${day.day}'),
                style: TextStyle(
                  color: redDay ? const Color(0xFFE53935) : AppColors.primary,
                  fontWeight: FontWeight.w900,
                  fontSize: numSize,
                ),
              ),
            ],
          ),
        ),
      );
    }

    // 2+ compromissos: divide a célula pelas cores (padrão Controle Total).
    // StackFit.expand evita a célula “encolher” ao tamanho do número.
    if (fillColors.length >= 2) {
      final cell = AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        margin: const EdgeInsets.symmetric(horizontal: 1, vertical: 2),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected
                ? Colors.white
                : (isToday
                    ? AppColors.primary
                    : fillColors.first.withValues(alpha: 0.9)),
            width: (isSelected || isToday) ? 2.5 : 1.2,
          ),
          boxShadow: [
            BoxShadow(
              color: fillColors.first.withValues(alpha: 0.35),
              blurRadius: isSelected ? 8 : 4,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10.5),
          child: Stack(
            fit: StackFit.expand,
            alignment: Alignment.center,
            children: [
              CustomPaint(
                painter: _CalendarDayNPartsPainter(colors: fillColors),
              ),
              Center(
                child: Text(
                  trv('${day.day}'),
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: numSize,
                    shadows: const [
                      Shadow(
                        color: Colors.black54,
                        blurRadius: 4,
                        offset: Offset(0, 1),
                      ),
                    ],
                  ),
                ),
              ),
              if (isSelected)
                Positioned(
                  top: 4,
                  right: 4,
                  child: Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                      border: Border.all(color: AppColors.primary, width: 1.5),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
      return isToday ? _withTodayBadge(cell) : cell;
    }

    if (hasFill) {
      final c = fillColors.isNotEmpty
          ? fillColors.first
          : GoogleCalendarSyncService.googleEventColor;
      final cell = AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        margin: const EdgeInsets.symmetric(horizontal: 1, vertical: 2),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [c, c.withValues(alpha: 0.78)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected
                ? Colors.white
                : (isToday
                    ? AppColors.primary
                    : borderColor.withValues(alpha: 0.9)),
            width: isSelected ? 2.5 : (isToday ? 2.5 : 1.2),
          ),
          boxShadow: [
            BoxShadow(
              color: c.withValues(alpha: 0.35),
              blurRadius: isSelected ? 8 : 4,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Stack(
          fit: StackFit.expand,
          alignment: Alignment.center,
          children: [
            Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    trv('${day.day}'),
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                      fontSize: numSize,
                    ),
                  ),
                  if (googleOnly && fillColors.isEmpty)
                    const Icon(Icons.cloud_rounded,
                        color: Colors.white70, size: 10),
                ],
              ),
            ),
            if (isSelected)
              Positioned(
                top: 4,
                right: 4,
                child: Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    border: Border.all(color: AppColors.primary, width: 1.5),
                  ),
                ),
              ),
          ],
        ),
      );
      return isToday ? _withTodayBadge(cell) : cell;
    }

    return Center(
      child: Text(
        trv('${day.day}'),
        style: TextStyle(
          color: redDay
              ? const Color(0xFFE53935)
              : (context.isDarkMode
                  ? context.appTextPrimary
                  : const Color(0xFF1A1C1E)),
          fontWeight: redDay ? FontWeight.w900 : FontWeight.w700,
          fontSize: numSize,
        ),
      ),
    );
  }

  Color? _financeMarkerColor(
    DateTime day,
    Map<DateTime, List<AgendaFinancePendingItem>> financeByDay,
  ) {
    final items = financeByDay[_dayKey(day)];
    if (items == null || items.isEmpty) return null;
    // Cor escolhida no lançamento («Cor no calendário») tem prioridade sobre o padrão.
    for (final e in items) {
      final hex = (e.data['calendarColorHex'] ?? '').toString().trim();
      if (hex.isNotEmpty) return _colorFromHex(hex);
    }
    if (items.any((e) => !e.isIncome)) return const Color(0xFFF97316);
    return const Color(0xFF0EA5E9);
  }

  /// Volta o calendário para o dia de hoje com 1 clique (padrão Controle Total).
  void _applyTodaySelection() {
    final hoje = DateTime.now();
    final norm = _dayKey(hoje);
    final changedMonth =
        _focusedDay.year != hoje.year || _focusedDay.month != hoje.month;
    setState(() {
      _focusedDay = norm;
      _selectedDay = norm;
      _filledDayPrimedForAdd = null;
    });
    if (changedMonth) {
      unawaited(_refreshGoogleDays());
      unawaited(_refreshAppleDays());
    }
  }

  /// Faixa Sync · Hoje · Config — compacta (padrão Escalas / Controle Total).
  /// Marca do modo seleção — aplicada a TODA célula (com ou sem compromisso,
  /// fim de semana, feriado, hoje). Antes ficava só dentro de `_dayCell`, e
  /// os dias vazios (desenhados por `_diaVazioCaixa`) nunca mostravam a marca.
  Widget _comMarcaSelecao(DateTime day, Widget cell) {
    if (!_modoSelecao || !_diasSel.contains(_dayKey(day))) return cell;
    return Stack(
      fit: StackFit.expand,
      clipBehavior: Clip.none,
      children: [
        cell,
        Positioned.fill(
          child: IgnorePointer(
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 1, vertical: 2),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFF7C3AED), width: 3),
                color: const Color(0xFF7C3AED).withValues(alpha: 0.18),
              ),
            ),
          ),
        ),
        const Positioned(
          top: 2,
          left: 3,
          child: IgnorePointer(
            child: CircleAvatar(
              radius: 8,
              backgroundColor: Color(0xFF7C3AED),
              child: Icon(Icons.check_rounded, size: 11, color: Colors.white),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildVoltarHojeButton({required bool isNarrow}) {
    final h = isNarrow ? 34.0 : 36.0;
    final iconSize = isNarrow ? 14.0 : 15.0;
    final fontSize = isNarrow ? 10.5 : 11.0;
    final gap = isNarrow ? 5.0 : 6.0;
    final hPad = isNarrow ? 9.0 : 10.0;
    final radius = BorderRadius.circular(10);

    Widget chip({
      required List<Color> colors,
      required VoidCallback? onTap,
      required Widget child,
      required String tooltip,
      double? width,
    }) {
      return Tooltip(
        message: trv(tooltip),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: radius,
            onTap: onTap,
            child: Ink(
              height: h,
              width: width,
              padding:
                  EdgeInsets.symmetric(horizontal: width == null ? hPad : 0),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: colors,
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: radius,
                boxShadow: [
                  BoxShadow(
                    color: colors.last.withValues(alpha: 0.18),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Center(child: child),
            ),
          ),
        ),
      );
    }

    TextStyle labelStyle() => TextStyle(
          fontSize: fontSize,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.1,
          color: Colors.white,
          height: 1.0,
        );

    Widget rotulo(IconData ic, String t) => FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(ic, size: iconSize, color: Colors.white),
              const SizedBox(width: 4),
              Text(trv(t), maxLines: 1, style: labelStyle()),
            ],
          ),
        );

    // Barra padrão Controle Total: Sincronizar · Selecionar · Hoje ·
    // Funções (engrenagem) · Lixeira — cada um com o seu degradê.
    final syncBtn = chip(
      colors: const [Color(0xFF2563EB), Color(0xFF10B981)],
      onTap: _calendarExtSyncBusy ? null : _onSyncCalendarioTap,
      tooltip: trv(_googleEnabled || _appleEnabled
          ? tr('Sincronizar Google / Apple')
          : tr('Conectar Google Agenda / Apple Calendário')),
      child: _calendarExtSyncBusy
          ? SizedBox(
              width: iconSize,
              height: iconSize,
              child: const CircularProgressIndicator(
                strokeWidth: 1.8,
                color: Colors.white,
              ),
            )
          // Desconectado: o botão NÃO puxa nem envia nada — só oferece conectar.
          : _googleEnabled || _appleEnabled
              ? rotulo(Icons.sync_rounded, 'Sincronizar')
              : rotulo(Icons.link_rounded, 'Conectar'),
    );

    final selBtn = chip(
      colors: _modoSelecao
          ? const [Color(0xFF4C1D95), Color(0xFF6D28D9)]
          : const [Color(0xFF7C3AED), Color(0xFFA855F7)],
      onTap: _alternarModoSelecao,
      tooltip: trv(_modoSelecao
          ? tr('Sair da seleção')
          : tr('Selecionar vários dias (ou pressione e segure um dia)')),
      child: rotulo(
        _modoSelecao ? Icons.close_rounded : Icons.checklist_rounded,
        _modoSelecao ? 'Concluir' : 'Selecionar',
      ),
    );

    final hojeBtn = chip(
      colors: const [AppColors.deepBlueDark, Color(0xFF0D9488)],
      onTap: _applyTodaySelection,
      tooltip: tr('Ir para hoje'),
      child: rotulo(Icons.today_rounded, 'Hoje'),
    );

    final configBtn = chip(
      colors: const [Color(0xFFEC4899), Color(0xFFF97316)],
      onTap: () => setState(() => _funcoesExpanded = !_funcoesExpanded),
      tooltip: tr('Funções do calendário'),
      width: h,
      child: Icon(
        Icons.settings_rounded,
        size: iconSize + 1,
        color: Colors.white,
      ),
    );

    final lixeiraBtn = chip(
      colors: const [Color(0xFF1F2937), Color(0xFF475569)],
      onTap: _userDocId.isEmpty
          ? null
          : () => unawaited(AgendaLixeiraPage.abrir(context, _userDocId)),
      tooltip: tr('Lixeira (compromissos excluídos)'),
      width: h,
      child: Icon(
        Icons.delete_outline_rounded,
        size: iconSize + 1,
        color: Colors.white,
      ),
    );

    return Row(
      children: [
        Expanded(flex: 13, child: syncBtn),
        SizedBox(width: gap),
        Expanded(flex: 12, child: selBtn),
        SizedBox(width: gap),
        Expanded(flex: 8, child: hojeBtn),
        SizedBox(width: gap),
        configBtn,
        SizedBox(width: gap),
        lixeiraBtn,
      ],
    );
  }

  Future<void> _onSyncCalendarioTap() async {
    if (_userDocId.isEmpty || _calendarExtSyncBusy) return;
    final gOn = await GoogleCalendarSyncService.isEnabled(_userDocId);
    final aOn = AppleCalendarSyncService.isPlatformSupported &&
        await AppleCalendarSyncService.isEnabled(_userDocId);
    if (!mounted) return;
    setState(() {
      _googleEnabled = gOn;
      _appleEnabled = aOn;
    });
    if (!gOn && !aOn) {
      await _openExternalCalendarSyncPreview();
      return;
    }
    await _sincronizarCalendarioExterno();
  }

  Future<void> _openExternalCalendarSyncPreview() async {
    if (_userDocId.isEmpty) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => ExternalCalendarSyncScreen(
          userDocId: _userDocId,
          focusMonth: _focusedDay,
          onGoogleChanged: () {
            unawaited(_refreshGoogleDays());
            if (mounted) setState(() {});
          },
          onAppleChanged: () {
            unawaited(_refreshAppleDays());
            if (mounted) setState(() {});
          },
        ),
      ),
    );
    if (!mounted) return;
    final gOn = await GoogleCalendarSyncService.isEnabled(_userDocId);
    final aOn = AppleCalendarSyncService.isPlatformSupported &&
        await AppleCalendarSyncService.isEnabled(_userDocId);
    if (!mounted) return;
    setState(() {
      _googleEnabled = gOn;
      _appleEnabled = aOn;
    });
    unawaited(_refreshGoogleDays());
    unawaited(_refreshAppleDays());
    // Liga/desliga o timer 00h/12h conforme o que ficou conectado (o painel
    // já sincroniza na hora ao conectar; desconectado → para tudo).
    unawaited(ExternalCalendarScheduledSync.reavaliar(_userDocId));
  }

  Future<void> _sincronizarCalendarioExterno() async {
    if (_calendarExtSyncBusy || _userDocId.isEmpty) return;
    setState(() => _calendarExtSyncBusy = true);
    try {
      // Rápido: só o mês visível ± 1 (antes 4 meses, um por vez).
      final r = await ExternalCalendarBidirectionalSync.runNow(
        _userDocId,
        focusMonth: _focusedDay,
      );
      if (!mounted) return;
      unawaited(_refreshGoogleDays());
      unawaited(_refreshAppleDays());
      if (r.nenhumConectado) {
        setState(() {
          _googleEnabled = false;
          _appleEnabled = false;
        });
        await _openExternalCalendarSyncPreview();
        return;
      }
      final msg = r.skipped
          ? 'Sincronização já em andamento.'
          : r.hadChanges
              ? 'Calendário sincronizado: '
                  '${r.totalPulled} trazido(s)'
                  '${r.totalPushed > 0 ? ', ${r.totalPushed} enviado(s)' : ''}'
                  '${r.totalRemoved > 0 ? ', ${r.totalRemoved} removido(s) (apagados no Google/Apple)' : ''}.'
              : 'Calendário já está em dia.';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(trv(msg)),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 3),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr('Não foi possível sincronizar agora. Verifique a internet e tente de novo.'),
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _calendarExtSyncBusy = false);
    }
  }

  Future<void> _openCalendarWeekStartSettings() async {
    var draft = _calendarWeekStart;
    final selected = await showModalBottomSheet<StartingDayOfWeek>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) => Container(
          decoration: BoxDecoration(
            color: sheetContext.isDarkMode
                ? sheetContext.appSurface
                : const Color(0xFFF8FAFC),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 42,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 16),
                      decoration: BoxDecoration(
                        color: Colors.grey.shade400,
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(9),
                        decoration: BoxDecoration(
                          color: AppColors.primary.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.view_week_rounded,
                          color: AppColors.primary,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          tr('Início da semana no calendário'),
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w900,
                            color: sheetContext.appTextPrimary,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: tr('Fechar'),
                        onPressed: () => Navigator.pop(sheetContext),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _calendarWeekStartOption(
                    selected: draft == StartingDayOfWeek.sunday,
                    title: tr('Domingo'),
                    subtitle: tr('Padrão — DOM a SAB'),
                    labels: const [
                      'DOM',
                      'SEG',
                      'TER',
                      'QUA',
                      'QUI',
                      'SEX',
                      'SAB'
                    ],
                    accent: const Color(0xFFE65100),
                    onTap: () =>
                        setSheetState(() => draft = StartingDayOfWeek.sunday),
                  ),
                  const SizedBox(height: 10),
                  _calendarWeekStartOption(
                    selected: draft == StartingDayOfWeek.monday,
                    title: tr('Segunda-feira'),
                    subtitle: tr('SEG a DOM'),
                    labels: const [
                      'SEG',
                      'TER',
                      'QUA',
                      'QUI',
                      'SEX',
                      'SAB',
                      'DOM'
                    ],
                    accent: AppColors.primary,
                    onTap: () =>
                        setSheetState(() => draft = StartingDayOfWeek.monday),
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: () => Navigator.pop(sheetContext, draft),
                    icon: const Icon(Icons.check_rounded),
                    label: Text(tr('Aplicar')),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                      backgroundColor: AppColors.primary,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (selected == null || !mounted || selected == _calendarWeekStart) {
      return;
    }
    setState(() => _calendarWeekStart = selected);
    await AgendaCalendarWeekStartPreferences.save(
      _userDocId,
      startsOnSunday: selected == StartingDayOfWeek.sunday,
    );
  }

  Widget _calendarWeekStartOption({
    required bool selected,
    required String title,
    required String subtitle,
    required List<String> labels,
    required Color accent,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: selected
                ? accent.withValues(alpha: 0.12)
                : (context.isDarkMode
                    ? context.appChipIdleBg
                    : Colors.grey.shade100),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected
                  ? accent.withValues(alpha: 0.65)
                  : (context.isDarkMode
                      ? context.appChipIdleBorder
                      : Colors.grey.shade300),
              width: selected ? 2 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    selected
                        ? Icons.radio_button_checked_rounded
                        : Icons.radio_button_off_rounded,
                    color: selected ? accent : Colors.grey.shade500,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          trv(title),
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w900,
                            color: context.isDarkMode
                                ? context.appDeepTitle
                                : AppColors.deepBlue,
                          ),
                        ),
                        Text(
                          trv(subtitle),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: context.isDarkMode
                                ? context.appTextSecondary
                                : AppColors.deepBlue.withValues(alpha: 0.65),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: labels
                    .map(
                      (label) => Expanded(
                        child: Container(
                          margin: const EdgeInsets.symmetric(horizontal: 2),
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          decoration: BoxDecoration(
                            color: context.isDarkMode
                                ? context.appSurface
                                : Colors.white,
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: Text(
                            trv(label),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w900,
                              color: label == 'SAB' || label == 'DOM'
                                  ? const Color(0xFFD32F2F)
                                  : (context.isDarkMode
                                      ? context.appCalendarWeekday
                                      : AppColors.deepBlue),
                            ),
                          ),
                        ),
                      ),
                    )
                    .toList(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCalendar(
    Map<DateTime, List<QueryDocumentSnapshot<Map<String, dynamic>>>> byDay,
    Set<String> holidayKeys,
    bool isNarrow,
    Map<DateTime, List<AgendaFinancePendingItem>> financeByDay,
  ) {
    return TableCalendar<QueryDocumentSnapshot<Map<String, dynamic>>>(
      locale: 'pt_BR',
      firstDay: DateTime(2020, 1, 1),
      lastDay: DateTime(2035, 12, 31),
      focusedDay: _focusedDay,
      selectedDayPredicate: (d) => _isSameDay(_selectedDay, d),
      calendarFormat: CalendarFormat.month,
      startingDayOfWeek: _calendarWeekStart,
      availableGestures: AvailableGestures.horizontalSwipe,
      // Cabeçalho do mês é o do Controle Total (faixa colorida acima).
      headerVisible: false,
      onCalendarCreated: (c) => _calPageController = c,
      holidayPredicate: (day) {
        final key = _dayKey(day);
        final hasItems = (byDay[key] ?? []).isNotEmpty;
        final hasFinance = (financeByDay[key] ?? []).isNotEmpty;
        return _isHolidayDay(day, holidayKeys) && !hasItems && !hasFinance;
      },
      headerStyle: HeaderStyle(
        formatButtonVisible: false,
        titleCentered: true,
        titleTextStyle: TextStyle(
          fontWeight: FontWeight.w900,
          fontSize: isNarrow ? 22 : 26,
          letterSpacing: -0.4,
          color: context.isDarkMode
              ? context.appTextPrimary
              : const Color(0xFF0F172A),
        ),
        leftChevronIcon:
            const Icon(Icons.chevron_left_rounded, color: AppColors.primary),
        rightChevronIcon:
            const Icon(Icons.chevron_right_rounded, color: AppColors.primary),
        headerPadding: EdgeInsets.symmetric(vertical: isNarrow ? 6 : 10),
      ),
      daysOfWeekHeight: isNarrow ? 30 : 32,
      rowHeight: _dayRowHeight(isNarrow),
      calendarStyle: CalendarStyle(
        outsideDaysVisible: false,
        // Cores dos compromissos vão na célula — sem pontinhos (padrão CT).
        markersMaxCount: 0,
        canMarkersOverflow: false,
        defaultTextStyle: TextStyle(
          fontWeight: FontWeight.w700,
          fontSize: _dayNumFontSize(isNarrow),
        ),
        weekendTextStyle: TextStyle(
          color: const Color(0xFFE53935),
          fontWeight: FontWeight.w900,
          fontSize: _dayNumFontSize(isNarrow),
        ),
        holidayTextStyle: TextStyle(
          color: const Color(0xFFE53935),
          fontWeight: FontWeight.w900,
          fontSize: _dayNumFontSize(isNarrow),
        ),
        todayDecoration: const BoxDecoration(shape: BoxShape.circle),
        selectedDecoration: const BoxDecoration(shape: BoxShape.circle),
        cellMargin: EdgeInsets.symmetric(
          horizontal: isNarrow ? 4 : 5,
          vertical: isNarrow ? 6 : 8,
        ),
      ),
      onPageChanged: (focused) {
        final monthChanged = focused.year != _focusedDay.year ||
            focused.month != _focusedDay.month;
        setState(() => _focusedDay = focused);
        unawaited(_refreshGoogleDays());
        unawaited(_refreshAppleDays());
        if (monthChanged) {
          unawaited(_warmFinanceForAgenda());
        }
      },
      eventLoader: (day) => byDay[_dayKey(day)] ?? [],
      onDayLongPressed: (selected, focused) {
        _entrarSelecaoCom(selected);
      },
      onDaySelected: (selected, focused) {
        final key = _dayKey(selected);
        if (_modoSelecao) {
          setState(() {
            _focusedDay = focused;
            if (!_diasSel.remove(key)) _diasSel.add(key);
          });
          return;
        }
        final items = byDay[key] ?? [];
        final financeForDay =
            financeByDay[key] ?? const <AgendaFinancePendingItem>[];
        final allDocs = byDay.values.expand((e) => e);
        final googleForDay = _externalGoogleEventsForDay(selected, allDocs);
        final vazio =
            items.isEmpty && financeForDay.isEmpty && googleForDay.isEmpty;
        // 1º toque em dia preenchido: seleciona e mostra o resumo abaixo;
        // 2º toque no mesmo dia: abre a inclusão de mais compromissos (CT).
        final segundoToque = !vazio &&
            _filledDayPrimedForAdd != null &&
            _isSameDay(_filledDayPrimedForAdd, selected);
        setState(() {
          _selectedDay = selected;
          _focusedDay = focused;
          _filledDayPrimedForAdd = vazio ? null : key;
        });
        if (!widget.profile.hasActiveLicense) {
          mostrarAvisoSeLicencaInativa(context, widget.profile);
          return;
        }
        if (vazio || segundoToque) {
          unawaited(_adicionarNaData(selected));
        }
      },
      calendarBuilders: CalendarBuilders(
        markerBuilder: (context, day, events) {
          // Divisão de cor na célula; pontinhos encolhiam o dia com 2+ itens.
          return const SizedBox.shrink();
        },
        dowBuilder: (context, day) {
          const names = ['SEG', 'TER', 'QUA', 'QUI', 'SEX', 'SAB', 'DOM'];
          final idx = day.weekday - 1;
          final isWeekend = _isWeekend(day);
          return Center(
            child: Text(
              trv(names[idx]),
              style: TextStyle(
                fontSize: isNarrow ? 11 : 10.5,
                fontWeight: FontWeight.w900,
                letterSpacing: 0.2,
                color: isWeekend
                    ? Colors.red.shade700
                    : context.appCalendarWeekday,
              ),
            ),
          );
        },
        todayBuilder: (context, day, _) {
          final visual = _dayVisualCombined(day, byDay, financeByDay);
          return _comMarcaSelecao(day, _dayCell(
            day: day,
            isToday: true,
            isSelected: _isSameDay(_selectedDay, day),
            isHoliday: _isHolidayDay(day, holidayKeys),
            fillColors: visual.colors,
            googleOnly: visual.googleOnly,
            isNarrow: isNarrow,
          ));
        },
        selectedBuilder: (context, day, _) {
          if (!_isSameDay(_selectedDay, day)) return null;
          final visual = _dayVisualCombined(day, byDay, financeByDay);
          return _comMarcaSelecao(day, _dayCell(
            day: day,
            isToday: _isSameDay(DateTime.now(), day),
            isSelected: true,
            isHoliday: _isHolidayDay(day, holidayKeys),
            fillColors: visual.colors,
            googleOnly: visual.googleOnly,
            isNarrow: isNarrow,
          ));
        },
        holidayBuilder: (context, day, _) {
          final visual = _dayVisualCombined(day, byDay, financeByDay);
          if (visual.colors.isNotEmpty || visual.googleOnly) return null;
          if (!_isSameDay(DateTime.now(), day) &&
              !_isSameDay(_selectedDay, day)) {
            return _comMarcaSelecao(day,
                _diaVazioCaixa(day, isHoliday: true, isNarrow: isNarrow));
          }
          return _comMarcaSelecao(day, _dayCell(
            day: day,
            isToday: _isSameDay(DateTime.now(), day),
            isSelected: _isSameDay(_selectedDay, day),
            isHoliday: true,
            fillColors: const [],
            googleOnly: false,
            isNarrow: isNarrow,
          ));
        },
        defaultBuilder: (context, day, _) {
          final visual = _dayVisualCombined(day, byDay, financeByDay);
          final isHol = _isHolidayDay(day, holidayKeys);
          if (visual.colors.isNotEmpty ||
              visual.googleOnly ||
              _isSameDay(DateTime.now(), day) ||
              isHol) {
            return _comMarcaSelecao(day, _dayCell(
              day: day,
              isToday: _isSameDay(DateTime.now(), day),
              isSelected: _isSameDay(_selectedDay, day),
              isHoliday: isHol,
              fillColors: visual.colors,
              googleOnly: visual.googleOnly,
              isNarrow: isNarrow,
            ));
          }
          return _comMarcaSelecao(day,
              _diaVazioCaixa(day, isHoliday: false, isNarrow: isNarrow));
        },
      ),
    );
  }

  Widget _buildRodapeTotalDia(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> items, {
    List<AgendaFinancePendingItem> incomePending = const [],
    List<AgendaFinancePendingItem> expensePending = const [],
    List<GoogleCalendarEventItem> googleOnly = const [],
  }) {
    if (_selectedDay == null) return const SizedBox.shrink();
    final day = _selectedDay!;

    return _premiumCardShell(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.today_rounded,
                    size: 18,
                    color: context.isDarkMode
                        ? context.appDeepTitle
                        : AppColors.deepBlue,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('Resumo do dia'),
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.55,
                          color: context.appTextMuted,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        trv(dataNoIdioma('EEEE, dd/MM/yyyy').format(day)),
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w900,
                          color: context.appTextPrimary,
                          height: 1.2,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: tr('Ver o dia em tela cheia'),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => unawaited(_abrirPreviaDia(
                    day,
                    items,
                    [...incomePending, ...expensePending],
                  )),
                  icon: Icon(
                    Icons.open_in_full_rounded,
                    color: context.isDarkMode
                        ? context.appDeepTitle
                        : AppColors.deepBlue,
                  ),
                ),
                IconButton(
                  tooltip: tr('Mais opções do dia'),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _mostrarMenuDiaAgenda(
                    context,
                    day,
                    items,
                    financePending: [...incomePending, ...expensePending],
                    googleEvents: googleOnly,
                  ),
                  icon: Icon(
                    Icons.more_horiz_rounded,
                    color: context.isDarkMode
                        ? context.appDeepTitle
                        : AppColors.deepBlue,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (_mesAba == _AgendaMesAba.financeiro) ...[
              if (incomePending.isEmpty && expensePending.isEmpty)
                Text(
                  tr('Nenhum lançamento financeiro pendente neste dia.'),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: context.isDarkMode
                        ? context.appTextSecondary
                        : Colors.grey.shade700,
                    height: 1.35,
                  ),
                )
              else ...[
                for (final item in incomePending)
                  _resumoFinancePendingLinha(item),
                for (final item in expensePending)
                  _resumoFinancePendingLinha(item),
              ],
            ] else if (_mesAba == _AgendaMesAba.particular) ...[
              if (items.isEmpty && googleOnly.isEmpty)
                Text(
                  tr('Nenhum compromisso particular neste dia.'),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: context.isDarkMode
                        ? context.appTextSecondary
                        : Colors.grey.shade700,
                    height: 1.35,
                  ),
                )
              else ...[
                ...items.map(_resumoCompromissoLinha),
                ...googleOnly.map(_resumoGoogleEventLinha),
              ],
            ] else ...[
              // Aba «Todos»: particulares + Google + financeiro juntos.
              if (items.isEmpty &&
                  googleOnly.isEmpty &&
                  incomePending.isEmpty &&
                  expensePending.isEmpty)
                Text(
                  tr('Nenhum compromisso ou lançamento neste dia.'),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: context.isDarkMode
                        ? context.appTextSecondary
                        : Colors.grey.shade700,
                    height: 1.35,
                  ),
                )
              else ...[
                ...items.map(_resumoCompromissoLinha),
                ...googleOnly.map(_resumoGoogleEventLinha),
                for (final item in incomePending)
                  _resumoFinancePendingLinha(item),
                for (final item in expensePending)
                  _resumoFinancePendingLinha(item),
              ],
            ],
            const SizedBox(height: 4),
            FilledButton.icon(
              onPressed: () => _adicionarNaData(day),
              icon: const Icon(Icons.add_rounded, size: 20),
              label: Text(
                tr('Adicionar compromisso'),
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
              style: FilledButton.styleFrom(
                minimumSize: const Size(double.infinity, 48),
                backgroundColor: AppColors.primary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Emoji/ícone do compromisso (`commitmentSymbol`) ou o deduzido do título.
  Widget _simboloCompromisso(
    Map<String, dynamic> data, {
    double size = 20,
    Color? color,
  }) {
    return commitmentSymbolWidget(
      symbol: CommitmentSymbol.fromData(data),
      title: (data['title'] ?? '').toString(),
      size: size,
      color: color,
    );
  }

  /// «Resumo do dia» — card colorido do compromisso local com as ações no
  /// próprio card (padrão Controle Total): compartilhar, editar e excluir.
  Widget _resumoCompromissoLinha(
      QueryDocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data();
    final color = _colorFromHex(data['colorHex']?.toString());
    final title = (data['title'] ?? 'Compromisso').toString();
    final time = (data['time'] ?? '').toString();
    final end = (data['endTime'] ?? '').toString();
    final notes = (data['notes'] ?? '').toString().trim();
    final horario = end.isNotEmpty ? '$time – $end' : time;
    final local = (data['linkLocalizacao'] ?? '').toString().trim();
    return AgendaDiaResumoCard(
      cor: color,
      simbolo: _simboloCompromisso(data, color: color),
      titulo: trv(title),
      etiqueta: data['type'] == 'audiencia' ? 'Audiência' : 'Compromisso',
      horario: horario,
      notas: [
        if (local.isNotEmpty && !local.startsWith('http')) '📍 $local',
        if (notes.isNotEmpty) notes,
      ].join('\n'),
      onTap: () => _mostrarDetalhesCompromisso(doc),
      acoes: [
        AgendaDiaResumoAcao(
          icon: Icons.share_rounded,
          tooltip: tr('Compartilhar'),
          color: const Color(0xFF22C55E),
          onPressed: () => unawaited(shareCompromisso(context, data)),
        ),
        AgendaDiaResumoAcao(
          icon: Icons.edit_rounded,
          tooltip: tr('Editar'),
          color: const Color(0xFF0EA5E9),
          onPressed: () =>
              unawaited(_openAgendaReminderByDoc(context: context, doc: doc)),
        ),
        AgendaDiaResumoAcao(
          icon: Icons.delete_outline_rounded,
          tooltip: tr('Excluir'),
          color: const Color(0xFFEF4444),
          onPressed: () => unawaited(_confirmRemoverCompromissoLocal(doc)),
        ),
      ],
    );
  }

  Widget _resumoGoogleEventLinha(GoogleCalendarEventItem event) {
    const color = GoogleCalendarSyncService.googleEventColor;
    return AgendaDiaResumoCard(
      cor: color,
      simbolo: const Icon(Icons.cloud_rounded),
      titulo: trv(event.title),
      etiqueta: 'Google',
      horario: event.horarioLabel,
      notas: event.notes.trim(),
      acoes: [
        AgendaDiaResumoAcao(
          icon: Icons.edit_rounded,
          tooltip: tr('Editar (importa do Google)'),
          color: const Color(0xFF0EA5E9),
          onPressed: () => unawaited(
              _openCompromissoForm(context: context, googleEvent: event)),
        ),
        AgendaDiaResumoAcao(
          icon: Icons.delete_outline_rounded,
          tooltip: tr('Excluir'),
          color: const Color(0xFFEF4444),
          onPressed: () => unawaited(_confirmRemoverGoogleEvent(event)),
        ),
      ],
    );
  }

  Widget _resumoFinancePendingLinha(AgendaFinancePendingItem item) {
    final isIncome = item.isIncome;
    final cor = isIncome ? const Color(0xFF0284C7) : const Color(0xFFEA580C);
    final data = item.data;
    final desc =
        (data['description'] ?? data['category'] ?? '').toString().trim();
    final title = desc.isEmpty
        ? (isIncome ? 'Receita pendente' : 'Despesa pendente')
        : desc;
    final amount = ((data['amount'] ?? 0) as num).toDouble().abs();

    return AgendaDiaResumoCard(
      cor: cor,
      simbolo:
          Icon(isIncome ? Icons.south_west_rounded : Icons.north_east_rounded),
      titulo: trv(title),
      etiqueta: isIncome ? 'Receita pendente' : 'Despesa pendente',
      valor: CurrencyFormats.formatBRL(amount),
      onTap: () => unawaited(_editFinancePending(item)),
      acoes: [
        AgendaDiaResumoAcao(
          icon: Icons.edit_rounded,
          tooltip: tr('Editar'),
          color: const Color(0xFF0EA5E9),
          onPressed: () => unawaited(_editFinancePending(item)),
        ),
        AgendaDiaResumoAcao(
          icon: Icons.delete_outline_rounded,
          tooltip: tr('Excluir'),
          color: const Color(0xFFEF4444),
          onPressed: () => unawaited(_deleteFinancePending(item)),
        ),
      ],
    );
  }

  Widget _buildMesGridModerno(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
    Map<DateTime, List<AgendaFinancePendingItem>> financeByDay,
  ) {
    final filtro = switch (_mesAba) {
      _AgendaMesAba.financeiro => 'Financeiro',
      _AgendaMesAba.particular => 'Particular',
      _ => null,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () =>
                unawaited(_abrirPreviaMes(docs, financeByDay, filtro: filtro)),
            child: Ink(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [AppColors.deepBlueDark, Color(0xFF0D9488)],
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                ),
                borderRadius: BorderRadius.circular(14),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.deepBlue.withValues(alpha: 0.22),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Row(
                children: [
                  const Icon(Icons.open_in_full_rounded,
                      color: Colors.white, size: 18),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      tr('Resumo do mês em tela cheia · {0}', [_focusedMonthTitle()]),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded, color: Colors.white),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        _buildMesGridConteudo(docs, financeByDay),
      ],
    );
  }

  Widget _buildMesGridConteudo(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
    Map<DateTime, List<AgendaFinancePendingItem>> financeByDay,
  ) {
    if (_mesAba == _AgendaMesAba.financeiro) {
      return _buildMesGridFinanceiro(financeByDay);
    }
    if (_mesAba == _AgendaMesAba.particular) {
      return _buildMesGridParticular(docs);
    }
    // Aba «Todos»: resumo do mês particular + financeiro em sequência.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildMesGridParticular(docs),
        const SizedBox(height: 12),
        _buildMesGridFinanceiro(financeByDay),
      ],
    );
  }

  Widget _buildMesGridFinanceiro(
    Map<DateTime, List<AgendaFinancePendingItem>> financeByDay,
  ) {
    final tituloMes = _focusedMonthTitle();
    var cardIndex = 0;
    final monthItems = <AgendaFinancePendingItem>[];
    for (final entry in financeByDay.entries) {
      final day = entry.key;
      if (day.year != _focusedDay.year || day.month != _focusedDay.month) {
        continue;
      }
      monthItems.addAll(entry.value);
    }
    monthItems.sort((a, b) {
      final da = agendaFinanceEffectiveDay(a.data);
      final db = agendaFinanceEffectiveDay(b.data);
      if (da == null || db == null) return 0;
      return da.compareTo(db);
    });
    if (monthItems.isEmpty) {
      return _premiumCardShell(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            tr('Nenhum compromisso financeiro pendente em {0}.', [tituloMes]),
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: context.isDarkMode
                  ? context.appTextSecondary
                  : Colors.grey.shade700,
            ),
          ),
        ),
      );
    }
    return _premiumCardShell(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AgendaModernUI.sectionHeaderOf(
              context,
              title: tr('Resumo do mês'),
              subtitle:
                  trv('Financeiro · ${monthItems.length} lançamento${monthItems.length == 1 ? '' : 's'} · $tituloMes'),
              icon: Icons.payments_outlined,
              color: const Color(0xFFF97316),
            ),
            ...monthItems.map((item) {
              final idx = cardIndex++;
              final day = agendaFinanceEffectiveDay(item.data);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (day != null) _mesCardDataLabel(day),
                  AgendaModernFadeIn(
                    index: idx,
                    child: _mesCardFinance(item),
                  ),
                ],
              );
            }),
          ],
        ),
      ),
    );
  }

  Widget _buildMesGridParticular(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) {
    final tituloMes = _focusedMonthTitle();
    var cardIndex = 0;
    final monthItems = _itemsForFocusedMonth(docs);
    final googleMonth = _googleParticularForMonth(docs);
    final total = monthItems.length + googleMonth.length;
    if (total == 0) {
      return _premiumCardShell(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            trv('Nenhum compromisso particular em $tituloMes.'
            '${_googleEnabled ? ' Eventos Google aparecem aqui quando houver sync.' : ''}'),
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: context.isDarkMode
                  ? context.appTextSecondary
                  : Colors.grey.shade700,
              height: 1.35,
            ),
          ),
        ),
      );
    }

    final docsById = {for (final d in docs) d.id: d};
    return _premiumCardShell(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AgendaModernUI.sectionHeaderOf(
              context,
              title: tr('Resumo do mês'),
              subtitle:
                  trv('Particular · $total item${total == 1 ? '' : 'ns'} · $tituloMes'
                  '${googleMonth.isNotEmpty ? ' · Google Calendar' : ''}'),
              icon: Icons.event_available_rounded,
              color: _corCompromisso,
            ),
            ...monthItems.map((row) {
              final id = (row['id'] ?? '').toString();
              final doc = docsById[id];
              if (doc == null) return const SizedBox.shrink();
              final idx = cardIndex++;
              final date = CompromissoReminderService.dateFromDoc(row);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (date != null) _mesCardDataLabel(date),
                  AgendaModernFadeIn(
                    index: idx,
                    child: _mesCardCompromisso(doc),
                  ),
                ],
              );
            }),
            ...googleMonth.map(
              (e) => _buildGoogleEventCard(e, cardIndex++),
            ),
          ],
        ),
      ),
    );
  }

  Widget _mesCardDataLabel(DateTime day) {
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 6),
      child: Text(
        trv(dataNoIdioma('EEEE, dd/MM').format(day)),
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          color:
              context.isDarkMode ? context.appTextMuted : Colors.grey.shade600,
        ),
      ),
    );
  }

  /// Rodapé do mês: só o «Exportar PDF» — a lista de feriados vive agora no
  /// rodapé do calendário (`_buildFeriadosRodapeCalendario`), sem repetir.
  Widget _buildRodapeFeriadosMes(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs, {
    required Map<DateTime, List<AgendaFinancePendingItem>> financeByDay,
  }) {
    return ModernPdfExportButton(
      onPressed: () => _openExportPdfSheet(
        context,
        docs,
        financeByDay: financeByDay,
      ),
      label: tr('Exportar PDF'),
      subtitle: _focusedMonthTitle(),
    );
  }

  /// Card moderno do compromisso particular no resumo do mês, com rodapé
  /// de ações Editar · Detalhes · Excluir (padrão Controle Total).
  Widget _mesCardCompromisso(QueryDocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data();
    final accent = _colorFromHex(data['colorHex']?.toString());
    final title = (data['title'] ?? 'Compromisso').toString();
    final time = (data['time'] ?? '').toString();
    final end = (data['endTime'] ?? '').toString();
    final notes = (data['notes'] ?? '').toString().trim();
    final horario = end.isNotEmpty ? '$time – $end' : time;
    final diaDoc = CompromissoReminderService.dateFromDoc(data);
    return GestureDetector(
      onLongPress: diaDoc == null ? null : () => _entrarSelecaoCom(diaDoc),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              context.isDarkMode ? context.appSurface : Colors.white,
              accent.withValues(alpha: context.isDarkMode ? 0.12 : 0.06),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: accent.withValues(alpha: 0.28)),
          boxShadow: [
            BoxShadow(
              color: accent.withValues(alpha: 0.14),
              blurRadius: 12,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [accent, accent.withValues(alpha: 0.75)],
                      ),
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: [
                        BoxShadow(
                          color: accent.withValues(alpha: 0.35),
                          blurRadius: 8,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: _simboloCompromisso(
                      data,
                      size: 18,
                      color: Colors.white,
                    ),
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
                            fontSize: 16,
                            color: context.appDeepTitle,
                          ),
                        ),
                        if (horario.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Row(
                            children: [
                              Icon(Icons.schedule_rounded,
                                  size: 13, color: accent),
                              const SizedBox(width: 4),
                              Text(
                                trv(horario),
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w800,
                                  color: accent,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              if (notes.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  trv(notes),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: context.isDarkMode
                        ? context.appTextSecondary
                        : Colors.grey.shade700,
                    height: 1.35,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              _mesCardRodapeAcoes(
                onEditar: () => unawaited(
                    _openAgendaReminderByDoc(context: context, doc: doc)),
                onDetalhes: () => _mostrarDetalhesCompromisso(doc),
                onExcluir: () => unawaited(_confirmDelete(doc)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Card moderno do lançamento financeiro pendente no resumo do mês.
  Widget _mesCardFinance(AgendaFinancePendingItem item) {
    const incomeGradient = [Color(0xFF0EA5E9), Color(0xFF0284C7)];
    const expenseGradient = [Color(0xFFF97316), Color(0xFFEA580C)];
    final isIncome = item.isIncome;
    final gradient = isIncome ? incomeGradient : expenseGradient;
    final accent = gradient.last;
    final data = item.data;
    final desc =
        (data['description'] ?? data['category'] ?? '').toString().trim();
    final title = desc.isEmpty
        ? (isIncome ? 'Receita pendente' : 'Despesa pendente')
        : desc;
    final amount = ((data['amount'] ?? 0) as num).toDouble().abs();
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            context.isDarkMode ? context.appSurface : Colors.white,
            accent.withValues(alpha: context.isDarkMode ? 0.12 : 0.06),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: accent.withValues(alpha: 0.28)),
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: 0.14),
            blurRadius: 12,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: gradient),
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: [
                      BoxShadow(
                        color: accent.withValues(alpha: 0.35),
                        blurRadius: 8,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: Icon(
                    isIncome
                        ? Icons.trending_up_rounded
                        : Icons.trending_down_rounded,
                    size: 18,
                    color: Colors.white,
                  ),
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
                          fontSize: 16,
                          color: context.appDeepTitle,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        trv(isIncome ? tr('Receita pendente') : tr('Despesa pendente')),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: accent,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  CurrencyFormats.formatBRL(amount),
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                    color: accent,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _mesCardRodapeAcoes(
              onEditar: () => unawaited(_editFinancePending(item)),
              onDetalhes: () => _mostrarDetalhesFinance(item),
              onExcluir: () => unawaited(_deleteFinancePending(item)),
            ),
          ],
        ),
      ),
    );
  }

  /// Rodapé padrão dos cards do mês: Editar · Detalhes · Excluir alinhados.
  Widget _mesCardRodapeAcoes({
    required VoidCallback onEditar,
    required VoidCallback onDetalhes,
    required VoidCallback onExcluir,
  }) {
    return Row(
      children: [
        _mesCardAcao(
          icon: Icons.edit_rounded,
          label: tr('Editar'),
          color: const Color(0xFF0EA5E9),
          onTap: onEditar,
        ),
        const SizedBox(width: 8),
        _mesCardAcao(
          icon: Icons.visibility_rounded,
          label: tr('Detalhes'),
          color: const Color(0xFF8B5CF6),
          onTap: onDetalhes,
        ),
        const SizedBox(width: 8),
        _mesCardAcao(
          icon: Icons.delete_outline_rounded,
          label: tr('Excluir'),
          color: const Color(0xFFEF4444),
          onTap: onExcluir,
        ),
      ],
    );
  }

  Widget _mesCardAcao({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: color.withValues(alpha: 0.30)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 16, color: color),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    trv(label),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w900,
                      color: color,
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

  /// Bottom sheet moderno com os detalhes do compromisso + ações.
  void _mostrarDetalhesCompromisso(
      QueryDocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data();
    final accent = _colorFromHex(data['colorHex']?.toString());
    final title = (data['title'] ?? 'Compromisso').toString();
    final date = CompromissoReminderService.dateFromDoc(data);
    final time = (data['time'] ?? '').toString();
    final end = (data['endTime'] ?? '').toString();
    final notes = (data['notes'] ?? '').toString().trim();
    final horario = end.isNotEmpty ? '$time – $end' : time;
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(
                      color: context.isDarkMode
                          ? context.appChipIdleBorder
                          : Colors.grey.shade300,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [accent, accent.withValues(alpha: 0.75)],
                        ),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: _simboloCompromisso(
                        data,
                        color: Colors.white,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tr('Detalhes do compromisso'),
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.55,
                              color: context.appTextMuted,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            trv(title),
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w900,
                              color: context.appTextPrimary,
                              height: 1.2,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (date != null)
                  _detalheLinha(
                    Icons.calendar_month_rounded,
                    'Data',
                    dataNoIdioma('EEEE, dd/MM/yyyy').format(date),
                    accent,
                  ),
                if (horario.isNotEmpty)
                  _detalheLinha(
                      Icons.schedule_rounded, 'Horário', horario, accent),
                if ((data['linkLocalizacao'] ?? '')
                    .toString()
                    .trim()
                    .isNotEmpty)
                  _detalheLinha(
                    Icons.place_rounded,
                    'Local',
                    (data['linkLocalizacao'] ?? '').toString().trim(),
                    accent,
                  ),
                if (notes.isNotEmpty)
                  _detalheLinha(
                      Icons.notes_rounded, 'Anotações', notes, accent),
                const SizedBox(height: 10),
                Builder(
                  builder: (btnCtx) => OutlinedButton.icon(
                    onPressed: () => unawaited(shareCompromisso(btnCtx, data)),
                    icon: const Icon(Icons.share_rounded, size: 18),
                    label: Text(
                      tr('Compartilhar'),
                      style: TextStyle(fontWeight: FontWeight.w900),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF16A34A),
                      side: const BorderSide(color: Color(0xFF16A34A)),
                      minimumSize: const Size(double.infinity, 46),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          unawaited(_openAgendaReminderByDoc(
                              context: context, doc: doc));
                        },
                        icon: const Icon(Icons.edit_rounded, size: 18),
                        label: Text(
                          tr('Editar'),
                          style: TextStyle(fontWeight: FontWeight.w900),
                        ),
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF0EA5E9),
                          minimumSize: const Size(0, 46),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          unawaited(_confirmDelete(doc));
                        },
                        icon:
                            const Icon(Icons.delete_outline_rounded, size: 18),
                        label: Text(
                          tr('Excluir'),
                          style: TextStyle(fontWeight: FontWeight.w900),
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFEF4444),
                          side: const BorderSide(color: Color(0xFFEF4444)),
                          minimumSize: const Size(0, 46),
                        ),
                      ),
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

  /// Bottom sheet moderno com os detalhes do lançamento financeiro + ações.
  void _mostrarDetalhesFinance(AgendaFinancePendingItem item) {
    const incomeGradient = [Color(0xFF0EA5E9), Color(0xFF0284C7)];
    const expenseGradient = [Color(0xFFF97316), Color(0xFFEA580C)];
    final isIncome = item.isIncome;
    final gradient = isIncome ? incomeGradient : expenseGradient;
    final accent = gradient.last;
    final data = item.data;
    final desc = (data['description'] ?? '').toString().trim();
    final category = (data['category'] ?? '').toString().trim();
    final title = desc.isEmpty
        ? (category.isEmpty
            ? (isIncome ? 'Receita pendente' : 'Despesa pendente')
            : category)
        : desc;
    final amount = ((data['amount'] ?? 0) as num).toDouble().abs();
    final day = agendaFinanceEffectiveDay(data);
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(
                      color: context.isDarkMode
                          ? context.appChipIdleBorder
                          : Colors.grey.shade300,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(colors: gradient),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(
                        isIncome
                            ? Icons.trending_up_rounded
                            : Icons.trending_down_rounded,
                        color: Colors.white,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tr('Detalhes do lançamento'),
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.55,
                              color: context.appTextMuted,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            trv(title),
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w900,
                              color: context.appTextPrimary,
                              height: 1.2,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                _detalheLinha(
                  isIncome
                      ? Icons.trending_up_rounded
                      : Icons.trending_down_rounded,
                  'Tipo',
                  isIncome ? 'Receita pendente' : 'Despesa pendente',
                  accent,
                ),
                _detalheLinha(
                  Icons.attach_money_rounded,
                  'Valor',
                  CurrencyFormats.formatBRL(amount),
                  accent,
                ),
                if (day != null)
                  _detalheLinha(
                    Icons.calendar_month_rounded,
                    'Data',
                    dataNoIdioma('EEEE, dd/MM/yyyy').format(day),
                    accent,
                  ),
                if (category.isNotEmpty)
                  _detalheLinha(
                      Icons.category_rounded, 'Categoria', category, accent),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          unawaited(_editFinancePending(item));
                        },
                        icon: const Icon(Icons.edit_rounded, size: 18),
                        label: Text(
                          tr('Editar'),
                          style: TextStyle(fontWeight: FontWeight.w900),
                        ),
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF0EA5E9),
                          minimumSize: const Size(0, 46),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          unawaited(_deleteFinancePending(item));
                        },
                        icon:
                            const Icon(Icons.delete_outline_rounded, size: 18),
                        label: Text(
                          tr('Excluir'),
                          style: TextStyle(fontWeight: FontWeight.w900),
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFEF4444),
                          side: const BorderSide(color: Color(0xFFEF4444)),
                          minimumSize: const Size(0, 46),
                        ),
                      ),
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

  /// Linha de detalhe (ícone + rótulo + valor) das folhas de detalhes.
  Widget _detalheLinha(IconData icon, String label, String value, Color color) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 16, color: color),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  trv(label),
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.5,
                    color: context.appTextMuted,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  trv(value),
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: context.appTextPrimary,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGoogleEventCard(GoogleCalendarEventItem event, int index) {
    const color = GoogleCalendarSyncService.googleEventColor;
    return AgendaModernFadeIn(
      index: index,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => _openCompromissoForm(
            context: context,
            googleEvent: event,
          ),
          child: Container(
            margin: const EdgeInsets.only(bottom: 10),
            decoration: AgendaModernUI.modernCardDecorationOf(
              context,
              accent: color,
              elevated: true,
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 5,
                    height: 48,
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(4),
                      boxShadow: [
                        BoxShadow(
                          color: color.withValues(alpha: 0.35),
                          blurRadius: 6,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                trv(event.title),
                                style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 16,
                                  color: context.appDeepTitle,
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: color.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: color.withValues(alpha: 0.35),
                                ),
                              ),
                              child: Text(
                                tr('GOOGLE'),
                                style: TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.w900,
                                  color: color,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          trv(event.horarioLabel),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: AppColors.primary,
                          ),
                        ),
                        if (event.notes.trim().isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            trv(event.notes.trim()),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: context.isDarkMode
                                  ? context.appTextSecondary
                                  : Colors.grey.shade700,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: tr('Editar'),
                    icon: const Icon(Icons.edit_rounded, size: 20),
                    color: color,
                    onPressed: () => _openCompromissoForm(
                      context: context,
                      googleEvent: event,
                    ),
                  ),
                  IconButton(
                    tooltip: tr('Excluir'),
                    icon: const Icon(Icons.delete_outline_rounded, size: 20),
                    color: Colors.red.shade700,
                    onPressed: () => _confirmDeleteGoogleEvent(event),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Map<DateTime, List<AgendaFinancePendingItem>> _mergeFinanceByDay(
    List<AgendaFinancePendingItem> income,
    List<AgendaFinancePendingItem> expense,
  ) {
    final map = <DateTime, List<AgendaFinancePendingItem>>{};
    for (final item in [...income, ...expense]) {
      final day = agendaFinanceEffectiveDay(item.data);
      if (day == null) continue;
      map.putIfAbsent(day, () => []).add(item);
    }
    return map;
  }

  @override
  Widget build(BuildContext context) {
    final holidayKeys = HolidayHelper.getFeriados(_focusedDay.year)
        .map((h) => DateFormat('yyyy-MM-dd').format(h.date))
        .toSet();
    final isNarrow = MediaQuery.sizeOf(context).width < 520;

    // Recria só ao trocar de usuário/ano ou em «Tentar novamente».
    _ensureAgendaStreams();

    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _incomePendingStream,
      builder: (context, incomePendingSnap) {
        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _expensePendingStream,
          builder: (context, expensePendingSnap) {
            return StreamBuilder<Map<String, dynamic>>(
              stream: _incomePrefsStream,
              builder: (context, incomePrefsSnap) {
                return StreamBuilder<Map<String, dynamic>>(
                  stream: _expensePrefsStream,
                  builder: (context, expensePrefsSnap) {
                    return StreamBuilder<List<FinanceAccount>>(
                      stream: _accountsStream,
                      builder: (context, accSnap) {
                        final ccIds =
                            FinanceAccountBalanceUtils.creditCardAccountIds(
                          accSnap.data ?? const [],
                        );
                        final showFixedIncome =
                            incomePrefsSnap.data?['showInPending'] as bool? ??
                                true;
                        final showFixedExpense =
                            expensePrefsSnap.data?['showInPending'] as bool? ??
                                true;
                        final monthsAhead = [
                          (incomePrefsSnap.data?['pendingMonthsAhead']
                                  as int?) ??
                              defaultAgendaFinancePendingMonthsAhead(),
                          (expensePrefsSnap.data?['pendingMonthsAhead']
                                  as int?) ??
                              defaultAgendaFinancePendingMonthsAhead(),
                        ].reduce((a, b) => a > b ? a : b).clamp(1, 12);
                        final limitDate =
                            agendaFinancePendingLimitDate(monthsAhead);

                        final incomePendingAll = filterAgendaFinancePending(
                          docs: incomePendingSnap.data?.docs ?? const [],
                          type: 'income',
                          creditCardAccountIds: ccIds,
                          showFixedInPending: showFixedIncome,
                          limitDate: limitDate,
                        );
                        final expensePendingAll = filterAgendaFinancePending(
                          docs: expensePendingSnap.data?.docs ?? const [],
                          type: 'expense',
                          creditCardAccountIds: ccIds,
                          showFixedInPending: showFixedExpense,
                          limitDate: limitDate,
                        );
                        final streamsReady = incomePendingSnap.hasData ||
                            expensePendingSnap.hasData;
                        final financeByDay = streamsReady
                            ? _mergeFinanceByDay(
                                incomePendingAll, expensePendingAll)
                            : _seedFinanceByDay;
                        final selectedKey = _selectedDay != null
                            ? _dayKey(_selectedDay!)
                            : null;
                        final selectedIncome = selectedKey == null
                            ? const <AgendaFinancePendingItem>[]
                            : streamsReady
                                ? filterAgendaFinancePending(
                                    docs: incomePendingSnap.data?.docs ??
                                        const [],
                                    type: 'income',
                                    creditCardAccountIds: ccIds,
                                    showFixedInPending: showFixedIncome,
                                    limitDate: limitDate,
                                    onlyDay: _selectedDay,
                                  )
                                : (financeByDay[selectedKey] ?? const [])
                                    .where((e) => e.isIncome)
                                    .toList();
                        final selectedExpense = selectedKey == null
                            ? const <AgendaFinancePendingItem>[]
                            : streamsReady
                                ? filterAgendaFinancePending(
                                    docs: expensePendingSnap.data?.docs ??
                                        const [],
                                    type: 'expense',
                                    creditCardAccountIds: ccIds,
                                    showFixedInPending: showFixedExpense,
                                    limitDate: limitDate,
                                    onlyDay: _selectedDay,
                                  )
                                : (financeByDay[selectedKey] ?? const [])
                                    .where((e) => !e.isIncome)
                                    .toList();

                        return StreamBuilder<
                            QuerySnapshot<Map<String, dynamic>>>(
                          key: ValueKey(
                              'agenda-rem-${_focusedDay.year}-$_streamGeneration'),
                          stream: _remindersStream,
                          builder: (context, snap) {
                            return _buildAgendaBody(
                              context,
                              snap: snap,
                              holidayKeys: holidayKeys,
                              isNarrow: isNarrow,
                              financeByDay: financeByDay,
                              selectedIncomePending: selectedIncome,
                              selectedExpensePending: selectedExpense,
                            );
                          },
                        );
                      },
                    );
                  },
                );
              },
            );
          },
        );
      },
    );
  }

  /// Barra «FUNÇÕES CALENDÁRIO» recolhível (padrão Controle Total): cabeçalho
  /// azul arredondado com engrenagem e seta; expande para agrupar as funções do
  /// calendário (contadores do mês + limpeza em lote). Só layout — nada lê ou
  /// grava dados; agrupa widgets/handlers que já existiam.
  // ── Prévias em tela cheia (padrão Controle Total) ─────────────────────────

  /// Item da prévia a partir de um compromisso do calendário.
  PreviaListaItem _previaItemCompromisso(
    QueryDocumentSnapshot<Map<String, dynamic>> doc, {
    bool comData = true,
  }) {
    final data = doc.data();
    final cor = _colorFromHex(data['colorHex']?.toString());
    final title = (data['title'] ?? '').toString().trim();
    final time = (data['time'] ?? '').toString().trim();
    final end = (data['endTime'] ?? '').toString().trim();
    final date = CompromissoReminderService.dateFromDoc(data);
    final horario = end.isNotEmpty && end != time ? '$time – $end' : time;
    final symbol = CommitmentSymbol.fromData(data);
    return PreviaListaItem(
      titulo: title.isEmpty ? 'Compromisso' : title,
      subtitulo: [
        if (comData && date != null)
          dataNoIdioma('EEE, dd/MM').format(date),
        if (horario.isNotEmpty) horario,
      ].join(' · '),
      detalhe: (data['notes'] ?? '').toString().trim(),
      emoji: symbol?.emoji ?? suggestCommitmentEmoji(title),
      icone: Icons.event_available_rounded,
      cor: cor,
      filtros: const {'Particular'},
      textoCompartilhar: compromissoShareText(data),
      onAbrir: () =>
          unawaited(_openAgendaReminderByDoc(context: context, doc: doc)),
      onDetalhes: () => _mostrarDetalhesCompromisso(doc),
    );
  }

  /// Item da prévia a partir de um lançamento financeiro pendente.
  PreviaListaItem _previaItemFinance(AgendaFinancePendingItem item,
      {bool comData = true}) {
    final data = item.data;
    final isIncome = item.isIncome;
    final cor = isIncome ? const Color(0xFF0284C7) : const Color(0xFFEA580C);
    final desc =
        (data['description'] ?? data['category'] ?? '').toString().trim();
    final amount = ((data['amount'] ?? 0) as num).toDouble().abs();
    final day = agendaFinanceEffectiveDay(data);
    return PreviaListaItem(
      titulo: desc.isEmpty
          ? (isIncome ? 'Receita pendente' : 'Despesa pendente')
          : desc,
      subtitulo: [
        if (comData && day != null)
          dataNoIdioma('EEE, dd/MM').format(day),
        isIncome ? 'Receita a receber' : 'Despesa a pagar',
      ].join(' · '),
      valor: CurrencyFormats.formatBRL(amount),
      icone: isIncome ? Icons.trending_up_rounded : Icons.trending_down_rounded,
      cor: cor,
      filtros: {'Financeiro', isIncome ? 'Receitas' : 'Despesas'},
      textoCompartilhar: CompartilharItem.deFinanceiro(data),
      onAbrir: () => unawaited(_editFinancePending(item)),
      onDetalhes: () => _mostrarDetalhesFinance(item),
    );
  }

  /// Contadores / «Resumo do mês» → lista do mês em tela cheia (busca e chips).
  Future<void> _abrirPreviaMes(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
    Map<DateTime, List<AgendaFinancePendingItem>> financeByDay, {
    String? filtro,
  }) {
    final docsById = {for (final d in docs) d.id: d};
    final itens = <PreviaListaItem>[
      for (final row in _itemsForFocusedMonth(docs))
        if (docsById[(row['id'] ?? '').toString()] != null)
          _previaItemCompromisso(docsById[(row['id'] ?? '').toString()]!),
    ];
    final fin = <AgendaFinancePendingItem>[
      for (final e in financeByDay.entries)
        if (e.key.year == _focusedDay.year && e.key.month == _focusedDay.month)
          ...e.value,
    ]..sort((a, b) {
        final da = agendaFinanceEffectiveDay(a.data);
        final db = agendaFinanceEffectiveDay(b.data);
        if (da == null || db == null) return 0;
        return da.compareTo(db);
      });
    itens.addAll(fin.map(_previaItemFinance));
    final mes = _focusedMonthTitle();
    return PreviaListaTelaCheia.abrir(
      context,
      titulo: tr('Resumo do mês'),
      subtitulo:
          '$mes · ${itens.length} ${itens.length == 1 ? 'item' : 'itens'}',
      icone: Icons.calendar_month_rounded,
      cor: AppColors.deepBlue,
      filtros: const ['Particular', 'Financeiro', 'Receitas', 'Despesas'],
      filtroInicial: filtro,
      vazio: 'Nada na agenda em $mes.',
      cabecalhoCompartilhar: '🗓️ *Agenda — $mes*',
      itens: itens,
    );
  }

  /// «Resumo do dia» → os itens do dia em tela cheia.
  Future<void> _abrirPreviaDia(
    DateTime day,
    List<QueryDocumentSnapshot<Map<String, dynamic>>> items,
    List<AgendaFinancePendingItem> financePending,
  ) {
    final itens = <PreviaListaItem>[
      for (final d in items) _previaItemCompromisso(d, comData: false),
      for (final f in financePending) _previaItemFinance(f, comData: false),
    ];
    final dia = dataNoIdioma('EEEE, dd/MM/yyyy').format(day);
    return PreviaListaTelaCheia.abrir(
      context,
      titulo: tr('Resumo do dia'),
      subtitulo: '${dia[0].toUpperCase()}${dia.substring(1)}',
      icone: Icons.today_rounded,
      cor: const Color(0xFF0F766E),
      filtros: const ['Particular', 'Financeiro'],
      vazio: 'Nada neste dia.',
      cabecalhoCompartilhar:
          '🗓️ *Agenda — ${DateFormat('dd/MM/yyyy', 'pt_BR').format(day)}*',
      itens: itens,
    );
  }

  /// Card de ações do modo seleção (padrão Controle Total): Adicionar
  /// compromisso · Trocar cor · Limpar dias · Ver · Compartilhar · Desmarcar.
  Widget _buildBarraSelecao(
    Map<DateTime, List<QueryDocumentSnapshot<Map<String, dynamic>>>> byDay,
    Map<DateTime, List<AgendaFinancePendingItem>> financeByDay,
  ) {
    final dias = _diasSel.toList()..sort();
    final docs = <QueryDocumentSnapshot<Map<String, dynamic>>>[
      for (final d in dias) ...(byDay[d] ?? const []),
    ];
    final fin = <AgendaFinancePendingItem>[
      for (final d in dias) ...(financeByDay[d] ?? const []),
    ];
    final itens = <PreviaListaItem>[
      ...docs.map(_previaItemCompromisso),
      ...fin.map(_previaItemFinance),
    ];
    final fmt = DateFormat('dd/MM', 'pt_BR');
    final textoDias = dias.isEmpty
        ? 'Toque nos dias do calendário para marcar'
        : '${dias.length} dia${dias.length == 1 ? '' : 's'} · '
            '${itens.length} ${itens.length == 1 ? 'item' : 'itens'}';
    final listaDias = dias.isEmpty
        ? ''
        : (dias.length <= 6
            ? dias.map(fmt.format).join(', ')
            : '${dias.take(6).map(fmt.format).join(', ')} … (+${dias.length - 6})');

    Widget acao(String t, IconData ic, List<Color> cs, VoidCallback? f,
            double w) =>
        SizedBox(
          width: w,
          child: Opacity(
            opacity: f == null ? 0.45 : 1,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: f,
                child: Ink(
                  height: 64,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: cs,
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                        color: Colors.white.withValues(alpha: 0.25)),
                    boxShadow: [
                      BoxShadow(
                        color: cs.last.withValues(alpha: 0.35),
                        blurRadius: 8,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(ic, color: Colors.white, size: 21),
                      const SizedBox(height: 3),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(trv(t),
                            maxLines: 1,
                            style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                                fontSize: 12)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );

    final semDias = dias.isEmpty;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF3B0764), Color(0xFF6D28D9), Color(0xFF9333EA)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF7C3AED).withValues(alpha: 0.32),
            blurRadius: 14,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.checklist_rounded,
                    color: Colors.white, size: 21),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(trv(textoDias),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w900,
                            fontSize: 14.5)),
                    Text(
                        trv(listaDias.isEmpty
                            ? 'Modo seleção — toque de novo para desmarcar'
                            : listaDias),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.88),
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
              IconButton(
                tooltip: tr('Sair da seleção'),
                onPressed: _alternarModoSelecao,
                style: IconButton.styleFrom(
                  backgroundColor: Colors.white.withValues(alpha: 0.16),
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
          const SizedBox(height: 10),
          LayoutBuilder(builder: (context, c) {
            const gap = 8.0;
            final colunas = c.maxWidth >= 620 ? 6 : 3;
            final w = (c.maxWidth - gap * (colunas - 1)) / colunas;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                acao(
                  'Adicionar',
                  Icons.add_circle_outline_rounded,
                  const [Color(0xFF1D4ED8), Color(0xFF3B82F6)],
                  semDias ? null : () => unawaited(_adicionarNosDiasSelecionados()),
                  w,
                ),
                acao(
                  'Trocar cor',
                  Icons.palette_rounded,
                  const [Color(0xFFBE185D), Color(0xFFF472B6)],
                  docs.isEmpty ? null : () => unawaited(_trocarCorSelecionados(docs)),
                  w,
                ),
                acao(
                  'Editar',
                  Icons.edit_calendar_rounded,
                  const [Color(0xFFC2410C), Color(0xFFF97316)],
                  docs.isEmpty ? null : () => unawaited(_editarSelecionados(docs)),
                  w,
                ),
                acao(
                  'Limpar dias',
                  Icons.delete_sweep_rounded,
                  const [Color(0xFF991B1B), Color(0xFFEF4444)],
                  docs.isEmpty || _bulkClearLoading
                      ? null
                      : () => unawaited(_excluirSelecionados(docs)),
                  w,
                ),
                acao(
                  'Ver',
                  Icons.open_in_full_rounded,
                  const [Color(0xFF0F766E), Color(0xFF14B8A6)],
                  itens.isEmpty
                      ? null
                      : () => unawaited(PreviaListaTelaCheia.abrir(
                            context,
                            titulo: tr('Selecionados'),
                            subtitulo: textoDias,
                            icone: Icons.checklist_rounded,
                            cor: const Color(0xFF6D28D9),
                            filtros: const ['Particular', 'Financeiro'],
                            cabecalhoCompartilhar: '🗓️ *Agenda — selecionados*',
                            itens: itens,
                          )),
                  w,
                ),
                acao(
                  'Compartilhar',
                  Icons.share_rounded,
                  const [Color(0xFF128C7E), Color(0xFF25D366)],
                  itens.isEmpty
                      ? null
                      : () => unawaited(CompartilharItem.abrirPrevia(
                            context,
                            titulo: tr('Agenda — selecionados'),
                            texto: CompartilharItem.deVarios(
                              '🗓️ *Agenda*',
                              itens.map((e) => e.textoCompartilhar).toList(),
                            ),
                            icone: Icons.event_note_rounded,
                            cor: const Color(0xFF6D28D9),
                          )),
                  w,
                ),
                acao(
                  'Desmarcar',
                  Icons.deselect_rounded,
                  const [Color(0xFF334155), Color(0xFF64748B)],
                  semDias ? null : () => setState(_diasSel.clear),
                  w,
                ),
              ],
            );
          }),
        ],
      ),
    );
  }

  /// «Adicionar compromisso» nos dias marcados: abre o formulário já com as
  /// datas escolhidas (o mesmo «Vários dias» do formulário).
  Future<void> _adicionarNosDiasSelecionados() async {
    final dias = _diasSel.toList()..sort();
    if (dias.isEmpty) return;
    await _openCompromissoForm(
      context: context,
      initialDate: dias.first,
      initialDates: dias,
    );
    if (!mounted) return;
    setState(() {
      _modoSelecao = false;
      _diasSel.clear();
    });
  }

  /// «Trocar cor» dos compromissos dos dias marcados: mesma paleta do
  /// formulário; grava no mesmo campo `colorHex` (e no espelho de Escalas).
  Future<void> _trocarCorSelecionados(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) async {
    if (docs.isEmpty || _userDocId.isEmpty) return;
    final primeira = (docs.first.data()['colorHex'] ?? '').toString();
    final escolhida = await mostrarSeletorDeCores(
      context,
      titulo: trv('Cor dos ${docs.length} compromisso${docs.length == 1 ? '' : 's'}'),
      selecionadaHex: primeira.isEmpty ? null : primeira,
    );
    if (escolhida == null || !mounted) return;
    var h = escolhida
        .replaceFirst('#', '')
        .replaceFirst(RegExp(r'^0x', caseSensitive: false), '');
    if (h.length > 6) h = h.substring(h.length - 6);
    if (h.length < 6) return;
    final hex = '#${h.toUpperCase()}';
    final fs = FirebaseFirestore.instance;
    final user = fs.collection('users').doc(_userDocId);
    var n = 0;
    var batch = fs.batch();
    var noLote = 0;
    for (final d in docs) {
      batch.update(d.reference, {
        'colorHex': hex,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      n++;
      if (++noLote >= 400) {
        await batch.commit();
        batch = fs.batch();
        noLote = 0;
      }
    }
    try {
      if (noLote > 0) await batch.commit();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(trv('Erro ao trocar a cor: ${erroAmigavel(e)}')),
          backgroundColor: const Color(0xFFB91C1C),
        ));
      }
      return;
    }
    // Espelho no calendário de Escalas (só se existir — nunca cria).
    for (final d in docs) {
      unawaited(user
          .collection('scales')
          .doc('agenda_${d.id}')
          .update({'colorHex': hex}).catchError((Object _) {}));
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(trv('Cor trocada em $n compromisso${n == 1 ? '' : 's'}.')),
    ));
    setState(() => _streamGeneration++);
  }

  /// «Editar selecionados»: abre o MESMO formulário com o 1.º compromisso e
  /// aplica as mudanças (título, horário, cor, local, observações, lembrete,
  /// emoji) em todos os marcados — cada um no seu dia, com prévia antes.
  /// Série anual e audiências ficam de fora (têm edição própria).
  Future<void> _editarSelecionados(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) async {
    if (_userDocId.isEmpty) return;
    if (!widget.profile.hasActiveLicense) {
      mostrarAvisoSeLicencaInativa(context, widget.profile);
      return;
    }
    final alvo = [
      for (final d in docs)
        if (CompromissoReminderService.isCompromissoDoc(d.data()) &&
            !YearlyCommitmentRepeatService.isYearlyRepeatEntry(d.data()) &&
            d.data()['repeatYearly'] != true &&
            d.data()['isYearlyRepeatTemplate'] != true)
          d,
    ];
    if (alvo.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(tr('Nenhum compromisso avulso nos dias marcados '
            '(série anual se edita pelo próprio compromisso).')),
      ));
      return;
    }
    if (alvo.length == 1) {
      await _openCompromissoForm(context: context, existing: alvo.first);
      return;
    }
    final result = await Navigator.of(context).push<CompromissoFormResult?>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => CompromissoFormPage(
          profile: widget.profile,
          hasActiveLicense: widget.profile.hasActiveLicense,
          existingDoc: alvo.first,
          grupoSelecionado: alvo,
        ),
      ),
    );
    if (result == null || !mounted) return;
    try {
      final res = await CompromissoReminderService.update(
        userDocId: _userDocId,
        doc: alvo.first,
        result: result,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(trv(res.message))),
      );
      setState(() {
        _modoSelecao = false;
        _diasSel.clear();
        _streamGeneration++;
      });
      if (_googleEnabled) unawaited(_refreshGoogleDays());
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(trv('Erro ao gravar: ${erroAmigavel(e)}')),
        backgroundColor: const Color(0xFFB91C1C),
      ));
    }
  }

  /// Exclui os compromissos dos dias marcados — vão para a Lixeira (30 dias).
  Future<void> _excluirSelecionados(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) async {
    if (docs.isEmpty || _userDocId.isEmpty) return;
    final fmtD = DateFormat('dd/MM', 'pt_BR');
    final nomes = <String>[
      for (final d in docs.take(8))
        () {
          final t = (d.data()['title'] ?? '').toString().trim();
          final dt = CompromissoReminderService.dateFromDoc(d.data());
          return '• ${t.isEmpty ? 'Compromisso' : t}'
              '${dt == null ? '' : ' (${fmtD.format(dt)})'}';
        }(),
      if (docs.length > 8) '… e mais ${docs.length - 8}',
    ];
    final ok = await confirmarTelaCheia(
      context,
      titulo: tr('Limpar dias selecionados?'),
      icone: Icons.delete_sweep_rounded,
      mensagem: trv('${docs.length} compromisso${docs.length == 1 ? '' : 's'} em '
          '${_diasSel.length} dia${_diasSel.length == 1 ? '' : 's'}:\n\n'
          '${nomes.join('\n')}'),
      rotuloConfirmar: 'Limpar ${docs.length} compromisso${docs.length == 1 ? '' : 's'}',
      subConfirmar: 'Vão para a Lixeira da Agenda — dá para restaurar por 30 dias.',
      iconeConfirmar: Icons.delete_sweep_rounded,
      rodape: 'Lançamentos do Financeiro não são alterados. Ocorrências de '
          'série anual saem só deste ano.',
    );
    if (!ok || !mounted) return;
    setState(() => _bulkClearLoading = true);
    try {
      final n = await CompromissoReminderService.clearCompromissosBulk(
        userDocId: _userDocId,
        docs: docs,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(trv(n == 0
            ? 'Nada foi removido.'
            : '$n compromisso${n == 1 ? '' : 's'} na Lixeira — dá para restaurar por 30 dias.')),
        action: SnackBarAction(
          label: tr('Lixeira'),
          onPressed: () =>
              unawaited(AgendaLixeiraPage.abrir(context, _userDocId)),
        ),
      ));
      setState(() {
        _modoSelecao = false;
        _diasSel.clear();
        _streamGeneration++;
      });
      unawaited(_refreshGoogleDays());
    } finally {
      if (mounted) setState(() => _bulkClearLoading = false);
    }
  }

  Widget _buildFuncoesCalendarioBar({
    required bool isNarrow,
    required Widget expandedChild,
  }) {
    final dark = context.isDarkMode;
    final accent = dark ? AppColors.accent : AppColors.primary;
    final header = Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => setState(() => _funcoesExpanded = !_funcoesExpanded),
        borderRadius: BorderRadius.circular(14),
        child: Ink(
          decoration: dark
              ? context.appNeonCardDecoration(
                  radius: 14,
                  borderAccent: accent,
                  borderAlpha: 0.14,
                )
              : BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      AppColors.deepBlue.withValues(alpha: 0.92),
                      AppColors.primary.withValues(alpha: 0.88),
                    ],
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                  ),
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.deepBlue.withValues(alpha: 0.22),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              Icon(Icons.settings_rounded,
                  size: 18, color: dark ? accent : Colors.white),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  tr('FUNÇÕES CALENDÁRIO'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: dark ? context.appTextPrimary : Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.55,
                  ),
                ),
              ),
              AnimatedRotation(
                turns: _funcoesExpanded ? 0.5 : 0,
                duration: const Duration(milliseconds: 200),
                child: Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 22,
                  color: dark
                      ? context.appTextSecondary
                      : Colors.white.withValues(alpha: 0.92),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        AnimatedCrossFade(
          firstChild: const SizedBox(width: double.infinity),
          secondChild: Padding(
            padding: const EdgeInsets.only(top: 10),
            child: expandedChild,
          ),
          crossFadeState: _funcoesExpanded
              ? CrossFadeState.showSecond
              : CrossFadeState.showFirst,
          duration: const Duration(milliseconds: 200),
        ),
      ],
    );
  }

  /// Contador compacto do mês (padrão CT pequeno) — substitui o antigo hero
  /// grande em gradiente. Só layout.
  Widget _miniCountChip({
    required IconData icon,
    required String label,
    required int value,
    required Color color,
    VoidCallback? onTap,
  }) {
    final dark = context.isDarkMode;
    final chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: color.withValues(alpha: dark ? 0.18 : 0.10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.30)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  trv('$value'),
                  maxLines: 1,
                  style: TextStyle(
                    color: context.appTextPrimary,
                    fontSize: 16,
                    height: 1.1,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                Text(
                  trv(label),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: context.appTextSecondary,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          if (onTap != null)
            Icon(Icons.open_in_full_rounded,
                size: 13, color: color.withValues(alpha: 0.8)),
        ],
      ),
    );
    if (onTap == null) return chip;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: chip,
      ),
    );
  }

  /// Legenda do calendário (padrão Controle Total): pontos coloridos + «hoje» +
  /// fim de semana/feriado. Só aparência.
  Widget _buildCalendarLegend(bool isNarrow) {
    final dark = context.isDarkMode;
    final muted = dark ? context.appTextSecondary : Colors.grey.shade700;
    Widget dot(Color c) => Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(color: c, shape: BoxShape.circle),
        );
    Widget item(List<Widget> leading, String text) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ...leading,
            const SizedBox(width: 5),
            Text(
              trv(text),
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: muted,
              ),
            ),
          ],
        );
    return Wrap(
      spacing: 14,
      runSpacing: 6,
      children: [
        item([dot(_corCompromisso)], 'Compromisso'),
        item([
          dot(const Color(0xFF34A853)),
          const SizedBox(width: 2),
          dot(const Color(0xFFF59E0B)),
          const SizedBox(width: 2),
          dot(AppColors.primary),
        ], 'Itens do dia'),
        item([
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.primary, width: 1.6),
            ),
          ),
        ], 'Hoje'),
        item(
          [Icon(Icons.cloud_rounded, size: 13, color: muted)],
          'Google Calendar',
        ),
        item(
          [const Icon(Icons.circle, size: 9, color: Color(0xFFE53935))],
          'Sáb · Dom · Feriado',
        ),
      ],
    );
  }

  /// Feriados do mês no rodapé do calendário (padrão Controle Total —
  /// `multi_date_month_picker_dialog` / Escalas): chips coloridos com data,
  /// dia da semana e nome; tocar seleciona o dia no calendário. Usa a mesma
  /// fonte das células (`HolidayHelper`), por isso atualiza ao trocar de mês.
  Widget _buildFeriadosRodapeCalendario(bool isNarrow) {
    final feriados = HolidayHelper.getFeriadosDoMes(_focusedDay);
    if (feriados.isEmpty) return const SizedBox.shrink();
    final dark = context.isDarkMode;
    final red = context.appCalendarHoliday;
    final hoje = _dayKey(DateTime.now());
    final sel = _selectedDay == null ? null : _dayKey(_selectedDay!);

    Widget chip(HolidayItem f) {
      final dia = _dayKey(f.date);
      final passou = dia.isBefore(hoje);
      final selecionado = sel != null && sel == dia;
      final cor = f.isOptional ? const Color(0xFFF59E0B) : red;
      final semana = dataNoIdioma('EEE').format(f.date).replaceAll('.', '');
      return ConstrainedBox(
        constraints: BoxConstraints(maxWidth: isNarrow ? 320 : 280),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => setState(() {
              _focusedDay = dia;
              _selectedDay = dia;
              _filledDayPrimedForAdd = null;
            }),
            child: Opacity(
              opacity: passou && !selecionado ? 0.62 : 1,
              child: Container(
                padding: const EdgeInsets.fromLTRB(6, 6, 10, 6),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      cor.withValues(alpha: dark ? 0.22 : 0.12),
                      cor.withValues(alpha: dark ? 0.10 : 0.04),
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: cor.withValues(alpha: selecionado ? 0.9 : 0.30),
                    width: selecionado ? 1.6 : 1,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 34,
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [cor, cor.withValues(alpha: 0.78)],
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                        ),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            trv(f.date.day.toString().padLeft(2, '0')),
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w900,
                              color: Colors.white,
                              height: 1.05,
                            ),
                          ),
                          Text(
                            trv(semana.toUpperCase()),
                            style: const TextStyle(
                              fontSize: 8.5,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                              letterSpacing: 0.3,
                              height: 1.1,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            trv(f.name),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: context.appTextPrimary,
                              height: 1.2,
                            ),
                          ),
                          Text(
                            trv('${DateFormat('dd/MM', 'pt_BR').format(f.date)} · '
                            '${dataNoIdioma('EEEE').format(f.date)}'
                            '${f.isOptional ? ' · facultativo' : ''}'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: dark
                                  ? context.appTextSecondary
                                  : Colors.grey.shade700,
                              height: 1.2,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(10, 9, 10, 10),
      decoration: BoxDecoration(
        color: red.withValues(alpha: dark ? 0.08 : 0.035),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: red.withValues(alpha: 0.16)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(Icons.celebration_rounded, size: 15, color: red),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  trv('Feriados de ${dataNoIdioma("MMMM").format(_focusedDay)}'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
                    color: dark ? context.appTextPrimary : AppColors.deepBlue,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                decoration: BoxDecoration(
                  color: red,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  trv('${feriados.length}'),
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w900,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [for (final f in feriados) chip(f)],
          ),
        ],
      ),
    );
  }

  Widget _buildAgendaBody(
    BuildContext context, {
    required AsyncSnapshot<QuerySnapshot<Map<String, dynamic>>> snap,
    required Set<String> holidayKeys,
    required bool isNarrow,
    required Map<DateTime, List<AgendaFinancePendingItem>> financeByDay,
    required List<AgendaFinancePendingItem> selectedIncomePending,
    required List<AgendaFinancePendingItem> selectedExpensePending,
  }) {
    if (snap.hasError) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.cloud_off_rounded,
                  size: 48, color: Colors.grey.shade500),
              const SizedBox(height: 12),
              Text(
                tr('Não foi possível carregar a agenda.'),
                textAlign: TextAlign.center,
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
              ),
              const SizedBox(height: 8),
              Text(
                tr('Toque abaixo para tentar novamente.'),
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: context.isDarkMode
                        ? context.appTextSecondary
                        : Colors.grey.shade700,
                    fontSize: 13),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _retryStream,
                icon: const Icon(Icons.refresh_rounded),
                label: Text(tr('Tentar novamente')),
              ),
            ],
          ),
        ),
      );
    }

    final docs = _filterCompromissos(snap.data?.docs ?? []);
    final byDay = _groupByDay(docs);
    final selectedItems = _selectedDay != null
        ? (byDay[_dayKey(_selectedDay!)] ??
            <QueryDocumentSnapshot<Map<String, dynamic>>>[])
        : <QueryDocumentSnapshot<Map<String, dynamic>>>[];
    final googleOnly = _selectedDay != null && _googleEnabled
        ? GoogleCalendarSyncService.externalEventsForDay(
            day: _selectedDay!,
            googleEvents: _googleEventsByDay.values.expand((e) => e).toList(),
            linkedGoogleEventIds: _linkedGoogleEventIds(docs),
          )
        : <GoogleCalendarEventItem>[];

    // Contadores do mês (padrão CT pequeno) — reaproveitam dados já carregados.
    final particularCount = _itemsForFocusedMonth(docs).length +
        _googleParticularForMonth(docs).length;
    var financeCount = 0;
    for (final entry in financeByDay.entries) {
      final day = entry.key;
      if (day.year == _focusedDay.year && day.month == _focusedDay.month) {
        financeCount += entry.value.length;
      }
    }
    final totalCount = particularCount + financeCount;

    final scroll = widget.shellScrollController ?? ScrollController();

    return ShellKeyboardBottomPad(
      child: CustomScrollView(
        controller: scroll,
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                isNarrow ? 8 : 12,
                8,
                isNarrow ? 8 : 12,
                24,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildFuncoesCalendarioBar(
                    isNarrow: isNarrow,
                    expandedChild: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: _miniCountChip(
                                icon: Icons.event_available_rounded,
                                label: tr('Particulares'),
                                value: particularCount,
                                onTap: () => _abrirPreviaMes(docs, financeByDay,
                                    filtro: 'Particular'),
                                color: _corCompromisso,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _miniCountChip(
                                icon: Icons.payments_outlined,
                                label: tr('Financeiro'),
                                value: financeCount,
                                onTap: () => _abrirPreviaMes(docs, financeByDay,
                                    filtro: 'Financeiro'),
                                color: const Color(0xFFF59E0B),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _miniCountChip(
                                icon: Icons.dashboard_rounded,
                                label: tr('Total'),
                                value: totalCount,
                                onTap: () =>
                                    _abrirPreviaMes(docs, financeByDay),
                                color: AppColors.primary,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        if (_bulkClearLoading)
                          const Padding(
                            padding: EdgeInsets.only(bottom: 6),
                            child: LinearProgressIndicator(minHeight: 2),
                          ),
                        AgendaBulkClearToolbar(
                          enabled: !_bulkClearLoading && _userDocId.isNotEmpty,
                          onClearWeek: _onClearWeek,
                          onClearMonth: _onClearMonth,
                          onClearPeriod: _onClearPeriod,
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: _openCalendarWeekStartSettings,
                                icon: const Icon(Icons.view_week_rounded,
                                    size: 18),
                                label: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(tr('Início da semana'),
                                      style: TextStyle(
                                          fontWeight: FontWeight.w800)),
                                ),
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(0, 44),
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12)),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: FilledButton.icon(
                                onPressed: _userDocId.isEmpty
                                    ? null
                                    : () => unawaited(AgendaLixeiraPage.abrir(
                                        context, _userDocId)),
                                icon: const Icon(Icons.delete_outline_rounded,
                                    size: 18),
                                label: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(tr('Lixeira'),
                                      style: TextStyle(
                                          fontWeight: FontWeight.w800)),
                                ),
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size(0, 44),
                                  backgroundColor: const Color(0xFF334155),
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12)),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (_modoSelecao) ...[
                    _buildBarraSelecao(byDay, financeByDay),
                    const SizedBox(height: 10),
                  ],
                  Container(
                    padding: EdgeInsets.fromLTRB(
                      isNarrow ? 10 : 14,
                      isNarrow ? 8 : 12,
                      isNarrow ? 10 : 14,
                      isNarrow ? 12 : 16,
                    ),
                    decoration: BoxDecoration(
                      color: context.isDarkMode
                          ? context.appSurface
                          : Colors.white,
                      borderRadius: BorderRadius.circular(isNarrow ? 22 : 28),
                      border: context.isDarkMode
                          ? Border.all(color: context.appChipIdleBorder)
                          : null,
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(
                              alpha: context.isDarkMode ? 0.4 : 0.06),
                          blurRadius: 20,
                          offset: const Offset(0, 8),
                        ),
                        BoxShadow(
                          color: AppColors.primary.withValues(alpha: 0.04),
                          blurRadius: 24,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Column(
                      children: [
                        if (_googleSyncLoading)
                          const Padding(
                            padding: EdgeInsets.only(bottom: 8),
                            child: LinearProgressIndicator(minHeight: 2),
                          ),
                        _buildVoltarHojeButton(isNarrow: isNarrow),
                        SizedBox(height: isNarrow ? 6 : 8),
                        EscalaCalendarioHeader(
                          mes: _focusedDay,
                          compacto: isNarrow,
                          onAnterior: () => _calPageController?.previousPage(
                            duration: const Duration(milliseconds: 300),
                            curve: Curves.easeOut,
                          ),
                          onProximo: () => _calPageController?.nextPage(
                            duration: const Duration(milliseconds: 300),
                            curve: Curves.easeOut,
                          ),
                        ),
                        SizedBox(height: isNarrow ? 6 : 10),
                        _buildCalendar(
                            byDay, holidayKeys, isNarrow, financeByDay),
                        const SizedBox(height: 10),
                        _buildCalendarLegend(isNarrow),
                        const SizedBox(height: 8),
                        if (HolidayHelper.getFeriadosDoMes(_focusedDay)
                            .isNotEmpty) ...[
                          _buildFeriadosRodapeCalendario(isNarrow),
                          const SizedBox(height: 8),
                        ],
                        Row(
                          children: [
                            Icon(Icons.touch_app_rounded,
                                size: 14, color: AppColors.primary),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                tr('Toque novamente no mesmo dia para incluir ou editar compromisso.'),
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: context.isDarkMode
                                      ? context.appTextSecondary
                                      : AppColors.deepBlue,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  _buildModernMesAbas(isNarrow: isNarrow),
                  if (_selectedDay != null) ...[
                    const SizedBox(height: 4),
                    _buildRodapeTotalDia(
                      selectedItems,
                      incomePending: selectedIncomePending,
                      expensePending: selectedExpensePending,
                      googleOnly: googleOnly,
                    ),
                    const SizedBox(height: 10),
                    ModernPdfExportButton(
                      onPressed: () => _openExportPdfSheet(
                        context,
                        docs,
                        financeByDay: financeByDay,
                      ),
                      label: tr('Exportar PDF'),
                      subtitle:
                          trv('Agenda · ${dataNoIdioma('MMMM yyyy').format(_focusedDay)}'),
                      compact: true,
                      minimumHeight: 46,
                    ),
                  ],
                  const SizedBox(height: 12),
                  _buildMesGridModerno(docs, financeByDay),
                  const SizedBox(height: 12),
                  _buildRodapeFeriadosMes(
                    docs,
                    financeByDay: financeByDay,
                  ),
                  const SizedBox(height: 8),
                  if (_googleEnabled)
                    Text(
                      tr('Calendário Google ativo — compromissos locais sincronizam automaticamente.'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: context.isDarkMode
                            ? context.appTextMuted
                            : Colors.grey.shade600,
                      ),
                    ),
                ],
              ),
            ),
          ),
          // Folga final para o Raio ⚡ e o «voltar ao topo» não cobrirem a
          // lixeira/ações do último item (ex.: «Resumo do dia»).
          SliverToBoxAdapter(
            child: SizedBox(
              height: homeShellScrollBottomPadding(
                context,
                embeddedInHomeShell: widget.shellScrollController != null,
                tail: 8,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
