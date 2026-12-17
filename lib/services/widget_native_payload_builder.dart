import 'dart:convert';

import 'package:controle_total_premium/l10n/idioma_service.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

import 'widget_event_symbols.dart';

/// Payload nativo v2 — só strings prontas para exibição (Android/iOS desenham, não pensam).
const String kWidgetNativePayloadVersion = '2';
const String kWidgetBrandName = 'WISDOMAPP';
const int _horizonDays = 5;
const int _maxEventsToday = 8;
const int _maxEventsFuture = 6;
const int _titleMaxLen = 42;
const int _financeMaxLen = 64;

// 🌐 Nomes no idioma do app (pt-BR · English · Español).
const _weekdayNamesPt = <String>[
  '',
  'SEGUNDA-FEIRA',
  'TERÇA-FEIRA',
  'QUARTA-FEIRA',
  'QUINTA-FEIRA',
  'SEXTA-FEIRA',
  'SÁBADO',
  'DOMINGO',
];
const _weekdayNamesEn = <String>[
  '', 'MONDAY', 'TUESDAY', 'WEDNESDAY', 'THURSDAY', 'FRIDAY', 'SATURDAY', 'SUNDAY',
];
const _weekdayNamesEs = <String>[
  '', 'LUNES', 'MARTES', 'MIÉRCOLES', 'JUEVES', 'VIERNES', 'SÁBADO', 'DOMINGO',
];

const _monthAbbrPt = <String>[
  'JAN',
  'FEV',
  'MAR',
  'ABR',
  'MAI',
  'JUN',
  'JUL',
  'AGO',
  'SET',
  'OUT',
  'NOV',
  'DEZ',
];
const _monthAbbrEn = <String>[
  'JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC',
];
const _monthAbbrEs = <String>[
  'ENE', 'FEB', 'MAR', 'ABR', 'MAY', 'JUN', 'JUL', 'AGO', 'SEP', 'OCT', 'NOV', 'DIC',
];

List<String> get _weekdayNames => switch (IdiomaService.instance.codigo) {
      'en' => _weekdayNamesEn,
      'es' => _weekdayNamesEs,
      _ => _weekdayNamesPt,
    };

List<String> get _monthAbbr => switch (IdiomaService.instance.codigo) {
      'en' => _monthAbbrEn,
      'es' => _monthAbbrEs,
      _ => _monthAbbrPt,
    };

/// Textos que o widget nativo (Android/iOS) monta sozinho na virada do dia.
Map<String, Object> widgetTextosNoIdioma() => {
      'wd': _weekdayNames,
      'mo': _monthAbbr,
      'de': IdiomaService.instance.codigo == 'en' ? '' : 'DE',
      'semHoje': _caps(tr('Sem compromissos para hoje')),
      'sem': _caps(tr('Sem compromissos')),
      'semHojeToque': _caps(tr('Sem compromissos para hoje — toque para abrir')),
      'toque': _caps(tr('Toque para abrir o WISDOMAPP')),
      'toqueCurto': _caps(tr('Toque para abrir')),
      'evento': _caps(tr('Evento')),
      'mais': _caps(tr('+{0} evento(s)')),
      'amanha': _caps(tr('Amanhã')),
      'semHojeCurto': _caps(tr('Sem compromissos hoje')),
    };

String _truncate(String raw, int maxLen) {
  final s = raw.trim();
  if (s.length <= maxLen) return s;
  if (maxLen <= 1) return s.substring(0, maxLen);
  return '${s.substring(0, maxLen - 1)}…';
}

/// Todo texto exibido no widget nativo em CAIXA ALTA.
String _caps(String raw) => raw.trim().toUpperCase();

String _headerLabelFromMs(int dayMs, {required bool isToday}) {
  final d = DateTime.fromMillisecondsSinceEpoch(dayMs);
  final idx = d.weekday;
  if (idx < 1 || idx > 7) return '';
  final wd = _weekdayNames[idx];
  if (isToday) return wd;
  final month = _monthAbbr[d.month - 1];
  return switch (IdiomaService.instance.codigo) {
    'en' => _caps('$wd, $month ${d.day}'),
    'es' => _caps('$wd, ${d.day} DE $month.'),
    _ => _caps('$wd, ${d.day} DE $month.'),
  };
}

