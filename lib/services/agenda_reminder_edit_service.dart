import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../constants/compromisso_despertador.dart';
import '../constants/field_text_limits.dart';
import '../screens/audiencia_form_page.dart';
import '../screens/compromisso_form_page.dart';
import 'audiencia_oficio_upload_service.dart';
import '../utils/agenda_delivery_reset.dart';
import 'agenda_notification_reschedule_helper.dart';
import 'agenda_scale_mirror_service.dart';
import 'apple_calendar_sync_service.dart';
import 'google_calendar_sync_service.dart';
import 'yearly_commitment_repeat_service.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// Persistência compartilhada entre Agenda e edição de espelhos em Escalas.
class AgendaReminderEditService {
  AgendaReminderEditService._();

  /// Campo que liga os compromissos criados juntos («Vários dias»).
  static const String kSeriesIdField = 'seriesId';

  static String novoSeriesId() =>
      'serie_${DateTime.now().microsecondsSinceEpoch}';

  static bool _ehAnual(Map<String, dynamic> d) =>
      d['repeatYearly'] == true ||
      d['isYearlyRepeatTemplate'] == true ||
      (d['yearlyRepeatTemplateId'] ?? '').toString().trim().isNotEmpty;

  static bool _ehCompromisso(Map<String, dynamic> d) =>
      (d['type'] ?? 'compromisso').toString().toLowerCase() == 'compromisso';

  static DateTime? _criadoEm(Map<String, dynamic> d) {
    final c = d['createdAt'];
    if (c is Timestamp) return c.toDate();
    return null;
  }

  /// Os compromissos da MESMA série do [doc] (inclui o próprio), por data.
  ///
  /// 1. `seriesId` igual (gravado em «Vários dias» desde 30/11/2026 e nas
  ///    séries antigas ao alterar «Todos»/«Este e os próximos»);
  /// 2. séries antigas sem `seriesId`: mesmo título + mesmo horário de início
  ///    + criados no mesmo minuto (o lote grava todos num só commit, com o
  ///    mesmo `createdAt`).
  /// [seriesId] = o vínculo já existente (null = série antiga ou sem série).
  static Future<
      ({
        List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
        String? seriesId,
      })> buscarSerie(QueryDocumentSnapshot<Map<String, dynamic>> doc) async {
    final data = doc.data();
    final sozinho = (
      docs: <QueryDocumentSnapshot<Map<String, dynamic>>>[doc],
      seriesId: null,
    );
    if (!_ehCompromisso(data) || _ehAnual(data)) return sozinho;
    final col = doc.reference.parent;
    final sid = (data[kSeriesIdField] ?? '').toString().trim();
    try {
      List<QueryDocumentSnapshot<Map<String, dynamic>>> lista;
      if (sid.isNotEmpty) {
        final snap = await col
            .where(kSeriesIdField, isEqualTo: sid)
            .limit(1000)
            .get()
            .timeout(const Duration(seconds: 20));
        lista = snap.docs
            .where((d) => _ehCompromisso(d.data()) && !_ehAnual(d.data()))
            .toList();
      } else {
        final titulo = (data['title'] ?? '').toString();
        final hora = (data['time'] ?? '').toString();
        final criado = _criadoEm(data);
        if (titulo.trim().isEmpty || criado == null) return sozinho;
        final snap = await col
            .where('title', isEqualTo: titulo)
            .limit(1000)
            .get()
            .timeout(const Duration(seconds: 20));
        lista = snap.docs.where((d) {
          final x = d.data();
          if (d.id == doc.id) return true;
          if (!_ehCompromisso(x) || _ehAnual(x)) return false;
          if ((x[kSeriesIdField] ?? '').toString().trim().isNotEmpty) {
            return false;
          }
          if ((x['time'] ?? '').toString() != hora) return false;
          final c = _criadoEm(x);
          return c != null && c.difference(criado).inSeconds.abs() < 60;
        }).toList();
      }
      if (!lista.any((d) => d.id == doc.id)) lista.add(doc);
      DateTime dia(QueryDocumentSnapshot<Map<String, dynamic>> d) {
        final v = d.data()['date'];
        return v is Timestamp ? v.toDate() : DateTime(1970);
      }

      lista.sort((a, b) => dia(a).compareTo(dia(b)));
      return (docs: lista, seriesId: sid.isEmpty ? null : sid);
    } catch (_) {
      return sozinho;
    }
  }

