import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import 'agenda_notifications_refresher.dart';
import 'yearly_commitment_repeat_service.dart';
import 'external_calendar_reminder_hooks.dart';

/// O que sai na lixeira de um item que faz parte de uma série.
enum SerieExclusaoModo {
  /// Só as ocorrências do dia tocado.
  somenteEste,

  /// O dia tocado e os seguintes (os anteriores ficam no histórico).
  aPartir,

  /// Tudo, inclusive os passados.
  todos,
}

/// Uma ocorrência (compromisso em `reminders` ou plantão em `scales`).
class SerieItem {
  const SerieItem({
    required this.id,
    required this.dia,
    required this.ano,
    this.dose = false,
    this.data = const {},
  });

  final String id;

  /// Só a data (00:00).
  final DateTime dia;

  /// Ano da ocorrência (série anual: `yearlyRepeatInstanceYear`).
  final int ano;

  /// Remédio do bot com dose já marcada (Tomei/Pulei) — histórico, não sai no
  /// «a partir».
  final bool dose;
  final Map<String, dynamic> data;
}

/// Série (ou item único) — o MESMO agrupamento do bot
/// (`functions/telegram_remover_compromisso.js`).
///
/// [tipo]: `a` série anual do app · `r` rotina/remédio do bot · `t` mesmo
/// título (lote do bot, geração automática, lançados um a um) · `s` mesmo
/// `seriesId` («Vários dias» do app) · `p` plantão.
class SerieGrupo {
  SerieGrupo({required this.chave, required this.tipo});

  final String chave;
  String tipo;
  String titulo = '';
  String hora = '';
  String modeloId = '';
  bool modeloSumiu = false;
  String rotinaId = '';
  bool remedio = false;
  String colorHex = '';
  final List<SerieItem> itens = [];

  bool get serie => tipo == 'a' || tipo == 'r' || itens.length > 1;
}

/// Agrupamento, contagem e exclusão em série (compromissos e plantões).
abstract final class SerieExclusao {
  static const int _maxOpsPorLote = 450;
  static const int _anosJanela = 9;

  // ── Texto ────────────────────────────────────────────────────────────────

  static const _de = 'áàâãäéèêëíìîïóòôõöúùûüçñ';
  static const _para = 'aaaaaeeeeiiiiooooouuuucn';
  static final _rePont = RegExp(r'''[?!.,;:"'«»()]+''');
  static final _reEsp = RegExp(r'\s+');

  /// Título normalizado (sem acento, minúsculo, sem pontuação) — o `limpar`
  /// do bot.
  static String norm(String? s) {
    final b = StringBuffer();
    for (final r in (s ?? '').toLowerCase().runes) {
      final ch = String.fromCharCode(r);
      final i = _de.indexOf(ch);
      b.write(i >= 0 ? _para[i] : ch);
    }
    return b
        .toString()
        .replaceAll(_rePont, ' ')
        .replaceAll(_reEsp, ' ')
        .trim();
  }

  static DateTime? _dataDe(Object? bruto) {
    if (bruto is Timestamp) return bruto.toDate();
    if (bruto is DateTime) return bruto;
    if (bruto is num) return DateTime.fromMillisecondsSinceEpoch(bruto.toInt());
    return null;
  }

  static DateTime soDia(DateTime d) => DateTime(d.year, d.month, d.day);

  static String _s(Object? v) => (v ?? '').toString().trim();

  // ── Compromissos (`reminders`) ───────────────────────────────────────────

  /// Entra na busca do bot: sem audiências e sem plantões.
  static bool entraCompromisso(Map<String, dynamic> x) {
    if (x['isPlantaoEscala'] == true) return false;
    final tipo = _s(x['type']).isEmpty ? 'compromisso' : _s(x['type']);
    return tipo.toLowerCase() != 'audiencia';
  }