/// Abreviatura para colunas estreitas do widget médio (5 dias).
String _weekdayShortFromMs(int dayMs) {
  final d = DateTime.fromMillisecondsSinceEpoch(dayMs);
  final idx = d.weekday;
  if (idx < 1 || idx > 7) return '';
  final full = _weekdayNames[idx];
  final part = full.split('-').first.trim();
  if (part.length <= 3) return part;
  return part.substring(0, 3);
}

String _formatUpdatedAt(int nowMs) {
  final d = DateTime.fromMillisecondsSinceEpoch(nowMs);
  final dd = d.day.toString().padLeft(2, '0');
  final mm = d.month.toString().padLeft(2, '0');
  final hh = d.hour.toString().padLeft(2, '0');
  final mi = d.minute.toString().padLeft(2, '0');
  return '$dd/$mm $hh:$mi';
}

String _dayOnlyMs(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  return DateTime(d.year, d.month, d.day).millisecondsSinceEpoch.toString();
}

String _symbolForType(String type, {String title = ''}) =>
    WidgetEventSymbols.resolve(type: type, title: title);

String _defaultBarColor(
  String type, {
  required bool isToday,
  String symbol = '',
}) =>
    WidgetEventSymbols.defaultBarHex(
      type: type,
      symbol: symbol,
      isToday: isToday,
    );

String _dayNumColor({required bool isToday}) =>
    isToday ? '#FFFF8A50' : '#FFFFFFFF';

Map<String, String> _row({
  required String k,
  String dn = '',
  String wd = '',
  String ws = '',
  String td = '0',
  String dc = '#FFFFFFFF',
  String sy = '',
  String ti = '',
  String tm = '',
  String bc = '#FF00BCD4',
  String tx = '',
  String ag = '',
}) =>
    {
      'k': k,
      if (dn.isNotEmpty) 'dn': dn,
      if (wd.isNotEmpty) 'wd': wd,
      if (ws.isNotEmpty) 'ws': ws,
      if (td.isNotEmpty) 'td': td,
      if (dc.isNotEmpty) 'dc': dc,
      if (sy.isNotEmpty) 'sy': sy,
      if (ti.isNotEmpty) 'ti': ti,
      if (tm.isNotEmpty) 'tm': tm,
      if (bc.isNotEmpty) 'bc': bc,
      if (tx.isNotEmpty) 'tx': tx,
      if (ag.isNotEmpty) 'ag': ag,
    };