  /// Aplica a edição do [result] nos OUTROS compromissos da série
  /// ([CompromissoFormResult.serieOutros]) — cada um mantém a sua data.
  /// Espelho em Escalas, notificações e Google/Apple (só se conectados).
  static Future<int> _aplicarNosOutrosDaSerie({
    required String userDocId,
    required CompromissoFormResult result,
    required String timeStr,
    required String endTimeStr,
  }) async {
    final outros = result.serieOutros;
    if (outros.isEmpty) return 0;
    final sid = (result.serieIdGravar ?? '').trim();
    final payload = <String, dynamic>{
      'title': result.title,
      'notes': result.notes,
      'linkLocalizacao': result.linkLocalizacao,
      'contatoWhatsApp': result.contatoWhatsApp,
      'time': timeStr,
      'endTime': endTimeStr,
      'colorHex': result.colorHex,
      'updatedAt': FieldValue.serverTimestamp(),
      'reminderLeads': FieldValue.delete(),
      'notificationSoundId': FieldValue.delete(),
      'notificationDeliveryMode': FieldValue.delete(),
      ...result.despertar.campos,
      ...camposDespertadorEdicao(result.despertador),
      ...result.camposSimboloEdicao,
      if (sid.isNotEmpty) kSeriesIdField: sid,
    };
    final fs = FirebaseFirestore.instance;
    for (var i = 0; i < outros.length; i += 400) {
      final batch = fs.batch();
      for (final d in outros.skip(i).take(400)) {
        batch.update(d.reference, payload);
      }
      await batch.commit();
    }

    final gcal = await GoogleCalendarSyncService.isEnabled(userDocId);
    if (gcal) await GoogleCalendarSyncService.warmUpIfEnabled(userDocId);
    final apple = await AppleCalendarSyncService.isEnabled(userDocId);
    for (var i = 0; i < outros.length; i += 40) {
      await Future.wait(outros.skip(i).take(40).map((d) async {
        final before = Map<String, dynamic>.from(d.data());
        final ts = before['date'];
        final dia = ts is Timestamp ? ts.toDate() : result.date;
        final afterPlan = Map<String, dynamic>.from(before)..addAll(payload);
        await AgendaScaleMirrorService.upsert(
          userDocId: userDocId,
          agendaId: d.id,
          type: AgendaMirrorType.compromisso,
          label: result.title,
          date: dia,
          startHHmm: timeStr,
          endHHmm: endTimeStr,
          colorHex: result.colorHex,
          notes: result.notes,
          commitmentSymbol: result.commitmentSymbol ?? '',
        );
        await AgendaNotificationRescheduleHelper.afterReminderSave(
          userDocId: userDocId,
          reminderRef: d.reference,
          beforeData: before,
          newDate: dia,
          newTimeHHmm: timeStr,
          afterPlanSnapshot: afterPlan,
        );
        if (gcal) {
          await GoogleCalendarSyncService.syncReminderToGoogle(
            userDocId: userDocId,
            reminderDocId: d.id,
            title: result.title,
            notes: result.notes,
            date: dia,
            timeHHmm: timeStr,
            endTimeHHmm: endTimeStr,
          );
        }
        if (apple) {
          unawaited(AppleCalendarSyncService.syncReminder(
            userDocId: userDocId,
            reminderDocId: d.id,
            title: result.title,
            notes: result.notes,
            date: dia,
            timeHHmm: timeStr,
            endTimeHHmm: endTimeStr,
          ));
        }
      }));
    }
    return outros.length;
  }

