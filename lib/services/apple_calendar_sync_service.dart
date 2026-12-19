
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:device_calendar/device_calendar.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../utils/firestore_web_guard.dart';
import 'agenda_scale_mirror_service.dart';
import 'yearly_commitment_repeat_service.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// Evento do Calendário nativo (EventKit — iPhone / iPad).
class AppleCalendarEventItem {
  const AppleCalendarEventItem({
    required this.id,
    required this.title,
    required this.day,
    this.timeStart = '',
    this.timeEnd = '',
    this.notes = '',
  });

  final String id;
  final String title;
  final DateTime day;
  final String timeStart;
  final String timeEnd;
  final String notes;

  String get horarioLabel {
    if (timeStart.isEmpty) return 'Dia inteiro';
    if (timeEnd.isNotEmpty) return '$timeStart – $timeEnd';
    return timeStart;
  }
}

/// Sincronização com **EventKit** (framework oficial Apple — iOS/iPadOS).
///
/// - **App nativo:** leitura/gravação local via EventKit (`device_calendar`).
/// - **Web:** a Apple não expõe API REST para iCloud; integração web→iCloud
///   exigiria **CalDAV** no servidor (fora do escopo do app Flutter web).
/// - **Google Calendar:** use OAuth (painel unificado) em web/Android/iOS.
class AppleCalendarSyncService {
  AppleCalendarSyncService._();

  static const appleEventColor = Color(0xFFFF3B30);
  static final DeviceCalendarPlugin _plugin = DeviceCalendarPlugin();
  static String? _defaultCalendarId;
  static bool _timeZonesReady = false;

  /// Desconectados nesta sessão: corte imediato (sync em curso para).
  static final Set<String> _desconectados = <String>{};

  static bool foiDesconectado(String uid) => _desconectados.contains(uid);

  /// Texto padrão quando a plataforma não tem EventKit (web / Android).
  static const String indisponivelNaPlataforma =
      'O Calendário da Apple só pode ser ligado no app do iPhone ou iPad — '
      'a Apple não libera o acesso pela web nem pelo Android. Aqui, use o '
      'Google Agenda (dá para ver o Google Agenda no iPhone também).';

  static void _ensureTimeZones() {
    if (_timeZonesReady) return;
    tz_data.initializeTimeZones();
    _timeZonesReady = true;
  }

  /// 🚫 Integração com o Calendário da Apple DESLIGADA (dono, 07/12/2026 —
  /// igual ao Controle Total): «não teremos mais essa opção».
  static bool get isPlatformSupported => false;

  static DocumentReference<Map<String, dynamic>> _settingsRef(String uid) =>
      FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('settings')
          .doc('apple_calendar_integration');

  static Future<bool> isEnabled(String uid) async {
    if (!isPlatformSupported || uid.isEmpty) return false;
    if (_desconectados.contains(uid)) return false;
    try {
      final snap = await _settingsRef(uid).get();
      return snap.data()?['enabled'] == true;
    } catch (_) {
      return false;
    }
  }

  static Stream<bool> enabledStream(String uid) {
    if (!isPlatformSupported || uid.isEmpty) {
      return Stream<bool>.value(false);
    }
    return _settingsRef(uid).snapshots().map((s) => s.data()?['enabled'] == true);
  }

  static Future<
      ({
        bool enabled,
        bool permissionGranted,
        DateTime? lastSyncAt,
      })> readState(
    String uid,
  ) async {
    if (!isPlatformSupported || uid.isEmpty) {
      return (enabled: false, permissionGranted: false, lastSyncAt: null);
    }
    try {
      final snap = await _settingsRef(uid).get();
      final last = snap.data()?['lastSyncAt'];
      return (
        enabled: snap.data()?['enabled'] == true &&
            !_desconectados.contains(uid),
        permissionGranted: snap.data()?['permissionGranted'] == true,
        lastSyncAt: last is Timestamp ? last.toDate() : null,
      );
    } catch (_) {
      return (enabled: false, permissionGranted: false, lastSyncAt: null);
    }
  }