/// Entrada serializável para a isolate — eventos já normalizados no Dart principal.
Map<String, dynamic> buildNativeWidgetPayload(Map<String, dynamic> input) {
  final nowMs = input['nowMs'] as int? ?? DateTime.now().millisecondsSinceEpoch;
  final financeRaw = (input['financeRaw'] as String? ?? '').trim();
  final financeItemsRaw = input['financeItems'];
  final financeItems = <Map<String, dynamic>>[];
  if (financeItemsRaw is List) {
    for (final fi in financeItemsRaw) {
      if (fi is Map) financeItems.add(Map<String, dynamic>.from(fi));
    }
  }
  final rawEvents = input['events'];
  final events = <Map<String, dynamic>>[];
  if (rawEvents is List) {
    for (final e in rawEvents) {
      if (e is Map) {
        events.add(Map<String, dynamic>.from(e));
      }
    }
  }

  final todayMs = DateTime.fromMillisecondsSinceEpoch(nowMs);
  final todayStart = DateTime(todayMs.year, todayMs.month, todayMs.day);
  final todayStartMs = todayStart.millisecondsSinceEpoch;

  events.removeWhere((e) {
    final dayMs = int.tryParse('${e['dayMs']}') ?? 0;
    if (dayMs < todayStartMs) return true;
    final untilMs = int.tryParse('${e['visibleUntilMs']}');
    if (untilMs != null && nowMs >= untilMs) return true;
    return false;
  });

  events.sort((a, b) {
    final sa = int.tryParse('${a['sortMs']}') ?? 0;
    final sb = int.tryParse('${b['sortMs']}') ?? 0;
    return sa.compareTo(sb);
  });

  final rows = <Map<String, String>>[];
  var hasAnyEvent = false;

  for (var i = 0; i < _horizonDays; i++) {
    final day = todayStart.add(Duration(days: i));
    final dayMs = day.millisecondsSinceEpoch;
    final dayKey = _dayOnlyMs(dayMs);
    final isToday = i == 0;

    final dayEvents = events.where((e) {
      final eDayMs = int.tryParse('${e['dayMs']}') ?? -1;
      return _dayOnlyMs(eDayMs) == dayKey;
    }).toList();

    rows.add(
      _row(
        k: 'h',
        dn: '${day.day}',
        wd: _headerLabelFromMs(dayMs, isToday: isToday),
        ws: _weekdayShortFromMs(dayMs),
        td: isToday ? '1' : '0',
        dc: _dayNumColor(isToday: isToday),
      ),
    );

    final max = isToday ? _maxEventsToday : _maxEventsFuture;
    final slice = dayEvents.take(max).toList();
    final extra = dayEvents.length - slice.length;

    if (slice.isEmpty) {
      rows.add(_row(
        k: 'x',
        tx: isToday
            ? _caps(tr('Sem compromissos para hoje'))
            : _caps(tr('Sem compromissos')),
      ));
    } else {
      for (final e in slice) {
        hasAnyEvent = true;
        final type = (e['type'] ?? 'scale').toString();
        final title = (e['title'] ?? 'Evento').toString();
        final accent = (e['accentHex'] ?? '').toString().trim();
        final symbol =
            (e['symbol'] ?? _symbolForType(type, title: title)).toString();
        rows.add(
          _row(
            k: 'e',
            sy: symbol,
            ti: _caps(_truncate(title, _titleMaxLen)),
            tm: _caps((e['timeRange'] ?? '').toString()),
            bc: accent.isNotEmpty
                ? accent.startsWith('#')
                    ? accent
                    : '#$accent'
                : _defaultBarColor(
                    type,
                    isToday: isToday,
                    symbol: symbol,
                  ),
            ag: type,
          ),
        );
      }
      if (extra > 0) {
        rows.add(_row(k: 'm', tx: _caps(tr('+{0} evento(s)', [extra]))));
      }
    }
  }

  // Finance rows — prefer new structured list; fallback to legacy financeRaw string.
  final hasFinanceItems = financeItems.isNotEmpty;
  if (hasFinanceItems) {
    for (final fi in financeItems) {
      final sym = (fi['symbol'] ?? '💳').toString();
      final txt =
          _caps(_truncate((fi['text'] ?? '').toString(), _financeMaxLen));
      final bar = (fi['barColor'] ?? '#FFFF8A50').toString();
      if (txt.isNotEmpty) {
        rows.add(_row(k: 'f', sy: sym, tx: txt, bc: bar));
      }
    }
  } else if (financeRaw.isNotEmpty) {
    final parts = financeRaw.split('|');
    final text = _caps(_truncate(parts.first.trim(), _financeMaxLen));
    if (text.isNotEmpty) {
      rows.add(_row(k: 'f', sy: '💳', tx: text, bc: '#FFFF8A50'));
    }
  }

  final hasFinance = hasFinanceItems || financeRaw.isNotEmpty;
  final hint = !hasAnyEvent && !hasFinance
      ? _caps(tr('Sem compromissos para hoje — toque para abrir'))
      : _caps(tr('Toque para abrir o WISDOMAPP'));

  return {
    'v': kWidgetNativePayloadVersion,
    'rev': nowMs,
    'horizonStartMs': todayStartMs,
    'brand': _caps(kWidgetBrandName),
    'hint': hint,
    // 🌐 Textos no idioma do app para o nativo (virada do dia com o app fechado).
    'lang': IdiomaService.instance.codigo,
    'txt': widgetTextosNoIdioma(),
    'updated': _formatUpdatedAt(nowMs),
    'events': events,
    'financeRaw': hasFinanceItems ? '' : financeRaw,
    'financeItems': financeItems,
    'rows': rows,
  };
}

/// Top-level para [compute] — monta JSON completo fora da UI thread.
String encodeNativeWidgetPayload(Map<String, dynamic> input) {
  return jsonEncode(buildNativeWidgetPayload(input));
}
