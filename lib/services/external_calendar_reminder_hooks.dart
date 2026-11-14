import 'apple_calendar_sync_service.dart';
import 'google_calendar_sync_service.dart';

/// Ganchos de calendário externo na exclusão de compromisso (igual ao
/// Controle Total): apagar no app apaga também no Google Agenda e no
/// Calendário do iPhone, quando o compromisso foi exportado para lá.
abstract final class ExternalCalendarReminderHooks {
  static Future<void> beforeReminderDelete({
    required String userDocId,
    required String reminderDocId,
    Map<String, dynamic>? beforeData,
  }) async {
    if (userDocId.isEmpty || reminderDocId.isEmpty) return;
    final gId = (beforeData?['googleEventId'] ?? '').toString().trim();
    try {
      await GoogleCalendarSyncService.deleteGoogleEventForReminder(
        userDocId: userDocId,
        reminderDocId: reminderDocId,
        googleEventId: gId.isEmpty ? null : gId,
        // Só esta ocorrência no Google — nunca a série recorrente inteira.
        tryDeleteEntireSeries: false,
      );
    } catch (_) {}
    try {
      final aId = (beforeData?['appleEventId'] ?? '').toString().trim();
      if (aId.isNotEmpty && AppleCalendarSyncService.isPlatformSupported) {
        await AppleCalendarSyncService.deleteAppleEventById(
          userDocId: userDocId,
          appleEventId: aId,
        );
      }
    } catch (_) {}
  }
}