  static Future<String> persistCompromissoEdit({
    required QueryDocumentSnapshot<Map<String, dynamic>> doc,
    required CompromissoFormResult result,
    required String userDocId,
  }) async {
    final beforeEdit = Map<String, dynamic>.from(doc.data());
    final timeStrSave =
        '${result.time.hour.toString().padLeft(2, '0')}:${result.time.minute.toString().padLeft(2, '0')}';
    final endTimeStrSave =
        '${result.endTime.hour.toString().padLeft(2, '0')}:${result.endTime.minute.toString().padLeft(2, '0')}';
    final scheduleChanged = AgendaDeliveryReset.reminderScheduleChanged(
      beforeEdit,
      result.date,
      timeStrSave,
    );

    final wasYearly = beforeEdit['repeatYearly'] == true ||
        beforeEdit['isYearlyRepeatTemplate'] == true ||
        (beforeEdit['yearlyRepeatTemplateId'] ?? '').toString().trim().isNotEmpty;
    final templateId =
        YearlyCommitmentRepeatService.templateIdFromReminderData(
              beforeEdit,
              doc.id,
            ) ??
            doc.id;

    if (result.repeatYearly) {
      await YearlyCommitmentRepeatService.updateYearlySeries(
        userDocId: userDocId,
        templateId: templateId,
        title: result.title,
        notes: YearlyCommitmentRepeatService.mergeUserNotesWithYearlyLine(
          userNotes: result.notes,
          month: result.date.month,
          day: result.date.day,
        ),
        anchorCalendarDay: result.date,
        startHHmm: timeStrSave,
        endHHmm: endTimeStrSave,
        colorHex: result.colorHex,
        yearlyRepeatWeekdays: result.yearlyRepeatWeekdays,
        despertar: result.despertar.toMap(),
        commitmentSymbol: result.commitmentSymbol ?? '',
      );
      return 'Compromisso anual atualizado — calendário limpo nas datas antigas, anos futuros recriados e notificações reprogramadas automaticamente.';
    }

    final isYearlyInstance =
        YearlyCommitmentRepeatService.isYearlyInstanceDocId(doc.id) ||
            YearlyCommitmentRepeatService.instanceYearFromData(
                  beforeEdit,
                  docId: doc.id,
                ) !=
                null;

    var detachedYearlyInstance = false;

    if (wasYearly && isYearlyInstance && !result.repeatYearly) {
      await YearlyCommitmentRepeatService.deleteYearlyInstanceOnly(
        userDocId: userDocId,
        instanceReminderDocId: doc.id,
        instanceData: beforeEdit,
      );
      detachedYearlyInstance = true;
    } else if (wasYearly) {
      await YearlyCommitmentRepeatService.deleteYearlySeries(
        userDocId: userDocId,
        templateId: templateId,
      );
    }

    final payload = <String, dynamic>{
      'title': result.title,
      'notes': result.notes,
      'linkLocalizacao': result.linkLocalizacao,
      'contatoWhatsApp': result.contatoWhatsApp,
      'date': Timestamp.fromDate(result.date),
      'time': timeStrSave,
      'endTime': endTimeStrSave,
      'colorHex': result.colorHex,
      'repeatYearly': false,
      'isYearlyRepeatTemplate': false,
      'yearlyRepeatTemplateId': FieldValue.delete(),
      'yearlyRepeatInstanceYear': FieldValue.delete(),
      'yearlyRepeatMonth': FieldValue.delete(),
      'yearlyRepeatDay': FieldValue.delete(),
      'updatedAt': FieldValue.serverTimestamp(),
      'reminderLeads': FieldValue.delete(),
      'notificationSoundId': FieldValue.delete(),
      'notificationDeliveryMode': FieldValue.delete(),
      // «Despertar» por item (liga/desliga + som ou só vibrar).
      ...result.despertar.campos,
    };
    final afterPlan = Map<String, dynamic>.from(beforeEdit)..addAll(payload);
    final deliveryReset = scheduleChanged ||
        AgendaDeliveryReset.reminderNotifyPlanChanged(beforeEdit, afterPlan);

    final targetRef = (wasYearly && !detachedYearlyInstance)
        ? FirebaseFirestore.instance
            .collection('users')
            .doc(userDocId)
            .collection('reminders')
            .doc()
        : (detachedYearlyInstance
            ? FirebaseFirestore.instance
                .collection('users')
                .doc(userDocId)
                .collection('reminders')
                .doc()
            : doc.reference);
    // «⏰ Despertar no horário»: doc novo só leva quando ligado; edição
    // grava ou apaga os campos.
    payload.addAll((wasYearly || detachedYearlyInstance)
        ? camposDespertadorNovo(result.despertador)
        : camposDespertadorEdicao(result.despertador));
    // Emoji/ícone: doc novo só leva quando escolhido; edição grava ou apaga.
    payload.addAll((wasYearly || detachedYearlyInstance)
        ? result.camposSimboloNovo
        : result.camposSimboloEdicao);
    final sidGravar = (result.serieIdGravar ?? '').trim();
    if (sidGravar.isNotEmpty && !wasYearly && !detachedYearlyInstance) {
      payload[kSeriesIdField] = sidGravar;
    }
    if (wasYearly || detachedYearlyInstance) {
      payload['type'] = 'compromisso';
      payload['status'] = 'EM_ABERTO';
      payload['done'] = false;
      payload['createdAt'] = FieldValue.serverTimestamp();
      await targetRef.set(payload);
    } else {
      await doc.reference.update(payload);
    }

    final agendaId = (wasYearly || detachedYearlyInstance) ? targetRef.id : doc.id;
    await AgendaScaleMirrorService.upsert(
      userDocId: userDocId,
      agendaId: agendaId,
      type: AgendaMirrorType.compromisso,
      label: result.title,
      date: result.date,
      startHHmm: timeStrSave,
      endHHmm: endTimeStrSave,
      colorHex: result.colorHex,
      notes: result.notes,
      commitmentSymbol: result.commitmentSymbol ?? '',
    );
    await AgendaNotificationRescheduleHelper.afterReminderSave(
      userDocId: userDocId,
      reminderRef: targetRef,
      beforeData: beforeEdit,
      newDate: result.date,
      newTimeHHmm: timeStrSave,
      afterPlanSnapshot: afterPlan,
    );
    // ALTERAR EM SÉRIE: os outros da série recebem as mesmas mudanças.
    final nSerie = (wasYearly || detachedYearlyInstance)
        ? 0
        : await _aplicarNosOutrosDaSerie(
            userDocId: userDocId,
            result: result,
            timeStr: timeStrSave,
            endTimeStr: endTimeStrSave,
          );
    // «Este e os próximos» numa série antiga sem `seriesId`: os dias
    // ANTERIORES ganham um vínculo próprio (só o campo — nada mais muda) e
    // continuam a editar/excluir em série entre si.
    final sidAnt = (result.serieIdAnteriores ?? '').trim();
    if (!wasYearly && !detachedYearlyInstance && sidAnt.isNotEmpty) {
      final ant = [
        for (final d in result.serieAnteriores)
          if (d.id != doc.id) d,
      ];
      if (ant.isNotEmpty) {
        final fs = FirebaseFirestore.instance;
        for (var i = 0; i < ant.length; i += 400) {
          final batch = fs.batch();
          for (final d in ant.skip(i).take(400)) {
            batch.update(d.reference, {kSeriesIdField: sidAnt});
          }
          await batch.commit();
        }
      }
    }
    if (nSerie > 0) {
      final total = nSerie + 1;
      return '$total compromissos da série atualizados (cada um no seu dia). '
          'Escalas e notificações reprogramadas automaticamente.';
    }
    return deliveryReset
        ? (detachedYearlyInstance
            ? 'Compromisso deste ano separado da série. Calendário e notificações reprogramados automaticamente.'
            : 'Compromisso atualizado. Notificações reprogramadas automaticamente para o novo dia/horário.')
        : (detachedYearlyInstance
            ? 'Compromisso deste ano separado da série.'
            : 'Compromisso atualizado.');
  }

