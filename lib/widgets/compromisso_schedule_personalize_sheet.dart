import 'package:flutter/material.dart';
import '../theme/theme_context.dart';
import 'package:intl/intl.dart';

import '../theme/app_colors.dart';
import '../utils/compromisso_schedule_dates.dart';
import 'compromisso_form_visual.dart';
import 'multi_date_month_picker_dialog.dart';
import 'br_datetime_input.dart' show BrDateInputFormatter;
import 'package:controle_total_premium/l10n/traducoes.dart';

enum _ScheduleScope { thisMonth, restOfYear, fullYear, customPeriod }

/// Personalizar datas: dia da semana, mês, ano ou período (férias).
Future<List<DateTime>?> showCompromissoSchedulePersonalizeSheet({
  required BuildContext context,
  required DateTime referenceMonth,
  List<DateTime>? initialSelected,
  String? uid,

  /// Cor do compromisso — só visual (cabeçalho, chips, botão). Padrão: azul do app.
  Color? accentColor,
}) {
  return showModalBottomSheet<List<DateTime>>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _CompromissoSchedulePersonalizeBody(
      referenceMonth: referenceMonth,
      initialSelected: initialSelected ?? const [],
      uid: uid,
      accent: accentColor ?? AppColors.primary,
    ),
  );
}

class _CompromissoSchedulePersonalizeBody extends StatefulWidget {
  const _CompromissoSchedulePersonalizeBody({
    required this.referenceMonth,
    required this.initialSelected,
    this.uid,
    this.accent = AppColors.primary,
  });

  final Color accent;
  final DateTime referenceMonth;
  final List<DateTime> initialSelected;
  final String? uid;

  @override
  State<_CompromissoSchedulePersonalizeBody> createState() =>
      _CompromissoSchedulePersonalizeBodyState();
}

