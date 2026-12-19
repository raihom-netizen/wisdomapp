import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';

/// Hora do SERVIDOR para as regras de licença (dono, 18/12/2026): vencimento,
/// carência de 3 dias e bloqueio usam esta hora — trocar a data do celular
/// não libera o acesso. Sem rede, cai na hora do aparelho (o servidor ainda
/// bloqueia pelo job diário `ctLicencaBloqueioServidorDiario`).
class RelogioServidor {
  RelogioServidor._();

  static Duration _diferenca = Duration.zero;
  static bool _sincronizado = false;
  static Future<void>? _pedido;

  /// Agora, corrigido pela hora do servidor.
  static DateTime agora() => DateTime.now().add(_diferenca);

  static bool get sincronizado => _sincronizado;

  /// Só para teste.
  static void definirDiferencaParaTeste(Duration d) {
    _diferenca = d;
    _sincronizado = true;
  }

  /// Busca a hora do servidor (`ctHoraServidor`) — uma vez por sessão.
  static Future<void> sincronizar() {
    return _pedido ??= _buscar().whenComplete(() {
      if (!_sincronizado) _pedido = null;
    });
  }

  static Future<void> _buscar() async {
    try {
      final antes = DateTime.now();
      final res = await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('ctHoraServidor')
          .call(<String, dynamic>{})
          .timeout(const Duration(seconds: 12));
      final depois = DateTime.now();
      final raw = res.data;
      final ms = raw is Map ? raw['agoraMs'] : null;
      if (ms is num) {
        final meio = antes.add(depois.difference(antes) ~/ 2);
        _diferenca = DateTime.fromMillisecondsSinceEpoch(ms.toInt()).difference(meio);
        _sincronizado = true;
      }
    } catch (_) {
      // sem rede: hora do aparelho
    }
  }

  /// Dia civil em São Paulo (UTC-3, sem horário de verão desde 2019).
  static DateTime diaSP(DateTime d) {
    final u = d.toUtc().subtract(const Duration(hours: 3));
    return DateTime.utc(u.year, u.month, u.day);
  }

  /// Hoje (dia civil de São Paulo) pela hora do servidor.
  static DateTime hojeSP() => diaSP(agora());
}
