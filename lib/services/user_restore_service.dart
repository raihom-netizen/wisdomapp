import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import 'package:controle_total_premium/utils/firestore_offline_ext.dart';
import 'user_backup_format.dart';
import 'user_backup_service.dart';

/// Resultado da validação de um arquivo de backup (prévia).
class BackupPreview {
  const BackupPreview({
    required this.exportedAt,
    this.backupUid,
    required this.collectionCounts,
    required this.isValid,
    this.backup,
  });

  final String exportedAt;
  final String? backupUid;

  /// chave → quantidade de itens (só o que esta versão restaura).
  final Map<String, int> collectionCounts;
  final bool isValid;
  final BackupLido? backup;
}

/// Como tratar itens que já existem na conta.
enum ModoRestauro {
  /// Só grava o que falta: nada que já existe é alterado (padrão).
  soFaltantes,

  /// Atualiza: os campos do backup substituem os do item com o mesmo id
  /// (merge — campos que o backup não tem continuam). Nada é apagado.
  atualizar,
}

/// Resumo por coleção ao final da restauração.
class ResumoColecaoRestauro {
  int gravados = 0;
  int jaExistiam = 0;
  int falhas = 0;
}

class ResumoRestauro {
  final Map<String, ResumoColecaoRestauro> porColecao = {};
  bool perfilRestaurado = false;
  String? perfilErro;
  bool cancelado = false;

  int get gravados =>
      porColecao.values.fold(0, (s, r) => s + r.gravados);
  int get jaExistiam =>
      porColecao.values.fold(0, (s, r) => s + r.jaExistiam);
  int get falhas => porColecao.values.fold(0, (s, r) => s + r.falhas);

  ResumoColecaoRestauro de(String chave) =>
      porColecao.putIfAbsent(chave, ResumoColecaoRestauro.new);
}

/// Restaura os dados a partir do arquivo JSON de backup.
///
/// - Lê o formato antigo (v1, datas ISO soltas) e o novo (v2, tipos marcados).
/// - Nunca apaga nada: grava por id com merge (upsert). No modo
///   [ModoRestauro.soFaltantes] (padrão) os itens que já existem nem são tocados.
/// - Grava em lotes de no máximo [BackupFormato.tamanhoLote] operações, com
///   progresso e cancelamento entre os lotes; se um lote é recusado, tenta item
///   a item e conta as falhas, sem parar o resto.
class UserRestoreService {
  UserRestoreService({FirebaseFirestore? db}) : _dbOpt = db;

  final FirebaseFirestore? _dbOpt;
  FirebaseFirestore get _db => _dbOpt ?? FirebaseFirestore.instance;

  /// Valida o JSON já decodificado e monta a prévia. `null` se inválido.
  BackupPreview? previewFromDecoded(Object? decodificado) {
    final backup = lerBackup(decodificado);
    if (backup == null) return null;
    return BackupPreview(
      exportedAt: backup.exportadoEm,
      backupUid: backup.uid,
      collectionCounts: {
        for (final c in backup.restauraveis) c.chave: backup.contagem(c.chave),
      },
      isValid: true,
      backup: backup,
    );
  }

  /// Chaves que esta versão restaura (compatibilidade com a API antiga).
  static List<String> get restorableCollections => [
        for (final c in kColecoesBackup)
          if (c.restauravel) c.chave,
      ];

  /// Compatibilidade: prévia a partir do texto do arquivo. `null` se inválido.
  BackupPreview? previewFromJsonString(String jsonString) {
    try {
      return previewFromDecoded(jsonDecode(jsonString));
    } catch (_) {
      return null;
    }
  }

  /// Compatibilidade: restaura TUDO do arquivo (perfil sem campos protegidos),
  /// sem apagar nada. Itens que já existem recebem os valores do backup
  /// (merge), como fazia a versão antiga.
  Future<ResumoRestauro> restore(String uid, String jsonString) async {
    final backup = lerBackup(jsonDecode(jsonString));
    if (backup == null) {
      throw const FormatException('Arquivo de backup inválido.');
    }
    return restaurar(
      uid,
      backup,
      chaves: {for (final c in backup.restauraveis) c.chave},
      modo: ModoRestauro.atualizar,
    );
  }

