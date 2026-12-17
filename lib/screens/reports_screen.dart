import 'dart:async';

import 'package:flutter/material.dart' hide showDatePicker;
import '../widgets/fast_text_field.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/user_profile.dart';
import '../services/logs_service.dart';
import '../models/scale_entry.dart';
import '../theme/app_colors.dart';
import '../widgets/skeleton_loader.dart';
import '../constants/date_time_formats.dart';
import '../constants/currency_formats.dart';
import '../models/scale_rates.dart';
import '../services/relatorio_service.dart';
import '../widgets/relatorio_previa_compartilhar.dart';
import 'report_preview_screen.dart';
import '../utils/anexo_viewer_helper.dart';
import '../utils/receipt_attachment_utils.dart';
import '../services/scale_rates_service.dart';
import '../utils/scale_entry_sei_ocorrencia.dart';
import '../services/ocorrencias_service.dart';
import '../utils/premium_upgrade.dart';
import '../models/shift_location.dart';
import '../utils/date_picker_a11y.dart';
import '../services/finance_accounts_service.dart';
import '../widgets/report_finance_charts_panel.dart';
import '../widgets/report_layout_responsive.dart';
import '../utils/firestore_user_doc_id.dart';
import '../utils/firestore_reliable_read.dart';
import '../utils/friendly_error.dart';
import '../utils/pdf_financeiro_super_extrato.dart';
import '../widgets/pdf_financeiro_formato_sheet.dart';
import '../utils/report_period_loader.dart';
import '../utils/finance_fora_dos_totais.dart';
import '../services/finance_opening_balance_service.dart';
import '../services/yearly_commitment_repeat_service.dart';
import '../models/finance_account.dart';
import '../widgets/finance_load_error_box.dart';
import '../services/express_compromisso_agenda_sync.dart';
import '../services/compromisso_reminder_service.dart';
import '../utils/keyboard_form_scaffold.dart';
import '../widgets/finance_confirm_payment_sheet.dart';
import '../widgets/report_modern_ui.dart';
import '../widgets/previa_lista_tela_cheia.dart';
import '../widgets/acoes_card.dart';
import '../widgets/finance_transaction_edit_dialog.dart';
import '../widgets/serie_exclusao_preview.dart' show serieExclusaoCorDoHex;
import '../services/compartilhar_item_service.dart';
import '../services/transaction_save_service.dart';
import '../services/agenda_reminder_edit_service.dart';
import '../services/agenda_reminder_delete_helper.dart';
import '../constants/finance_category_visuals.dart';
import '../constants/commitment_symbols.dart';
import '../utils/compromisso_share.dart';
import 'compromisso_form_page.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';
/// Relatórios — Clean Premium (PADRAO_VISUAL_CLEAN_PREMIUM.md).
/// Apenas filtro de período; abaixo aparecem os dados da consulta.
/// Funções mantidas: Imprimir, Exportar PDF, Compartilhar (WhatsApp).
const double _radiusCard = 20.0;
const double _radiusButton = 16.0;
const double _paddingCard = 16.0;
const int _criticalExportRowsThreshold = 1400;
/// Leituras Firestore para PDF: evita ficar indefinido com rede fraca ou bug do cliente Web.
const Duration _kReportsExportFirestoreTimeout = Duration(minutes: 3);

class ReportsScreen extends StatefulWidget {
  final String uid;
  final UserProfile profile;
  final void Function(int index)? onNavigateTo;

  const ReportsScreen({
    super.key,
    required this.uid,
    required this.profile,
    this.onNavigateTo,
  });

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

/// Tipo de relatório a emitir.
/// WISDOMAPP (02/10/2026): só Despesas e Receitas + Compromissos aparecem na tela;
/// Banco de Horas e Produtividade ficam no código, sem chip (o app não tem esses módulos).
enum _TipoRelatorio { despesasReceitas, compromissos, bancoHoras, produtividade }

class _ReportsScreenState extends State<ReportsScreen> {
  /// Padrão: 1 de janeiro do ano em curso até hoje. O utilizador ajusta o intervalo (datas ou atalhos) conforme o relatório.
  late DateTime _dateStart;
  late DateTime _dateEnd;
  _TipoRelatorio _tipoRelatorio = _TipoRelatorio.despesasReceitas;
  /// Filtro para relatório Banco de Horas: todos | state | municipality | private
  String _filtroVinculoBancoHoras = 'todos';
  /// Filtro Banco de Horas: todos | ja_tirados | a_tirar
  String _filtroJaTiradoBancoHoras = 'todos';
  /// Filtro para relatório Produtividade: todos | sem folga | usadas folga
  String _filtroProdutividade = 'todos';
  /// Padrão: despesas pagas e receitas recebidas (usuário pode alterar).
  String _filtroDespesas = 'pagos';
  String _filtroReceitas = 'recebidos';

  /// Cache de futures por período/tipo para não recriar a cada build (evita lentidão).
  String _reportDataKey = '';
  Future<Map<String, dynamic>>? _reportDataFuture;
  String _horasKey = '';
  Future<Map<String, dynamic>>? _horasFuture;
  String _produtividadeKey = '';
  Future<Map<String, dynamic>>? _produtividadeFuture;
  String _exportFinanceKey = '';
  Future<Map<String, dynamic>>? _exportFinanceFuture;
  String _exportBancoHorasKey = '';
  Future<Map<String, dynamic>>? _exportBancoHorasFuture;
  String _exportProdutividadeKey = '';
  Future<Map<String, dynamic>>? _exportProdutividadeFuture;
  String _compromissosKey = '';
  Future<List<Map<String, dynamic>>>? _compromissosFuture;
  String _txPairKey = '';
  Future<Map<String, List<Map<String, dynamic>>>>? _txPairFuture;
  final Map<String, QueryDocumentSnapshot<Map<String, dynamic>>> _compromissoDocs = {};
  final Map<String, Uint8List> _pdfBytesCache = {};
  final Map<String, DateTime> _pdfCacheTime = {};
  static const Duration _pdfCacheTtl = Duration(minutes: 5);

  String get _userDocId => firestoreUserDocIdForAppShell(widget.uid);