  static Future<String> persistAudienciaEdit({
    required QueryDocumentSnapshot<Map<String, dynamic>> doc,
    required AudienciaFormResult result,
    required String userDocId,
  }) async {
    final beforeEdit = Map<String, dynamic>.from(doc.data());
    final timeStrSave =
        '${result.time.hour.toString().padLeft(2, '0')}:${result.time.minute.toString().padLeft(2, '0')}';
    final endTimeStrSave =
        '${result.endTime.hour.toString().padLeft(2, '0')}:${result.endTime.minute.toString().padLeft(2, '0')}';
    final scheduleChanged = AgendaDeliveryReset.reminderScheduleChanged(
      beforeEdit,
      result.date,
      timeStrSave,
    );

    final sei = result.numeroSei.trim();
    final oco = result.numeroOcorrencia.trim();
    final relato = normalizeAudienciaRelatoForSave(result.resumoRelato);

    final payload = <String, dynamic>{
      'type': 'audiencia',
      'title': 'Compromisso',
      'numeroSei': sei,
      'numeroOcorrencia': oco,
      'resumoRelato': relato,
      'localAudiencia': result.localAudiencia.trim(),
      'linkSalaAudiencia': result.linkSalaAudiencia.trim(),
      'date': Timestamp.fromDate(result.date),
      'time': timeStrSave,
      'endTime': endTimeStrSave,
      'colorHex': result.colorHex,
      'updatedAt': FieldValue.serverTimestamp(),
    };
    final afterPlan = Map<String, dynamic>.from(beforeEdit)..addAll(payload);
    final deliveryReset = scheduleChanged ||
        AgendaDeliveryReset.reminderNotifyPlanChanged(beforeEdit, afterPlan);

    await doc.reference.update(payload);

    await AgendaScaleMirrorService.upsert(
      userDocId: userDocId,
      agendaId: doc.id,
      type: AgendaMirrorType.audiencia,
      label: tr('Compromisso'),
      date: result.date,
      startHHmm: timeStrSave,
      endHHmm: endTimeStrSave,
      colorHex: result.colorHex,
      notes: relato,
      numeroSei: sei,
      numeroOcorrencia: oco,
    );
    await AgendaNotificationRescheduleHelper.afterReminderSave(
      userDocId: userDocId,
      reminderRef: doc.reference,
      beforeData: beforeEdit,
      newDate: result.date,
      newTimeHHmm: timeStrSave,
      afterPlanSnapshot: afterPlan,
    );

    await AudienciaOficioUploadService.applyChange(
      userDocId: userDocId,
      reminderDocId: doc.id,
      removeOficio: result.removeOficio,
      bytes: result.oficioBytes,
      fileName: result.oficioFileName,
      mime: result.oficioMime,
      extension: result.oficioExtension,
    );

    return deliveryReset
        ? 'Compromisso atualizado. Notificações reprogramadas automaticamente para o novo dia/horário.'
        : 'Compromisso atualizado.';
  }
}