  /// Chave crua do bot (`chaveDe`).
  static String chaveCompromisso(String id, Map<String, dynamic> x) {
    if (x['rotina'] == true) {
      final rid = _s(x['rotinaId']).isNotEmpty
          ? _s(x['rotinaId'])
          : _s(x['telegramLoteId']);
      return 'r:${rid.isNotEmpty ? rid : norm(_s(x['title']))}';
    }
    if (x['isYearlyRepeatTemplate'] == true) return 'a:$id';
    final tid = _s(x['yearlyRepeatTemplateId']);
    if (tid.isNotEmpty) return 'a:$tid';
    // «Vários dias» do app (e as metades de «Este e os próximos»): o vínculo
    // `seriesId` manda — cada metade exclui em série SÓ a sua parte, mesmo
    // com o mesmo título; sem isto a exclusão juntava tudo pelo título (ou
    // deixava a metade antiga solta quando o título mudou).
    final sid = _s(x['seriesId']);
    if (sid.isNotEmpty) return 's:$sid';
    final lote = _s(x['telegramLoteId']);
    if (lote.isNotEmpty) return 'l:$lote';
    final magic = _s(x['magicBatchId']);
    if (magic.isNotEmpty) return 'm:$magic';
    return 't:${norm(_s(x['title']))}';
  }

  /// Lê os compromissos e junta em grupos (`carregarGrupos` do bot).
  static List<SerieGrupo> agruparCompromissos(
    Iterable<(String, Map<String, dynamic>)> docs,
  ) {
    final mapa = <String, SerieGrupo>{};
    for (final (id, x) in docs) {
      if (!entraCompromisso(x)) continue;
      final chave = chaveCompromisso(id, x);
      final g = mapa.putIfAbsent(
          chave, () => SerieGrupo(chave: chave, tipo: chave.substring(0, 1)));
      if (x['remedio'] == true) g.remedio = true;
      if (g.colorHex.isEmpty) g.colorHex = _s(x['colorHex'] ?? x['color']);
      if (x['isYearlyRepeatTemplate'] == true) {
        g.modeloId = id;
        if (g.titulo.isEmpty) g.titulo = _s(x['title']);
        if (g.hora.isEmpty) g.hora = _s(x['time']);
        continue;
      }
      final d = _dataDe(x['date']);
      if (d == null) continue;
      final dia = soDia(d);
      final anoBruto = x['yearlyRepeatInstanceYear'];
      g.itens.add(SerieItem(
        id: id,
        dia: dia,
        ano: anoBruto is num ? anoBruto.toInt() : dia.year,
        dose: x['doseStatus'] != null,
        data: x,
      ));
      if (g.titulo.isEmpty) g.titulo = _s(x['title']);
      if (g.hora.isEmpty) g.hora = _s(x['time']);
    }
    // Lote do bot e geração automática viram série pelo TÍTULO (como o bot).
    for (final g in mapa.values.toList()) {
      if (g.tipo != 'l' && g.tipo != 'm') continue;
      final chaveT = 't:${norm(g.titulo)}';
      mapa.remove(g.chave);
      final alvo = mapa[chaveT];
      if (alvo != null) {
        alvo.itens.addAll(g.itens);
        if (alvo.colorHex.isEmpty) alvo.colorHex = g.colorHex;
      } else {
        final novo = SerieGrupo(chave: chaveT, tipo: 't')
          ..titulo = g.titulo
          ..hora = g.hora
          ..colorHex = g.colorHex
          ..remedio = g.remedio;
        novo.itens.addAll(g.itens);
        mapa[chaveT] = novo;
      }
    }
    final grupos = <SerieGrupo>[];
    for (final g in mapa.values) {
      if (g.tipo == 'a' && g.modeloId.isEmpty) {
        g.modeloId = g.chave.substring(2);
        g.modeloSumiu = true;
      }
      if (g.tipo == 'r') g.rotinaId = g.chave.substring(2);
      if (g.itens.isEmpty && g.modeloId.isEmpty) continue;
      g.itens.sort((a, b) => a.dia.compareTo(b.dia));
      if (g.titulo.isEmpty) g.titulo = g.tipo == 'r' ? 'Remédio' : 'Compromisso';
      grupos.add(g);
    }
    return grupos;
  }

  /// Grupo do compromisso tocado (ou `null` se ele não entra na busca).
  static SerieGrupo? grupoDoCompromisso(
    Iterable<(String, Map<String, dynamic>)> docs,
    String reminderId,
  ) {
    for (final g in agruparCompromissos(docs)) {
      if (g.itens.any((i) => i.id == reminderId)) return g;
    }
    return null;
  }

