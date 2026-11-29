import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../utils/firestore_user_doc_id.dart';
import 'package:controle_total_premium/utils/firestore_offline_ext.dart';
import 'backup_destino.dart';
import 'user_backup_format.dart';
import 'user_backup_service.dart';
import 'user_settings_docs_cache.dart';

/// Configuração do backup (`users/{uid}/settings/backup`).
class ConfigBackup {
  const ConfigBackup({
    this.ativo = false,
    this.frequencia = 'daily',
    this.hora = 0,
    this.diasSemana = const [1],
    this.destino = DestinoBackup.pasta,
    this.ultimaExecucao,
    this.ultimoBackupEm,
    this.ultimoOnde,
    this.ultimosItens,
  });

  factory ConfigBackup.doMapa(Map<String, dynamic>? d) {
    DateTime? data(Object? v) {
      if (v is Timestamp) return v.toDate();
      if (v is DateTime) return v;
      if (v is String) return DateTime.tryParse(v)?.toLocal();
      return null;
    }

    final hora = d?['dailyHour'];
    return ConfigBackup(
      // WISDOMAPP: o automático sempre veio DESLIGADO (só liga quem escolheu
      // na tela de Configurações), então o `enabled` antigo vale como está —
      // quem já tinha ligado continua com a mesma escolha.
      // Campos: enabled, frequency, dailyHour, weeklyDays, lastRunAt (antigos)
      // + destino, lastBackupAt, lastBackupWhere, lastBackupItems (novos).
      ativo: d?['enabled'] == true,
      frequencia: d?['frequency'] == 'weekly' ? 'weekly' : 'daily',
      hora: hora is num ? hora.toInt().clamp(0, 23) : 0,
      diasSemana: diasSemanaDoDoc(d?['weeklyDays']),
      destino: DestinoBackup.normalizar(d?['destino']),
      ultimaExecucao: data(d?['lastRunAt']),
      ultimoBackupEm: data(d?['lastBackupAt']) ?? data(d?['lastRunAt']),
      ultimoOnde: d?['lastBackupWhere'] as String?,
      ultimosItens:
          d?['lastBackupItems'] is num ? (d!['lastBackupItems'] as num).toInt() : null,
    );
  }

  final bool ativo;

  /// `daily` | `weekly`.
  final String frequencia;
  final int hora;
  final List<int> diasSemana;
  final String destino;
  final DateTime? ultimaExecucao;
  final DateTime? ultimoBackupEm;
  final String? ultimoOnde;
  final int? ultimosItens;

  bool get vencido => backupAutomaticoVencido(
        agora: DateTime.now(),
        ultimaExecucao: ultimaExecucao,
        frequencia: frequencia,
        hora: hora,
        diasSemana: diasSemana,
      );
}

const Map<int, String> kDiasSemanaCurto = {
  1: 'Seg',
  2: 'Ter',
  3: 'Qua',
  4: 'Qui',
  5: 'Sex',
  6: 'Sáb',
  7: 'Dom',
};

String _dois(int n) => n.toString().padLeft(2, '0');

String formatarDataHoraBackup(DateTime d) =>
    '${_dois(d.day)}/${_dois(d.month)} ${_dois(d.hour)}:${_dois(d.minute)}';

/// «Diário às 22:00» / «Semanal (Seg, Qui) às 08:00».
String descreverFrequencia(ConfigBackup c) {
  final h = '${_dois(c.hora)}:00';
  if (c.frequencia == 'weekly') {
    final dias = c.diasSemana.map((d) => kDiasSemanaCurto[d] ?? '').join(', ');
    return 'Semanal ($dias) às $h';
  }
  return 'Diário às $h';
}

String descreverDestino(String destino, {String? pasta}) {
  if (destino == DestinoBackup.drive) return 'Google Drive';
  if (kIsWeb) return 'Downloads do navegador';
  if (pasta != null && pasta.isNotEmpty) {
    final partes = pasta.split(RegExp(r'[\\/]')).where((p) => p.isNotEmpty);
    return 'Pasta ${partes.isEmpty ? pasta : partes.last}';
  }
  return 'Pasta do aparelho';
}

/// Backup automático: roda após o app ficar ocioso (gatilho do HomeShell),
/// nunca no 1º paint, com trava para não rodar duas vezes ao mesmo tempo e no
/// máximo uma vez por período escolhido (diário/semanal + horário).
abstract final class BackupAutomaticoService {
  static const String _kPasta = 'backup_auto_pasta_v1';
  static const String _kAdiadoAte = 'backup_auto_adiado_ate_v1';

  static bool _rodando = false;
  static bool get rodando => _rodando;

  /// Última configuração lida por [verificar] (para o aviso «Fazer agora»).
  static ConfigBackup? ultimaConfig;

  static DocumentReference<Map<String, dynamic>> refConfig(String uid) =>
      FirebaseFirestore.instance
          .collection('users')
          .doc(firestoreUserDocIdForAppShell(uid))
          .collection('settings')
          .doc('backup');

