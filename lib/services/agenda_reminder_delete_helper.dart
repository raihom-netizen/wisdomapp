import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';

import 'agenda_lixeira_service.dart';
import 'agenda_notifications_refresher.dart';
import 'agenda_scale_mirror_service.dart';
import 'external_calendar_reminder_hooks.dart';
import 'serie_exclusao_service.dart';
import 'yearly_commitment_repeat_service.dart';
import '../widgets/escolha_tela_cheia.dart';
import '../widgets/serie_exclusao_preview.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';
import 'package:controle_total_premium/l10n/erro_amigavel.dart';

/// Escopo da exclusão de compromisso com repetição anual.
enum AgendaYearlyDeleteScope {
  cancel,
  thisYearOnly,
  allYears,
}

/// Apaga anexos de audiência no Storage (ofício, etc.).
Future<void> deleteAudienciaStorageForReminder({
  required String userDocId,
  required String reminderDocId,
}) async {
  if (userDocId.isEmpty || reminderDocId.isEmpty) return;
  try {
    final pref = FirebaseStorage.instance
        .ref('users/$userDocId/audiencias/$reminderDocId');
    final list = await pref.listAll();
    for (final it in list.items) {
      await it.delete();
    }
    for (final p in list.prefixes) {
      final sub = await p.listAll();
      for (final it in sub.items) {
        await it.delete();
      }
    }
  } catch (_) {}
}

/// Pergunta: remover só este ano ou toda a série anual.
Future<AgendaYearlyDeleteScope> askYearlyDeleteScope(
  BuildContext context, {
  required int? instanceYear,
  required String title,
}) async {
  final yearLabel = instanceYear != null ? ' de $instanceYear' : '';
  final choice = await mostrarEscolhaTelaCheia<AgendaYearlyDeleteScope>(
    context,
    titulo: tr('Excluir compromisso anual'),
    subtitulo: '«$title»$yearLabel',
    icone: Icons.event_repeat_rounded,
    cor: const Color(0xFF7C3AED),
    mensagem: '«$title»$yearLabel faz parte de uma série que repete todo ano.\n\n'
        'Escolha o que sai da Agenda:',
    rodape: 'Sai também do calendário de Escalas e dos avisos.',
    opcoes: [
      EscolhaOpcao(
        valor: AgendaYearlyDeleteScope.thisYearOnly,
        titulo: 'Só este ano${instanceYear != null ? ' ($instanceYear)' : ''}',
        subtitulo: tr('Os outros anos continuam na agenda.'),
        icone: Icons.event_busy_rounded,
        cor: const Color(0xFF0EA5E9),
      ),
      EscolhaOpcao(
        valor: AgendaYearlyDeleteScope.allYears,
        titulo: tr('Todos os anos'),
        subtitulo: tr('Cancela a repetição: a série inteira sai da agenda.'),
        icone: Icons.delete_sweep_rounded,
        cor: Color(0xFFB91C1C),
        destaque: true,
      ),
      EscolhaOpcao(
        valor: AgendaYearlyDeleteScope.cancel,
        titulo: tr('Cancelar'),
        subtitulo: tr('Não excluir nada'),
        icone: Icons.close_rounded,
        cor: Color(0xFF475569),
      ),
    ],
  );
  return choice ?? AgendaYearlyDeleteScope.cancel;
}

/// Remove lembrete na Agenda + espelho em Escalas (sem diálogo).
Future<bool> deleteAgendaReminderCore({
  required String userDocId,
  required String reminderDocId,
  required bool isAudiencia,
  Map<String, dynamic>? beforeDataConhecido,
  bool paraLixeira = false,
}) async {
  if (userDocId.isEmpty || reminderDocId.isEmpty) return false;
  try {
    // Google Agenda / Calendário do iPhone: apaga lá também (igual ao
    // Controle Total). Lê o vínculo ANTES de apagar o documento.
    var antes = beforeDataConhecido;
    if (antes == null) {
      try {
        antes = (await FirebaseFirestore.instance
                .collection('users')
                .doc(userDocId)
                .collection('reminders')
                .doc(reminderDocId)
                .get())
            .data();
      } catch (_) {}
    }
    // Exclusão feita pela PESSOA: a cópia vai para a Lixeira (30 dias).
    if (paraLixeira) {
      await AgendaLixeiraService.guardar(
        userDocId: userDocId,
        reminderDocId: reminderDocId,
        dados: antes,
      );
    }
    unawaited(ExternalCalendarReminderHooks.beforeReminderDelete(
      userDocId: userDocId,
      reminderDocId: reminderDocId,
      beforeData: antes,
    ));
    if (isAudiencia) {
      await deleteAudienciaStorageForReminder(
        userDocId: userDocId,
        reminderDocId: reminderDocId,
      );
    }
    await FirebaseFirestore.instance
        .collection('users')
        .doc(userDocId)
        .collection('reminders')
        .doc(reminderDocId)
        .delete();
    await AgendaScaleMirrorService.delete(
      userDocId: userDocId,
      agendaId: reminderDocId,
    );
    unawaited(AgendaNotificationsRefresher.refresh(uid: userDocId));
    return true;
  } catch (_) {
    return false;
  }
}

