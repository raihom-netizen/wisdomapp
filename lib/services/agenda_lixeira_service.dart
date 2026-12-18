import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import 'agenda_notifications_refresher.dart';
import 'agenda_scale_mirror_service.dart';
import 'package:controle_total_premium/l10n/erro_amigavel.dart';

/// Lixeira da Agenda (padrão Controle Total, 30 dias).
/// ============================================================================
/// Só entra o que o USUÁRIO apagou (botão Excluir com confirmação): antes de
/// apagar `users/{uid}/reminders/{id}`, a cópia inteira do documento vai para
/// `users/{uid}/agenda_lixeira/c_{id}`. Rotinas do sistema (séries anuais,
/// sincronização Google/Apple, limpezas automáticas) não chamam [guardar].
///
/// O compromisso continua sendo APAGADO de `reminders` (não é soft delete):
/// listas, resumos, alertas e o Raio não precisam filtrar nada.
///
/// Formato do item:
///   colecao   'reminders'  (para onde volta)
///   docId     id original (volta com o MESMO id)
///   categoria 'compromisso' | 'audiencia'
///   titulo, data (Timestamp do compromisso), dados (o doc inteiro)
///   loteId    exclusões em sequência (até 2 min) dividem o mesmo lote
///   excluidoEm / expiraEm (30 dias)
///
/// Restaurar usa a cópia guardada; se já existe um compromisso com o mesmo id
/// é conflito — avisa e NÃO sobrescreve.
class AgendaLixeiraService {
  AgendaLixeiraService._();

  static const colecao = 'agenda_lixeira';
  static const prazo = Duration(days: 30);
  static const _janelaLote = Duration(minutes: 2);

  static String? _ultimoLote;
  static DateTime? _ultimoLoteEm;

  static CollectionReference<Map<String, dynamic>> _col(String uid) =>
      FirebaseFirestore.instance.collection('users').doc(uid).collection(colecao);

  static String _lote() {
    final agora = DateTime.now();
    final ult = _ultimoLoteEm;
    if (_ultimoLote == null || ult == null || agora.difference(ult) > _janelaLote) {
      _ultimoLote = 'l${agora.millisecondsSinceEpoch}';
    }
    _ultimoLoteEm = agora;
    return _ultimoLote!;
  }

  /// Guarda a cópia do compromisso ANTES de apagar. Não espera o servidor:
  /// a gravação entra na fila do Firestore antes da exclusão (mesmo offline).
  static Future<void> guardar({
    required String userDocId,
    required String reminderDocId,
    required Map<String, dynamic>? dados,
  }) async {
    final uid = userDocId.trim();
    final id = reminderDocId.trim();
    final d = dados;
    if (uid.isEmpty || id.isEmpty || d == null || d.isEmpty) return;
    final agora = DateTime.now();
    final tipo = (d['type'] ?? '').toString() == 'audiencia' ? 'audiencia' : 'compromisso';
    final write = _col(uid).doc('c_$id').set({
      'colecao': 'reminders',
      'docId': id,
      'categoria': tipo,
      'titulo': (d['title'] ?? '').toString(),
      if (d['date'] is Timestamp) 'data': d['date'],
      'colorHex': (d['colorHex'] ?? '').toString(),
      'dados': d,
      'loteId': _lote(),
      'excluidoEm': Timestamp.fromDate(agora),
      'expiraEm': Timestamp.fromDate(agora.add(prazo)),
      'origem': 'voce',
    });
    unawaited(write.catchError((Object _) {}));
    // Dá tempo de a escrita entrar na fila local antes da exclusão.
    try {
      await write.timeout(const Duration(milliseconds: 600));
    } catch (_) {}
  }

  /// Itens da lixeira, mais recentes primeiro.
  static Stream<List<AgendaLixeiraItem>> itens(String userDocId) {
    if (userDocId.isEmpty) return Stream.value(const []);
    return _col(userDocId)
        .orderBy('excluidoEm', descending: true)
        .limit(800)
        .snapshots()
        .map((s) => [
              for (final d in s.docs)
                if (d.data()['dados'] is Map) AgendaLixeiraItem.fromDoc(d),
            ]);
  }