  static Future<ConfigBackup> carregar(String uid) async {
    final d = await UserSettingsDocsCache.ensure(uid, 'backup');
    return ConfigBackup.doMapa(d);
  }

  /// Pasta escolhida NESTE aparelho (caminho é do aparelho, não da conta).
  static Future<String?> pastaLocal() async {
    try {
      final p = await SharedPreferences.getInstance();
      return p.getString(_kPasta);
    } catch (_) {
      return null;
    }
  }

  static Future<void> salvarPastaLocal(String? pasta) async {
    try {
      final p = await SharedPreferences.getInstance();
      if (pasta == null || pasta.isEmpty) {
        await p.remove(_kPasta);
      } else {
        await p.setString(_kPasta, pasta);
      }
    } catch (_) {}
  }

  static Future<void> salvarConfig(String uid, Map<String, dynamic> campos) async {
    await refConfig(uid).set({
      ...campos,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true)).semEsperarServidor();
    UserSettingsDocsCache.put(uid, 'backup', {
      ...?UserSettingsDocsCache.peek(uid, 'backup'),
      ...campos,
    });
  }

  /// Marca o backup como feito (manual ou automático): conta para o período.
  static Future<void> registrarBackupFeito(
    String uid, {
    required String onde,
    required int itens,
  }) async {
    final agora = DateTime.now();
    try {
      await refConfig(uid).set({
        'lastRunAt': Timestamp.fromDate(agora),
        'lastBackupAt': Timestamp.fromDate(agora),
        'lastBackupWhere': onde,
        'lastBackupItems': itens,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true)).semEsperarServidor();
    } catch (e) {
      debugPrint('[BackupAuto] registrar: $e');
    }
    UserSettingsDocsCache.put(uid, 'backup', {
      ...?UserSettingsDocsCache.peek(uid, 'backup'),
      'lastRunAt': Timestamp.fromDate(agora),
      'lastBackupAt': Timestamp.fromDate(agora),
      'lastBackupWhere': onde,
      'lastBackupItems': itens,
    });
  }

  /// Adia o lembrete (destino que precisa de toque: Drive / iOS).
  static Future<void> adiar(Duration d) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setInt(_kAdiadoAte, DateTime.now().add(d).millisecondsSinceEpoch);
    } catch (_) {}
  }

  static Future<bool> _adiado() async {
    try {
      final p = await SharedPreferences.getInstance();
      final ate = p.getInt(_kAdiadoAte) ?? 0;
      return DateTime.now().millisecondsSinceEpoch < ate;
    } catch (_) {
      return false;
    }
  }

  /// Confere se está na hora e roda.
  ///
  /// Retorna o que aconteceu: `null` = nada a fazer; [ResultadoAuto.salvo] =
  /// gravou sozinho na pasta; [ResultadoAuto.precisaToque] = destino exige o
  /// usuário (Drive ou iOS) — o chamador mostra o aviso «Fazer agora».
  static Future<ResultadoAuto?> verificar(String uid) async {
    if (_rodando || uid.isEmpty) return null;
    _rodando = true;
    try {
      final snap = await refConfig(uid).getOffline();
      final cfg = ConfigBackup.doMapa(snap.data());
      ultimaConfig = cfg;
      UserSettingsDocsCache.put(uid, 'backup', snap.data());
      if (!cfg.ativo || !cfg.vencido) return null;

      final silencioso =
          cfg.destino == DestinoBackup.pasta && backupPastaSalvaSozinha;
      if (!silencioso) {
        if (await _adiado()) return null;
        return const ResultadoAuto.precisaToque();
      }

      final json = await UserBackupService().exportUserDataAsJson(uid);
      final nome = nomeArquivoBackup(DateTime.now());
      final caminho =
          await salvarBackupNaPasta(nome, json, pasta: await pastaLocal());
      if (caminho == null) return const ResultadoAuto.precisaToque();
      final itens = _contarItens(json);
      await registrarBackupFeito(uid, onde: caminho, itens: itens);
      return ResultadoAuto.salvo(caminho);
    } catch (e) {
      debugPrint('[BackupAuto] $e');
      return null;
    } finally {
      _rodando = false;
    }
  }

  static int _contarItens(String json) {
    // Conta barata pelo campo "counts" no começo do arquivo.
    final m = RegExp(r'"counts":\{([^}]*)\}').firstMatch(json);
    if (m == null) return 0;
    var total = 0;
    for (final n in RegExp(r':(\d+)').allMatches(m.group(1)!)) {
      total += int.parse(n.group(1)!);
    }
    return total;
  }
}

class ResultadoAuto {
  const ResultadoAuto.salvo(this.caminho) : precisaToque = false;
  const ResultadoAuto.precisaToque()
      : caminho = null,
        precisaToque = true;

  final String? caminho;
  final bool precisaToque;
}
