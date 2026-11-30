import 'package:flutter/foundation.dart' show debugPrint;

import 'apple_calendar_sync_service.dart';
import 'google_calendar_sync_service.dart';

/// Resultado agregado da sync Google + Apple.
class ExternalCalendarSyncResult {
  const ExternalCalendarSyncResult({
    this.googlePushed = 0,
    this.googlePulled = 0,
    this.applePulled = 0,
    this.googleRemoved = 0,
    this.appleRemoved = 0,
    this.skipped = false,
    this.googleAtivo = false,
    this.appleAtivo = false,
  });

  final int googlePushed;
  final int googlePulled;
  final int applePulled;

  /// Compromissos do app removidos porque o evento foi apagado no Google/Apple.
  final int googleRemoved;
  final int appleRemoved;
  final bool skipped;

  /// Calendários que estavam conectados nesta rodada.
  final bool googleAtivo;
  final bool appleAtivo;

  /// Nenhum calendário conectado: nada foi puxado nem enviado.
  bool get nenhumConectado => !skipped && !googleAtivo && !appleAtivo;

  int get totalRemoved => googleRemoved + appleRemoved;

  int get totalPulled => googlePulled + applePulled;
  int get totalPushed => googlePushed;

  bool get hadChanges => totalPulled > 0 || totalPushed > 0 || totalRemoved > 0;
}

/// Orquestra sync WisdomApp ↔ Google / Apple Calendar.
///
/// - App → calendário: hooks ao criar/editar.
/// - Calendário → app: importa novos do Google; Apple só atualiza overlay.
/// - Só age em quem está CONECTADO; desconectou → para no próximo passo.
///
/// Chamado no agendamento 00h/12h, catch-up e no botão «Sincronizar».
class ExternalCalendarBidirectionalSync {
  ExternalCalendarBidirectionalSync._();

  static String? _lastUid;
  static DateTime? _lastRunAt;
  static Future<ExternalCalendarSyncResult>? _inFlight;

  static const Duration autoMinInterval = Duration(seconds: 45);

  /// Janela padrão (agendada): mês civil atual + 3.
  static const int monthsBack = 0;
  static const int monthsForward = 3;

  static Future<ExternalCalendarSyncResult> runIfDue(String userDocId) {
    return _run(userDocId, force: false);
  }

  /// [focusMonth]: sync RÁPIDA só do período visível ± 1 mês (botão
  /// «Sincronizar agora» da Agenda). Sem ele: janela padrão.
  static Future<ExternalCalendarSyncResult> runNow(
    String userDocId, {
    DateTime? focusMonth,
  }) {
    return _run(userDocId, force: true, focusMonth: focusMonth);
  }

  static Future<ExternalCalendarSyncResult> _run(
    String userDocId, {
    required bool force,
    DateTime? focusMonth,
  }) async {
    if (userDocId.isEmpty) {
      return const ExternalCalendarSyncResult(skipped: true);
    }

    if (_inFlight != null) return _inFlight!;

    final now = DateTime.now();
    if (!force &&
        _lastUid == userDocId &&
        _lastRunAt != null &&
        now.difference(_lastRunAt!) < autoMinInterval) {
      return const ExternalCalendarSyncResult(skipped: true);
    }

    _inFlight = _execute(userDocId, focusMonth: focusMonth).whenComplete(() {
      _inFlight = null;
      _lastUid = userDocId;
      _lastRunAt = DateTime.now();
    });
    return _inFlight!;
  }

  static Future<ExternalCalendarSyncResult> _execute(
    String userDocId, {
    DateTime? focusMonth,
  }) async {
    var gPush = 0, gPull = 0, aPull = 0, gRem = 0, aRem = 0;
    final anchor = focusMonth ?? DateTime.now();
    final back = focusMonth != null ? 1 : monthsBack;
    final forward = focusMonth != null ? 1 : monthsForward;
    final janelaIni = DateTime(anchor.year, anchor.month - back, 1);
    final janelaFim =
        DateTime(anchor.year, anchor.month + forward + 1, 0, 23, 59, 59);

    final gOn = await GoogleCalendarSyncService.isEnabled(userDocId);
    final aOn = AppleCalendarSyncService.isPlatformSupported &&
        await AppleCalendarSyncService.isEnabled(userDocId);

    if (gOn) {
      try {
        final g = await GoogleCalendarSyncService.syncBidirectionalNow(
          userDocId: userDocId,
          monthsBack: back,
          monthsForward: forward,
          anchor: anchor,
        );
        gPush = g.pushed;
        gPull = g.pulled;
        // Integração total: apagou no Google → sai do app.
        gRem = await GoogleCalendarSyncService.removeLocalForDeletedGoogleEvents(
          userDocId: userDocId,
          from: janelaIni,
          to: janelaFim,
        );
        await GoogleCalendarSyncService.marcarUltimaSync(userDocId);
      } catch (e, st) {
        debugPrint('ExternalCalendarBidirectionalSync Google: $e\n$st');
      }
    }

    if (aOn) {
      try {
        await AppleCalendarSyncService.warmUpIfEnabled(userDocId);
        final lotes = await Future.wait([
          for (var i = -back; i <= forward; i++)
            AppleCalendarSyncService.fetchEventsForMonth(
              DateTime(anchor.year, anchor.month + i, 1),
              userDocId: userDocId,
            ),
        ]);
        aPull = lotes.fold<int>(0, (s, l) => s + l.length);
        // Integração total: apagou no iPhone → sai do app.
        aRem = await AppleCalendarSyncService.removeLocalForDeletedAppleEvents(
          userDocId: userDocId,
          from: janelaIni,
          to: janelaFim,
        );
        await AppleCalendarSyncService.marcarUltimaSync(userDocId);
      } catch (e, st) {
        debugPrint('ExternalCalendarBidirectionalSync Apple: $e\n$st');
      }
    }

    return ExternalCalendarSyncResult(
      googlePushed: gPush,
      googlePulled: gPull,
      applePulled: aPull,
      googleRemoved: gRem,
      appleRemoved: aRem,
      googleAtivo: gOn,
      appleAtivo: aOn,
    );
  }
}