  /// Restaura. Devolve `null` se voltou, ou a mensagem do problema.
  static Future<String?> restaurar(String userDocId, AgendaLixeiraItem item) async {
    final fs = FirebaseFirestore.instance;
    final ref = fs.collection('users').doc(userDocId).collection('reminders').doc(item.docId);
    try {
      final atual = await ref.get();
      if (atual.exists) {
        return '«${item.titulo}» já existe na agenda (não sobrescrevi).';
      }
    } catch (_) {}
    try {
      final dados = Map<String, dynamic>.from(item.dados)
        ..['updatedAt'] = FieldValue.serverTimestamp()
        ..['restauradoDaLixeiraEm'] = FieldValue.serverTimestamp();
      await ref.set(dados);
      await _col(userDocId).doc(item.id).delete();
      unawaited(_espelho(userDocId, item).catchError((Object _) {}));
      unawaited(AgendaNotificationsRefresher.refresh(uid: userDocId));
      return null;
    } catch (e) {
      return 'Não consegui restaurar «${item.titulo}»: ${erroAmigavel(e)}';
    }
  }

  /// Recria o espelho no calendário de Escalas (o que a exclusão apagou).
  static Future<void> _espelho(String uid, AgendaLixeiraItem item) async {
    final d = item.dados;
    final data = item.data;
    if (data == null) return;
    final ini = (d['time'] ?? '').toString().trim();
    final fim = (d['endTime'] ?? '').toString().trim();
    await AgendaScaleMirrorService.upsert(
      userDocId: uid,
      agendaId: item.docId,
      type: item.ehAudiencia ? AgendaMirrorType.audiencia : AgendaMirrorType.compromisso,
      label: item.titulo,
      date: data,
      startHHmm: ini,
      endHHmm: fim.isEmpty ? ini : fim,
      colorHex: (d['colorHex'] ?? '').toString(),
      notes: (d['notes'] ?? '').toString(),
      numeroSei: (d['numeroSei'] ?? '').toString(),
      numeroOcorrencia: (d['numeroOcorrencia'] ?? '').toString(),
    );
  }

  /// Apaga de vez (sem volta).
  static Future<int> excluirDeVez(String userDocId, Iterable<AgendaLixeiraItem> itens) async {
    var n = 0;
    var batch = FirebaseFirestore.instance.batch();
    var noLote = 0;
    for (final it in itens) {
      batch.delete(_col(userDocId).doc(it.id));
      n++;
      if (++noLote >= 400) {
        await batch.commit();
        batch = FirebaseFirestore.instance.batch();
        noLote = 0;
      }
    }
    if (noLote > 0) await batch.commit();
    return n;
  }

  /// Limpeza automática: o que passou dos 30 dias sai sozinho (chamado ao
  /// abrir a lixeira — sem função de servidor).
  static Future<void> limparExpirados(String userDocId) async {
    if (userDocId.isEmpty) return;
    try {
      final q = await _col(userDocId)
          .where('expiraEm', isLessThan: Timestamp.now())
          .limit(300)
          .get();
      if (q.docs.isEmpty) return;
      final b = FirebaseFirestore.instance.batch();
      for (final d in q.docs) {
        b.delete(d.reference);
      }
      await b.commit();
    } catch (_) {}
  }
}

/// Um item da lixeira.
class AgendaLixeiraItem {
  AgendaLixeiraItem({
    required this.id,
    required this.docId,
    required this.categoria,
    required this.titulo,
    required this.dados,
    required this.loteId,
    this.data,
    this.excluidoEm,
    this.expiraEm,
    this.colorHex = '',
  });

  factory AgendaLixeiraItem.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final m = doc.data() ?? const <String, dynamic>{};
    DateTime? ts(Object? v) => v is Timestamp ? v.toDate() : null;
    final dados = Map<String, dynamic>.from(m['dados'] as Map);
    final t = (m['titulo'] ?? dados['title'] ?? '').toString().trim();
    return AgendaLixeiraItem(
      id: doc.id,
      docId: (m['docId'] ?? '').toString(),
      categoria: (m['categoria'] ?? 'compromisso').toString(),
      titulo: t.isEmpty ? 'Compromisso' : t,
      dados: dados,
      loteId: (m['loteId'] ?? '').toString(),
      data: ts(m['data']) ?? ts(dados['date']),
      excluidoEm: ts(m['excluidoEm']),
      expiraEm: ts(m['expiraEm']),
      colorHex: (m['colorHex'] ?? dados['colorHex'] ?? '').toString(),
    );
  }

  final String id;
  final String docId;
  final String categoria;
  final String titulo;
  final Map<String, dynamic> dados;
  final String loteId;
  final DateTime? data;
  final DateTime? excluidoEm;
  final DateTime? expiraEm;
  final String colorHex;

  bool get ehAudiencia => categoria == 'audiencia';

  int get diasRestantes {
    final e = expiraEm;
    if (e == null) return 30;
    final d = e.difference(DateTime.now()).inHours / 24;
    return d <= 0 ? 0 : d.ceil();
  }
}