  Future<ResumoRestauro> restaurar(
    String uid,
    BackupLido backup, {
    required Set<String> chaves,
    bool incluirPerfil = true,
    ModoRestauro modo = ModoRestauro.soFaltantes,
    void Function(BackupProgresso p)? onProgresso,
    BackupCancelamento? cancelamento,
  }) async {
    final resumo = ResumoRestauro();
    final userRef = _db.collection('users').doc(uid);
    Object? resolver(String path) {
      try {
        return _db.doc(path);
      } catch (_) {
        return path;
      }
    }

    final ops = planejarRestauro(backup, chaves: chaves, resolverRef: resolver);

    // Perfil: só campos livres (nome, preferências); plano/licença nunca.
    if (incluirPerfil) {
      final perfil = perfilParaRestaurar(backup, resolverRef: resolver);
      if (perfil != null) {
        try {
          await userRef.set(perfil, SetOptions(merge: true)).semEsperarServidor();
          resumo.perfilRestaurado = true;
        } catch (e) {
          resumo.perfilErro = e is FirebaseException ? e.code : '$e';
        }
      }
    }

    // Agrupa por coleção (na ordem do catálogo) para o progresso.
    final porChave = <String, List<OperacaoRestauro>>{};
    for (final op in ops) {
      porChave.putIfAbsent(op.chave, () => []).add(op);
    }
    final total = porChave.length;
    var etapa = 0;
    var itens = 0;

    try {
      for (final entrada in porChave.entries) {
        etapa++;
        final col = colecaoPorChave(entrada.key);
        final rotulo = col?.rotulo ?? entrada.key;
        final r = resumo.de(entrada.key);
        var lista = entrada.value;

        cancelamento?.checar();
        onProgresso?.call(BackupProgresso(
            etapa: etapa, total: total, rotulo: rotulo, itens: itens));

        if (modo == ModoRestauro.soFaltantes) {
          final existentes = await _idsExistentes(userRef, lista, cancelamento);
          final antes = lista.length;
          lista = lista
              .where((o) => !existentes.contains(o.caminhoRelativo))
              .toList();
          r.jaExistiam += antes - lista.length;
        }

        for (final lote in dividirEmLotes(lista)) {
          cancelamento?.checar();
          final batch = _db.batch();
          for (final op in lote) {
            batch.set(_ref(userRef, op), op.dados, SetOptions(merge: true));
          }
          try {
            await batch.commit().semEsperarServidor();
            r.gravados += lote.length;
          } catch (e) {
            debugPrint('[Restaurar] lote recusado em ${entrada.key}: $e');
            // Um item recusado derruba o lote inteiro: tenta um a um.
            for (final op in lote) {
              try {
                await _ref(userRef, op)
                    .set(op.dados, SetOptions(merge: true))
                    .semEsperarServidor();
                r.gravados++;
              } catch (_) {
                r.falhas++;
              }
            }
          }
          itens += lote.length;
          onProgresso?.call(BackupProgresso(
              etapa: etapa, total: total, rotulo: rotulo, itens: itens));
          await Future<void>.delayed(Duration.zero);
        }
      }
    } on BackupCanceladoException {
      resumo.cancelado = true;
    }
    return resumo;
  }

  DocumentReference<Map<String, dynamic>> _ref(
      DocumentReference<Map<String, dynamic>> userRef, OperacaoRestauro op) {
    return userRef.collection(op.caminhoColecao.join('/')).doc(op.id);
  }

  /// Ids que já existem nas coleções tocadas por [ops] (caminho relativo).
  /// Lê só os ids em páginas — nenhum documento é alterado.
  Future<Set<String>> _idsExistentes(
    DocumentReference<Map<String, dynamic>> userRef,
    List<OperacaoRestauro> ops,
    BackupCancelamento? cancelamento,
  ) async {
    final caminhos = <String>{for (final o in ops) o.caminhoColecao.join('/')};
    final out = <String>{};
    for (final caminho in caminhos) {
      DocumentSnapshot<Map<String, dynamic>>? ultimo;
      try {
        while (true) {
          cancelamento?.checar();
          Query<Map<String, dynamic>> q = userRef
              .collection(caminho)
              .orderBy(FieldPath.documentId)
              .limit(BackupFormato.tamanhoPagina);
          if (ultimo != null) q = q.startAfterDocument(ultimo);
          final snap = await q.getOffline();
          for (final d in snap.docs) {
            out.add('$caminho/${d.id}');
          }
          await Future<void>.delayed(Duration.zero);
          if (snap.docs.length < BackupFormato.tamanhoPagina) break;
          ultimo = snap.docs.last;
        }
      } on BackupCanceladoException {
        rethrow;
      } catch (e) {
        // Sem leitura: segue; a gravação dirá se a coleção aceita.
        debugPrint('[Restaurar] não leu ids de $caminho: $e');
      }
    }
    return out;
  }
}
