import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../utils/firestore_user_doc_id.dart';
import 'package:controle_total_premium/utils/firestore_offline_ext.dart';
import 'user_backup_format.dart';

/// Progresso de um backup/restauração para mostrar na tela.
class BackupProgresso {
  const BackupProgresso({
    required this.etapa,
    required this.total,
    required this.rotulo,
    this.itens = 0,
  });

  /// Coleção atual (1..total).
  final int etapa;
  final int total;
  final String rotulo;

  /// Itens já lidos/gravados até agora.
  final int itens;

  double get fracao => total <= 0 ? 0 : (etapa / total).clamp(0.0, 1.0);
}

/// Botão «Cancelar»: checado entre um lote e outro.
class BackupCancelamento {
  bool _cancelado = false;
  bool get cancelado => _cancelado;
  void cancelar() => _cancelado = true;

  void checar() {
    if (_cancelado) throw const BackupCanceladoException();
  }
}

class BackupCanceladoException implements Exception {
  const BackupCanceladoException();
  @override
  String toString() => 'Cancelado pelo usuário.';
}

/// Serviço para o usuário exportar seus próprios dados (backup local).
///
/// Para não travar o app:
/// - lê coleção por coleção, em páginas de [BackupFormato.tamanhoPagina]
///   documentos (`orderBy(documentId)` + `startAfterDocument`), devolvendo a vez
///   para a interface entre uma página e outra;
/// - leitura pelo `getOffline()` do projeto: sem rede usa o cache local do
///   Firestore; com rede vai ao servidor (o cache só tem o que este aparelho já
///   abriu — usar o cache com rede gerava backup incompleto);
/// - uma coleção negada (permission-denied) ou com erro é PULADA e registrada em
///   `skipped` — nunca derruba a exportação inteira;
/// - o JSON é montado fora da thread principal (`compute`) no Android/iOS/
///   desktop; na web (sem isolate) é montado em partes, uma coleção por vez.
class UserBackupService {
  UserBackupService({FirebaseFirestore? db})
      : _db = db ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  /// Gera o mapa com todos os dados do usuário para exportação.
  Future<Map<String, dynamic>> exportUserData(
    String uid, {
    void Function(BackupProgresso p)? onProgresso,
    BackupCancelamento? cancelamento,
  }) async {
    final id = firestoreUserDocIdForAppShell(uid);
    final userRef = _db.collection('users').doc(id);
    final colecoes = <String, List<Map<String, Object?>>>{};
    final puladas = <Map<String, String>>[];

    Map<String, Object?>? perfil;
    try {
      final userSnap = await userRef.getOffline();
      if (userSnap.exists) perfil = mapaParaJson(userSnap.data()!);
    } catch (e) {
      puladas.add({'colecao': 'profile', 'motivo': _motivo(e)});
    }

    // Ids dos pais, para ler as subcoleções aninhadas (goals → contributions).
    final idsPorColecao = <String, List<String>>{};
    final total = kColecoesBackup.length;
    var itens = 0;

    for (var i = 0; i < total; i++) {
      final c = kColecoesBackup[i];
      cancelamento?.checar();
      onProgresso?.call(BackupProgresso(
          etapa: i + 1, total: total, rotulo: c.rotulo, itens: itens));
      final lista = <Map<String, Object?>>[];
      try {
        if (c.pai == null) {
          final ids = <String>[];
          await _lerPaginado(userRef.collection(c.nome), cancelamento,
              (doc) {
            if (c.nome == 'settings' && kSettingsForaDoBackup.contains(doc.id)) {
              return;
            }
            ids.add(doc.id);
            lista.add({'id': doc.id, ...mapaParaJson(doc.data())});
          });
          idsPorColecao[c.nome] = ids;
        } else {
          for (final paiId in idsPorColecao[c.pai] ?? const <String>[]) {
            await _lerPaginado(
                userRef.collection(c.pai!).doc(paiId).collection(c.nome),
                cancelamento, (doc) {
              lista.add({
                'id': doc.id,
                '_parentId': paiId,
                ...mapaParaJson(doc.data()),
              });
            });
          }
        }
        colecoes[c.chave] = lista;
        itens += lista.length;
      } on BackupCanceladoException {
        rethrow;
      } catch (e) {
        // Coleção negada/indisponível: pula e segue com as outras.
        puladas.add({'colecao': c.chave, 'motivo': _motivo(e)});
        debugPrint('[Backup] pulou ${c.chave}: $e');
      }
    }

    return {
      'app': 'WisdomApp',
      'formatVersion': BackupFormato.versaoAtual,
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'uid': id,
      'counts': {for (final e in colecoes.entries) e.key: e.value.length},
      'skipped': puladas,
      'profile': perfil,
      'collections': colecoes,
    };
  }