class _CompromissoSchedulePersonalizeBodyState
    extends State<_CompromissoSchedulePersonalizeBody> {
  static const _weekdayLabels = {
    DateTime.monday: 'Seg',
    DateTime.tuesday: 'Ter',
    DateTime.wednesday: 'Qua',
    DateTime.thursday: 'Qui',
    DateTime.friday: 'Sex',
    DateTime.saturday: 'Sáb',
    DateTime.sunday: 'Dom',
  };

  final Set<int> _weekdays = {};
  _ScheduleScope _scope = _ScheduleScope.thisMonth;
  late DateTime _periodStart;
  late DateTime _periodEnd;
  final _deCtrl = TextEditingController();
  final _ateCtrl = TextEditingController();

  @override
  void dispose() {
    _deCtrl.dispose();
    _ateCtrl.dispose();
    super.dispose();
  }

  static final _fmtDia = DateFormat('dd/MM/yyyy');

  void _sincronizarCamposPeriodo() {
    _deCtrl.text = _fmtDia.format(_periodStart);
    _ateCtrl.text = _fmtDia.format(_periodEnd);
  }

  /// Data digitada (dd/mm/aaaa). Nula enquanto incompleta/inválida.
  DateTime? _lerDigitada(String t) {
    final p = t.trim().split('/');
    if (p.length != 3 || p[2].length != 4) return null;
    final d = int.tryParse(p[0]), m = int.tryParse(p[1]), a = int.tryParse(p[2]);
    if (d == null || m == null || a == null || m < 1 || m > 12 || d < 1) return null;
    final dt = DateTime(a, m, d);
    if (dt.month != m || dt.day != d) return null;
    return dt;
  }

  /// Marca rápida dos dias da semana: todos, seg a sex, fim de semana, limpar.
  Widget _atalhosDias(Color accent) {
    Widget b(String t, Set<int> dias) {
      final ativo = dias.isNotEmpty && _weekdays.length == dias.length && _weekdays.containsAll(dias);
      return ChoiceChip(
        label: Text(trv(t), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
        selected: ativo,
        selectedColor: accent.withValues(alpha: 0.22),
        onSelected: (_) => setState(() {
          _weekdays
            ..clear()
            ..addAll(dias);
        }),
      );
    }

    return Wrap(spacing: 6, runSpacing: 6, children: [
      b('Todos os dias', {1, 2, 3, 4, 5, 6, 7}),
      b('Seg a sex', {1, 2, 3, 4, 5}),
      b('Fim de semana', {6, 7}),
      b('Limpar', {}),
    ]);
  }

  /// Campo de data: digita dd/mm/aaaa ou toca no calendário.
  Widget _campoData({
    required String rotulo,
    required TextEditingController ctrl,
    required IconData icone,
    required bool inicio,
  }) {
    const c = Color(0xFFF97316);
    return TextField(
      controller: ctrl,
      keyboardType: TextInputType.number,
      inputFormatters: [BrDateInputFormatter()],
      style: const TextStyle(fontWeight: FontWeight.w800),
      onChanged: (t) {
        final d = _lerDigitada(t);
        if (d == null) return;
        setState(() {
          if (inicio) {
            _periodStart = d;
            if (_periodEnd.isBefore(_periodStart)) {
              _periodEnd = _periodStart;
              _ateCtrl.text = _fmtDia.format(_periodEnd);
            }
          } else {
            _periodEnd = d;
            if (_periodEnd.isBefore(_periodStart)) {
              _periodStart = _periodEnd;
              _deCtrl.text = _fmtDia.format(_periodStart);
            }
          }
        });
      },
      decoration: InputDecoration(
        labelText: trv(rotulo),
        hintText: tr('dd/mm/aaaa'),
        isDense: true,
        prefixIcon: Icon(icone, size: 18, color: c),
        suffixIcon: IconButton(
          tooltip: tr('Calendário'),
          icon: const Icon(Icons.calendar_month_rounded, color: c),
          onPressed: () => _pickPeriodDay(start: inicio),
        ),
        filled: true,
        fillColor: CompromissoVisual.soft(context, c),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    final ref = CompromissoScheduleDates.norm(widget.referenceMonth);
    _periodStart = ref;
    _periodEnd = ref.add(const Duration(days: 6));
    _sincronizarCamposPeriodo();
  }

  List<DateTime> get _preview {
    if (_weekdays.isEmpty) return const [];
    final ref = CompromissoScheduleDates.norm(widget.referenceMonth);
    late DateTime start;
    late DateTime end;
    switch (_scope) {
      case _ScheduleScope.thisMonth:
        start = CompromissoScheduleDates.monthStart(ref);
        end = CompromissoScheduleDates.monthEnd(ref);
      case _ScheduleScope.restOfYear:
        start = CompromissoScheduleDates.restOfYearStart(DateTime.now());
        end = CompromissoScheduleDates.yearEnd(ref);
      case _ScheduleScope.fullYear:
        start = CompromissoScheduleDates.yearStart(ref);
        end = CompromissoScheduleDates.yearEnd(ref);
      case _ScheduleScope.customPeriod:
        start = CompromissoScheduleDates.norm(_periodStart);
        end = CompromissoScheduleDates.norm(_periodEnd);
    }
    return CompromissoScheduleDates.weekdaysInRange(
      weekdays: _weekdays,
      rangeStart: start,
      rangeEnd: end,
    );
  }

  Future<void> _pickPeriodDay({required bool start}) async {
    final initial = start ? _periodStart : _periodEnd;
    final picked = await pickSingleDateWithHolidayCalendar(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked == null) return;
    setState(() {
      if (start) {
        _periodStart = picked;
        if (_periodEnd.isBefore(_periodStart)) _periodEnd = _periodStart;
      } else {
        _periodEnd = picked;
        if (_periodEnd.isBefore(_periodStart)) _periodStart = _periodEnd;
      }
      _sincronizarCamposPeriodo();
    });
  }

  Future<void> _pickPeriodRangeAllDays() async {
    final start = await pickSingleDateWithHolidayCalendar(
      context: context,
      initialDate: _periodStart,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (start == null || !mounted) return;
    final end = await pickSingleDateWithHolidayCalendar(
      context: context,
      initialDate: _periodEnd.isBefore(start) ? start : _periodEnd,
      firstDate: start,
      lastDate: DateTime(2100),
    );
    if (end == null || !mounted) return;
    final days = CompromissoScheduleDates.daysInPeriod(start, end);
    if (days.isEmpty) return;
    Navigator.pop(
        context,
        CompromissoScheduleDates.uniqueSorted([
          ...widget.initialSelected,
          ...days,
        ]));
  }

  void _confirmWeekdays() {
    final generated = _preview;
    if (generated.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Marque ao menos um dia da semana.'))),
      );
      return;
    }
    Navigator.pop(
      context,
      CompromissoScheduleDates.uniqueSorted([
        ...widget.initialSelected,
        ...generated,
      ]),
    );
  }

  // Cores por opção de alcance (identidade visual; nada é gravado).
  static const _scopeColors = {
    _ScheduleScope.thisMonth: Color(0xFF2563EB),
    _ScheduleScope.restOfYear: Color(0xFF8B5CF6),
    _ScheduleScope.fullYear: Color(0xFF16A34A),
    _ScheduleScope.customPeriod: Color(0xFFF97316),
  };

  static const _kFerias = Color(0xFFF97316);

  @override
  Widget build(BuildContext context) {
    final refLabel =
        dataNoIdioma('MMMM yyyy').format(widget.referenceMonth);
    final preview = _preview;
    final previewCount = preview.length;
    final accent = widget.accent;
    final onAccent = CompromissoVisual.onColor(accent);
    final inkAccent = CompromissoVisual.ink(context, accent);

    return DraggableScrollableSheet(
      initialChildSize: 0.88,
      minChildSize: 0.45,
      maxChildSize: 0.95,
      expand: false,
      builder: (context, scrollController) {
        return Container(
          decoration: BoxDecoration(
            color: context.appScaffold,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            border: Border(
              top: BorderSide(color: context.appBorderSubtle),
            ),
          ),
          child: Column(
            children: [
              const SizedBox(height: 8),
              Container(
                width: 42,
                height: 4.5,
                decoration: BoxDecoration(
                  color: context.appTextSecondary.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    gradient: LinearGradient(
                      colors: [accent, CompromissoVisual.darken(accent, 0.28)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: accent.withValues(alpha: 0.30),
                        blurRadius: 14,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: onAccent.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(13),
                        ),
                        child:
                            Icon(Icons.tune_rounded, color: onAccent, size: 23),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              tr('Personalizar datas'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w900,
                                color: onAccent,
                              ),
                            ),
                            Text(
                              tr('Referência: {0}', [refLabel]),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: onAccent.withValues(alpha: 0.86),
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: tr('Fechar'),
                        onPressed: () => Navigator.pop(context),
                        color: onAccent,
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: ListView(
                  controller: scrollController,
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 20),
                  children: [
                    _sectionCard(
                      icon: Icons.beach_access_rounded,
                      color: _kFerias,
                      title: tr('Período contínuo (férias, viagem…)'),
                      subtitle:
                          tr('Marca todos os dias entre duas datas — ideal para férias.'),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          FilledButton.tonalIcon(
                            onPressed: _pickPeriodRangeAllDays,
                            icon: const Icon(Icons.date_range_rounded),
                            label: Text(
                              tr('Escolher início e fim do período'),
                              textAlign: TextAlign.center,
                              style: TextStyle(fontWeight: FontWeight.w800),
                            ),
                            style: FilledButton.styleFrom(
                              backgroundColor:
                                  CompromissoVisual.soft(context, _kFerias),
                              foregroundColor:
                                  CompromissoVisual.ink(context, _kFerias),
                              minimumSize: const Size(0, 48),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14)),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    _sectionCard(
                      icon: Icons.view_week_rounded,
                      color: accent,
                      title: tr('Dia da semana'),
                      subtitle:
                          tr('Ex.: toda terça deste mês, ou todas as segundas do ano.'),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Os 7 dias numa linha só: a bolha encolhe em tela
                          // estreita (360 px) em vez de quebrar a linha.
                          LayoutBuilder(builder: (context, c) {
                            final size =
                                ((c.maxWidth - 6 * 4) / 7).clamp(32.0, 44.0);
                            return Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: _weekdayLabels.entries
                                  .map((e) => _weekdayBubble(
                                      e.key, e.value, accent, onAccent, size))
                                  .toList(),
                            );
                          }),
                          const SizedBox(height: 10),
                          _atalhosDias(accent),
                          const SizedBox(height: 14),
                          Text(
                            tr('ALCANCE'),
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.6,
                              color: context.appTextSecondary,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Expanded(
                                  child: _scopeTile(
                                _ScheduleScope.thisMonth,
                                'Somente este mês',
                                Icons.calendar_view_month_rounded,
                              )),
                              const SizedBox(width: 8),
                              Expanded(
                                  child: _scopeTile(
                                _ScheduleScope.restOfYear,
                                'Restante deste ano',
                                Icons.calendar_today_rounded,
                              )),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                  child: _scopeTile(
                                _ScheduleScope.fullYear,
                                'Ano inteiro',
                                Icons.event_repeat_rounded,
                              )),
                              const SizedBox(width: 8),
                              Expanded(
                                  child: _scopeTile(
                                _ScheduleScope.customPeriod,
                                'Período personalizado',
                                Icons.edit_calendar_rounded,
                              )),
                            ],
                          ),
                          AnimatedSize(
                            duration: CompromissoVisual.anim,
                            curve: Curves.easeOut,
                            alignment: Alignment.topCenter,
                            child: _scope == _ScheduleScope.customPeriod
                                ? Padding(
                                    padding: const EdgeInsets.only(top: 8),
                                    // Data inicial e final: digitar ou
                                    // tocar no calendário.
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: _campoData(
                                            rotulo: tr('Data inicial'),
                                            ctrl: _deCtrl,
                                            icone: Icons.first_page_rounded,
                                            inicio: true,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: _campoData(
                                            rotulo: tr('Data final'),
                                            ctrl: _ateCtrl,
                                            icone: Icons.last_page_rounded,
                                            inicio: false,
                                          ),
                                        ),
                                      ],
                                    ),
                                  )
                                : const SizedBox(width: double.infinity),
                          ),
                          AnimatedSwitcher(
                            duration: CompromissoVisual.anim,
                            child: _weekdays.isEmpty
                                ? const SizedBox.shrink()
                                : Column(
                                    key: const ValueKey('preview'),
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      const SizedBox(height: 12),
                                      Container(
                                        padding: const EdgeInsets.all(10),
                                        decoration: BoxDecoration(
                                          color: CompromissoVisual.soft(
                                              context, accent),
                                          borderRadius:
                                              BorderRadius.circular(14),
                                          border: Border.all(
                                            color:
                                                accent.withValues(alpha: 0.35),
                                          ),
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Icon(
                                                    previewCount == 0
                                                        ? Icons
                                                            .event_busy_rounded
                                                        : Icons
                                                            .event_available_rounded,
                                                    size: 17,
                                                    color: inkAccent),
                                                const SizedBox(width: 6),
                                                Expanded(
                                                  child: Text(
                                                    trv(previewCount == 0
                                                        ? tr('Nenhum dia neste intervalo.')
                                                        : tr('{0} dia(s) serão adicionados à seleção.', [previewCount])),
                                                    style: TextStyle(
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      fontSize: 12.5,
                                                      color: inkAccent,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            if (previewCount > 0) ...[
                                              const SizedBox(height: 8),
                                              _previewChips(
                                                  preview, accent, onAccent),
                                            ],
                                          ],
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                      _confirmButton(accent, onAccent),
                                    ],
                                  ),
                          ),
                        ],
                      ),
                    ),
                    if (widget.initialSelected.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Icon(Icons.check_circle_rounded,
                              size: 16, color: context.appTextSecondary),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              tr('Já selecionados: {0} dia(s)', [widget.initialSelected.length]),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: context.appTextSecondary,
                              ),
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
        );
      },
    );
  }

  /// Dia da semana em bolha redonda (selecionado = cor do compromisso).
  Widget _weekdayBubble(
      int weekday, String label, Color accent, Color on, double size) {
    final sel = _weekdays.contains(weekday);
    final fimDeSemana =
        weekday == DateTime.saturday || weekday == DateTime.sunday;
    final idleText = fimDeSemana
        ? (context.isDarkMode
            ? const Color(0xFFFCA5A5)
            : const Color(0xFFDC2626))
        : context.appTextPrimary;
    return Semantics(
      button: true,
      selected: sel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() {
          if (sel) {
            _weekdays.remove(weekday);
          } else {
            _weekdays.add(weekday);
          }
        }),
        child: AnimatedContainer(
          duration: CompromissoVisual.anim,
          curve: Curves.easeOut,
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: sel
                ? LinearGradient(
                    colors: [accent, CompromissoVisual.darken(accent, 0.22)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  )
                : null,
            color: sel ? null : context.appInputFill,
            border: Border.all(
              color: sel ? Colors.transparent : context.appBorderSubtle,
            ),
            boxShadow: sel
                ? [
                    BoxShadow(
                      color: accent.withValues(alpha: 0.35),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ]
                : null,
          ),
          child: Text(
            trv(label),
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w900,
              color: sel ? on : idleText,
            ),
          ),
        ),
      ),
    );
  }

  /// Opção de alcance em card colorido (substitui a lista de rádio).
  Widget _scopeTile(
    _ScheduleScope scope,
    String label,
    IconData icon,
  ) {
    final color = _scopeColors[scope]!;
    final sel = _scope == scope;
    final ink = CompromissoVisual.ink(context, color);
    return Semantics(
      selected: sel,
      inMutuallyExclusiveGroup: true,
      button: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: () => setState(() => _scope = scope),
          borderRadius: BorderRadius.circular(14),
          child: AnimatedContainer(
            duration: CompromissoVisual.anim,
            height: 62,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              color: sel
                  ? CompromissoVisual.soft(context, color)
                  : context.appInputFill,
              border: Border.all(
                color: sel ? color : context.appBorderSubtle,
                width: sel ? 2 : 1,
              ),
            ),
            child: Row(
              children: [
                AnimatedContainer(
                  duration: CompromissoVisual.anim,
                  width: 30,
                  height: 30,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: sel ? color : color.withValues(alpha: 0.14),
                  ),
                  child: Icon(
                    sel ? Icons.check_rounded : icon,
                    size: 17,
                    color: sel ? CompromissoVisual.onColor(color) : ink,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    trv(label),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.15,
                      fontWeight: sel ? FontWeight.w900 : FontWeight.w700,
                      color: sel ? ink : context.appTextPrimary,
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

  /// Prévia das primeiras datas que vão entrar (só leitura).
  Widget _previewChips(List<DateTime> dates, Color accent, Color on) {
    const max = 12;
    final fmt = dataNoIdioma('dd/MM EEE');
    return Wrap(
      spacing: 5,
      runSpacing: 5,
      children: [
        for (final d in dates.take(max))
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: accent,
              borderRadius: BorderRadius.circular(99),
            ),
            child: Text(
              trv(fmt.format(d)),
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: on,
              ),
            ),
          ),
        if (dates.length > max)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: context.appInputFill,
              borderRadius: BorderRadius.circular(99),
              border: Border.all(color: context.appBorderSubtle),
            ),
            child: Text(
              trv('+${dates.length - max}'),
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w900,
                color: context.appTextPrimary,
              ),
            ),
          ),
      ],
    );
  }

  Widget _confirmButton(Color accent, Color on) {
    final radius = BorderRadius.circular(16);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          colors: [accent, CompromissoVisual.darken(accent, 0.22)],
        ),
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: 0.35),
            blurRadius: 12,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: _confirmWeekdays,
          borderRadius: radius,
          child: SizedBox(
            height: 50,
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.check_rounded, color: on),
                    const SizedBox(width: 8),
                    Text(
                      tr('Adicionar dias da semana'),
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 15,
                        color: on,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _sectionCard({
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required Widget child,
  }) {
    return CompromissoSectionCard(
      icon: icon,
      color: color,
      title: trv(title),
      subtitle: trv(subtitle),
      child: child,
    );
  }
}