  /// Hora da última sincronização (cartão «Conectado»). Nunca para desconectado.
  static Future<void> marcarUltimaSync(String uid) async {
    if (!isPlatformSupported || uid.isEmpty || _desconectados.contains(uid)) {
      return;
    }
    try {
      await _settingsRef(uid).set({
        'lastSyncAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (_) {}
  }

  /// Ativa: pede permissão iOS uma vez; depois sync silencioso.
  static Future<({bool ok, String? message})> enable(String uid) async {
    if (!isPlatformSupported) {
      return (ok: false, message: tr('Disponível apenas no iPhone/iPad.'));
    }
    if (uid.isEmpty) {
      return (ok: false, message: tr('Sessão inválida.'));
    }

    _ensureTimeZones();
    final granted = await _requestPermission();
    if (!granted) {
      return (
        ok: false,
        message: tr('Permissão do Calendário negada. Ative em Ajustes > WISDOMAPP.'),
      );
    }

    final calId = await _resolveDefaultCalendarId(uid);
    if (calId == null) {
      return (ok: false, message: tr('Nenhum calendário gravável encontrado.'));
    }

    _desconectados.remove(uid);
    await FirestoreWebGuard.runFirestoreOpSafe(() async {
      await _settingsRef(uid).set({
        'enabled': true,
        'permissionGranted': true,
        'defaultCalendarId': calId,
        'provider': 'apple_eventkit',
        'disabledByUser': false,
        'desconectadoEm': FieldValue.delete(),
        'connectedAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    });

    return (ok: true, message: null);
  }

  /// Desconecta: nada lê nem grava no Calendário do iPhone até reconectar.
  /// Os eventos do iPhone continuam no app Calendário (nada é apagado lá) e
  /// deixam de aparecer na Agenda do WISDOMAPP.
  static Future<void> disable(String uid) async {
    if (uid.isEmpty) return;
    _desconectados.add(uid);
    _defaultCalendarId = null;
    await FirestoreWebGuard.runFirestoreOpSafe(() async {
      await _settingsRef(uid).set({
        'enabled': false,
        'disabledByUser': true,
        'disabledAt': FieldValue.serverTimestamp(),
        'desconectadoEm': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    });
  }

  static Future<bool> warmUpIfEnabled(String uid) async {
    if (!await isEnabled(uid)) return false;
    return _requestPermission();
  }

  static Future<bool> _requestPermission() async {
    try {
      final has = await _plugin.hasPermissions();
      if (has.isSuccess && has.data == true) return true;
      final r = await _plugin.requestPermissions();
      return r.isSuccess && r.data == true;
    } catch (e, st) {
      debugPrint('AppleCalendar permission: $e\n$st');
      return false;
    }
  }

  static Future<String?> _resolveDefaultCalendarId(String uid) async {
    if (_defaultCalendarId != null) return _defaultCalendarId;
    try {
      final snap = await _settingsRef(uid).get();
      final stored = (snap.data()?['defaultCalendarId'] ?? '').toString().trim();
      if (stored.isNotEmpty) {
        _defaultCalendarId = stored;
        return stored;
      }
    } catch (_) {}

    final res = await _plugin.retrieveCalendars();
    if (!res.isSuccess || res.data == null) return null;
    Calendar? pick;
    for (final c in res.data!) {
      if (c.isReadOnly == true) continue;
      if (c.isDefault == true) {
        pick = c;
        break;
      }
      pick ??= c;
    }
    _defaultCalendarId = pick?.id;
    return _defaultCalendarId;
  }

  static Future<String?> _calendarIdForUser(String uid) async {
    return _resolveDefaultCalendarId(uid);
  }

  /// Limpeza em massa da Agenda (autorizada pelo dono 02/10/2026): apaga no
  /// Calendário do iPhone o evento vinculado ao compromisso. Só no iOS, com a
  /// integração ligada e permissão; qualquer falha devolve false (nada quebra).
  static Future<bool> deleteAppleEventById({
    required String userDocId,
    required String appleEventId,
  }) async {
    final id = appleEventId.trim();
    if (id.isEmpty || !isPlatformSupported) return false;
    try {
      if (!await isEnabled(userDocId)) return false;
      if (!await _requestPermission()) return false;
      final calId = await _calendarIdForUser(userDocId);
      if (calId == null) return false;
      final res = await _plugin
          .deleteEvent(calId, id)
          .timeout(const Duration(seconds: 15));
      return res.isSuccess && res.data == true;
    } catch (_) {
      return false;
    }
  }

  static Future<List<AppleCalendarEventItem>> fetchEventsForMonth(
    DateTime month, {
    required String userDocId,
  }) async {
    if (!isPlatformSupported || !await isEnabled(userDocId)) return [];
    if (!await _requestPermission()) return [];

    final calId = await _calendarIdForUser(userDocId);
    if (calId == null) return [];

    final start = DateTime(month.year, month.month, 1);
    final end = DateTime(month.year, month.month + 1, 0, 23, 59, 59);

    try {
      final res = await _plugin.retrieveEvents(
        calId,
        RetrieveEventsParams(startDate: start, endDate: end),
      );
      if (!res.isSuccess || res.data == null) return [];

      final fmt = DateFormat('HH:mm');
      final out = <AppleCalendarEventItem>[];
      for (final e in res.data!) {
        final startDt = e.start;
        if (startDt == null) continue;
        final local = startDt.toLocal();
        final endDt = e.end?.toLocal();
        out.add(
          AppleCalendarEventItem(
            id: e.eventId ?? '${local.millisecondsSinceEpoch}',
            title: (e.title ?? 'Compromisso').trim(),
            day: DateTime(local.year, local.month, local.day),
            timeStart: e.allDay == true ? '' : fmt.format(local),
            timeEnd: endDt != null && e.allDay != true ? fmt.format(endDt) : '',
            notes: (e.description ?? '').trim(),
          ),
        );
      }
      return out;
    } catch (e, st) {
      debugPrint('AppleCalendar fetch: $e\n$st');
      return [];
    }
  }

  static Map<DateTime, List<AppleCalendarEventItem>> groupEventsByDay(
    List<AppleCalendarEventItem> events,
  ) {
    final map = <DateTime, List<AppleCalendarEventItem>>{};
    for (final e in events) {
      final k = DateTime(e.day.year, e.day.month, e.day.day);
      map.putIfAbsent(k, () => []).add(e);
    }
    return map;
  }

  /// Grava compromisso no Calendário Apple (silencioso após permissão).
  static Future<bool> syncReminder({
    required String userDocId,
    required String reminderDocId,
    required String title,
    required String notes,
    required DateTime date,
    required String timeHHmm,
    required String endTimeHHmm,
  }) async {
    if (!await isEnabled(userDocId)) return false;
    _ensureTimeZones();
    if (!await _requestPermission()) return false;

    final calId = await _calendarIdForUser(userDocId);
    if (calId == null) return false;

    DateTime start;
    DateTime end;
    final allDay = timeHHmm.trim().isEmpty;
    if (allDay) {
      start = DateTime(date.year, date.month, date.day);
      end = DateTime(date.year, date.month, date.day, 23, 59);
    } else {
      start = _combineDateTime(date, timeHHmm);
      end = endTimeHHmm.trim().isNotEmpty
          ? _combineDateTime(date, endTimeHHmm)
          : start.add(const Duration(hours: 1));
    }

    try {
      final event = Event(calId)
        ..title = title
        ..description = notes
        ..start = tz.TZDateTime.from(start, tz.local)
        ..end = tz.TZDateTime.from(end, tz.local)
        ..allDay = allDay;

      final existingId = await _storedAppleEventId(userDocId, reminderDocId);
      if (existingId != null && existingId.isNotEmpty) {
        event.eventId = existingId;
      }

      final res = await _plugin.createOrUpdateEvent(event);
      if (res == null) return false;
      if (res.isSuccess && res.data != null && res.data!.isNotEmpty) {
        await _saveAppleEventId(userDocId, reminderDocId, res.data!);
        return true;
      }
      return res.isSuccess;
    } catch (e, st) {
      debugPrint('AppleCalendar syncReminder: $e\n$st');
      return false;
    }
  }

  /// Integração total (iPhone → app): compromisso do app vinculado a um
  /// evento do Calendário Apple (appleEventId) que foi apagado no iPhone sai
  /// do app na próxima sincronização. Só apaga com a leitura bem-sucedida e
  /// o evento ausente; sem permissão/erro nunca apaga. Compromisso só do app
  /// (sem appleEventId) nunca é tocado. Série anual: sai só a ocorrência.
  static Future<int> removeLocalForDeletedAppleEvents({
    required String userDocId,
    required DateTime from,
    required DateTime to,
    int maxChecks = 150,
  }) async {
    if (!isPlatformSupported || userDocId.isEmpty) return 0;
    if (!await isEnabled(userDocId)) return 0;
    if (!await _requestPermission()) return 0;
    final calId = await _calendarIdForUser(userDocId);
    if (calId == null) return 0;
    QuerySnapshot<Map<String, dynamic>> snap;
    try {
      snap = await FirebaseFirestore.instance
          .collection('users')
          .doc(userDocId)
          .collection('reminders')
          .where('date', isGreaterThanOrEqualTo: Timestamp.fromDate(from))
          .where('date', isLessThanOrEqualTo: Timestamp.fromDate(to))
          .get()
          .timeout(const Duration(seconds: 30));
    } catch (_) {
      return 0;
    }
    var checks = 0;
    var removed = 0;
    for (final doc in snap.docs) {
      if (_desconectados.contains(userDocId)) break;
      final data = doc.data();
      final appleId = (data['appleEventId'] ?? '').toString().trim();
      if (appleId.isEmpty || data['isYearlyRepeatTemplate'] == true) continue;
      if (checks++ >= maxChecks) break;
      bool apagado;
      try {
        final res = await _plugin.retrieveEvents(
          calId,
          RetrieveEventsParams(eventIds: [appleId]),
        );
        apagado = res.isSuccess &&
            res.data != null &&
            !res.data!.any((e) => e.eventId == appleId);
      } catch (_) {
        apagado = false;
      }
      if (!apagado) continue;
      try {
        if ((data['yearlyRepeatTemplateId'] ?? '').toString().trim().isNotEmpty) {
          await YearlyCommitmentRepeatService.deleteYearlyInstanceOnly(
            userDocId: userDocId,
            instanceReminderDocId: doc.id,
            instanceData: data,
          );
        } else {
          await doc.reference.delete().timeout(const Duration(seconds: 15));
          await AgendaScaleMirrorService.delete(
            userDocId: userDocId,
            agendaId: doc.id,
          );
        }
        removed++;
      } catch (e) {
        debugPrint('removeLocalForDeletedAppleEvents ${doc.id}: $e');
      }
    }
    if (removed > 0) {
      debugPrint('Apple → app: $removed compromisso(s) apagado(s) no iPhone '
          'removido(s) do app.');
    }
    return removed;
  }

  static DateTime _combineDateTime(DateTime date, String hhmm) {
    final p = hhmm.split(':');
    final h = int.tryParse(p.first) ?? 0;
    final m = p.length > 1 ? int.tryParse(p[1]) ?? 0 : 0;
    return DateTime(date.year, date.month, date.day, h, m);
  }

  static Future<String?> _storedAppleEventId(String uid, String reminderId) async {
    try {
      final snap = await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('reminders')
          .doc(reminderId)
          .get();
      final raw = (snap.data()?['appleEventId'] ?? '').toString().trim();
      return raw.isEmpty ? null : raw;
    } catch (_) {
      return null;
    }
  }

  static Future<void> _saveAppleEventId(
    String uid,
    String reminderId,
    String appleEventId,
  ) async {
    try {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('reminders')
          .doc(reminderId)
          .set({'appleEventId': appleEventId}, SetOptions(merge: true));
    } catch (_) {}
  }
}