  Future<void> _lerPaginado(
    CollectionReference<Map<String, dynamic>> col,
    BackupCancelamento? cancelamento,
    void Function(QueryDocumentSnapshot<Map<String, dynamic>> doc) cadaDoc,
  ) async {
    DocumentSnapshot<Map<String, dynamic>>? ultimo;
    while (true) {
      cancelamento?.checar();
      Query<Map<String, dynamic>> q = col
          .orderBy(FieldPath.documentId)
          .limit(BackupFormato.tamanhoPagina);
      if (ultimo != null) q = q.startAfterDocument(ultimo);
      final snap = await q.getOffline();
      for (final d in snap.docs) {
        cadaDoc(d);
      }
      // Devolve a vez para a interface entre uma página e outra.
      await Future<void>.delayed(Duration.zero);
      if (snap.docs.length < BackupFormato.tamanhoPagina) break;
      ultimo = snap.docs.last;
    }
  }

  static String _motivo(Object e) {
    if (e is FirebaseException) return e.code;
    return e.toString().split('\n').first;
  }

  /// Retorna o JSON do backup como string (para download/share).
  Future<String> exportUserDataAsJson(
    String uid, {
    void Function(BackupProgresso p)? onProgresso,
    BackupCancelamento? cancelamento,
  }) async {
    final data = await exportUserData(uid,
        onProgresso: onProgresso, cancelamento: cancelamento);
    cancelamento?.checar();
    return codificarBackupJson(data);
  }
}

String _codificar(Map<String, dynamic> data) => jsonEncode(data);

/// JSON do backup sem travar a interface.
///
/// Backup pequeno (até ~1.500 itens) é montado na hora — abrir um isolate
/// custaria mais que o próprio trabalho.
Future<String> codificarBackupJson(Map<String, dynamic> data) async {
  var itens = 0;
  final counts = data['counts'];
  if (counts is Map) {
    for (final n in counts.values) {
      if (n is num) itens += n.toInt();
    }
  }
  if (itens <= 1500) return jsonEncode(data);
  if (!kIsWeb) return compute(_codificar, data);
  // Web: sem isolate — monta em partes, uma coleção por vez.
  final cols = data['collections'] as Map? ?? const {};
  final buf = StringBuffer('{');
  var primeiro = true;
  for (final e in data.entries) {
    if (e.key == 'collections') continue;
    if (!primeiro) buf.write(',');
    primeiro = false;
    buf
      ..write(jsonEncode(e.key))
      ..write(':')
      ..write(jsonEncode(e.value));
  }
  buf.write('${primeiro ? '' : ','}"collections":{');
  var primeiraCol = true;
  for (final e in cols.entries) {
    if (!primeiraCol) buf.write(',');
    primeiraCol = false;
    buf
      ..write(jsonEncode(e.key.toString()))
      ..write(':')
      ..write(jsonEncode(e.value));
    await Future<void>.delayed(Duration.zero);
  }
  buf.write('}}');
  return buf.toString();
}

Object? _decodificar(String s) => jsonDecode(s);

/// Lê o JSON do arquivo sem travar a interface.
Future<Object?> decodificarBackupJson(String jsonString) {
  if (!kIsWeb && jsonString.length > 200000) {
    return compute(_decodificar, jsonString);
  }
  return Future.value(jsonDecode(jsonString));
}