  // ── Plantões (`scales`) ──────────────────────────────────────────────────

  /// Plantão que pode entrar numa série (sem espelho da Agenda, folga de
  /// Produtividade nem o trecho automático da virada do mês).
  static bool entraPlantao(String id, Map<String, dynamic> x) {
    if (id.startsWith('agenda_')) return false;
    if (x['isAgendaMirror'] == true) return false;
    if (x['isProdutividadeFolgaMirror'] == true) return false;
    if (_s(x['autoViradaSourceId']).isNotEmpty) return false;
    if (_s(x['notes']).contains('[AUTO_VIRADA_MES:')) return false;
    return true;
  }

  static String _chavePlantao(Map<String, dynamic> x) =>
      'p:${norm(_s(x['label']))}|${_s(x['start'])}|${_s(x['end'])}';

  static String _loteDe(Map<String, dynamic> x) {
    final m = _s(x['magicBatchId']);
    if (m.isNotEmpty) return 'm:$m';
    final l = _s(x['telegramLoteId']);
    return l.isNotEmpty ? 'l:$l' : '';
  }

  /// Série do plantão tocado: mesmo nome + mesmo horário; e também os do
  /// MESMO lote (Período automático `magicBatchId`, lote do bot
  /// `telegramLoteId`) com o mesmo nome, mesmo que o horário mude.
  static SerieGrupo? grupoDoPlantao(
    Iterable<(String, Map<String, dynamic>)> docs,
    String scaleId,
  ) {
    final lista = docs.where((d) => entraPlantao(d.$1, d.$2)).toList();
    Map<String, dynamic>? alvo;
    for (final d in lista) {
      if (d.$1 == scaleId) {
        alvo = d.$2;
        break;
      }
    }
    if (alvo == null) return null;
    final chave = _chavePlantao(alvo);
    final nome = norm(_s(alvo['label']));
    final lote = _loteDe(alvo);
    final g = SerieGrupo(chave: chave, tipo: 'p')
      ..titulo = _s(alvo['label']).isEmpty ? 'Plantão' : _s(alvo['label'])
      ..hora = '${_s(alvo['start'])} às ${_s(alvo['end'])}'
      ..colorHex = _s(alvo['colorHex']);
    final vistos = <String>{};
    for (final (id, x) in lista) {
      final mesmo = _chavePlantao(x) == chave ||
          (lote.isNotEmpty && _loteDe(x) == lote && norm(_s(x['label'])) == nome);
      if (!mesmo || !vistos.add(id)) continue;
      final d = _dataDe(x['date']);
      if (d == null) continue;
      final dia = soDia(d);
      g.itens.add(SerieItem(id: id, dia: dia, ano: dia.year, data: x));
    }
    g.itens.sort((a, b) => a.dia.compareTo(b.dia));
    return g;
  }

  // ── Contagem ─────────────────────────────────────────────────────────────

  /// O que sai em cada modo (`alvoDe` do bot). [dia] = dia tocado.
  static List<SerieItem> alvo(
    SerieGrupo g,
    SerieExclusaoModo modo,
    DateTime dia,
  ) {
    final d0 = soDia(dia);
    switch (modo) {
      case SerieExclusaoModo.todos:
        return g.itens.toList();
      case SerieExclusaoModo.somenteEste:
        return g.itens.where((i) => i.dia == d0).toList();
      case SerieExclusaoModo.aPartir:
        return g.itens
            .where((i) => !i.dia.isBefore(d0) && !(g.tipo == 'r' && i.dose))
            .toList();
    }
  }

  /// «diária», «semanal», «mensal», «anual» ou «série» pelo intervalo das
  /// datas (`frequenciaDe` do bot).
  static String frequencia(SerieGrupo g) {
    if (g.tipo == 'a') return 'anual';
    final dias = g.itens.map((i) => i.dia).toSet().toList()..sort();
    if (dias.length < 2) return g.serie ? 'série' : '';
    final gaps = <int>[
      for (var k = 1; k < dias.length; k++)
        (dias[k].difference(dias[k - 1]).inHours + 12) ~/ 24,
    ]..sort();
    final mediana = gaps[gaps.length ~/ 2];
    if (mediana == 1) return 'diária';
    if (mediana == 7) return 'semanal';
    if (mediana >= 28 && mediana <= 31) return 'mensal';
    return 'série';
  }