  @override
  void dispose() {
    _reportLoadProgress.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    // Padrão: mês civil em curso (o utilizador muda com atalhos ou datas).
    _dateStart = DateTime(now.year, now.month, 1);
    _dateEnd = DateTime(now.year, now.month + 1, 0);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(RelatorioService.warmUpPdfAssets());
    });
  }

  /// Atualiza todos os relatórios (pull-to-refresh e após voltar de outro módulo com dados novos).
  void _refreshAllReportCaches() {
    setState(() {
      _reportDataKey = '';
      _reportDataFuture = null;
      _horasKey = '';
      _horasFuture = null;
      _produtividadeKey = '';
      _produtividadeFuture = null;
      _exportFinanceKey = '';
      _exportFinanceFuture = null;
      _exportBancoHorasKey = '';
      _exportBancoHorasFuture = null;
      _exportProdutividadeKey = '';
      _exportProdutividadeFuture = null;
      _compromissosKey = '';
      _compromissosFuture = null;
      _txPairKey = '';
      _txPairFuture = null;
      _pdfBytesCache.clear();
      _pdfCacheTime.clear();
    });
  }

  CollectionReference<Map<String, dynamic>> get _tx =>
      FirebaseFirestore.instance.collection('users').doc(_userDocId).collection('transactions');
  CollectionReference<Map<String, dynamic>> get _scales =>
      FirebaseFirestore.instance.collection('users').doc(_userDocId).collection('scales');

  // Tema: alinhar Relatórios ao ColorScheme (modo claro/escuro) e ao aspeto premium do app.
  bool get _reportDark => Theme.of(context).brightness == Brightness.dark;
  ColorScheme get _cs => Theme.of(context).colorScheme;
  Color get _reportOnSurface => _cs.onSurface;
  Color get _reportOnSurfaceVar => _cs.onSurfaceVariant;
  Color get _reportSurface => _cs.surface;
  Color get _reportSurfaceContainer => _cs.surfaceContainerHighest;

  List<Color> get _periodCardGradientColors {
    if (_reportDark) {
      final s = _reportSurface;
      return [
        s,
        Color.lerp(s, const Color(0xFF0F7668), 0.2) ?? s,
        Color.lerp(s, const Color(0xFF1E3A5F), 0.24) ?? s,
      ];
    }
    return const [Color(0xFFFFFFFF), Color(0xFFEFFBF4), Color(0xFFF0F7FF)];
  }

  List<BoxShadow> get _cardShadow => [
        BoxShadow(
          color: Colors.black.withValues(alpha: _reportDark ? 0.45 : 0.07),
          blurRadius: _reportDark ? 20 : 10,
          offset: const Offset(0, 4),
        ),
      ];

  @override
  Widget build(BuildContext context) {
    final isNarrow = MediaQuery.of(context).size.width < 720;
    final padding = MediaQuery.paddingOf(context);
    final leftPad = isNarrow && padding.left > 16 ? padding.left : (isNarrow ? 16.0 : 24.0);
    final rightPad = isNarrow && padding.right > 16 ? padding.right : (isNarrow ? 16.0 : 24.0);
    final bottomPad = widget.onNavigateTo != null
        ? (isNarrow ? 12.0 : 8.0)
        : (isNarrow ? 24.0 : 0.0) + padding.bottom;
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      resizeToAvoidBottomInset: scaffoldKeyboardResizeToAvoidBottomInset(
        embeddedInHomeShell: widget.onNavigateTo != null,
      ),
      body: RefreshIndicator(
        color: _cs.primary,
        onRefresh: () async {
          _refreshAllReportCaches();
          await Future.delayed(const Duration(milliseconds: 120));
        },
        child: RepaintBoundary(
          child: CustomScrollView(
          physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
          slivers: [
          SliverToBoxAdapter(
            child: LayoutBuilder(
              builder: (context, constraints) {
                return SafeArea(
                  top: false,
                  left: true,
                  right: true,
                  bottom: true,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(leftPad, isNarrow ? 14 : 10, rightPad, bottomPad),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: reportContentWidth(constraints.maxWidth),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _buildPeriodFilter(),
                            const SizedBox(height: 20),
                            _buildActionButtons(),
                            const SizedBox(height: 24),
                            _buildReportContent(),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
        ),
      ),
      ),
    );
  }

  /// Chip colorido estilo premium (Relatórios).
  Widget _premiumChoiceChip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
    required Color accent,
  }) {
    final darker = Color.lerp(accent, Colors.black, 0.14) ?? accent;
    return Padding(
      padding: const EdgeInsets.only(right: 8, bottom: 8),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              gradient: selected ? LinearGradient(colors: [accent, darker], begin: Alignment.topLeft, end: Alignment.bottomRight) : null,
              color: selected ? null : _reportSurfaceContainer,
              border: Border.all(color: accent.withValues(alpha: selected ? 0 : 0.65), width: selected ? 0 : 2),
              boxShadow: selected
                  ? [BoxShadow(color: accent.withValues(alpha: 0.42), blurRadius: 12, offset: const Offset(0, 5))]
                  : [BoxShadow(color: accent.withValues(alpha: 0.1), blurRadius: 6, offset: const Offset(0, 2))],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (selected) ...[
                  const Icon(Icons.check_rounded, size: 18, color: Colors.white),
                  const SizedBox(width: 6),
                ],
                Text(
                  trv(label),
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                    color: selected ? Colors.white : accent,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static bool _sameCalendarDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  bool _matchesQuickMesAtual() {
    final now = DateTime.now();
    final s = DateTime(now.year, now.month, 1);
    final e = DateTime(now.year, now.month + 1, 0);
    return _sameCalendarDay(_dateStart, s) && _sameCalendarDay(_dateEnd, e);
  }

  bool _matchesQuickMesAnterior() {
    final now = DateTime.now();
    final lm = DateTime(now.year, now.month - 1);
    final s = DateTime(lm.year, lm.month, 1);
    final e = DateTime(lm.year, lm.month + 1, 0);
    return _sameCalendarDay(_dateStart, s) && _sameCalendarDay(_dateEnd, e);
  }

  bool _matchesQuickUltimos7Dias() {
    final now = DateTime.now();
    final s = now.subtract(const Duration(days: 7));
    final start = DateTime(s.year, s.month, s.day);
    final end = DateTime(now.year, now.month, now.day);
    return _sameCalendarDay(_dateStart, start) && _sameCalendarDay(_dateEnd, end);
  }

  bool _matchesQuickAno() {
    final now = DateTime.now();
    final s = DateTime(now.year, 1, 1);
    final e = DateTime(now.year, 12, 31);
    return _sameCalendarDay(_dateStart, s) && _sameCalendarDay(_dateEnd, e);
  }

  /// Botões de data do filtro (Período) — legíveis no claro e no escuro.
  ButtonStyle _dateOutlineStyle() => OutlinedButton.styleFrom(
        foregroundColor: _reportOnSurface,
        side: BorderSide(color: _cs.outlineVariant.withValues(alpha: _reportDark ? 0.55 : 0.5)),
        padding: const EdgeInsets.symmetric(vertical: 14),
        minimumSize: const Size(0, 44),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(_radiusButton)),
      );

  void _applyQuickReportPeriod(String key) {
    final now = DateTime.now();
    setState(() {
      switch (key) {
        case 'mes_atual':
          _dateStart = DateTime(now.year, now.month, 1);
          _dateEnd = DateTime(now.year, now.month + 1, 0);
          break;
        case 'mes_ant':
          final lm = DateTime(now.year, now.month - 1);
          _dateStart = DateTime(lm.year, lm.month, 1);
          _dateEnd = DateTime(lm.year, lm.month + 1, 0);
          break;
        case 'semana':
          final s = now.subtract(const Duration(days: 7));
          _dateStart = DateTime(s.year, s.month, s.day);
          _dateEnd = DateTime(now.year, now.month, now.day);
          break;
        case 'ano':
          _dateStart = DateTime(now.year, 1, 1);
          _dateEnd = DateTime(now.year, 12, 31);
          break;
      }
    });
  }

  Widget _buildPeriodFilter() {
    return Container(
      padding: const EdgeInsets.all(_paddingCard),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: _periodCardGradientColors,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(_radiusCard),
        boxShadow: _cardShadow,
        border: Border.all(
          color: AppColors.primary.withValues(alpha: _reportDark ? 0.32 : 0.14),
          width: 1.5,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [AppColors.primary, Color.lerp(AppColors.primary, AppColors.accent, 0.45)!],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: [BoxShadow(color: AppColors.primary.withValues(alpha: 0.28), blurRadius: 8, offset: const Offset(0, 3))],
                ),
                child: const Icon(Icons.date_range_rounded, color: Colors.white, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  tr('Período'),
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _reportOnSurface),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            tr('Defina início e fim ou use um atalho. O conteúdo abaixo atualiza na hora. '
            'Despesas e receitas usam a data do lançamento.'),
            style: TextStyle(fontSize: 13, color: _reportOnSurfaceVar, height: 1.35),
          ),
          const SizedBox(height: 12),
          Wrap(
            children: [
              _premiumChoiceChip(
                label: tr('Mês atual'),
                selected: _matchesQuickMesAtual(),
                onTap: () => _applyQuickReportPeriod('mes_atual'),
                accent: const Color(0xFF0891B2),
              ),
              _premiumChoiceChip(
                label: tr('Mês anterior'),
                selected: _matchesQuickMesAnterior(),
                onTap: () => _applyQuickReportPeriod('mes_ant'),
                accent: const Color(0xFF6366F1),
              ),
              _premiumChoiceChip(
                label: tr('7 dias'),
                selected: _matchesQuickUltimos7Dias(),
                onTap: () => _applyQuickReportPeriod('semana'),
                accent: const Color(0xFF059669),
              ),
              _premiumChoiceChip(
                label: tr('Ano'),
                selected: _matchesQuickAno(),
                onTap: () => _applyQuickReportPeriod('ano'),
                accent: const Color(0xFFEA580C),
              ),
            ],
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, constraints) {
              final narrow = constraints.maxWidth < 380;
              if (narrow) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    OutlinedButton.icon(
                      style: _dateOutlineStyle(),
                      onPressed: () async {
                        final d = await showDatePicker(
                          context: context,
                          initialDate: _dateStart.isBefore(_dateEnd) ? _dateStart : _dateEnd,
                          firstDate: DateTime(2020),
                          lastDate: DateTime(2030),
                          initialDatePickerMode: DatePickerMode.day,
                        );
                        if (d != null) setState(() => _dateStart = d);
                      },
                      icon: const Icon(Icons.calendar_today_rounded, size: 18),
                      label: Text(DateTimeFormats.dateBR.format(_dateStart)),
                    ),
                    const SizedBox(height: 8),
                    Center(
                      child: Text(tr('até'), style: TextStyle(fontWeight: FontWeight.w600, color: _reportOnSurfaceVar)),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      style: _dateOutlineStyle(),
                      onPressed: () async {
                        final firstAllowed = _dateStart.isBefore(_dateEnd) ? _dateStart : _dateEnd;
                        final d = await showDatePicker(
                          context: context,
                          initialDate: _dateEnd,
                          firstDate: firstAllowed,
                          lastDate: DateTime(2030),
                          initialDatePickerMode: DatePickerMode.day,
                        );
                        if (d != null) setState(() => _dateEnd = d);
                      },
                      icon: const Icon(Icons.calendar_today_rounded, size: 18),
                      label: Text(DateTimeFormats.dateBR.format(_dateEnd)),
                    ),
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: _dateOutlineStyle(),
                      onPressed: () async {
                        final d = await showDatePicker(
                          context: context,
                          initialDate: _dateStart.isBefore(_dateEnd) ? _dateStart : _dateEnd,
                          firstDate: DateTime(2020),
                          lastDate: DateTime(2030),
                          initialDatePickerMode: DatePickerMode.day,
                        );
                        if (d != null) setState(() => _dateStart = d);
                      },
                      icon: const Icon(Icons.calendar_today_rounded, size: 18),
                      label: Text(DateTimeFormats.dateBR.format(_dateStart)),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(tr('até'), style: TextStyle(fontWeight: FontWeight.w600, color: _reportOnSurfaceVar)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: _dateOutlineStyle(),
                      onPressed: () async {
                        final firstAllowed = _dateStart.isBefore(_dateEnd) ? _dateStart : _dateEnd;
                        final d = await showDatePicker(
                          context: context,
                          initialDate: _dateEnd,
                          firstDate: firstAllowed,
                          lastDate: DateTime(2030),
                          initialDatePickerMode: DatePickerMode.day,
                        );
                        if (d != null) setState(() => _dateEnd = d);
                      },
                      icon: const Icon(Icons.calendar_today_rounded, size: 18),
                      label: Text(DateTimeFormats.dateBR.format(_dateEnd)),
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 20),
          Text(
            tr('Tipo de relatório'),
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _reportOnSurface),
          ),
          const SizedBox(height: 10),
          Wrap(
            children: [
              _premiumChoiceChip(
                label: tr('Despesas e Receitas'),
                selected: _tipoRelatorio == _TipoRelatorio.despesasReceitas,
                onTap: () => setState(() => _tipoRelatorio = _TipoRelatorio.despesasReceitas),
                accent: AppColors.primary,
              ),
              _premiumChoiceChip(
                label: tr('Compromissos'),
                selected: _tipoRelatorio == _TipoRelatorio.compromissos,
                onTap: () => setState(() => _tipoRelatorio = _TipoRelatorio.compromissos),
                accent: AppColors.accent,
              ),
            ],
          ),
          if (_tipoRelatorio == _TipoRelatorio.produtividade) ...[
            const SizedBox(height: 16),
            Text(
              tr('Filtro'),
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _reportOnSurfaceVar),
            ),
            const SizedBox(height: 6),
            Wrap(
              children: [
                _premiumChoiceChip(
                  label: tr('Todos'),
                  selected: _filtroProdutividade == 'todos',
                  onTap: () => setState(() => _filtroProdutividade = 'todos'),
                  accent: AppColors.primary,
                ),
                _premiumChoiceChip(
                  label: tr('Sem marcar folga'),
                  selected: _filtroProdutividade == 'sem_folga',
                  onTap: () => setState(() => _filtroProdutividade = 'sem_folga'),
                  accent: const Color(0xFFEA580C),
                ),
                _premiumChoiceChip(
                  label: tr('Usadas para folga'),
                  selected: _filtroProdutividade == 'usadas_folga',
                  onTap: () => setState(() => _filtroProdutividade = 'usadas_folga'),
                  accent: AppColors.accent,
                ),
              ],
            ),
          ],
          if (_tipoRelatorio == _TipoRelatorio.bancoHoras) ...[
            const SizedBox(height: 16),
            Text(
              tr('Vínculo'),
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _reportOnSurfaceVar),
            ),
            const SizedBox(height: 6),
            Wrap(
              children: [
                _premiumChoiceChip(
                  label: tr('Todos'),
                  selected: _filtroVinculoBancoHoras == 'todos',
                  onTap: () => setState(() => _filtroVinculoBancoHoras = 'todos'),
                  accent: AppColors.primary,
                ),
                _premiumChoiceChip(
                  label: tr('Estado'),
                  selected: _filtroVinculoBancoHoras == 'state',
                  onTap: () => setState(() => _filtroVinculoBancoHoras = 'state'),
                  accent: AppColors.deepBlue,
                ),
                _premiumChoiceChip(
                  label: tr('Município'),
                  selected: _filtroVinculoBancoHoras == 'municipality',
                  onTap: () => setState(() => _filtroVinculoBancoHoras = 'municipality'),
                  accent: AppColors.accent,
                ),
                _premiumChoiceChip(
                  label: tr('Particular'),
                  selected: _filtroVinculoBancoHoras == 'private',
                  onTap: () => setState(() => _filtroVinculoBancoHoras = 'private'),
                  accent: const Color(0xFF9333EA),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              tr('Situação do plantão'),
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _reportOnSurfaceVar),
            ),
            const SizedBox(height: 6),
            Wrap(
              children: [
                _premiumChoiceChip(
                  label: tr('Todos'),
                  selected: _filtroJaTiradoBancoHoras == 'todos',
                  onTap: () => setState(() => _filtroJaTiradoBancoHoras = 'todos'),
                  accent: AppColors.primary,
                ),
                _premiumChoiceChip(
                  label: tr('Já tirados'),
                  selected: _filtroJaTiradoBancoHoras == 'ja_tirados',
                  onTap: () => setState(() => _filtroJaTiradoBancoHoras = 'ja_tirados'),
                  accent: AppColors.success,
                ),
                _premiumChoiceChip(
                  label: tr('A tirar'),
                  selected: _filtroJaTiradoBancoHoras == 'a_tirar',
                  onTap: () => setState(() => _filtroJaTiradoBancoHoras = 'a_tirar'),
                  accent: const Color(0xFF2563EB),
                ),
              ],
            ),
          ],
          if (_tipoRelatorio == _TipoRelatorio.despesasReceitas) ...[
            const SizedBox(height: 16),
            Text(
              tr('Despesas'),
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _reportOnSurfaceVar),
            ),
            const SizedBox(height: 6),
            Wrap(
              children: [
                _premiumChoiceChip(
                  label: tr('Todos'),
                  selected: _filtroDespesas == 'todos',
                  onTap: () => setState(() => _filtroDespesas = 'todos'),
                  accent: AppColors.primary,
                ),
                _premiumChoiceChip(
                  label: tr('Pagas'),
                  selected: _filtroDespesas == 'pagos',
                  onTap: () => setState(() => _filtroDespesas = 'pagos'),
                  accent: AppColors.success,
                ),
                _premiumChoiceChip(
                  label: tr('Pendentes'),
                  selected: _filtroDespesas == 'pendentes',
                  onTap: () => setState(() => _filtroDespesas = 'pendentes'),
                  accent: const Color(0xFFF59E0B),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              tr('Receitas'),
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _reportOnSurfaceVar),
            ),
            const SizedBox(height: 6),
            Wrap(
              children: [
                _premiumChoiceChip(
                  label: tr('Todos'),
                  selected: _filtroReceitas == 'todos',
                  onTap: () => setState(() => _filtroReceitas = 'todos'),
                  accent: AppColors.primary,
                ),
                _premiumChoiceChip(
                  label: tr('Pagas'),
                  selected: _filtroReceitas == 'recebidos',
                  onTap: () => setState(() => _filtroReceitas = 'recebidos'),
                  accent: AppColors.success,
                ),
                _premiumChoiceChip(
                  label: tr('Pendentes'),
                  selected: _filtroReceitas == 'pendentes',
                  onTap: () => setState(() => _filtroReceitas = 'pendentes'),
                  accent: const Color(0xFFF59E0B),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildActionButtons() {
    // Só pode emitir relatórios com licença ativa (trial ou plano pago). Sem licença = modo só visualização.
    final canEmit = widget.profile.hasActiveLicense;
    final isNarrow = MediaQuery.of(context).size.width < 400;
    final buttons = [
      _actionBtn(
        Icons.print_outlined,
        'Imprimir',
        const Color(0xFF0F766E),
        canEmit ? _onImprimir : () => mostrarAvisoSeLicencaInativa(context, widget.profile),
      ),
      _actionBtn(
        Icons.picture_as_pdf_rounded,
        'PDF — Super Premium',
        AppColors.logoOrange,
        canEmit ? _onExportarPdf : () => mostrarAvisoSeLicencaInativa(context, widget.profile),
      ),
      _actionBtn(
        Icons.share_rounded,
        isNarrow ? 'Compartilhar' : 'Compartilhar (WhatsApp)',
        const Color(0xFF059669),
        canEmit ? _onCompartilhar : () => mostrarAvisoSeLicencaInativa(context, widget.profile),
      ),
    ];
    // No celular: Wrap para os 3 botões caberem (ou scroll horizontal com padding para o último aparecer completo).
    if (isNarrow) {
      return Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          buttons[0],
          buttons[1],
          buttons[2],
        ],
      );
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.only(right: 16),
      child: Row(
        children: [
          buttons[0],
          const SizedBox(width: 12),
          buttons[1],
          const SizedBox(width: 12),
          buttons[2],
        ],
      ),
    );
  }

  Widget _actionBtn(IconData icon, String label, Color bg, VoidCallback onPressed) {
    return FilledButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 20),
      label: Text(trv(label), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
      style: FilledButton.styleFrom(
        backgroundColor: bg,
        foregroundColor: Colors.white,
        elevation: 2,
        shadowColor: bg.withValues(alpha: 0.45),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        minimumSize: const Size(44, 44),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(_radiusButton)),
      ),
    );
  }

  double _toDoubleDynamic(dynamic v, [double fallback = 0]) {
    if (v is num) return v.toDouble();
    if (v is String) return double.tryParse(v.replaceAll(',', '.')) ?? fallback;
    return fallback;
  }

  int _toIntDynamic(dynamic v, [int fallback = 0]) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v.trim()) ?? fallback;
    return fallback;
  }

  DateTime? _extractScaleDateDynamic(dynamic raw) {
    if (raw is Timestamp) return raw.toDate();
    if (raw is DateTime) return raw;
    return null;
  }

  DateTime? _extractAnyDateDynamic(dynamic raw) {
    if (raw is Timestamp) return raw.toDate();
    if (raw is DateTime) return raw;
    if (raw is int) {
      try {
        return DateTime.fromMillisecondsSinceEpoch(raw);
      } catch (_) {
        return null;
      }
    }
    if (raw is String) {
      final s = raw.trim();
      if (s.isEmpty) return null;
      final iso = DateTime.tryParse(s);
      if (iso != null) return iso;
      final parts = s.split('/');
      if (parts.length == 3) {
        final d = int.tryParse(parts[0]);
        final m = int.tryParse(parts[1]);
        final y = int.tryParse(parts[2]);
        if (d != null && m != null && y != null) {
          try {
            return DateTime(y, m, d);
          } catch (_) {
            return null;
          }
        }
      }
    }
    return null;
  }

  int _financeBatchYieldSize() {
    final days = _dateEnd.difference(_dateStart).inDays + 1;
    if (days <= 31) return 320;
    if (days <= 93) return 240;
    if (days <= 186) return 180;
    return 120;
  }

  int _bancoHorasBatchYieldSize() {
    final days = _dateEnd.difference(_dateStart).inDays + 1;
    if (days <= 31) return 300;
    if (days <= 93) return 220;
    if (days <= 186) return 160;
    return 120;
  }

  String _financeExportCacheKey() =>
      'f_${_dateStart.millisecondsSinceEpoch}_${_dateEnd.millisecondsSinceEpoch}_${_filtroDespesas}_${_filtroReceitas}_super_v1';

  String _bancoHorasExportCacheKey() =>
      'bh_${_dateStart.millisecondsSinceEpoch}_${_dateEnd.millisecondsSinceEpoch}_$_filtroVinculoBancoHoras$_filtroJaTiradoBancoHoras';

  String _produtividadeExportCacheKey() =>
      'p_${_dateStart.millisecondsSinceEpoch}_${_dateEnd.millisecondsSinceEpoch}_$_filtroProdutividade';

  String _txPeriodCacheKey() =>
      'tx_${_dateStart.millisecondsSinceEpoch}_${_dateEnd.millisecondsSinceEpoch}';

  /// Progresso da leitura do relatório («Lendo mês 3 de 12…»).
  final ValueNotifier<String?> _reportLoadProgress = ValueNotifier<String?>(null);

  /// Lançamentos do período lidos MÊS A MÊS ([reportCollectByMonth]): cada mês
  /// é uma consulta pequena com prazo e nova tentativa; o ano inteiro são 12.
  /// Antes era uma consulta só do período inteiro, sem nova tentativa — na Web
  /// o «Serviço temporariamente indisponível» deixava o esqueleto para sempre.
  Future<Map<String, List<Map<String, dynamic>>>> _loadTransactionsPair() async {
    final docs = await reportCollectByMonth(
      from: _dateStart,
      to: _dateEnd,
      buildQuery: (s, e) => _tx
          .where('date', isGreaterThanOrEqualTo: Timestamp.fromDate(s))
          .where('date', isLessThan: Timestamp.fromDate(e))
          .orderBy('date', descending: false),
      onProgress: (done, total) {
        _reportLoadProgress.value =
            total <= 1 ? null : 'Lendo lançamentos: mês $done de $total…';
      },
    );
    _reportLoadProgress.value = null;
    final expenses = <Map<String, dynamic>>[];
    final incomes = <Map<String, dynamic>>[];
    // Pagamento de fatura, transferência própria e depósito/resgate de meta
    // (financeForaDosTotais — mesma regra do Financeiro e do Controle Total):
    // fora das receitas/despesas do relatório; voltam só no saldo (ajuste).
    final foraIncome = <Map<String, dynamic>>[];
    final foraExpense = <Map<String, dynamic>>[];
    var n = 0;
    for (final d in docs) {
      final data = d.data();
      data['id'] = d.id;
      final type = (data['type'] ?? '').toString();
      if (financeForaDosTotais(data)) {
        if (type == 'income') {
          foraIncome.add(data);
        } else if (type == 'expense') {
          foraExpense.add(data);
        }
      } else if (type == 'expense') {
        expenses.add(data);
      } else if (type == 'income') {
        incomes.add(data);
      }
      n++;
      if (n % 180 == 0) {
        await Future<void>.delayed(Duration.zero);
      }
    }
    return {
      'expense': expenses,
      'income': incomes,
      'foraIncome': foraIncome,
      'foraExpense': foraExpense,
    };
  }

  /// Líquido do que ficou fora dos totais, com os MESMOS filtros de status da
  /// tela — o saldo do relatório continua o mesmo de antes.
  double _ajusteForaDosTotais(
      List<Map<String, dynamic>> foraIncome, List<Map<String, dynamic>> foraExpense) {
    return _somaValores(_filterByStatus(foraIncome, _filtroReceitas)) -
        _somaValores(_filterByStatus(foraExpense, _filtroDespesas));
  }

  static double _somaValores(List<Map<String, dynamic>> l) =>
      l.fold<double>(0, (s, e) => s + ((e['amount'] ?? 0) as num).toDouble().abs());

  /// Tira do cache um Future que falhou — o «Tentar de novo» lê de novo.
  void _forgetFailed<T>(Future<T>? f, void Function() clear) {
    f?.then<void>((_) {}, onError: (Object _) {
      if (mounted) clear();
    });
  }

  Future<Map<String, List<Map<String, dynamic>>>> _getTransactionsPairCached() {
    final key = _txPeriodCacheKey();
    if (_txPairKey != key || _txPairFuture == null) {
      _txPairKey = key;
      final f = _txPairFuture = _loadTransactionsPair();
      _forgetFailed(f, () {
        if (identical(_txPairFuture, f)) {
          _txPairFuture = null;
          _txPairKey = '';
        }
      });
    }
    return _txPairFuture!;
  }

  Future<Map<String, dynamic>> _loadFinanceExportData() async {
    // Firestore Web: evitar duas queries pesadas em paralelo na mesma coleção (reduz INTERNAL ASSERTION / travamentos).
    final results = await Future.wait<Object>([
      _getTransactionsPairCached(),
      _loadSaldoAbertura(),
      _accountsForReport(),
    ]);
    final txPair = results[0] as Map<String, List<Map<String, dynamic>>>;
    final saldoAbertura = results[1] as double;
    final accounts = results[2] as List<FinanceAccount>;
    return {
      'expenseListRaw': txPair['expense'] ?? const <Map<String, dynamic>>[],
      'incomeListRaw': txPair['income'] ?? const <Map<String, dynamic>>[],
      'foraIncomeRaw': txPair['foraIncome'] ?? const <Map<String, dynamic>>[],
      'foraExpenseRaw': txPair['foraExpense'] ?? const <Map<String, dynamic>>[],
      'saldoAbertura': saldoAbertura,
      'financeAccList': accounts,
    };
  }

  Future<Map<String, dynamic>> _getFinanceExportDataCached() {
    final key = _financeExportCacheKey();
    if (_exportFinanceKey != key || _exportFinanceFuture == null) {
      _exportFinanceKey = key;
      final f = _exportFinanceFuture = _loadFinanceExportData();
      _forgetFailed(f, () {
        if (identical(_exportFinanceFuture, f)) {
          _exportFinanceFuture = null;
          _exportFinanceKey = '';
        }
      });
    }
    return _exportFinanceFuture!;
  }

  Future<Map<String, dynamic>> _getBancoHorasExportDataCached() {
    final key = _bancoHorasExportCacheKey();
    if (_exportBancoHorasKey != key || _exportBancoHorasFuture == null) {
      _exportBancoHorasKey = key;
      _exportBancoHorasFuture = _loadHorasValores();
    }
    return _exportBancoHorasFuture!;
  }

  String _compromissosCacheKey() =>
      'c_${_dateStart.millisecondsSinceEpoch}_${_dateEnd.millisecondsSinceEpoch}';

  /// Compromissos da Agenda no período (mesma consulta da limpeza em lote da Agenda),
  /// ordenados por dia e horário.
  Future<List<Map<String, dynamic>>> _loadCompromissosPeriodo() async {
    // Mês a mês (mesma consulta indexada type+date da Agenda), com prazo e
    // nova tentativa por mês — o anual são 12 leituras pequenas.
    final raw = await reportCollectByMonth(
      from: _dateStart,
      to: _dateEnd,
      buildQuery: (s, e) => FirebaseFirestore.instance
          .collection('users')
          .doc(_userDocId)
          .collection('reminders')
          .where('type', isEqualTo: 'compromisso')
          .where('date', isGreaterThanOrEqualTo: Timestamp.fromDate(s))
          .where('date', isLessThan: Timestamp.fromDate(e))
          .orderBy('date'),
      onProgress: (done, total) {
        _reportLoadProgress.value =
            total <= 1 ? null : 'Lendo compromissos: mês $done de $total…';
      },
    );
    _reportLoadProgress.value = null;
    final docs = raw
        .where((d) => YearlyCommitmentRepeatService.shouldShowInAgendaList(
              d.data(),
              docId: d.id,
            ))
        .toList();
    // Docs guardados para EDITAR na mesma tela da Agenda (CompromissoFormPage).
    _compromissoDocs
      ..clear()
      ..addAll({for (final d in docs) d.id: d});
    final items = <Map<String, dynamic>>[
      for (final d in docs) {...d.data(), 'id': d.id},
    ];
    items.sort((a, b) {
      final da = CompromissoReminderService.dateFromDoc(a);
      final db = CompromissoReminderService.dateFromDoc(b);
      if (da != null && db != null) {
        final cmp = DateTime(da.year, da.month, da.day)
            .compareTo(DateTime(db.year, db.month, db.day));
        if (cmp != 0) return cmp;
      }
      return (a['time'] ?? '').toString().compareTo((b['time'] ?? '').toString());
    });
    return items;
  }

  Future<List<Map<String, dynamic>>> _getCompromissosCached() {
    final key = _compromissosCacheKey();
    if (_compromissosKey != key || _compromissosFuture == null) {
      _compromissosKey = key;
      final f = _compromissosFuture = _loadCompromissosPeriodo();
      _forgetFailed(f, () {
        if (identical(_compromissosFuture, f)) {
          _compromissosFuture = null;
          _compromissosKey = '';
        }
      });
    }
    return _compromissosFuture!;
  }

  static String _compromissoHorario(Map<String, dynamic> e) {
    final t = (e['time'] ?? '').toString().trim();
    final f = (e['endTime'] ?? '').toString().trim();
    if (t.isEmpty) return 'Dia todo';
    return f.isEmpty ? t : '$t – $f';
  }

  static String _compromissoDetalhe(Map<String, dynamic> e) {
    final local = (e['linkLocalizacao'] ?? '').toString().trim();
    final obs = (e['notes'] ?? '').toString().trim();
    return [if (local.isNotEmpty) 'Local: $local', if (obs.isNotEmpty) obs].join(' · ');
  }

  Widget _buildCompromissosContent() {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _getCompromissosCached(),
      builder: (context, snap) {
        if (snap.hasError) {
          return _reportLoadError(
            'Não foi possível carregar os compromissos.',
            snap.error,
            onRetry: () => setState(() {
              _compromissosKey = '';
              _compromissosFuture = null;
              _pdfBytesCache.clear();
              _pdfCacheTime.clear();
            }),
          );
        }
        if (!snap.hasData) {
          return _reportLoadingSkeleton(itemCount: 5);
        }
        final items = snap.data!;
        final comData = items
            .where((e) => CompromissoReminderService.dateFromDoc(e) != null)
            .toList();
        String diaKey(Map<String, dynamic> e) {
          final d = CompromissoReminderService.dateFromDoc(e)!;
          return DateTimeFormats.dateBR.format(d);
        }

        final nDias = {for (final e in comData) diaKey(e)}.length;
        final nPassados = items.where(_compromissoPassou).length;
        final nProximos = items.length - nPassados;
        String qtd(int n) => '$n ${n == 1 ? 'compromisso' : 'compromissos'}';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _sectionTitle('Relatório de Compromissos'),
            const SizedBox(height: 8),
            Text(
              tr('{0} a {1}'
              ' · toque num card para abrir a lista', [DateTimeFormats.dateBR.format(_dateStart), DateTimeFormats.dateBR.format(_dateEnd)]),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, color: _reportOnSurfaceVar),
            ),
            const SizedBox(height: 12),
            ReportKpiGrid(cards: [
              ReportKpiCard(
                icone: Icons.event_note_rounded,
                rotulo: tr('Compromissos'),
                valor: '${items.length}',
                cores: ReportKpiCores.agenda,
                detalhe: 'No período',
                onTap: () => _abrirPreviaCompromissos(items,
                    titulo: tr('Compromissos do período'),
                    cor: const Color(0xFF1D4ED8),
                    icone: Icons.event_note_rounded),
              ),
              ReportKpiCard(
                icone: Icons.upcoming_rounded,
                rotulo: tr('Próximos'),
                valor: '$nProximos',
                cores: ReportKpiCores.acumulado,
                detalhe: 'De hoje em diante',
                onTap: () => _abrirPreviaCompromissos(items,
                    titulo: tr('Próximos compromissos'),
                    cor: AppColors.deepBlue,
                    icone: Icons.upcoming_rounded,
                    filtroInicial: 'Próximos'),
              ),
              ReportKpiCard(
                icone: Icons.history_rounded,
                rotulo: tr('Já passaram'),
                valor: '$nPassados',
                cores: ReportKpiCores.cinza,
                detalhe: 'Antes de hoje',
                onTap: () => _abrirPreviaCompromissos(items,
                    titulo: tr('Compromissos que já passaram'),
                    cor: const Color(0xFF334155),
                    icone: Icons.history_rounded,
                    filtroInicial: 'Já passaram'),
              ),
              ReportKpiCard(
                icone: Icons.calendar_month_rounded,
                rotulo: tr('Dias com agenda'),
                valor: '$nDias',
                cores: ReportKpiCores.ciano,
                detalhe: trv(qtd(comData.length)),
                onTap: () => _abrirPreviaCompromissos(items,
                    titulo: tr('Compromissos do período'),
                    cor: const Color(0xFF0E7490),
                    icone: Icons.calendar_month_rounded),
              ),
            ]),
            const SizedBox(height: 18),
            if (comData.isEmpty)
              _emptyCard('Nenhum compromisso na Agenda neste período.')
            else
              ReportGradeCards<Map<String, dynamic>>(
                itens: comData,
                grupo: diaKey,
                cabecalho: (g, doDia) => _cabecalhoDia(
                  _rotuloDia(CompromissoReminderService.dateFromDoc(doDia.first)!),
                  doDia.length,
                  null,
                  AppColors.primary,
                  'compromisso',
                  'compromissos',
                ),
                item: _compromissoCard,
              ),
            const SizedBox(height: 32),
          ],
        );
      },
    );
  }

  Future<Map<String, dynamic>> _getProdutividadeExportDataCached() {
    final key = _produtividadeExportCacheKey();
    if (_exportProdutividadeKey != key || _exportProdutividadeFuture == null) {
      _exportProdutividadeKey = key;
      _exportProdutividadeFuture = _loadProdutividadeData();
    }
    return _exportProdutividadeFuture!;
  }

  /// Memo do gráfico de evolução (ver o builder).
  Map<String, dynamic>? _graficosDe;
  dynamic _evolucaoMemo;

  /// Formato escolhido para o PDF de Despesas e Receitas (analítico/sintético).
  PdfFinanceiroFormato _formatoPdf = (modo: 'analitico', soTipo: '');

  /// Pergunta o formato (só no relatório financeiro). `false` = cancelou.
  Future<bool> _perguntarFormatoPdf() async {
    if (_tipoRelatorio != _TipoRelatorio.despesasReceitas) return true;
    final f = await escolherFormatoPdfFinanceiro(context);
    if (f == null) return false;
    _formatoPdf = f;
    return true;
  }

  String _pdfCacheKey() {
    switch (_tipoRelatorio) {
      case _TipoRelatorio.despesasReceitas:
        return 'pdf_fin_${_financeExportCacheKey()}_${_formatoPdf.modo}_${_formatoPdf.soTipo}';
      case _TipoRelatorio.compromissos:
        return 'pdf_comp_${_compromissosCacheKey()}';
      case _TipoRelatorio.bancoHoras:
        return 'pdf_bh_${_bancoHorasExportCacheKey()}';
      case _TipoRelatorio.produtividade:
        return 'pdf_prod_${_produtividadeExportCacheKey()}';
    }
  }

  Uint8List? _getPdfFromCache(String key) {
    final bytes = _pdfBytesCache[key];
    final t = _pdfCacheTime[key];
    if (bytes == null || t == null) return null;
    if (DateTime.now().difference(t) > _pdfCacheTtl) {
      _pdfBytesCache.remove(key);
      _pdfCacheTime.remove(key);
      return null;
    }
    return bytes;
  }

  void _putPdfInCache(String key, Uint8List bytes) {
    _pdfBytesCache[key] = bytes;
    _pdfCacheTime[key] = DateTime.now();
  }

  Future<Map<String, dynamic>> _loadProdutividadeData() async {
    final start = DateTime(_dateStart.year, _dateStart.month, _dateStart.day);
    final end = DateTime(_dateEnd.year, _dateEnd.month, _dateEnd.day, 23, 59, 59);
    final service = OcorrenciasService();

    List<Map<String, dynamic>> base;
    try {
      base = await service.getByPeriod(_userDocId, start, end);
    } catch (_) {
      // Fallback robusto para casos com índice/tipagem irregular no Firestore.
      final all = await service.getAll(_userDocId);
      base = all.where((e) {
        final d = _extractAnyDateDynamic(e['date']);
        if (d == null) return false;
        return !d.isBefore(start) && !d.isAfter(end);
      }).toList();
    }

    final todas = base.map((e) {
      final date = _extractAnyDateDynamic(e['date']);
      final folgaDate = _extractAnyDateDynamic(e['folgaDate']);
      return <String, dynamic>{
        ...e,
        'date': date ?? e['date'],
        'folgaDate': folgaDate,
        'pontuacao': _toIntDynamic(e['pontuacao']),
        'numeroOcorrencia': (e['numeroOcorrencia'] ?? '').toString().trim(),
        'naturezaLabel': (e['naturezaLabel'] ?? '').toString().trim(),
        'observacao': (e['observacao'] ?? '').toString().trim(),
      };
    }).toList()
      ..sort((a, b) {
        final da = _extractAnyDateDynamic(a['date']) ?? DateTime(1900);
        final db = _extractAnyDateDynamic(b['date']) ?? DateTime(1900);
        return da.compareTo(db);
      });

    final semFolga = todas.where((e) => e['folgaDate'] == null).toList();
    final comFolga = todas.where((e) => e['folgaDate'] != null).toList();
    final byFolga = <String, List<Map<String, dynamic>>>{};
    final diasSemana = ['Segunda', 'Terça', 'Quarta', 'Quinta', 'Sexta', 'Sábado', 'Domingo'];
    for (final e in comFolga) {
      final folgaDt = _extractAnyDateDynamic(e['folgaDate']);
      if (folgaDt == null) continue;
      final key = DateTimeFormats.dateBR.format(folgaDt);
      byFolga.putIfAbsent(key, () => []).add(e);
    }
    final usadasFolga = byFolga.entries.map((ent) {
      final dt = _extractAnyDateDynamic(ent.value.first['folgaDate']) ?? DateTime.now();
      return {
        'folgaDate': ent.key,
        'diaSemana': diasSemana[dt.weekday - 1],
        'ocorrencias': ent.value,
      };
    }).toList();
    return {
      'todas': todas,
      'semFolga': semFolga,
      'usadasFolga': usadasFolga,
    };
  }

  /// Gera o PDF com uma janelinha de progresso (barra + «Lendo mês 3 de 12…»).
  /// Antes não havia nada na tela enquanto o PDF do ano era montado — parecia
  /// travado. A janela fecha sozinha (sucesso ou erro).
  Future<T> _runWithPdfProgress<T>({
    required String message,
    required Future<T> Function() action,
  }) async {
    if (!mounted) {
      throw StateError('reports_pdf_unmounted');
    }
    final nav = Navigator.of(context, rootNavigator: true);
    var aberto = true;
    unawaited(showDialog<void>(
      context: context,
      barrierDismissible: false,
      useRootNavigator: true,
      builder: (ctx) => PopScope(
        canPop: false,
        child: AlertDialog(
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.picture_as_pdf_rounded, color: AppColors.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(trv(message),
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: const LinearProgressIndicator(minHeight: 5),
              ),
              const SizedBox(height: 8),
              ValueListenableBuilder<String?>(
                valueListenable: _reportLoadProgress,
                builder: (context, msg, _) => Text(
                  trv(msg ?? 'Montando o documento…'),
                  style: TextStyle(fontSize: 12.5, color: _reportOnSurfaceVar),
                ),
              ),
            ],
          ),
        ),
      ),
    ).whenComplete(() => aberto = false));
    try {
      // Deixa a janela pintar antes do trabalho pesado (Web = mesma thread).
      await Future<void>.delayed(const Duration(milliseconds: 60));
      return await action();
    } finally {
      _reportLoadProgress.value = null;
      if (aberto && nav.mounted) nav.pop();
    }
  }

  void _onImprimir() => _exportarOuImprimir();
  void _onExportarPdf() => _exportarOuImprimir();

  /// Monta bytes do PDF (Firestore + composição). Preview abre **fora** do overlay para não esconder erros.
  Future<(Uint8List, String, bool)> _montarPayloadPdfRelatorio({
    required String periodo,
    required String filenameBase,
    required String pdfKey,
  }) async {
    if (_tipoRelatorio == _TipoRelatorio.despesasReceitas) {
      final raw = await _getFinanceExportDataCached().timeout(
        _kReportsExportFirestoreTimeout,
        onTimeout: () => throw TimeoutException('Dados financeiros: tempo esgotado.'),
      );
      final expenseListRaw = raw['expenseListRaw'] as List<Map<String, dynamic>>;
      final incomeListRaw = raw['incomeListRaw'] as List<Map<String, dynamic>>;
      final expenseList = _filterByStatus(expenseListRaw, _filtroDespesas);
      final incomeList = _filterByStatus(incomeListRaw, _filtroReceitas);
      final saldoAbertura = raw['saldoAbertura'] as double;
      final totalDespesas = _somaValores(expenseList);
      final totalReceitas = _somaValores(incomeList);
      final ajusteFora = _ajusteForaDosTotais(
        (raw['foraIncomeRaw'] as List?)?.cast<Map<String, dynamic>>() ?? const [],
        (raw['foraExpenseRaw'] as List?)?.cast<Map<String, dynamic>>() ?? const [],
      );
      final batchYield = _financeBatchYieldSize();

      String dataStr(dynamic ts) {
        if (ts == null) return '';
        if (ts is DateTime) return DateTimeFormats.dateBR.format(ts);
        if (ts is Timestamp) return DateTimeFormats.dateBR.format(ts.toDate());
        return '';
      }

      void pushRow(Map<String, dynamic> e, bool income, List<Map<String, dynamic>> out) {
        final dt = _extractAnyDateDynamic(e['date']);
        final sortMs = dt?.millisecondsSinceEpoch ?? 0;
        final cat = (e['category'] ?? '').toString().trim();
        final desc = (e['description'] ?? '').toString().trim();
        final rawDesc = (cat.isNotEmpty ? 'Categoria: $cat' : '') +
            (cat.isNotEmpty && desc.isNotEmpty ? ' — ' : '') +
            (desc.isNotEmpty ? 'Descrição: $desc' : (cat.isEmpty ? (income ? 'Receita' : 'Despesa') : ''));
        final descricao = RelatorioService.sanitizeForReport(rawDesc.trim().isEmpty ? (income ? 'Receita' : 'Despesa') : rawDesc);
        final tituloLinha = desc.isNotEmpty ? desc : (income ? 'Receita' : 'Despesa');
        out.add({
          'sortMs': sortMs,
          'data': dataStr(e['date']),
          'categoria': cat,
          'titulo': tituloLinha,
          'descricao': descricao,
          'tipo': income ? 'receita' : 'despesa',
          'valor': ((e['amount'] ?? 0) as num).toDouble().abs(),
          'observacao': (e['observacao'] ?? e['notes'] ?? '').toString(),
        });
      }

      final transacoes = <Map<String, dynamic>>[];
      var i = 0;
      for (final e in incomeList) {
        pushRow(e, true, transacoes);
        i++;
        if (i > 0 && i % batchYield == 0) {
          await Future<void>.delayed(Duration.zero);
        }
      }
      for (final e in expenseList) {
        pushRow(e, false, transacoes);
        i++;
        if (i > 0 && i % batchYield == 0) {
          await Future<void>.delayed(Duration.zero);
        }
      }
      transacoes.sort((a, b) => (a['sortMs'] as int).compareTo(b['sortMs'] as int));

      final logo = await RelatorioService.loadPdfLogoBytesOnce();
      final bytes = await gerarPdfFinanceiroSuperExtrato(
        transacoes: transacoes,
        nomeUsuario: widget.profile.name,
        conta: 'Todas as contas',
        periodo: periodo,
        saldoAbertura: saldoAbertura,
        totalReceitas: totalReceitas,
        totalDespesas: totalDespesas,
        logoPngBytes: logo,
        ajusteSaldoForaDosTotais: ajusteFora,
        modo: _formatoPdf.modo,
        soTipo: _formatoPdf.soTipo,
      );
      _putPdfInCache(pdfKey, bytes);
      return (
        bytes,
        _formatoPdf.modo == 'sintetico'
            ? filenameBase.replaceFirst('despesa_receita', 'financeiro_sintetico')
            : filenameBase,
        false,
      );
    }

    if (_tipoRelatorio == _TipoRelatorio.bancoHoras) {
      final data = await _getBancoHorasExportDataCached().timeout(
        _kReportsExportFirestoreTimeout,
        onTimeout: () => throw TimeoutException('Banco de horas: tempo esgotado.'),
      );
      final items = (data['items'] as List<dynamic>?)?.cast<Map<String, dynamic>>() ?? [];
      double totalRecebido = 0;
      double totalPendente = 0;
      double hdT = 0, hnT = 0, hdR = 0, hnR = 0, hdP = 0, hnP = 0;
      final escalas = <Map<String, dynamic>>[];
      final linhasPdfCat = <Map<String, dynamic>>[];
      final hoje = DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);
      final batchYield = _bancoHorasBatchYieldSize();
      for (var i = 0; i < items.length; i++) {
        final e = items[i];
        final date = e['date'];
        final dt = date is DateTime ? date : (date is Timestamp ? date.toDate() : DateTime.now());
        final dataPlantao = DateTime(dt.year, dt.month, dt.day);
        final jaTirado = e['jaTirado'] == true;
        final status = dataPlantao.isAfter(hoje)
            ? 'A confirmar'
            : (jaTirado ? 'Já tirado' : 'A tirar');
        final valor = _toDoubleDynamic(e['valor']);
        final isCompromisso = e['isCompromisso'] == true;
        if (!isCompromisso && valor > 0) {
          if (jaTirado) {
            totalRecebido += valor;
          } else {
            totalPendente += valor;
          }
        }
        final hDay = _toDoubleDynamic(e['hoursDay']);
        final hNight = _toDoubleDynamic(e['hoursNight']);
        hdT += hDay;
        hnT += hNight;
        if (jaTirado) {
          hdR += hDay;
          hnR += hNight;
        } else {
          hdP += hDay;
          hnP += hNight;
        }
        linhasPdfCat.add({
          'isCompromisso': isCompromisso,
          'temFinanceiro': e['temFinanceiro'] == true,
          'employerType': (e['employerType'] ?? 'private').toString(),
          'jaTirado': jaTirado,
          'hoursDay': hDay,
          'hoursNight': hNight,
          'valor': valor,
          'paid': e['paid'] == true,
        });
        // Escalas sem valor (compromisso ou 0): R$ 0,00 no PDF. Incluir Nº Escala igual ao módulo Escalas.
        final valorStr = (isCompromisso || valor == 0)
            ? 'R\$ 0,00'
            : CurrencyFormats.formatBRL(valor);
        escalas.add({
          'sortDate': dt,
          'data': DateTimeFormats.dateBR.format(dt),
          'numeroEscala': (e['scaleNumber'] ?? '').toString(),
          'compromisso': (e['label'] ?? 'Plantão').toString(),
          'valor': valorStr,
          'status': status,
          'observacao': (e['notes'] ?? '').toString(),
          'horasLinha': RelatorioService.formatHorasLinhaPdf(hDay, hNight),
          'horasCompacta': RelatorioService.formatHorasLinhaPdfCompact(hDay, hNight),
        });
        if (i > 0 && i % batchYield == 0) {
          await Future<void>.delayed(Duration.zero);
        }
      }
      escalas.sort((a, b) => (a['sortDate'] as DateTime).compareTo(b['sortDate'] as DateTime));
      for (final row in escalas) {
        row.remove('sortDate');
      }
      final vinculoPart = _filtroVinculoBancoHoras == 'todos'
          ? ''
          : ' (Vínculo: ${_filtroVinculoBancoHoras == 'state' ? 'Estado' : _filtroVinculoBancoHoras == 'municipality' ? 'Município' : 'Particular'})';
      final sitPart = _filtroJaTiradoBancoHoras == 'todos'
          ? ''
          : _filtroJaTiradoBancoHoras == 'ja_tirados'
              ? ' · Já tirados'
              : ' · A tirar';
      final vinculoLabel = 'Relatório Banco de Horas$vinculoPart$sitPart';
      final resumoPdf = ResumoBancoHorasPdf(
        horasDiurnasTotal: hdT,
        horasNoturnasTotal: hnT,
        horasDiurnasRealizadas: hdR,
        horasNoturnasRealizadas: hnR,
        horasDiurnasPendentes: hdP,
        horasNoturnasPendentes: hnP,
        valorJaRecebido: totalRecebido,
        valorAReceber: totalPendente,
        categorias: RelatorioService.buildCategoriasResumoBancoHoras(linhasPdfCat),
        horasPlantaoMarcadoPago: _toDoubleDynamic(data['horasPlantaoMarcadoPago']),
        quantidadeCompromissos: _toIntDynamic(data['qtdCompromissos']),
        horasCompromissos: _toDoubleDynamic(data['horasCompromissos']),
        horasProfissionalSemFinanceiroPainel:
            _toDoubleDynamic(data['horasProfissionalSemFinanceiro']),
      );
      await Future<void>.delayed(const Duration(milliseconds: 32));
      final (bytes, _) = await RelatorioService.buildRelatorioEscalasBytes(
        periodo: periodo,
        escalas: escalas,
        totalRecebido: totalRecebido,
        totalPendente: totalPendente,
        notaProximoMes: null,
        reportTitle: vinculoLabel,
        suggestedFilename: filenameBase,
        resumoBancoHoras: resumoPdf,
      );
      final avisoVolume = items.length >= _criticalExportRowsThreshold;
      _putPdfInCache(pdfKey, bytes);
      return (bytes, filenameBase, avisoVolume);
    }

    if (_tipoRelatorio == _TipoRelatorio.produtividade) {
      final data = await _getProdutividadeExportDataCached().timeout(
        _kReportsExportFirestoreTimeout,
        onTimeout: () => throw TimeoutException('Produtividade: tempo esgotado.'),
      );
      final semFolga = (data['semFolga'] as List<dynamic>?)?.cast<Map<String, dynamic>>() ?? [];
      final usadasFolga = (data['usadasFolga'] as List<dynamic>?)?.cast<Map<String, dynamic>>() ?? [];
      String filtro = 'todos';
      if (_filtroProdutividade == 'sem_folga') filtro = 'sem_folga';
      if (_filtroProdutividade == 'usadas_folga') filtro = 'usadas_folga';
      await Future<void>.delayed(const Duration(milliseconds: 32));
      final (bytes, _) = await RelatorioService.buildRelatorioProdutividadeOcorrenciasBytes(
        periodo: periodo,
        semFolga: semFolga,
        usadasFolga: usadasFolga,
        filtro: filtro,
        suggestedFilename: filenameBase,
      );
      _putPdfInCache(pdfKey, bytes);
      return (bytes, filenameBase, false);
    }

    if (_tipoRelatorio == _TipoRelatorio.compromissos) {
      final items = await _getCompromissosCached();
      await Future<void>.delayed(const Duration(milliseconds: 32));
      // Mesmo PDF da Agenda (marca WISDOMAPP), só com os compromissos.
      final (bytes, _) = await RelatorioService.buildRelatorioCompromissosAudienciaBytes(
        periodo: periodo,
        items: items,
        contentFilter: AgendaPdfContentFilter.particular,
        suggestedFilename: filenameBase,
      );
      _putPdfInCache(pdfKey, bytes);
      return (bytes, filenameBase, false);
    }

    throw StateError('tipo_relatorio_pdf');
  }

  /// Gera PDF conforme tipo selecionado e abre o preview primeiro (depois usuário compartilha, imprime ou salva).
  Future<void> _exportarOuImprimir() async {
    if (!await _perguntarFormatoPdf() || !mounted) return;
    final periodo = '${DateTimeFormats.dateBR.format(_dateStart)} a ${DateTimeFormats.dateBR.format(_dateEnd)}';
    final String filtroProdutividadeSufixo = _filtroProdutividade == 'sem_folga'
        ? 'sem folga'
        : _filtroProdutividade == 'usadas_folga'
            ? 'usadas folga'
            : '';
    final filenameBase = _tipoRelatorio == _TipoRelatorio.despesasReceitas
        ? RelatorioService.reportFilenameFromPeriod('despesa_receita', _dateStart, _dateEnd)
        : _tipoRelatorio == _TipoRelatorio.compromissos
            ? RelatorioService.reportFilenameFromPeriod('compromissos', _dateStart, _dateEnd)
        : _tipoRelatorio == _TipoRelatorio.bancoHoras
            ? RelatorioService.reportFilenameFromPeriod('banco_horas', _dateStart, _dateEnd)
            : RelatorioService.reportFilenameFromPeriod(
                'produtividade_ocorrencias',
                _dateStart,
                _dateEnd,
                filtroProdutividadeSufixo.isEmpty ? null : filtroProdutividadeSufixo,
              );
    final pdfKey = _pdfCacheKey();

    final cachedBytes = _getPdfFromCache(pdfKey);
    if (cachedBytes != null) {
      if (!mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => ReportPreviewScreen(bytes: cachedBytes, filename: filenameBase),
        ),
      );
      return;
    }

    try {
      final triple = await _runWithPdfProgress<(Uint8List, String, bool)>(
        message: tr('A gerar o PDF…'),
        action: () => _montarPayloadPdfRelatorio(
          periodo: periodo,
          filenameBase: filenameBase,
          pdfKey: pdfKey,
        ),
      );
      if (!mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => ReportPreviewScreen(bytes: triple.$1, filename: triple.$2),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr('Não foi possível gerar o PDF. Tente período menor ou verifique a rede.\n{0}', [friendlyMessage(e)]),
            ),
            backgroundColor: AppColors.error,
            duration: const Duration(seconds: 8),
          ),
        );
      }
    }
  }

  /// Compartilha conforme o tipo de relatório selecionado (Despesas/Receitas ou Banco de Horas).
  Future<void> _onCompartilhar() async {
    final periodo = '${DateTimeFormats.dateBR.format(_dateStart)} a ${DateTimeFormats.dateBR.format(_dateEnd)}';
    String text;
    String subject;

    if (_tipoRelatorio == _TipoRelatorio.despesasReceitas) {
      final txPair = await _getTransactionsPairCached();
      final expenseListRaw = txPair['expense'] ?? const <Map<String, dynamic>>[];
      final incomeListRaw = txPair['income'] ?? const <Map<String, dynamic>>[];
      final expenseList = _filterByStatus(expenseListRaw, _filtroDespesas);
      final incomeList = _filterByStatus(incomeListRaw, _filtroReceitas);
      final saldoAbertura = await _loadSaldoAbertura();
      final totalDespesas = _somaValores(expenseList);
      final totalReceitas = _somaValores(incomeList);
      final saldoPeriodo = totalReceitas -
          totalDespesas +
          _ajusteForaDosTotais(
              txPair['foraIncome'] ?? const [], txPair['foraExpense'] ?? const []);
      final saldoAcumulado = saldoAbertura + saldoPeriodo;
      text = '''
Relatório WISDOMAPP - Despesas e Receitas
Período: $periodo

Saldo de abertura: ${CurrencyFormats.formatBRL(saldoAbertura)}
Receitas: ${CurrencyFormats.formatBRL(totalReceitas)}
Despesas: ${CurrencyFormats.formatBRL(totalDespesas)}
Saldo (acum.): ${CurrencyFormats.formatBRL(saldoAcumulado)}
''';
      subject = 'RELATORIO FINANCEIRO WISDOMAPP';
    } else if (_tipoRelatorio == _TipoRelatorio.compromissos) {
      final items = await _getCompromissosCached();
      final sb = StringBuffer();
      sb.writeln('Relatório WISDOMAPP - Compromissos');
      sb.writeln('Período: $periodo');
      sb.writeln('Total de compromissos: ${items.length}');
      sb.writeln('');
      for (final e in items) {
        final d = CompromissoReminderService.dateFromDoc(e);
        final det = _compromissoDetalhe(e);
        sb.writeln(
            '${d == null ? '' : DateTimeFormats.dateBR.format(d)} · ${_compromissoHorario(e)} · '
            '${(e['title'] ?? 'Compromisso')}${det.isEmpty ? '' : ' ($det)'}');
      }
      text = sb.toString();
      subject = 'RELATORIO COMPROMISSOS WISDOMAPP';
    } else if (_tipoRelatorio == _TipoRelatorio.produtividade) {
      final data = await _loadProdutividadeData();
      final semFolga = (data['semFolga'] as List<dynamic>?)?.cast<Map<String, dynamic>>() ?? [];
      final usadasFolga = (data['usadasFolga'] as List<dynamic>?)?.cast<Map<String, dynamic>>() ?? [];
      text = '''
Relatório WISDOMAPP - Produtividade / Ocorrências
Período: $periodo

Sem marcar folga: ${semFolga.length}
Usadas para folga: ${usadasFolga.fold<int>(0, (s, g) => s + (((g['ocorrencias'] as List?)?.length) ?? 0))}
''';
      subject = 'RELATORIO PRODUTIVIDADE OCORRENCIAS WISDOMAPP';
    } else {
      final data = await _loadHorasValores();
      final items = (data['items'] as List<dynamic>?)?.cast<Map<String, dynamic>>() ?? [];
      final totalHoras = _toDoubleDynamic(data['totalHoras']);
      final totalValor = _toDoubleDynamic(data['totalValor']);
      final hExtra = _toDoubleDynamic(data['horasPlantaoMarcadoPago']);
      final qComp = _toIntDynamic(data['qtdCompromissos']);
      final hComp = _toDoubleDynamic(data['horasCompromissos']);
      final hSemFin = _toDoubleDynamic(data['horasProfissionalSemFinanceiro']);
      final hoje = DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);
      final sb = StringBuffer();
      sb.writeln('Relatório WISDOMAPP - Banco de Horas');
      sb.writeln('Período: $periodo');
      sb.writeln('');
      sb.writeln('Total de horas: ${totalHoras.toStringAsFixed(1)} h');
      sb.writeln('Valor total: ${CurrencyFormats.formatBRL(totalValor)}');
      sb.writeln('Horas em plantões «pago» (incl. hora extra): ${hExtra.toStringAsFixed(1)} h');
      sb.writeln('Compromissos: $qComp · ${hComp.toStringAsFixed(1)} h');
      sb.writeln('Plantões sem financeiro no painel: ${hSemFin.toStringAsFixed(1)} h');
      sb.writeln('');
      for (final e in items) {
        final dt = e['date'];
        final date = dt is DateTime ? dt : (dt is Timestamp ? dt.toDate() : DateTime.now());
        final dataPlantao = DateTime(date.year, date.month, date.day);
        final jaT = e['jaTirado'] == true;
        final status =
            dataPlantao.isAfter(hoje) ? 'A confirmar' : (jaT ? 'Já tirado' : 'A tirar');
        final isC = e['isCompromisso'] == true;
        final temFin = e['temFinanceiro'] == true;
        final tag = isC
            ? ' [Compromisso]'
            : (!temFin ? ' [Sem fin. painel]' : '');
        sb.writeln(
            '${DateTimeFormats.dateBR.format(date)} · ${(e['label'] ?? 'Plantão')} · ${CurrencyFormats.formatBRL(_toDoubleDynamic(e['valor']))} ($status)$tag');
      }
      text = sb.toString();
      subject = 'RELATORIO BANCO DE HORAS WISDOMAPP';
    }

    if (!mounted) return;
    // Prévia em tela cheia (padrão Controle Total): «Retornar» no topo,
    // Copiar · WhatsApp · Compartilhar · PDF embaixo.
    await relatorioAbrirPreviaTexto(
      context,
      titulo: tr('Relatório'),
      texto: trv(text.trim()),
      assunto: subject,
      cor: AppColors.deepBlue,
      onPdf: _exportarOuImprimir,
    );
  }

  Widget _chipResumoOcorrencias(String label, int total, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Text(
        trv('$label: $total'),
        style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 12),
      ),
    );
  }

  Widget _statusFolgaChip(DateTime? folgaDate) {
    final jaTirado = folgaDate != null;
    final color = jaTirado ? Colors.green.shade700 : Colors.orange.shade700;
    final label = jaTirado ? 'Já tirado' : 'Folga a tirar';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Text(
        trv(label),
        style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 11),
      ),
    );
  }

  Widget _buildOcorrenciasGridPremium(List<Map<String, dynamic>> rows) {
    final sorted = [...rows]
      ..sort((a, b) {
        final da = _extractAnyDateDynamic(a['date']) ?? DateTime(1900);
        final db = _extractAnyDateDynamic(b['date']) ?? DateTime(1900);
        return da.compareTo(db);
      });
    return LayoutBuilder(
      builder: (context, c) {
        final minGridWidth = c.maxWidth < 980 ? 980.0 : c.maxWidth;
        return Container(
          width: double.infinity,
          decoration: BoxDecoration(
            color: _reportSurface,
            borderRadius: BorderRadius.circular(_radiusCard),
            border: Border.all(
              color: _reportDark
                  ? _cs.outline.withValues(alpha: 0.32)
                  : AppColors.deepBlueDark.withValues(alpha: 0.1),
            ),
            boxShadow: _cardShadow,
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: minGridWidth),
              child: DataTable(
                columnSpacing: 18,
                horizontalMargin: 12,
                headingRowHeight: 48,
                dataRowMinHeight: 52,
                dataRowMaxHeight: 60,
                dividerThickness: 0.8,
                headingTextStyle: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: _reportOnSurface,
                  fontSize: 12.5,
                ),
                dataTextStyle: TextStyle(
                  fontSize: 12.5,
                  color: _reportOnSurface,
                ),
                dataRowColor: WidgetStateProperty.resolveWith((states) {
                  if (states.contains(WidgetState.selected)) {
                    return AppColors.primary.withValues(alpha: 0.08);
                  }
                  return null;
                }),
                columns: [
                  DataColumn(label: Text(tr('Data'))),
                  DataColumn(label: Text(tr('Nº ocorrência'))),
                  DataColumn(label: Text(tr('Natureza'))),
                  DataColumn(label: Text(tr('Pontos'))),
                  DataColumn(label: Text(tr('Status'))),
                  DataColumn(label: Text(tr('Folga'))),
                ],
                rows: sorted.map((e) {
                  final dt = _extractAnyDateDynamic(e['date']);
                  final folgaDt = _extractAnyDateDynamic(e['folgaDate']);
                  return DataRow(cells: [
                    DataCell(Text(trv(dt == null ? '-' : DateTimeFormats.dateBR.format(dt)))),
                    DataCell(
                      Text(
                        trv(((e['numeroOcorrencia'] ?? '').toString().trim()).isEmpty
                            ? '-'
                            : (e['numeroOcorrencia'] ?? '').toString()),
                      ),
                    ),
                    DataCell(
                      Text(
                        trv(((e['naturezaLabel'] ?? '').toString().trim()).isEmpty
                            ? '-'
                            : (e['naturezaLabel'] ?? '').toString()),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    DataCell(Text(trv('${_toIntDynamic(e['pontuacao'])}'))),
                    DataCell(_statusFolgaChip(folgaDt)),
                    DataCell(Text(trv(folgaDt == null ? '-' : DateTimeFormats.dateBR.format(folgaDt)))),
                  ]);
                }).toList(),
              ),
            ),
          ),
        );
      },
    );
  }

  /// Conteúdo conforme tipo de relatório selecionado.
  Widget _buildReportContent() {
    if (_tipoRelatorio == _TipoRelatorio.compromissos) {
      return _buildCompromissosContent();
    }
    if (_tipoRelatorio == _TipoRelatorio.produtividade) {
      final key =
          '${_dateStart.millisecondsSinceEpoch}_${_dateEnd.millisecondsSinceEpoch}_$_filtroProdutividade';
      if (_produtividadeKey != key) {
        _produtividadeKey = key;
        _produtividadeFuture = _loadProdutividadeData();
      }
      return FutureBuilder<Map<String, dynamic>>(
        future: _produtividadeFuture,
        builder: (context, snap) {
          if (snap.hasError) {
            return _emptyCard(
              'Erro ao carregar produtividade. Atualize e tente novamente.\n\nDetalhe: ${snap.error}',
            );
          }
          if (!snap.hasData) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 16),
              child: SkeletonListLoader(itemCount: 5, itemHeight: 56),
            );
          }
          final data = snap.data!;
          final todas = (data['todas'] as List<dynamic>?)?.cast<Map<String, dynamic>>() ?? [];
          final semFolga = (data['semFolga'] as List<dynamic>?)?.cast<Map<String, dynamic>>() ?? [];
          final usadasFolga = (data['usadasFolga'] as List<dynamic>?)?.cast<Map<String, dynamic>>() ?? [];
          final totalUsadas = usadasFolga.fold<int>(0, (s, g) => s + (((g['ocorrencias'] as List?)?.length) ?? 0));
          final showRows = _filtroProdutividade == 'sem_folga'
              ? semFolga
              : _filtroProdutividade == 'usadas_folga'
                  ? usadasFolga
                      .expand((g) => ((g['ocorrencias'] as List?) ?? const []).cast<Map<String, dynamic>>())
                      .toList()
                  : todas;

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _sectionTitle('Relatório Produtividade / Ocorrências'),
              const SizedBox(height: 8),
              Text(
                trv('${DateTimeFormats.dateBR.format(_dateStart)} a ${DateTimeFormats.dateBR.format(_dateEnd)}'),
                style: TextStyle(fontSize: 13, color: _reportOnSurfaceVar),
              ),
              const SizedBox(height: 6),
              Text(
                tr('Grade Super Premium com todas as ocorrências do período e status da folga.'),
                style: TextStyle(fontSize: 12, color: _reportOnSurfaceVar, height: 1.3),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _chipResumoOcorrencias('Total', todas.length, AppColors.primary),
                  _chipResumoOcorrencias('Folga a tirar', semFolga.length, Colors.orange.shade700),
                  _chipResumoOcorrencias('Já tirado', totalUsadas, Colors.green.shade700),
                ],
              ),
              const SizedBox(height: 12),
              if (showRows.isEmpty)
                _emptyCard('Nenhuma ocorrência encontrada para este filtro/período.')
              else
                _buildOcorrenciasGridPremium(showRows),
              const SizedBox(height: 32),
            ],
          );
        },
      );
    }

    if (_tipoRelatorio == _TipoRelatorio.bancoHoras) {
      final key = '${_dateStart.millisecondsSinceEpoch}_${_dateEnd.millisecondsSinceEpoch}_$_filtroVinculoBancoHoras$_filtroJaTiradoBancoHoras';
      if (_horasKey != key) {
        _horasKey = key;
        _horasFuture = _loadHorasValores();
      }
      return FutureBuilder<Map<String, dynamic>>(
        future: _horasFuture,
        builder: (context, snap) {
          if (snap.hasError) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 10),
              child: _emptyCard(
                'Erro ao carregar banco de horas. Atualize e tente novamente.\n\nDetalhe: ${snap.error}',
              ),
            );
          }
          if (!snap.hasData) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 16),
              child: SkeletonListLoader(itemCount: 5, itemHeight: 56),
            );
          }
          final data = snap.data!;
          final items = (data['items'] as List<dynamic>?)?.cast<Map<String, dynamic>>() ?? [];
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              _sectionTitle('Relatório Banco de Horas'),
              const SizedBox(height: 8),
              Text(
                trv('${DateTimeFormats.dateBR.format(_dateStart)} a ${DateTimeFormats.dateBR.format(_dateEnd)}'),
                style: TextStyle(fontSize: 13, color: _reportOnSurfaceVar),
              ),
              const SizedBox(height: 6),
              Text(
                tr('Inclui horas «pago»/extra, compromissos e plantões sem financeiro no painel.'),
                style: TextStyle(fontSize: 12, color: _reportOnSurfaceVar, height: 1.3),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.amber.shade50,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.amber.shade200),
                ),
                child: Row(
                  children: [
                    Icon(Icons.info_outline_rounded, color: Colors.amber.shade800, size: 22),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        trv(RelatorioService.kNotaPadraoGoias),
                        style: TextStyle(fontSize: 12, color: Colors.amber.shade900),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              _horasResumoCard(data),
              if (data['truncated'] == true)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.orange.shade50,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.orange.shade200),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.info_outline_rounded, size: 18, color: Colors.orange.shade800),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            tr('Mostrando até {0} plantões. Reduza o período ou os filtros para ver todos.', [_kBancoHorasMaxDocs]),
                            style: TextStyle(fontSize: 12, color: Colors.orange.shade900),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (items.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Center(
                    child: Text(
                      tr('Nenhum plantão no período selecionado.'),
                      style: TextStyle(fontSize: 14, color: _reportOnSurfaceVar, fontStyle: FontStyle.italic),
                    ),
                  ),
                )
              else ...[
                const SizedBox(height: 20),
                _sectionTitle('Detalhamento'),
                const SizedBox(height: 8),
                ...items.map((e) => _buildBancoHorasPlantaoTile(
                  e,
                  onRefresh: () => setState(() {
                    _horasKey = DateTime.now().millisecondsSinceEpoch.toString();
                    _horasFuture = _loadHorasValores();
                  }),
                )),
              ],
              const SizedBox(height: 32),
            ],
          );
        },
      );
    }

    final key = 'dr_${_dateStart.millisecondsSinceEpoch}_${_dateEnd.millisecondsSinceEpoch}_${_filtroDespesas}_$_filtroReceitas';
    if (_reportDataKey != key) {
      _reportDataKey = key;
      _reportDataFuture = _loadAllReportData();
    }
    return FutureBuilder<Map<String, dynamic>>(
      future: _reportDataFuture,
        builder: (context, snap) {
        // Erro/prazo: antes o esqueleto ficava para sempre (só testava hasData).
        if (snap.hasError) {
          return _reportLoadError(
            'Não foi possível carregar o relatório financeiro.',
            snap.error,
            onRetry: () => setState(() {
              _reportDataKey = '';
              _reportDataFuture = null;
              _txPairKey = '';
              _txPairFuture = null;
              _exportFinanceKey = '';
              _exportFinanceFuture = null;
            }),
          );
        }
        if (!snap.hasData) {
          return _reportLoadingSkeleton(itemCount: 6);
        }
        final data = snap.data!;
        final totalReceitas = (data['totalReceitas'] ?? 0.0) as double;
        final totalDespesas = (data['totalDespesas'] ?? 0.0) as double;
        final saldoAbertura = (data['saldoAbertura'] ?? 0.0) as double;
        final ajusteFora = (data['ajusteSaldo'] ?? 0.0) as double;
        final expenseList = (data['expenseList'] as List<Map<String, dynamic>>?) ?? [];
        final incomeList = (data['incomeList'] as List<Map<String, dynamic>>?) ?? [];
        final horasData = data['horasData'] as Map<String, dynamic>?;
        final porConta = (data['porConta'] as List<Map<String, dynamic>>?) ?? [];
        final gastosPorCategoria = (data['gastosPorCategoria'] as List<Map<String, dynamic>>?) ?? [];
        final receitasPorCategoria = (data['receitasPorCategoria'] as List<Map<String, dynamic>>?) ?? [];
        // Pagamento de fatura / transferência / meta saem de Receitas e
        // Despesas, mas o dinheiro mexeu na conta: volta no saldo.
        final saldoPeriodo = totalReceitas - totalDespesas + ajusteFora;
        final saldoAcumulado = saldoAbertura + saldoPeriodo;
        // Gráfico memoizado pelo resultado da carga: antes era refeito a
        // cada toque em aba ou filtro da tela (igual ao Controle Total).
        if (!identical(_graficosDe, data)) {
          _graficosDe = data;
          _evolucaoMemo = computeReportFinanceEvolucao(
            incomeList: incomeList,
            expenseList: expenseList,
            rangeStart: _dateStart,
            rangeEnd: _dateEnd,
          );
        }
        final evolucao = _evolucaoMemo;

        final expenseRaw = (data['expenseRaw'] as List<Map<String, dynamic>>?) ??
            const <Map<String, dynamic>>[];
        final incomeRaw = (data['incomeRaw'] as List<Map<String, dynamic>>?) ??
            const <Map<String, dynamic>>[];
        final contas = (data['accountLabels'] as Map<String, String>?) ??
            const <String, String>{};
        final pendentes = [
          ...expenseRaw.where(_txPendente),
          ...incomeRaw.where(_txPendente),
        ];
        final totalPendentes = _somaValores(pendentes);
        final somaCat = <String, double>{};
        for (final e in expenseList) {
          final c = _txCategoria(e, 'expense');
          somaCat[c] = (somaCat[c] ?? 0) + _toDoubleDynamic(e['amount']).abs();
        }
        final nCategorias = {
          ...somaCat.keys,
          for (final e in incomeList) _txCategoria(e, 'income'),
        }.length;
        String? maiorCategoria;
        for (final c in somaCat.entries) {
          if (maiorCategoria == null || c.value > somaCat[maiorCategoria]!) {
            maiorCategoria = c.key;
          }
        }
        String qtd(int n) => '$n ${n == 1 ? 'lançamento' : 'lançamentos'}';
        void recarregar() => unawaited(_recarregarFinanceiro());
        List<Map<String, dynamic>> todos(Map<String, dynamic> d) => [
              ...((d['incomeList'] as List<Map<String, dynamic>>?) ?? const []),
              ...((d['expenseList'] as List<Map<String, dynamic>>?) ?? const []),
            ];

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _sectionTitle('Resumo do período'),
            const SizedBox(height: 4),
            Text(
              tr('Toque num card para abrir a lista em tela cheia.'),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: _reportOnSurfaceVar),
            ),
            const SizedBox(height: 10),
            ReportKpiGrid(cards: [
              ReportKpiCard(
                icone: Icons.south_west_rounded,
                rotulo: tr('Receitas'),
                valor: CurrencyFormats.formatBRL(totalReceitas),
                cores: ReportKpiCores.receitas,
                detalhe: trv(qtd(incomeList.length)),
                onTap: () => _abrirPreviaLancamentos(
                  data,
                  titulo: tr('Receitas do período'),
                  cor: const Color(0xFF16A34A),
                  icone: Icons.south_west_rounded,
                  selecionar: (d) =>
                      (d['incomeList'] as List<Map<String, dynamic>>?) ?? const [],
                ),
              ),
              ReportKpiCard(
                icone: Icons.north_east_rounded,
                rotulo: tr('Despesas'),
                valor: CurrencyFormats.formatBRL(totalDespesas),
                cores: ReportKpiCores.despesas,
                detalhe: trv(qtd(expenseList.length)),
                onTap: () => _abrirPreviaLancamentos(
                  data,
                  titulo: tr('Despesas do período'),
                  cor: const Color(0xFFDC2626),
                  icone: Icons.north_east_rounded,
                  selecionar: (d) =>
                      (d['expenseList'] as List<Map<String, dynamic>>?) ?? const [],
                ),
              ),
              ReportKpiCard(
                icone: saldoPeriodo >= 0
                    ? Icons.trending_up_rounded
                    : Icons.trending_down_rounded,
                rotulo: tr('Saldo no período'),
                valor: CurrencyFormats.formatBRL(saldoPeriodo),
                cores: saldoPeriodo >= 0
                    ? ReportKpiCores.saldoPositivo
                    : ReportKpiCores.saldoNegativo,
                detalhe: 'Receitas − despesas',
                onTap: () => _abrirPreviaLancamentos(
                  data,
                  titulo: tr('Lançamentos do período'),
                  cor: saldoPeriodo >= 0
                      ? const Color(0xFF0F766E)
                      : const Color(0xFFC2410C),
                  icone: Icons.swap_vert_rounded,
                  selecionar: todos,
                ),
              ),
              ReportKpiCard(
                icone: Icons.schedule_rounded,
                rotulo: tr('Pendentes'),
                valor: CurrencyFormats.formatBRL(totalPendentes),
                cores: ReportKpiCores.pendentes,
                detalhe: trv('${pendentes.length} a pagar/receber'),
                onTap: () => _abrirPreviaLancamentos(
                  data,
                  titulo: tr('Pendentes do período'),
                  cor: const Color(0xFFD97706),
                  icone: Icons.schedule_rounded,
                  selecionar: (d) => [
                    ...((d['expenseRaw'] as List<Map<String, dynamic>>?) ??
                            const <Map<String, dynamic>>[])
                        .where(_txPendente),
                    ...((d['incomeRaw'] as List<Map<String, dynamic>>?) ??
                            const <Map<String, dynamic>>[])
                        .where(_txPendente),
                  ],
                ),
              ),
              ReportKpiCard(
                icone: Icons.donut_large_rounded,
                rotulo: tr('Por categoria'),
                valor: '$nCategorias ${nCategorias == 1 ? 'categoria' : 'categorias'}',
                cores: ReportKpiCores.categorias,
                detalhe: trv(maiorCategoria == null
                    ? 'Sem despesas no período'
                    : 'Maior: $maiorCategoria'),
                onTap: () => _abrirPreviaLancamentos(
                  data,
                  titulo: tr('Por categoria'),
                  cor: const Color(0xFF7C3AED),
                  icone: Icons.donut_large_rounded,
                  selecionar: todos,
                  chipsCategoria: true,
                  filtroInicial: maiorCategoria,
                ),
              ),
              ReportKpiCard(
                icone: Icons.account_balance_rounded,
                rotulo: tr('Saldo de abertura'),
                valor: CurrencyFormats.formatBRL(saldoAbertura),
                cores: ReportKpiCores.abertura,
                detalhe: trv('Antes de ${DateTimeFormats.dateBR.format(_dateStart)}'),
                onTap: () => _abrirPreviaLancamentos(
                  data,
                  titulo: tr('Lançamentos do período'),
                  cor: AppColors.deepBlue,
                  icone: Icons.account_balance_rounded,
                  selecionar: todos,
                ),
              ),
              ReportKpiCard(
                icone: Icons.savings_rounded,
                rotulo: tr('Saldo (acum.)'),
                valor: CurrencyFormats.formatBRL(saldoAcumulado),
                cores: saldoAcumulado >= 0
                    ? ReportKpiCores.acumulado
                    : ReportKpiCores.saldoNegativo,
                detalhe: 'Abertura + período',
                onTap: () => _abrirPreviaLancamentos(
                  data,
                  titulo: tr('Lançamentos do período'),
                  cor: AppColors.deepBlue,
                  icone: Icons.savings_rounded,
                  selecionar: todos,
                ),
              ),
            ]),
            const SizedBox(height: 24),
            _sectionTitle('Painel visual'),
            const SizedBox(height: 8),
            if (porConta.isNotEmpty)
              ReportDuasColunas(
                quebra: 1000,
                esquerda: ReportFinanceEvolucaoLineChart(data: evolucao),
                direita: ReportFinancePorContaPanel(rows: porConta),
              )
            else
              ReportFinanceEvolucaoLineChart(data: evolucao),
            const SizedBox(height: 16),
            ReportFinanceBiCharts(
              totalReceitas: totalReceitas,
              totalDespesas: totalDespesas,
              gastosPorCategoria: gastosPorCategoria,
              receitasPorCategoria: receitasPorCategoria,
            ),
            const SizedBox(height: 28),
            _sectionTitle('Despesas'),
            const SizedBox(height: 12),
            _transactionList(expenseList, AppColors.error, 'expense', recarregar, contas),
            const SizedBox(height: 28),
            _sectionTitle('Receitas'),
            const SizedBox(height: 12),
            _transactionList(incomeList, AppColors.success, 'income', recarregar, contas),
            if (horasData != null && _toDoubleDynamic(horasData['totalHoras']) > 0) ...[
              const SizedBox(height: 28),
              _sectionTitle('Horas e Valores'),
              const SizedBox(height: 12),
              _horasResumoCard(horasData),
            ],
            const SizedBox(height: 32),
          ],
        );
      },
    );
  }

  /// Saldo de abertura = a MESMA fonte do Financeiro, do Início e da ficha
  /// da conta ([FinanceOpeningBalanceService]: somas mensais do servidor +
  /// mês parcial, data efetiva). Antes o relatório lia TODO o histórico
  /// anterior ao período (lento e, na Web, o que mais estourava o prazo) com
  /// regra própria (`paidAt ?? date`, sem data efetiva).
  Future<double> _loadSaldoAbertura() async {
    final start = DateTime(_dateStart.year, _dateStart.month, _dateStart.day);
    final r = await FinanceOpeningBalanceService.load(
      uid: _userDocId,
      periodStart: start,
      loadAccounts: false,
    ).timeout(const Duration(seconds: 60));
    return r.total;
  }

  /// Contas (rótulos «por conta»): lista da sessão primeiro, com prazo; sem
  /// resposta, segue sem rótulos em vez de travar o relatório.
  Future<List<FinanceAccount>> _accountsForReport() async {
    final memo = FinanceAccountsService.peekLastKnown(_userDocId);
    if (memo != null) return memo;
    try {
      return await FinanceAccountsService()
          .listOnce(_userDocId)
          .timeout(const Duration(seconds: 20));
    } catch (_) {
      return const <FinanceAccount>[];
    }
  }

  Future<Map<String, dynamic>> _loadAllReportData() async {
    // Lançamentos, abertura e contas em PARALELO (cada um com prazo). Antes
    // eram em série e a abertura relia o histórico inteiro.
    final results = await Future.wait<Object>([
      _getTransactionsPairCached(),
      _loadSaldoAbertura(),
      _accountsForReport(),
    ]);
    final txPair = results[0] as Map<String, List<Map<String, dynamic>>>;
    final saldoAbertura = results[1] as double;
    final accounts = results[2] as List<FinanceAccount>;
    final expenseListRaw = txPair['expense'] ?? const <Map<String, dynamic>>[];
    final incomeListRaw = txPair['income'] ?? const <Map<String, dynamic>>[];
    final expenseList = _filterByStatus(expenseListRaw, _filtroDespesas);
    final incomeList = _filterByStatus(incomeListRaw, _filtroReceitas);
    final accountLabels = {for (final a in accounts) a.id: a.displayName};
    final totalReceitas = _somaValores(incomeList);
    final totalDespesas = _somaValores(expenseList);
    final porConta = computeReportPorConta(incomeList, expenseList, accountLabels);
    final gastosPorCategoria = computeReportGastosPorCategoria(expenseList);
    final receitasPorCategoria = computeReportReceitasPorCategoria(incomeList);
    // Pré-preenche o cache de exportação/PDF (evita 2.ª leitura Firestore + saldo + contas ao gerar PDF).
    _exportFinanceKey = _financeExportCacheKey();
    _exportFinanceFuture = Future.value({
      'expenseListRaw': List<Map<String, dynamic>>.from(expenseListRaw),
      'incomeListRaw': List<Map<String, dynamic>>.from(incomeListRaw),
      'foraIncomeRaw': List<Map<String, dynamic>>.from(txPair['foraIncome'] ?? const []),
      'foraExpenseRaw': List<Map<String, dynamic>>.from(txPair['foraExpense'] ?? const []),
      'saldoAbertura': saldoAbertura,
      'financeAccList': accounts,
    });
    return {
      'expenseList': expenseList,
      'incomeList': incomeList,
      'totalReceitas': totalReceitas,
      'totalDespesas': totalDespesas,
      'ajusteSaldo': _ajusteForaDosTotais(
          txPair['foraIncome'] ?? const [], txPair['foraExpense'] ?? const []),
      'saldoAbertura': saldoAbertura,
      'horasData': null,
      'previsaoData': null,
      'porConta': porConta,
      'gastosPorCategoria': gastosPorCategoria,
      'receitasPorCategoria': receitasPorCategoria,
      // Brutos (sem o filtro Pagas/Pendentes) — card «Pendentes» e prévias.
      'expenseRaw': expenseListRaw,
      'incomeRaw': incomeListRaw,
      'accountLabels': accountLabels,
    };
  }

  /// Esqueleto + linha de progresso («Lendo lançamentos: mês 3 de 12…»).
  Widget _reportLoadingSkeleton({required int itemCount}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ValueListenableBuilder<String?>(
            valueListenable: _reportLoadProgress,
            builder: (context, msg, _) {
              if (msg == null) return const SizedBox(height: 4);
              return Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: const LinearProgressIndicator(minHeight: 4),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      trv(msg),
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12.5, color: _reportOnSurfaceVar),
                    ),
                  ],
                ),
              );
            },
          ),
          SkeletonListLoader(itemCount: itemCount, itemHeight: 56),
        ],
      ),
    );
  }

  /// Erro de carga com «Tentar de novo» (nunca esqueleto eterno).
  Widget _reportLoadError(String titulo, Object? error, {required VoidCallback onRetry}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: FinanceLoadErrorBox(
        error: error,
        message: '$titulo ${FinanceLoadErrorBox.mensagemPara(error)}',
        onRetry: onRetry,
      ),
    );
  }

  Widget _sectionTitle(String title) {
    return Row(
      children: [
        Container(
          width: 4,
          height: 20,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(4),
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [AppColors.accent, AppColors.primary],
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            trv(title),
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w900,
              color: _reportOnSurface,
              letterSpacing: -0.2,
            ),
          ),
        ),
      ],
    );
  }

  static bool _txPendente(Map<String, dynamic> e) =>
      (e['status'] ?? 'paid').toString() != 'paid';

  static String _txTipo(Map<String, dynamic> e) =>
      (e['type'] ?? '').toString() == 'income' ? 'income' : 'expense';

  static String _txCategoria(Map<String, dynamic> e, String type) {
    final c = (e['category'] ?? '').toString().trim();
    return c.isNotEmpty ? c : (type == 'income' ? 'Receita' : 'Despesa');
  }

  static DateTime _txData(Map<String, dynamic> e) {
    final ts = e['date'];
    return ts is Timestamp ? ts.toDate() : DateTime.now();
  }

  static const _diasSemanaCurtos = ['seg', 'ter', 'qua', 'qui', 'sex', 'sáb', 'dom'];

  static String _rotuloDia(DateTime d) =>
      '${_diasSemanaCurtos[d.weekday - 1]}, ${DateTimeFormats.dateBR.format(d)}';

  /// Cabeçalho de dia da grade (data + quantidade à esquerda, subtotal à direita).
  Widget _cabecalhoDia(String rotulo, int qtd, double? subtotal, Color cor,
      String singular, String plural) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: cor.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: cor.withValues(alpha: 0.2)),
      ),
      child: Row(
        children: [
          Icon(Icons.calendar_today_rounded, size: 15, color: cor),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              trv('$rotulo · $qtd ${qtd == 1 ? singular : plural}'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: _reportOnSurface,
              ),
            ),
          ),
          if (subtotal != null) ...[
            const SizedBox(width: 8),
            Text(
              CurrencyFormats.formatBRL(subtotal),
              maxLines: 1,
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900, color: cor),
            ),
          ],
        ],
      ),
    );
  }

  /// Grade moderna dos lançamentos (1 coluna no celular, 2–3 na tela larga),
  /// agrupada por dia com subtotal; editar/excluir em cada card.
  Widget _transactionList(List<Map<String, dynamic>> items, Color accentColor, String type,
      VoidCallback? onRefresh, [Map<String, String> contas = const {}]) {
    if (items.isEmpty) {
      return _emptyCard('Nenhum lançamento no período.');
    }
    final byPeriod = _groupByPeriod(items, _txData);
    final total = _somaValores(items);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        color: _reportSurface,
        borderRadius: BorderRadius.circular(_radiusCard),
        border: Border.all(color: accentColor.withValues(alpha: 0.16)),
        boxShadow: _cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  trv('${items.length} ${items.length == 1 ? 'lançamento' : 'lançamentos'}'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: _reportOnSurfaceVar,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    tr('Total {0}', [CurrencyFormats.formatBRL(total)]),
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w900,
                      color: accentColor,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ReportGradeCards<Map<String, dynamic>>(
            itens: items,
            grupo: (e) => _periodKey(_txData(e)),
            cabecalho: (g, doDia) => _cabecalhoDia(
              _rotuloDia(_txData(doDia.first)),
              doDia.length,
              byPeriod[g],
              accentColor,
              'lançamento',
              'lançamentos',
            ),
            item: (e) => _transactionTile(e, accentColor, type, onRefresh, contas),
          ),
        ],
      ),
    );
  }

  Widget _transactionTile(Map<String, dynamic> e, Color accentColor, String type,
      VoidCallback? onRefresh, [Map<String, String> contas = const {}]) {
    final date = _txData(e);
    final catLabel = _txCategoria(e, type);
    final desc = (e['description'] ?? '').toString().trim();
    final amount = _toDoubleDynamic(e['amount']);
    final receipt = Map<String, dynamic>.from(e['receipt'] ?? {});
    final hasReceiptView = ReceiptAttachmentUtils.hasViewableReceipt(receipt);
    final docId = (e['id'] ?? '').toString();
    final isPending = _txPendente(e);
    final income = type == 'income';
    final conta = contas[(e['financeAccountId'] ?? '').toString().trim()] ?? '';
    final visual = financeCategoryVisualFor(catLabel, isIncome: income);
    Future<void> editar() async {
      if (await _editarTx(e, type)) onRefresh?.call();
    }

    Future<void> excluir() async {
      if (await _excluirTx(e, type)) onRefresh?.call();
    }

    return ReportItemCard(
      titulo: trv(desc.isNotEmpty ? desc : catLabel),
      subtitulo: trv(desc.isNotEmpty ? catLabel : (income ? 'Receita' : 'Despesa')),
      detalhe: trv([
        DateTimeFormats.dateBR.format(date),
        if (conta.isNotEmpty) conta,
      ].join(' · ')),
      valor: CurrencyFormats.formatBRL(amount),
      icone: visual.icon,
      cor: accentColor,
      status: isPending
          ? (income ? 'A receber' : 'A pagar')
          : (income ? 'Recebido' : 'Pago'),
      corStatus: isPending ? const Color(0xFFD97706) : AppColors.success,
      onTap: docId.isEmpty ? null : () => unawaited(editar()),
      acoes: [
        if (isPending && docId.isNotEmpty)
          AcaoCard(
            icone: Icons.check_circle_rounded,
            cor: AppColors.success,
            dica: trv(income ? tr('Confirmar recebimento') : tr('Confirmar pagamento')),
            tamanho: 36,
            onPressed: () => _confirmarPagamentoTx(context, docId, onRefresh),
          ),
        if (hasReceiptView)
          AcaoCard(
            icone: Icons.attach_file_rounded,
            cor: AcaoCardCores.ver,
            dica: tr('Ver anexo'),
            tamanho: 36,
            onPressed: () => mostrarComprovanteReceipt(context, receipt),
          ),
        AcaoCard.compartilhar(
          tamanho: 36,
          onPressed: () => unawaited(_compartilharTx(e, conta)),
        ),
        AcaoCard.editar(
          tamanho: 36,
          onPressed: docId.isEmpty ? null : () => unawaited(editar()),
        ),
        AcaoCard.excluir(
          tamanho: 36,
          onPressed: docId.isEmpty ? null : () => unawaited(excluir()),
        ),
      ],
    );
  }

  Future<void> _compartilharTx(Map<String, dynamic> e, String conta) {
    final income = _txTipo(e) == 'income';
    return CompartilharItem.abrirPrevia(
      context,
      titulo: trv(income ? tr('Receita') : tr('Despesa')),
      texto: CompartilharItem.deFinanceiro(e, contaNome: conta),
      cor: income ? const Color(0xFF16A34A) : const Color(0xFFDC2626),
      icone: Icons.receipt_long_rounded,
    );
  }

  /// Confirma pagamento/recebimento: sheet premium (data, banco, comprovante).
  Future<void> _confirmarPagamentoTx(BuildContext context, String docId, VoidCallback? onRefresh) async {
    if (!widget.profile.hasActiveLicense) {
      mostrarAvisoSeLicencaInativa(context, widget.profile);
      return;
    }
    if (docId.isEmpty) return;
    final txRef = _tx.doc(docId);
    final preSnap = await txRef.get();
    if (!preSnap.exists) return;
    final preData = preSnap.data() ?? {};
    final txType = (preData['type'] ?? 'expense').toString();
    final isIncome = txType == 'income';
    final rawAid = (preData['financeAccountId'] ?? '').toString().trim();
    final financeAccounts = await FinanceAccountsService().listOnce(_userDocId);
    if (!context.mounted) return;

    final result = await showFinanceConfirmPaymentSheet(
      context: context,
      isIncome: isIncome,
      financeAccounts: financeAccounts,
      initialFinanceAccountId: rawAid.isEmpty ? null : rawAid,
      orphanAccountId: rawAid,
      canAttachReceipt: widget.profile.temAcessoPremium,
      amountPreview: (preData['amount'] as num?)?.toDouble(),
      categoryPreview: (preData['category'] ?? '').toString(),
      descriptionPreview: (preData['description'] ?? '').toString(),
    );
    if (result == null || !context.mounted) return;

    try {
      await commitFinanceConfirmPayment(
        txRef: txRef,
        uid: widget.uid,
        result: result,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(trv(isIncome ? tr('Recebimento confirmado.') : tr('Pagamento confirmado.'))),
        behavior: SnackBarBehavior.floating,
      ));
      onRefresh?.call();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(trv('Erro ao confirmar: ${e.toString().split('\n').first}')),
        backgroundColor: AppColors.error,
      ));
    }
  }

  /// Relê o financeiro do período (depois de editar/excluir) — sem cache.
  Future<Map<String, dynamic>> _recarregarFinanceiro() {
    _txPairKey = '';
    _txPairFuture = null;
    _exportFinanceKey = '';
    _exportFinanceFuture = null;
    _pdfBytesCache.clear();
    _pdfCacheTime.clear();
    final f = _loadAllReportData();
    if (mounted) setState(() => _reportDataFuture = f);
    return f;
  }

  /// EDITAR = a MESMA tela do Financeiro (`showFinanceTransactionEditDialog`,
  /// usada por `finance_screen.dart` `_editTx`): mesmo formato de dados,
  /// transferência abre a edição de transferência. `true` = salvou/excluiu.
  Future<bool> _editarTx(Map<String, dynamic> e, String type) async {
    if (!widget.profile.hasActiveLicense) {
      mostrarAvisoSeLicencaInativa(context, widget.profile);
      return false;
    }
    final docId = (e['id'] ?? '').toString();
    if (docId.isEmpty) return false;
    var mudou = false;
    final saved = await showFinanceTransactionEditDialog(
      context: context,
      uid: widget.uid,
      profile: widget.profile,
      docId: docId,
      current: e,
      type: type,
      logModulo: 'Relatórios',
      onSaved: (_, __, ___) => mudou = true,
      onDeleted: (_, __) => mudou = true,
    );
    return saved || mudou;
  }

  /// EXCLUIR com a confirmação padrão do app; transferência leva as duas
  /// pernas (igual ao Financeiro). Local primeiro (offline sincroniza depois).
  Future<bool> _excluirTx(Map<String, dynamic> e, String type) async {
    if (!widget.profile.hasActiveLicense) {
      mostrarAvisoSeLicencaInativa(context, widget.profile);
      return false;
    }
    final docId = (e['id'] ?? '').toString();
    if (docId.isEmpty) return false;
    final amount = _toDoubleDynamic(e['amount']).abs();
    final category = (e['category'] ?? '').toString().trim();
    final desc = (e['description'] ?? '').toString().trim();
    final pairId = (e['transferPairId'] ?? '').toString().trim();
    final nome = desc.isNotEmpty ? desc : (category.isEmpty ? 'Lançamento' : category);
    final ok = await confirmarExclusaoPadrao(
      context,
      titulo: trv(type == 'income' ? tr('Excluir receita?') : tr('Excluir despesa?')),
      mensagem: trv('$nome · ${CurrencyFormats.formatBRL(amount)}\n\n'
          '${pairId.isNotEmpty ? 'É uma transferência: as duas partes serão excluídas.\n\n' : ''}'
          'Esta ação não pode ser desfeita.'),
    );
    if (!ok || !mounted) return false;
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      if (pairId.isNotEmpty) {
        final pairSnap = await _tx.where('transferPairId', isEqualTo: pairId).get();
        final batch = FirebaseFirestore.instance.batch();
        var incluiuEste = false;
        for (final d in pairSnap.docs) {
          batch.delete(d.reference);
          if (d.id == docId) incluiuEste = true;
        }
        if (!incluiuEste) batch.delete(_tx.doc(docId));
        await TransactionSaveService.writeLocalFirst(
          () => batch.commit(),
          messenger: messenger,
          failureMessage: 'Não foi possível excluir no servidor',
        );
      } else {
        await TransactionSaveService.writeLocalFirst(
          () => _tx.doc(docId).delete(),
          messenger: messenger,
          failureMessage: 'Não foi possível excluir no servidor',
        );
      }
    } catch (err) {
      messenger?.showSnackBar(SnackBar(
        content: Text(trv('Erro ao excluir: ${err.toString().split('\n').first}')),
        backgroundColor: AppColors.error,
      ));
      return false;
    }
    HapticFeedback.lightImpact();
    unawaited(LogsService()
        .saveLog(
          modulo: 'Relatórios',
          acao: type == 'income' ? 'Excluiu receita' : 'Excluiu despesa',
          detalhes: '${category.isEmpty ? 'Categoria' : category} · ${CurrencyFormats.formatBRL(amount)}',
        )
        .catchError((_) {}));
    messenger?.showSnackBar(SnackBar(content: Text(tr('Lançamento excluído.'))));
    return true;
  }

  /// Item da prévia em tela cheia a partir de um lançamento.
  PreviaListaItem _previaItemTx(Map<String, dynamic> e, Map<String, String> contas) {
    final type = _txTipo(e);
    final income = type == 'income';
    final cat = _txCategoria(e, type);
    final desc = (e['description'] ?? '').toString().trim();
    final pend = _txPendente(e);
    final conta = contas[(e['financeAccountId'] ?? '').toString().trim()] ?? '';
    final docId = (e['id'] ?? '').toString();
    return PreviaListaItem(
      titulo: desc.isNotEmpty ? desc : cat,
      subtitulo: [
        if (desc.isNotEmpty) cat,
        DateTimeFormats.dateBR.format(_txData(e)),
      ].join(' · '),
      detalhe: [
        pend ? (income ? 'A receber' : 'A pagar') : (income ? 'Recebido' : 'Pago'),
        if (conta.isNotEmpty) conta,
      ].join(' · '),
      valor: CurrencyFormats.formatBRL(_toDoubleDynamic(e['amount'])),
      icone: financeCategoryVisualFor(cat, isIncome: income).icon,
      cor: income ? const Color(0xFF16A34A) : const Color(0xFFDC2626),
      filtros: {income ? 'Receitas' : 'Despesas', pend ? 'Pendentes' : 'Pagos', cat},
      textoCompartilhar: CompartilharItem.deFinanceiro(e, contaNome: conta),
      onEditar: docId.isEmpty ? null : () => _editarTx(e, type),
      onExcluir: docId.isEmpty ? null : () => _excluirTx(e, type),
    );
  }

  /// Card de resumo → prévia em TELA CHEIA (Retornar, busca, chips, grade,
  /// subir ao topo, Copiar · WhatsApp · Compartilhar · PDF). Editar/excluir
  /// lá dentro relê o período e o relatório atualiza junto.
  Future<void> _abrirPreviaLancamentos(
    Map<String, dynamic> dados, {
    required String titulo,
    required Color cor,
    required IconData icone,
    required List<Map<String, dynamic>> Function(Map<String, dynamic> d) selecionar,
    bool chipsCategoria = false,
    String? filtroInicial,
  }) async {
    List<PreviaListaItem> montar(Map<String, dynamic> d) {
      final contas = (d['accountLabels'] as Map<String, String>?) ??
          const <String, String>{};
      return [for (final e in selecionar(d)) _previaItemTx(e, contas)];
    }

    final lista = selecionar(dados);
    final filtros = <String>[
      if (lista.any((e) => _txTipo(e) == 'income')) 'Receitas',
      if (lista.any((e) => _txTipo(e) == 'expense')) 'Despesas',
      if (lista.any(_txPendente)) 'Pendentes',
      if (lista.any((e) => !_txPendente(e))) 'Pagos',
    ];
    if (chipsCategoria) {
      final soma = <String, double>{};
      for (final e in lista) {
        final c = _txCategoria(e, _txTipo(e));
        soma[c] = (soma[c] ?? 0) + _toDoubleDynamic(e['amount']).abs();
      }
      final cats = soma.keys.toList()..sort((a, b) => soma[b]!.compareTo(soma[a]!));
      filtros.addAll(cats.where((c) => !filtros.contains(c)));
    }
    final periodo =
        '${DateTimeFormats.dateBR.format(_dateStart)} a ${DateTimeFormats.dateBR.format(_dateEnd)}';
    await PreviaListaTelaCheia.abrir(
      context,
      titulo: titulo,
      subtitulo: periodo,
      icone: icone,
      cor: cor,
      itens: montar(dados),
      filtros: filtros,
      filtroInicial: filtroInicial,
      vazio: 'Nenhum lançamento no período.',
      cabecalhoCompartilhar: '📊 *$titulo* · $periodo',
      recarregar: () async => montar(await _recarregarFinanceiro()),
      onPdf: _exportarOuImprimir,
    );
  }

  // ── Compromissos: editar (tela da Agenda), excluir (Lixeira), prévias ──

  static bool _compromissoPassou(Map<String, dynamic> e) {
    final d = CompromissoReminderService.dateFromDoc(e);
    if (d == null) return false;
    final agora = DateTime.now();
    return DateTime(d.year, d.month, d.day)
        .isBefore(DateTime(agora.year, agora.month, agora.day));
  }

  static Color _compromissoCor(Map<String, dynamic> e) =>
      serieExclusaoCorDoHex((e['colorHex'] ?? e['color'])?.toString()) ??
      AppColors.primary;

  static String? _compromissoEmoji(Map<String, dynamic> e) {
    final title = (e['title'] ?? '').toString().trim();
    return CommitmentSymbol.fromData(e)?.emoji ?? suggestCommitmentEmoji(title);
  }

  Future<List<Map<String, dynamic>>> _recarregarCompromissos() {
    _compromissosKey = '';
    _compromissosFuture = null;
    _pdfBytesCache.clear();
    _pdfCacheTime.clear();
    final f = _getCompromissosCached();
    if (mounted) setState(() {});
    return f;
  }

  /// EDITAR = a MESMA tela da Agenda (CompromissoFormPage + persistCompromissoEdit).
  Future<bool> _editarCompromisso(Map<String, dynamic> e) async {
    if (!widget.profile.hasActiveLicense) {
      mostrarAvisoSeLicencaInativa(context, widget.profile);
      return false;
    }
    final doc = _compromissoDocs[(e['id'] ?? '').toString()];
    if (doc == null) return false;
    final result = await Navigator.of(context).push<CompromissoFormResult?>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => CompromissoFormPage(
          profile: widget.profile,
          hasActiveLicense: widget.profile.hasActiveLicense,
          existingDoc: doc,
        ),
      ),
    );
    if (result == null || !mounted) return false;
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final msg = await AgendaReminderEditService.persistCompromissoEdit(
        doc: doc,
        result: result,
        userDocId: _userDocId,
      );
      messenger?.showSnackBar(SnackBar(content: Text(trv(msg))));
      return true;
    } catch (err) {
      messenger?.showSnackBar(SnackBar(
        content: Text(trv('Erro ao atualizar: ${err.toString().split('\n').first}')),
        backgroundColor: AppColors.error,
      ));
      return false;
    }
  }

  /// EXCLUIR com a prévia moderna da Agenda; a cópia vai para a Lixeira (30 dias).
  Future<bool> _excluirCompromisso(Map<String, dynamic> e) async {
    if (!widget.profile.hasActiveLicense) {
      mostrarAvisoSeLicencaInativa(context, widget.profile);
      return false;
    }
    final id = (e['id'] ?? '').toString();
    if (id.isEmpty) return false;
    final dados = Map<String, dynamic>.from(e)..remove('id');
    return deleteAgendaReminder(
      context: context,
      userDocId: _userDocId,
      reminderDocId: id,
      isAudiencia: false,
      reminderData: dados,
    );
  }

  PreviaListaItem _previaItemCompromisso(Map<String, dynamic> e) {
    final d = CompromissoReminderService.dateFromDoc(e);
    final title = (e['title'] ?? '').toString().trim();
    return PreviaListaItem(
      titulo: title.isEmpty ? 'Compromisso' : title,
      subtitulo: [
        if (d != null) _rotuloDia(d),
        _compromissoHorario(e),
      ].join(' · '),
      detalhe: _compromissoDetalhe(e),
      emoji: _compromissoEmoji(e),
      icone: Icons.event_available_rounded,
      cor: _compromissoCor(e),
      filtros: {_compromissoPassou(e) ? 'Já passaram' : 'Próximos'},
      textoCompartilhar: compromissoShareText(e),
      onEditar: () => _editarCompromisso(e),
      onExcluir: () => _excluirCompromisso(e),
    );
  }

  Future<void> _abrirPreviaCompromissos(
    List<Map<String, dynamic>> items, {
    required String titulo,
    required Color cor,
    required IconData icone,
    String? filtroInicial,
  }) {
    final periodo =
        '${DateTimeFormats.dateBR.format(_dateStart)} a ${DateTimeFormats.dateBR.format(_dateEnd)}';
    List<PreviaListaItem> montar(List<Map<String, dynamic>> l) =>
        [for (final e in l) _previaItemCompromisso(e)];
    return PreviaListaTelaCheia.abrir(
      context,
      titulo: titulo,
      subtitulo: periodo,
      icone: icone,
      cor: cor,
      itens: montar(items),
      filtros: const ['Próximos', 'Já passaram'],
      filtroInicial: filtroInicial,
      vazio: 'Nenhum compromisso na Agenda neste período.',
      cabecalhoCompartilhar: '📅 *$titulo* · $periodo',
      recarregar: () async => montar(await _recarregarCompromissos()),
      onPdf: _exportarOuImprimir,
    );
  }

  Widget _compromissoCard(Map<String, dynamic> e) {
    final title = (e['title'] ?? '').toString().trim();
    final passou = _compromissoPassou(e);
    Future<void> editar() async {
      if (await _editarCompromisso(e)) unawaited(_recarregarCompromissos());
    }

    Future<void> excluir() async {
      if (await _excluirCompromisso(e)) unawaited(_recarregarCompromissos());
    }

    return ReportItemCard(
      titulo: trv(title.isEmpty ? 'Compromisso' : title),
      subtitulo: _compromissoHorario(e),
      detalhe: _compromissoDetalhe(e),
      emoji: _compromissoEmoji(e),
      icone: Icons.event_available_rounded,
      cor: _compromissoCor(e),
      status: passou ? 'Já passou' : 'Próximo',
      corStatus: passou ? const Color(0xFF64748B) : const Color(0xFF2563EB),
      onTap: () => unawaited(editar()),
      acoes: [
        AcaoCard.compartilhar(
          tamanho: 36,
          onPressed: () => unawaited(CompartilharItem.abrirPrevia(
            context,
            titulo: trv(title.isEmpty ? 'Compromisso' : title),
            texto: trv(compromissoShareText(e)),
            cor: _compromissoCor(e),
            icone: Icons.event_available_rounded,
          )),
        ),
        AcaoCard.editar(tamanho: 36, onPressed: () => unawaited(editar())),
        AcaoCard.excluir(tamanho: 36, onPressed: () => unawaited(excluir())),
      ],
    );
  }

  /// Tile de um plantão no detalhamento do Relatório Banco de Horas: data, label, Nº escala, Observação (abaixo), valor, Editar e Remover (com confirmação).
  Widget _buildBancoHorasPlantaoTile(Map<String, dynamic> e, {VoidCallback? onRefresh}) {
    final dt = e['date'];
    final date = dt is DateTime ? dt : (dt is Timestamp ? dt.toDate() : DateTime.now());
    final hoje = DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);
    final dataPlantao = DateTime(date.year, date.month, date.day);
    final jaT = e['jaTirado'] == true;
    final statusTxt =
        dataPlantao.isAfter(hoje) ? 'A confirmar' : (jaT ? 'Já tirado' : 'A tirar');
    final scaleId = (e['scaleId'] ?? '').toString();
    final scaleNumber = (e['scaleNumber'] ?? '').toString().trim();
    final notesStr = (e['notes'] ?? '').toString().trim();
    final isComp = e['isCompromisso'] == true;
    final temFin = e['temFinanceiro'] == true;
    final bar = isComp ? AppColors.accent : (temFin ? AppColors.primary : const Color(0xFF7C3AED));
    final outline =
        _reportDark ? _cs.outline.withValues(alpha: 0.32) : AppColors.deepBlueDark.withValues(alpha: 0.06);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: _reportSurface,
        borderRadius: BorderRadius.circular(_radiusCard),
        border: Border(
          left: BorderSide(width: 4, color: bar),
          top: BorderSide(color: outline),
          right: BorderSide(color: outline),
          bottom: BorderSide(color: outline),
        ),
        boxShadow: _cardShadow,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(_radiusCard),
        child: LayoutBuilder(
          builder: (context, c) {
                    final stack = c.maxWidth < kReportTileStackBreakpoint;
                    final details = Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            if (isComp) _tagPlantaoChip('Compromisso', AppColors.accent),
                            if (!isComp && !temFin) _tagPlantaoChip('Sem fin. painel', const Color(0xFF7C3AED)),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          DateTimeFormats.dateBR.format(date),
                          style: TextStyle(
                              fontWeight: FontWeight.w800, fontSize: 12, color: _reportOnSurface),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          trv((e['label'] ?? '').toString()),
                          style: TextStyle(
                              color: _reportOnSurfaceVar, fontSize: 14, fontWeight: FontWeight.w700),
                        ),
                        Text(
                          trv('Nº escala: ${scaleNumber.isEmpty ? '-' : scaleNumber}'),
                          style: TextStyle(fontSize: 11, color: _reportOnSurfaceVar, fontWeight: FontWeight.w600),
                        ),
                        Text(
                          RelatorioService.formatHorasLinhaPdf(
                            _toDoubleDynamic(e['hoursDay']),
                            _toDoubleDynamic(e['hoursNight']),
                          ),
                          style: TextStyle(fontSize: 11, color: _reportOnSurfaceVar, fontWeight: FontWeight.w700),
                        ),
                        Text(
                          tr('Status: {0}', [statusTxt]),
                          style: TextStyle(
                            fontSize: 11,
                            color: statusTxt == 'A confirmar'
                                ? Colors.orange.shade800
                                : (jaT ? Colors.green.shade800 : Colors.blue.shade800),
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          trv('Obs.: ${notesStr.isEmpty ? '-' : notesStr}'),
                          style: TextStyle(fontSize: 11, color: _reportOnSurfaceVar),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    );
                    final valorTxt = Text(
                      CurrencyFormats.formatBRL(_toDoubleDynamic(e['valor'])),
                      style: const TextStyle(
                          fontWeight: FontWeight.w900, color: AppColors.primary, fontSize: 15),
                    );
                    final editBtn = FilledButton.tonal(
                      onPressed: () => _editarPlantaoRelatorio(context, e, onRefresh),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(40, 40),
                        padding: EdgeInsets.zero,
                        backgroundColor: AppColors.primary.withValues(alpha: 0.12),
                        foregroundColor: AppColors.primary,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      child: const Icon(Icons.edit_outlined, size: 20),
                    );
                    final delBtn = FilledButton.tonal(
                      onPressed: () => _confirmarRemoverPlantaoRelatorio(context, e, onRefresh),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(40, 40),
                        padding: EdgeInsets.zero,
                        backgroundColor: AppColors.error.withValues(alpha: 0.12),
                        foregroundColor: AppColors.error,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      child: const Icon(Icons.delete_outline_rounded, size: 20),
                    );
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                      child: stack
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                details,
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    Expanded(child: valorTxt),
                                    if (scaleId.isNotEmpty) ...[editBtn, const SizedBox(width: 8), delBtn],
                                  ],
                                ),
                              ],
                            )
                          : Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(child: details),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    valorTxt,
                                    if (scaleId.isNotEmpty) ...[
                                      const SizedBox(height: 8),
                                      editBtn,
                                      const SizedBox(height: 6),
                                      delBtn,
                                    ],
                                  ],
                                ),
                              ],
                            ),
                    );
          },
        ),
      ),
    );
  }

  Widget _tagPlantaoChip(String label, Color c) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: c.withValues(alpha: 0.35)),
      ),
      child: Text(
        trv(label),
        style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: c),
      ),
    );
  }

  Future<void> _editarPlantaoRelatorio(BuildContext context, Map<String, dynamic> e, VoidCallback? onRefresh) async {
    if (!widget.profile.hasActiveLicense) {
      mostrarAvisoSeLicencaInativa(context, widget.profile);
      return;
    }
    final scaleId = (e['scaleId'] ?? '').toString();
    if (scaleId.isEmpty) return;
    final scaleNumberCtrl = TextEditingController(text: (e['scaleNumber'] ?? '').toString());
    final observacoesCtrl = TextEditingController(text: (e['notes'] ?? '').toString());
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Editar plantão')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FastTextField(
                controller: scaleNumberCtrl,
                decoration: InputDecoration(
                  labelText: tr('Número da escala'),
                  hintText: tr('EX.: 123'),
                  border: OutlineInputBorder(),
                ),
                textCapitalization: TextCapitalization.none,
              ),
              const SizedBox(height: 16),
              FastTextField(
                controller: observacoesCtrl,
                decoration: InputDecoration(
                  labelText: tr('Observações (máx. 20 caracteres)'),
                  hintText: tr('Aceita acentos e caracteres especiais'),
                  border: OutlineInputBorder(),
                  counterText: '',
                ),
                maxLines: 2,
                maxLength: 20,
                maxLengthEnforcement: MaxLengthEnforcement.enforced,
                textCapitalization: TextCapitalization.sentences,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Cancelar'))),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('Salvar')),
          ),
        ],
      ),
    );
    if (saved != true || !context.mounted) return;
    try {
      final notesRaw = observacoesCtrl.text.trim();
      final notes = normalizeScaleNotesForSave(notesRaw);
      await _scales.doc(scaleId).update({
        'scaleNumber': scaleNumberCtrl.text.trim(),
        'notes': notes.isEmpty ? FieldValue.delete() : notes,
      });
      if (context.mounted) {
        HapticFeedback.lightImpact();
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Plantão atualizado.'))));
        onRefresh?.call();
      }
    } catch (err) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(trv('Erro ao atualizar: ${err.toString().split('\n').first}')), backgroundColor: AppColors.error),
        );
      }
    }
  }

  Future<void> _confirmarRemoverPlantaoRelatorio(BuildContext context, Map<String, dynamic> e, VoidCallback? onRefresh) async {
    if (!widget.profile.hasActiveLicense) {
      mostrarAvisoSeLicencaInativa(context, widget.profile);
      return;
    }
    final scaleId = (e['scaleId'] ?? '').toString();
    if (scaleId.isEmpty) return;
    final label = (e['label'] ?? 'Plantão').toString();
    final dt = e['date'];
    final date = dt is DateTime ? dt : (dt is Timestamp ? dt.toDate() : DateTime.now());
    final dateStr = DateTimeFormats.dateBR.format(date);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Remover plantão?')),
        content: Text(
          tr('O plantão "{0}" do dia {1} será excluído da escala. Esta ação não pode ser desfeita.\n\nDeseja continuar?', [label, dateStr]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Cancelar'))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('Remover')),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    try {
      final snap = await _scales.doc(scaleId).get();
      if (snap.exists) {
        final entry = ScaleEntry.fromDoc(snap);
        await ExpressCompromissoAgendaSync.deleteScaleWithAgendaSync(
          userDocId: _userDocId,
          entry: entry,
        );
      } else if (ExpressCompromissoAgendaSync.reminderIdFromScaleDocId(scaleId) !=
          null) {
        await ExpressCompromissoAgendaSync.deleteLinkedFromScaleDoc(
          userDocId: _userDocId,
          scaleDocId: scaleId,
        );
      } else {
        await _scales.doc(scaleId).delete();
      }
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Plantão removido.'))));
        onRefresh?.call();
      }
    } catch (err) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(trv('Erro ao remover: ${err.toString().split('\n').first}')), backgroundColor: AppColors.error),
        );
      }
    }
  }

  Widget _horasResumoCard(Map<String, dynamic> data) {
    final totalHorasDiurnas = _toDoubleDynamic(data['totalHorasDiurnas']);
    final totalHorasNoturnas = _toDoubleDynamic(data['totalHorasNoturnas']);
    final totalValor = _toDoubleDynamic(data['totalValor']);
    Widget blocoHoras(String label, String valor, Color corValor) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(trv(label),
              style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: _reportOnSurfaceVar),
              softWrap: true),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              trv(valor),
              maxLines: 1,
              style: TextStyle(
                  fontSize: 18, fontWeight: FontWeight.w900, color: corValor),
            ),
          ),
        ],
      );
    }

    Widget blocoValorTotal() {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr('Valor total'),
              style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: _reportOnSurfaceVar),
              softWrap: true),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              CurrencyFormats.formatBRLTight(totalValor),
              maxLines: 1,
              style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  color: AppColors.success),
            ),
          ),
        ],
      );
    }

    return Container(
      padding: const EdgeInsets.all(_paddingCard),
      decoration: BoxDecoration(
        color: _reportSurface,
        borderRadius: BorderRadius.circular(_radiusCard),
        boxShadow: _cardShadow,
        border: Border.all(
          color: _reportDark ? _cs.outline.withValues(alpha: 0.32) : AppColors.primary.withValues(alpha: 0.2),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr('Resumo do período'),
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: _reportOnSurfaceVar),
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, c) {
              final scale =
                  MediaQuery.textScalerOf(context).scale(14) / 14.0;
              final stack = c.maxWidth < kReportGridBreakpointCompact || scale > 1.12;
              if (stack) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    blocoHoras('Total horas diurnas',
                        '${totalHorasDiurnas.toStringAsFixed(1)} h',
                        AppColors.primary),
                    const SizedBox(height: 14),
                    blocoHoras(
                        'Total horas noturnas',
                        '${totalHorasNoturnas.toStringAsFixed(1)} h',
                        Colors.indigo.shade700),
                    const SizedBox(height: 14),
                    blocoValorTotal(),
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: blocoHoras(
                        'Total horas diurnas',
                        '${totalHorasDiurnas.toStringAsFixed(1)} h',
                        AppColors.primary),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: blocoHoras(
                        'Total horas noturnas',
                        '${totalHorasNoturnas.toStringAsFixed(1)} h',
                        Colors.indigo.shade700),
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: blocoValorTotal()),
                ],
              );
            },
          ),
          const Divider(height: 22),
          Text(
            tr('Indicadores complementares'),
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: _reportOnSurfaceVar,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            tr('Hora extra: horas em plantões marcados como «pago». Compromissos não usam financeiro no painel.'),
            style: TextStyle(fontSize: 11, color: _reportOnSurfaceVar, height: 1.3),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _metricChipReport(
                'Pago / hora extra',
                '${_fmtHorasUi(_toDoubleDynamic(data['horasPlantaoMarcadoPago']))} h',
                AppColors.logoOrange,
              ),
              _metricChipReport(
                'Compromissos',
                '${_toIntDynamic(data['qtdCompromissos'])} · ${_fmtHorasUi(_toDoubleDynamic(data['horasCompromissos']))} h',
                AppColors.accent,
              ),
              _metricChipReport(
                'Profissional sem fin. painel',
                '${_fmtHorasUi(_toDoubleDynamic(data['horasProfissionalSemFinanceiro']))} h',
                const Color(0xFF7C3AED),
              ),
            ],
          ),
          if (data['resumoBancoPdf'] is Map<String, dynamic>) ...[
            const Divider(height: 28),
            Text(
              tr('Resumo alinhado ao PDF (realizadas / pendentes)'),
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: AppColors.primary),
            ),
            const SizedBox(height: 10),
            ..._linhasResumoBancoPdfUi(data['resumoBancoPdf'] as Map<String, dynamic>),
          ],
          if (data['categoriasBanco'] is List && (data['categoriasBanco'] as List).isNotEmpty) ...[
            const Divider(height: 28),
            Text(
              tr('Por categoria (escalas / compromissos e vínculos)'),
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: AppColors.primary),
            ),
            const SizedBox(height: 10),
            ..._linhasCategoriasBancoHorasUi(
              (data['categoriasBanco'] as List).cast<ResumoBancoHorasCategoriaPdf>(),
            ),
          ],
        ],
      ),
    );
  }

  String _fmtHorasUi(double v) => v.toStringAsFixed(1).replaceAll('.', ',');

  Widget _metricChipReport(String title, String value, Color accent) {
    return Container(
      constraints: const BoxConstraints(minWidth: 148),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent.withValues(alpha: 0.42)),
        color: accent.withValues(alpha: 0.08),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            trv(title),
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w800,
              color: accent,
              height: 1.15,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            trv(value),
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w900,
              color: _reportOnSurface,
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _linhasCategoriasBancoHorasUi(List<ResumoBancoHorasCategoriaPdf> cats) {
    return cats.map((c) {
      final qTot = c.qtdJaTirado + c.qtdATirar;
      final hTot = c.horasJaTirado + c.horasATirar;
      final vJa = c.mostrarColunaValor ? CurrencyFormats.formatBRL(c.valorJaRecebido) : '-';
      final vP = c.mostrarColunaValor ? CurrencyFormats.formatBRL(c.valorATirar) : '-';
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              trv(c.titulo),
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12, color: AppColors.primary),
            ),
            const SizedBox(height: 4),
            Text(
              tr('Quantidade: {0} já tirados · {1} a tirar (total {2})', [c.qtdJaTirado, c.qtdATirar, qTot]),
              style: TextStyle(fontSize: 11, color: _reportOnSurfaceVar, height: 1.3),
            ),
            Text(
              tr('Horas: {0} h já · {1} h a tirar (total {2} h)', [_fmtHorasUi(c.horasJaTirado), _fmtHorasUi(c.horasATirar), _fmtHorasUi(hTot)]),
              style: TextStyle(fontSize: 11, color: _reportOnSurfaceVar, height: 1.3),
            ),
            Text(
              tr('Valores: {0} recebidos · {1} a receber', [vJa, vP]),
              style: TextStyle(fontSize: 11, color: _reportOnSurfaceVar, height: 1.3),
            ),
          ],
        ),
      );
    }).toList();
  }

  /// Mesmas métricas do bloco [ResumoBancoHorasPdf] no topo do PDF de banco de horas.
  List<Widget> _linhasResumoBancoPdfUi(Map<String, dynamic> m) {
    String h(String key) => _toDoubleDynamic(m[key]).toStringAsFixed(1);
    String fmt(num v) => CurrencyFormats.formatBRL(v);
    Widget linha(String esq, String dir) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                trv(esq),
                style: TextStyle(fontSize: 11, color: _reportOnSurfaceVar, height: 1.25),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              trv(dir),
              textAlign: TextAlign.right,
              style: const TextStyle(
                  fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.primary),
            ),
          ],
        ),
      );
    }

    final vRec = _toDoubleDynamic(m['valorJaRecebido']);
    final vPend = _toDoubleDynamic(m['valorAReceber']);
    return [
      linha('Horas diurnas (total)', '${h('horasDiurnasTotal')} h'),
      linha('Horas noturnas (total)', '${h('horasNoturnasTotal')} h'),
      linha('Diurnas realizadas / pendentes', '${h('horasDiurnasRealizadas')} h / ${h('horasDiurnasPendentes')} h'),
      linha('Noturnas realizadas / pendentes', '${h('horasNoturnasRealizadas')} h / ${h('horasNoturnasPendentes')} h'),
      linha('Valores já recebidos', fmt(vRec)),
      linha('Valores a receber', fmt(vPend)),
      linha('Total valores no período', fmt(vRec + vPend)),
      linha('Horas «pago» / hora extra', '${h('horasPlantaoMarcadoPago')} h'),
      linha('Compromissos (quantidade)', '${m['qtdCompromissos'] ?? 0}'),
      linha('Horas em compromissos', '${h('horasCompromissos')} h'),
      linha('Horas sem financeiro no painel', '${h('horasProfissionalSemFinanceiro')} h'),
    ];
  }

  Widget _emptyCard(String message) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: _reportSurface,
        borderRadius: BorderRadius.circular(_radiusCard),
        boxShadow: _cardShadow,
        border: _reportDark ? Border.all(color: _cs.outline.withValues(alpha: 0.28)) : null,
      ),
      child: Center(
        child: Text(trv(message), style: TextStyle(color: _reportOnSurfaceVar, fontSize: 14)),
      ),
    );
  }

  Map<String, double> _groupByPeriod(List<Map<String, dynamic>> items, DateTime Function(Map<String, dynamic>) getDate) {
    final map = <String, double>{};
    for (final e in items) {
      final d = getDate(e);
      final key = _periodKey(d);
      final amount = (e['amount'] ?? 0) as num;
      map[key] = (map[key] ?? 0) + amount.toDouble();
    }
    return map;
  }

  /// Agrupa por dia no período selecionado (apenas data inicial e final).
  String _periodKey(DateTime d) => DateTimeFormats.dateBR.format(d);

  /// Filtra lista de transações por status: todos | pagos/recebidos (paid) | pendentes.
  static List<Map<String, dynamic>> _filterByStatus(List<Map<String, dynamic>> list, String filter) {
    if (filter == 'todos') return list;
    final onlyPaid = (filter == 'pagos' || filter == 'recebidos');
    return list.where((e) {
      final isPaid = (e['status'] ?? 'paid').toString() == 'paid';
      return onlyPaid ? isPaid : !isPaid;
    }).toList();
  }

  /// Retorna (início real, fim real) do plantão em DateTime.
  (DateTime, DateTime) _actualStartEnd(ScaleEntry e) {
    final partsStart = e.start.split(':');
    final partsEnd = e.end.split(':');
    final sh = int.tryParse(partsStart.first) ?? 0;
    final sm = partsStart.length > 1 ? (int.tryParse(partsStart[1]) ?? 0) : 0;
    final eh = int.tryParse(partsEnd.first) ?? 0;
    final em = partsEnd.length > 1 ? (int.tryParse(partsEnd[1]) ?? 0) : 0;
    final actualStart = DateTime(e.date.year, e.date.month, e.date.day, sh, sm, 0);
    final actualEnd = (eh * 60 + em) <= (sh * 60 + sm)
        ? DateTime(e.date.year, e.date.month, e.date.day + 1, eh, em, 0)
        : DateTime(e.date.year, e.date.month, e.date.day, eh, em, 0);
    return (actualStart, actualEnd);
  }

  static String _employerTypeForEntry(ScaleEntry e, List<ShiftLocation> locations) {
    if (e.employerType != null && e.employerType!.isNotEmpty) return e.employerType!;
    final labelBase = (e.label ?? '').trim().toUpperCase();
    final abbr = (e.abbreviation ?? '').trim().toUpperCase();
    if (labelBase.isEmpty && abbr.isEmpty) return 'private';
    for (final loc in locations) {
      final nameBase = ShiftLocation.baseNameFromFull(loc.name).toUpperCase();
      final locAbbr = loc.abbreviation.trim().toUpperCase();
      if (nameBase.isNotEmpty && (labelBase.contains(nameBase) || nameBase.contains(labelBase))) return loc.employerType.name;
      if (locAbbr.isNotEmpty && (abbr == locAbbr || labelBase.contains(locAbbr))) return loc.employerType.name;
    }
    return 'private';
  }

  /// Limite de segurança por leitura; períodos longos usam paginação (não mais 1000 docs = ano/mês cortado).
  static const int _maxHorasItems = 1000;
  static const int _kBancoHorasQueryBatch = 500;
  static const int _kBancoHorasMaxDocs = 15000;

  Future<Map<String, dynamic>> _loadHorasValores() async {
    try {
      final start = DateTime(_dateStart.year, _dateStart.month, _dateStart.day);
      final end = DateTime(_dateEnd.year, _dateEnd.month, _dateEnd.day, 23, 59, 59);
      final diaAnterior = start.subtract(const Duration(days: 1));
      List<QueryDocumentSnapshot<Map<String, dynamic>>> scaleDocs;
      try {
        scaleDocs = [];
        QueryDocumentSnapshot<Map<String, dynamic>>? cursor;
        while (scaleDocs.length < _kBancoHorasMaxDocs) {
          var q = _scales
              .where('date', isGreaterThanOrEqualTo: Timestamp.fromDate(diaAnterior))
              .where('date', isLessThanOrEqualTo: Timestamp.fromDate(end))
              .orderBy('date');
          if (cursor != null) {
            q = q.startAfterDocument(cursor);
          }
          final batch = await firestoreQueryGetReliable(q.limit(_kBancoHorasQueryBatch));
          if (batch.docs.isEmpty) break;
          scaleDocs.addAll(batch.docs);
          cursor = batch.docs.last;
          if (batch.docs.length < _kBancoHorasQueryBatch) break;
        }
      } catch (_) {
        // Fallback definitivo: busca local e filtra por período (evita quebrar por índice/tipo legado).
        final fallbackSnap = await firestoreQueryGetReliable(_scales.limit(_maxHorasItems * 3));
        scaleDocs = fallbackSnap.docs.where((d) {
          final dt = _extractScaleDateDynamic(d.data()['date']);
          if (dt == null) return true; // deixa parse tentar (legado), sem derrubar
          return !dt.isBefore(diaAnterior) && !dt.isAfter(end);
        }).take(_kBancoHorasMaxDocs).toList();
      }
      final asyncDeps = await Future.wait<dynamic>([
        firestoreQueryGetReliable(
          FirebaseFirestore.instance.collection('users').doc(_userDocId).collection('locations'),
        ),
        ScaleRatesService().getRates(uid: _userDocId),
      ]);
      final locationsSnap = asyncDeps[0] as QuerySnapshot<Map<String, dynamic>>;
      final locations = locationsSnap.docs
          .map((d) => ShiftLocation.fromMap(d.id, d.data()))
          .where((l) => l.name.isNotEmpty || l.abbreviation.isNotEmpty)
          .toList();
      final rates = asyncDeps[1] as ScaleRates;
      final items = <Map<String, dynamic>>[];
      double totalHoras = 0, totalValor = 0, totalHorasDiurnas = 0, totalHorasNoturnas = 0;
      final byPeriod = <String, Map<String, double>>{};
      final hojeRef =
          DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);

      for (final doc in scaleDocs) {
        final docSnap = doc as DocumentSnapshot<Map<String, dynamic>>;
        // Espelhos da Agenda não entram no Banco de Horas — eles têm
        // relatório próprio em "Compromissos e Audiências" (Agenda).
        // Sem este filtro, audiências/compromissos da Agenda apareceriam
        // duplicados aqui e no relatório da Agenda.
        final sd = docSnap.data() ?? const {};
        if (sd['isAgendaMirror'] == true) continue;
        if (sd['isProdutividadeFolgaMirror'] == true) continue;
        ScaleEntry e;
        try {
          e = ScaleEntry.fromDoc(docSnap);
        } catch (_) {
          // Evita quebrar o relatório inteiro por um registro legado mal tipado.
          continue;
        }
        final employerType = _employerTypeForEntry(e, locations);
        if (_filtroVinculoBancoHoras != 'todos' && employerType != _filtroVinculoBancoHoras) continue;
        final (actualStart, actualEnd) = _actualStartEnd(e);
        double h;
        double v;
        double hDay = 0, hNight = 0;
        DateTime displayDate = e.date;
        if (actualStart.isBefore(start)) {
          if (actualEnd.isBefore(start) || actualEnd.isAtSameMomentAs(start)) continue;
          final clampEnd = actualEnd.isAfter(end) ? end : actualEnd;
          final res = await ScaleRatesService().computeShiftForUid(
            uid: _userDocId,
            start: start,
            end: clampEnd,
            entryDate: e.date,
          );
          hDay = (res['hoursDay'] ?? 0).toDouble();
          hNight = (res['hoursNight'] ?? 0).toDouble();
          h = hDay + hNight;
          v = res['total'] ?? 0;
          displayDate = start;
        } else if (actualEnd.isAfter(end)) {
          final res = await ScaleRatesService().computeShiftForUid(
            uid: _userDocId,
            start: actualStart,
            end: end,
            entryDate: e.date,
          );
          hDay = (res['hoursDay'] ?? 0).toDouble();
          hNight = (res['hoursNight'] ?? 0).toDouble();
          h = hDay + hNight;
          v = res['total'] ?? 0;
        } else {
          hDay = e.hoursDay;
          hNight = e.hoursNight;
          h = hDay + hNight;
          v = e.totalValue;
        }
        final jaTirado = e.effectiveJaTiradoParaExibicaoComLocais(hojeRef, locations);
        if (_filtroJaTiradoBancoHoras == 'ja_tirados' && !jaTirado) continue;
        if (_filtroJaTiradoBancoHoras == 'a_tirar' && jaTirado) continue;
        totalHoras += h;
        totalValor += v;
        totalHorasDiurnas += hDay;
        totalHorasNoturnas += hNight;
        final key = _periodKey(displayDate);
        byPeriod[key] ??= {'horas': 0, 'valor': 0};
        byPeriod[key]!['horas'] = (byPeriod[key]!['horas'] ?? 0) + h;
        byPeriod[key]!['valor'] = (byPeriod[key]!['valor'] ?? 0) + v;
        final label = (e.label ?? '').toString().trim().isEmpty ? 'Plantão' : (e.label ?? 'Plantão');
        items.add({
          'scaleId': docSnap.id,
          'label': label,
          'date': displayDate,
          'horas': h,
          'valor': v,
          'scaleNumber': e.scaleNumber ?? '',
          'notes': e.notes ?? '',
          'isCompromisso': e.isCompromisso,
          'employerType': employerType,
          'hoursDay': hDay,
          'hoursNight': hNight,
          'paid': e.paid,
          'jaTirado': jaTirado,
          'temFinanceiro': e.temFinanceiroPainelComLocais(locations),
        });
      }

      // Relatório Banco de Horas usa apenas escalas (plantões lançados em Escalas ou pelo atalho com pré-cadastro).
      // Não incluir calculator_entries para que todas as linhas mostrem o nome do plantão (pré-cadastro), igual às escalas.
      double horasPlantaoMarcadoPago = 0;
      int qtdCompromissos = 0;
      double horasCompromissos = 0;
      double horasProfissionalSemFinanceiro = 0;
      for (final it in items) {
        final h = _toDoubleDynamic(it['horas']);
        final isC = it['isCompromisso'] == true;
        final temFin = it['temFinanceiro'] == true;
        final paid = it['paid'] == true;
        if (isC) {
          qtdCompromissos++;
          horasCompromissos += h;
        } else {
          if (paid) horasPlantaoMarcadoPago += h;
          if (!temFin) horasProfissionalSemFinanceiro += h;
        }
      }
      items.sort((a, b) {
        final da = a['date'];
        final db = b['date'];
        final ad = da is DateTime ? da : (da is Timestamp ? da.toDate() : DateTime(2000));
        final bd = db is DateTime ? db : (db is Timestamp ? db.toDate() : DateTime(2000));
        return ad.compareTo(bd);
      });
      double rHdT = 0,
          rHnT = 0,
          rHdR = 0,
          rHnR = 0,
          rHdP = 0,
          rHnP = 0,
          rVrec = 0,
          rVpend = 0;
      for (final it in items) {
        final hDay = _toDoubleDynamic(it['hoursDay']);
        final hNight = _toDoubleDynamic(it['hoursNight']);
        rHdT += hDay;
        rHnT += hNight;
        if (it['jaTirado'] == true) {
          rHdR += hDay;
          rHnR += hNight;
        } else {
          rHdP += hDay;
          rHnP += hNight;
        }
        final valor = _toDoubleDynamic(it['valor']);
        if (it['isCompromisso'] != true && valor > 0) {
          if (it['jaTirado'] == true) {
            rVrec += valor;
          } else {
            rVpend += valor;
          }
        }
      }
      final linhasCat = items
          .map((it) => <String, dynamic>{
                'isCompromisso': it['isCompromisso'] == true,
                'temFinanceiro': it['temFinanceiro'] == true,
                'employerType': (it['employerType'] ?? 'private').toString(),
                'jaTirado': it['jaTirado'] == true,
                'hoursDay': _toDoubleDynamic(it['hoursDay']),
                'hoursNight': _toDoubleDynamic(it['hoursNight']),
                'valor': _toDoubleDynamic(it['valor']),
                'paid': it['paid'] == true,
              })
          .toList();
      final categoriasBanco = RelatorioService.buildCategoriasResumoBancoHoras(linhasCat);

      final truncated = scaleDocs.length >= _kBancoHorasMaxDocs;
      return {
        'totalHoras': totalHoras,
        'totalValor': totalValor,
        'totalHorasDiurnas': totalHorasDiurnas,
        'totalHorasNoturnas': totalHorasNoturnas,
        'items': items,
        'byPeriod': byPeriod,
        'truncated': truncated,
        'categoriasBanco': categoriasBanco,
        'horasPlantaoMarcadoPago': horasPlantaoMarcadoPago,
        'qtdCompromissos': qtdCompromissos,
        'horasCompromissos': horasCompromissos,
        'horasProfissionalSemFinanceiro': horasProfissionalSemFinanceiro,
        'resumoBancoPdf': {
          'horasDiurnasTotal': rHdT,
          'horasNoturnasTotal': rHnT,
          'horasDiurnasRealizadas': rHdR,
          'horasNoturnasRealizadas': rHnR,
          'horasDiurnasPendentes': rHdP,
          'horasNoturnasPendentes': rHnP,
          'valorJaRecebido': rVrec,
          'valorAReceber': rVpend,
          'horasPlantaoMarcadoPago': horasPlantaoMarcadoPago,
          'qtdCompromissos': qtdCompromissos,
          'horasCompromissos': horasCompromissos,
          'horasProfissionalSemFinanceiro': horasProfissionalSemFinanceiro,
        },
      };
    } catch (_) {
      // Blindagem final: nunca derrubar a tela de Relatórios por erro de leitura no banco de horas.
      return {
        'totalHoras': 0.0,
        'totalValor': 0.0,
        'totalHorasDiurnas': 0.0,
        'totalHorasNoturnas': 0.0,
        'items': const <Map<String, dynamic>>[],
        'byPeriod': const <String, Map<String, double>>{},
        'truncated': false,
        'categoriasBanco': const <ResumoBancoHorasCategoriaPdf>[],
        'horasPlantaoMarcadoPago': 0.0,
        'qtdCompromissos': 0,
        'horasCompromissos': 0.0,
        'horasProfissionalSemFinanceiro': 0.0,
        'resumoBancoPdf': const <String, dynamic>{},
      };
    }
  }
}