/// Exclusão em lote (Agenda → calendário Escalas via espelho).
Future<int> deleteAgendaRemindersBatch({
  required BuildContext context,
  required String userDocId,
  required List<({String id, bool isAudiencia, Map<String, dynamic>? data})>
      items,
  required String confirmTitle,
  required String confirmMessage,
}) async {
  if (items.isEmpty || userDocId.isEmpty) return 0;
  final ok = await confirmarTelaCheia(
    context,
    titulo: confirmTitle,
    mensagem: confirmMessage,
    rotuloConfirmar: items.length == 1
        ? 'Excluir 1 compromisso'
        : 'Excluir ${items.length} compromissos',
    subConfirmar: 'Vão para a Lixeira da Agenda (30 dias).',
    rodape: 'Compromissos comuns podem ser restaurados pela Lixeira. '
        'Séries anuais são recriadas pela própria série.',
  );
  if (!ok || !context.mounted) return 0;

  var n = 0;
  for (final it in items) {
    final okOne = await _deleteOneInBatch(
      context: context,
      userDocId: userDocId,
      reminderDocId: it.id,
      isAudiencia: it.isAudiencia,
      data: it.data,
    );
    if (okOne) n++;
  }
  if (context.mounted && n > 0) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          n == 1 ? tr('1 item excluído.') : tr('{0} itens excluídos.', [n]),
        ),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }
  return n;
}

Future<bool> _deleteOneInBatch({
  required BuildContext context,
  required String userDocId,
  required String reminderDocId,
  required bool isAudiencia,
  Map<String, dynamic>? data,
}) async {
  if (!isAudiencia &&
      data != null &&
      YearlyCommitmentRepeatService.isYearlyRepeatEntry(data)) {
    final scope = await askYearlyDeleteScope(
      context,
      instanceYear: YearlyCommitmentRepeatService.instanceYearFromData(
        data,
        docId: reminderDocId,
      ),
      title: (data['title'] ?? 'Compromisso').toString(),
    );
    if (!context.mounted || scope == AgendaYearlyDeleteScope.cancel) {
      return false;
    }
    if (scope == AgendaYearlyDeleteScope.allYears) {
      final tid = YearlyCommitmentRepeatService.templateIdFromReminderData(
        data,
        reminderDocId,
      );
      if (tid != null) {
        await YearlyCommitmentRepeatService.deleteYearlySeries(
          userDocId: userDocId,
          templateId: tid,
        );
        return true;
      }
    }
    await YearlyCommitmentRepeatService.deleteYearlyInstanceOnly(
      userDocId: userDocId,
      instanceReminderDocId: reminderDocId,
      instanceData: data,
    );
    return true;
  }
  return deleteAgendaReminderCore(
    userDocId: userDocId,
    reminderDocId: reminderDocId,
    isAudiencia: isAudiencia,
    beforeDataConhecido: data,
    paraLixeira: true,
  );
}

/// Exclusão de compromisso com a prévia moderna (igual ao Controle Total).
///
/// Série (anual, lote, o mesmo título em outras datas) → «Somente este dia»,
/// «A partir desta data» ou «Todos», com a quantidade e o período. Único →
/// confirmação simples. Apaga também no Google Agenda.
///
/// Devolve `true` se removeu, `false` se cancelou/falhou e `null` quando a
/// série não pôde ser lida e o item é de série anual (segue o fluxo antigo).
Future<bool?> excluirCompromissoComPrevia({
  required BuildContext context,
  required String userDocId,
  required String reminderDocId,
  Map<String, dynamic>? reminderData,
}) async {
  if (userDocId.isEmpty || reminderDocId.isEmpty) return false;
  final data = reminderData ?? const <String, dynamic>{};
  final titulo = (data['title'] ?? '').toString().trim().isNotEmpty
      ? (data['title']).toString().trim()
      : 'Compromisso';
  final ts = data['date'];
  final dia = ts is Timestamp ? ts.toDate() : DateTime.now();
  var falhouLeitura = false;
  final escolha = await showSerieExclusaoPreview(
    context,
    titulo: titulo,
    hora: (data['time'] ?? '').toString(),
    dia: dia,
    cor: serieExclusaoCorDoHex((data['colorHex'] ?? data['color'])?.toString()),
    carregar: () async {
      try {
        return await SerieExclusao.carregarGrupoCompromisso(
          userDocId: userDocId,
          reminderId: reminderDocId,
        );
      } catch (_) {
        falhouLeitura = true;
        return null;
      }
    },
  );
  if (escolha == null || !context.mounted) return false;

  if (escolha.unico) {
    if (falhouLeitura && YearlyCommitmentRepeatService.isYearlyRepeatEntry(data)) {
      return null;
    }
    final ok = await deleteAgendaReminderCore(
      userDocId: userDocId,
      reminderDocId: reminderDocId,
      isAudiencia: false,
      beforeDataConhecido: reminderData,
      paraLixeira: true,
    );
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(ok ? tr('Compromisso excluído.') : tr('Erro ao excluir.')),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
    return ok;
  }

  try {
    // Série comum (não anual): cada compromisso que sai vai para a Lixeira.
    // Série anual fica de fora — a própria série recria as ocorrências.
    if (escolha.grupo!.tipo != 'a') {
      for (final it in SerieExclusao.alvo(escolha.grupo!, escolha.modo, dia)) {
        await AgendaLixeiraService.guardar(
          userDocId: userDocId,
          reminderDocId: it.id,
          dados: it.data.isEmpty && it.id == reminderDocId ? reminderData : it.data,
        );
      }
    }
    final n = await SerieExclusao.executarCompromissos(
      userDocId: userDocId,
      grupo: escolha.grupo!,
      modo: escolha.modo,
      dia: dia,
    );
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(n == 1 ? tr('1 compromisso removido.') : tr('{0} compromissos removidos.', [n])),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
    return n > 0;
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr('Erro ao excluir: {0}', [erroAmigavel(e)])),
          backgroundColor: const Color(0xFFB91C1C),
        ),
      );
    }
    return false;
  }
}