  // ── Exclusão de compromissos (o mesmo caminho do bot) ────────────────────

  static CollectionReference<Map<String, dynamic>> _rem(
          FirebaseFirestore db, String uid) =>
      db.collection('users').doc(uid).collection('reminders');

  static CollectionReference<Map<String, dynamic>> _sc(
          FirebaseFirestore db, String uid) =>
      db.collection('users').doc(uid).collection('scales');

  static Future<void> _emLotes<T>(
    FirebaseFirestore db,
    List<T> itens,
    int opsPorItem,
    void Function(WriteBatch b, T x) fn,
  ) async {
    final tam = (_maxOpsPorLote ~/ opsPorItem).clamp(1, _maxOpsPorLote);
    for (var i = 0; i < itens.length; i += tam) {
      final b = db.batch();
      for (final x in itens.skip(i).take(tam)) {
        fn(b, x);
      }
      await b.commit();
    }
  }

  /// Lê os compromissos do usuário e devolve o grupo do [reminderId].
  static Future<SerieGrupo?> carregarGrupoCompromisso({
    required String userDocId,
    required String reminderId,
    FirebaseFirestore? db,
  }) async {
    final fs = db ?? FirebaseFirestore.instance;
    final snap = await _rem(fs, userDocId).get();
    return grupoDoCompromisso(
      snap.docs.map((d) => (d.id, d.data())),
      reminderId,
    );
  }

  /// Remove (espelho `scales/agenda_{id}` → `reminders/{id}`
  /// → avisos). Remédio do bot não vai para a lixeira (como no bot).
  static Future<int> _removerIds(
    FirebaseFirestore db,
    String uid,
    List<SerieItem> itens, {
    required bool marcar,
  }) async {
    final porId = <String, SerieItem>{for (final i in itens) i.id: i};
    final ids = porId.keys.where((id) => id.isNotEmpty).toList();
    if (ids.isEmpty) return 0;
    await _emLotes<String>(db, ids, 2, (b, id) {
      b.delete(_sc(db, uid).doc('agenda_$id'));
      b.delete(_rem(db, uid).doc(id));
    });
    // Google/Apple Agenda: o mesmo gancho da exclusão unitária (em segundo
    // plano para não segurar a tela).
    unawaited(() async {
      for (final id in ids) {
        await ExternalCalendarReminderHooks.beforeReminderDelete(
          userDocId: uid,
          reminderDocId: id,
          beforeData: porId[id]?.data,
        );
      }
    }());
    unawaited(AgendaNotificationsRefresher.refresh(uid: uid));
    return ids.length;
  }

