import 'package:firebase_auth/firebase_auth.dart';
import 'package:table_calendar/table_calendar.dart';

import '../utils/firestore_user_doc_id.dart';
import 'agenda_calendar_week_start_preferences.dart';

/// Início da semana nos calendários de escolher datas — mesma API do
/// Controle Total, apoiada na preferência da Agenda do WisdomApp
/// ([AgendaCalendarWeekStartPreferences]).
class ScalesCalendarWeekStartPrefs {
  ScalesCalendarWeekStartPrefs._();

  static const StartingDayOfWeek defaultWeekStart =
      AgendaCalendarWeekStartPreferences.defaultValue;

  static final Map<String, StartingDayOfWeek> _memoria = {};

  static const _mondayFirst = ['SEG', 'TER', 'QUA', 'QUI', 'SEX', 'SAB', 'DOM'];
  static const _sundayFirst = ['DOM', 'SEG', 'TER', 'QUA', 'QUI', 'SEX', 'SAB'];

  static String? resolveUidForCalendar(String? uid) {
    final clean = (uid ?? '').trim();
    if (clean.isNotEmpty) return clean;
    final auth = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (auth.isEmpty) return null;
    final doc = firestoreUserDocIdForAppShell(auth);
    return doc.isEmpty ? auth : doc;
  }

  static List<String> weekLabels(StartingDayOfWeek start) =>
      start == StartingDayOfWeek.sunday ? _sundayFirst : _mondayFirst;

  static String weekdayLabel(int weekday) => _mondayFirst[(weekday - 1).clamp(0, 6)];

  static StartingDayOfWeek resolveWeekStart(String? uid) {
    final u = resolveUidForCalendar(uid);
    if (u == null) return defaultWeekStart;
    return _memoria[u] ?? defaultWeekStart;
  }

  static int leadingBlanksForMonth(int year, int month, StartingDayOfWeek start) {
    final weekday = DateTime(year, month, 1).weekday;
    if (start == StartingDayOfWeek.sunday) return weekday % 7;
    return weekday - 1;
  }

  static bool isWeekendHeaderColumn(int columnIndex, StartingDayOfWeek start) {
    if (start == StartingDayOfWeek.sunday) {
      return columnIndex == 0 || columnIndex == 6;
    }
    return columnIndex >= 5;
  }

  static Future<StartingDayOfWeek> load(String? uid) async {
    final u = (uid ?? '').trim();
    if (u.isEmpty) return defaultWeekStart;
    try {
      final v = await AgendaCalendarWeekStartPreferences.load(u);
      _memoria[u] = v;
      return v;
    } catch (_) {
      return _memoria[u] ?? defaultWeekStart;
    }
  }
}