/// Remove lembrete na Agenda e o espelho em Escalas; tenta apagar anexos no Storage (audiência).
Future<bool> deleteAgendaReminder({
  required BuildContext context,
  required String userDocId,
  required String reminderDocId,
  required bool isAudiencia,
  Map<String, dynamic>? reminderData,
}) async {
  Map<String, dynamic>? data = reminderData;
  if (data == null && userDocId.isNotEmpty) {
    try {
      final snap = await FirebaseFirestore.instance
          .collection('users')
          .doc(userDocId)
          .collection('reminders')
          .doc(reminderDocId)
          .get();
      data = snap.data();
    } catch (_) {}
  }

  // Compromisso: prévia moderna (série → só este dia / a partir / todos;
  // único → confirmação simples). `null` = não deu para ler a série de um
  // compromisso anual: segue a pergunta antiga «só este ano / todos os anos».
  if (!isAudiencia && context.mounted) {
    final r = await excluirCompromissoComPrevia(
      context: context,
      userDocId: userDocId,
      reminderDocId: reminderDocId,
      reminderData: data,
    );
    if (r != null) return r;
    if (!context.mounted) return false;
  }

  if (!isAudiencia &&
      data != null &&
      YearlyCommitmentRepeatService.isYearlyRepeatEntry(data)) {
    final scope = await askYearlyDeleteScope(
      context,
      instanceYear: YearlyCommitmentRepeatService.instanceYearFromData(
        data,
        docId: reminderDocId,
      ),
      title: (data['title'] ?? 'Compromisso').toString().trim().isEmpty
          ? 'Compromisso'
          : (data['title'] ?? 'Compromisso').toString(),
    );
    if (!context.mounted || scope == AgendaYearlyDeleteScope.cancel) {
      return false;
    }
    try {
      if (scope == AgendaYearlyDeleteScope.allYears) {
        final tid = YearlyCommitmentRepeatService.templateIdFromReminderData(
          data,
          reminderDocId,
        );
        if (tid == null) return false;
        await YearlyCommitmentRepeatService.deleteYearlySeries(
          userDocId: userDocId,
          templateId: tid,
        );
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                tr('Série anual removida (todos os anos, Agenda e Escalas).'),
              ),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
        return true;
      }
      await YearlyCommitmentRepeatService.deleteYearlyInstanceOnly(
        userDocId: userDocId,
        instanceReminderDocId: reminderDocId,
        instanceData: data,
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr('Ocorrência deste ano removida (Agenda e calendário de Escalas).'),
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return true;
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr('Erro ao excluir: {0}', [erroAmigavel(e)])),
            backgroundColor: const Color(0xFFB91C1C),
          ),
        );
      }
      return false;
    }
  }

  final ok = await confirmarTelaCheia(
    context,
    titulo: tr('Excluir da Agenda?'),
    mensagem: isAudiencia
        ? 'A audiência e o espelho no calendário de Escalas serão removidos.'
        : 'O compromisso e o espelho no calendário de Escalas serão removidos.',
    rotuloConfirmar: 'Excluir',
    subConfirmar: 'Vai para a Lixeira da Agenda — dá para restaurar por 30 dias.',
  );
  if (!ok || !context.mounted) return false;

  try {
    final okCore = await deleteAgendaReminderCore(
      userDocId: userDocId,
      reminderDocId: reminderDocId,
      isAudiencia: isAudiencia,
      beforeDataConhecido: data,
      paraLixeira: true,
    );
    if (!okCore) throw Exception('Falha ao excluir');

    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr('Compromisso excluído.')),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      );
    }
    return true;
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr('Erro ao excluir: {0}', [erroAmigavel(e)])),
          backgroundColor: const Color(0xFFB91C1C),
        ),
      );
    }
    return false;
  }
}