  /// Ocorrências que ficam sem a série anual viram compromissos avulsos.
  static Future<void> _desvincularAnual(
      FirebaseFirestore db, String uid, List<SerieItem> itens) {
    final del = FieldValue.delete();
    return _emLotes<SerieItem>(db, itens, 1, (b, it) {
      b.set(
        _rem(db, uid).doc(it.id),
        {
          'type': 'compromisso',
          'repeatYearly': false,
          'isYearlyRepeatTemplate': false,
          'yearlyRepeatTemplateId': del,
          'yearlyRepeatInstanceYear': del,
          'yearlyRepeatMonth': del,
          'yearlyRepeatDay': del,
          // Fora de `yearly_repeat_instance`: o reparo de série órfã não
          // recria a série a partir destas.
          'source': 'yearly_repeat_encerrada',
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
    });
  }

  static Future<void> _apagarModeloAnual(
    FirebaseFirestore db,
    String uid,
    String tid,
    DateTime agora,
    Set<String> manterIds,
  ) async {
    if (tid.isEmpty) return;
    final manter = {for (final id in manterIds) 'agenda_$id'};
    final refs = <DocumentReference<Map<String, dynamic>>>[
      _sc(db, uid).doc('agenda_$tid'),
    ];
    for (var y = agora.year - 3; y <= agora.year + _anosJanela; y++) {
      final id = 'agenda_${tid}_y$y';
      if (!manter.contains(id)) refs.add(_sc(db, uid).doc(id));
    }
    refs.add(_rem(db, uid).doc(tid));
    await _emLotes<DocumentReference<Map<String, dynamic>>>(
        db, refs, 1, (b, r) => b.delete(r));
  }

  static Future<void> _ajustarRotina(
    FirebaseFirestore db,
    String uid,
    SerieGrupo g,
    SerieExclusaoModo modo,
    DateTime corte,
    DateTime agora,
  ) async {
    if (g.rotinaId.isEmpty) return;
    final hoje = soDia(agora);
    final campos = (modo == SerieExclusaoModo.todos || !corte.isAfter(hoje))
        ? {'ativo': false, 'paradoEm': DateTime.now().millisecondsSinceEpoch}
        : {'ateMs': corte.millisecondsSinceEpoch - 1};
    try {
      await db
          .collection('users')
          .doc(uid)
          .collection('settings')
          .doc('bot_rotinas')
          .set({
        'mapa': {g.rotinaId: campos}
      }, SetOptions(merge: true));
    } catch (_) {}
  }

  /// Executa a remoção da série de compromissos (`executar` do bot).
  /// Devolve quantos saíram.
  static Future<int> executarCompromissos({
    required String userDocId,
    required SerieGrupo grupo,
    required SerieExclusaoModo modo,
    required DateTime dia,
    FirebaseFirestore? db,
    DateTime? agora,
  }) async {
    final fs = db ?? FirebaseFirestore.instance;
    final now = agora ?? DateTime.now();
    final g = grupo;
    final marcar = g.tipo != 'r';
    final sai = alvo(g, modo, dia);
    // Série anual do WisdomApp: a regra própria do app (inclui série por dia
    // da semana, que exclui a DATA e não o ano inteiro).
    if (g.tipo == 'a' && !g.modeloSumiu && g.modeloId.isNotEmpty &&
        modo != SerieExclusaoModo.aPartir) {
      if (sai.isEmpty && modo == SerieExclusaoModo.somenteEste) return 0;
      unawaited(() async {
        for (final it in sai) {
          await ExternalCalendarReminderHooks.beforeReminderDelete(
            userDocId: userDocId,
            reminderDocId: it.id,
            beforeData: it.data,
          );
        }
      }());
      if (modo == SerieExclusaoModo.todos) {
        await YearlyCommitmentRepeatService.deleteYearlySeries(
          userDocId: userDocId,
          templateId: g.modeloId,
        );
      } else {
        for (final it in sai) {
          await YearlyCommitmentRepeatService.deleteYearlyInstanceOnly(
            userDocId: userDocId,
            instanceReminderDocId: it.id,
            instanceData: it.data,
          );
        }
      }
      unawaited(AgendaNotificationsRefresher.refresh(uid: userDocId));
      return sai.length;
    }
    if (modo == SerieExclusaoModo.somenteEste) {
      if (sai.isEmpty) return 0;
      if (g.tipo == 'a' && !g.modeloSumiu && g.modeloId.isNotEmpty) {
        // O app não recria o ano excluído.
        try {
          await _rem(fs, userDocId).doc(g.modeloId).set({
            'yearlyRepeatExcludedYears':
                FieldValue.arrayUnion(sai.map((i) => i.ano).toSet().toList()),
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
        } catch (_) {}
      }
      return _removerIds(fs, userDocId, sai, marcar: marcar);
    }
    final n = await _removerIds(fs, userDocId, sai, marcar: marcar);
    final sairam = {for (final i in sai) i.id};
    final ficam = g.itens.where((i) => !sairam.contains(i.id)).toList();
    if (g.tipo == 'a') {
      if (modo != SerieExclusaoModo.todos && ficam.isNotEmpty) {
        await _desvincularAnual(fs, userDocId, ficam);
      }
      await _apagarModeloAnual(
        fs,
        userDocId,
        g.modeloId,
        now,
        modo == SerieExclusaoModo.todos ? {} : {for (final i in ficam) i.id},
      );
    }
    if (g.tipo == 'r') {
      await _ajustarRotina(fs, userDocId, g, modo, soDia(dia), now);
    }
    return n;
  }
}
