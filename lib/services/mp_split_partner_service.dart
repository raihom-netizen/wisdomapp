import 'package:cloud_functions/cloud_functions.dart';

import 'mp_extrato_service.dart' show mpErroAmigavel;

/// Situação da divisão automática do Mercado Pago vista pelo sócio (ou master).
class StatusDivisaoMp {
  const StatusDivisaoMp({
    required this.permitido,
    required this.papel,
    required this.ligada,
    required this.conectada,
    this.validoAte,
    this.conectadaEm,
    this.diasRestantes,
    this.percentualDono,
    this.temErro = false,
    this.mensagem,
  });

  /// `false` = o usuário atual não é master nem o sócio cadastrado.
  final bool permitido;

  /// `master` | `partner` | `''`.
  final String papel;

  /// Divisão automática ligada no painel admin.
  final bool ligada;

  /// Conta Mercado Pago do sócio conectada (token válido).
  final bool conectada;
  final DateTime? validoAte;
  final DateTime? conectadaEm;
  final int? diasRestantes;
  final double? percentualDono;
  final bool temErro;
  final String? mensagem;

  bool get ehSocio => papel == 'partner';

  /// Precisa (re)autorizar: desconectada ou vence em até 20 dias.
  bool get precisaAutorizar =>
      !conectada || (diasRestantes != null && diasRestantes! <= 20);
}

/// Divisão do Mercado Pago para o SÓCIO autorizar sozinho (29/11/2026).
///
/// Servidor: `ctMpPartnerOAuthLink` (master ou o usuário cujo e-mail está em
/// «E-mail do usuário do sócio no WisdomApp») e `ctMpPartnerSplitStatus`
/// (`functions/mp_split_oauth.js`). Tokens nunca chegam ao app.
class MpSplitPartnerService {
  MpSplitPartnerService._();

  static final FirebaseFunctions _fn =
      FirebaseFunctions.instanceFor(region: 'us-central1');

  static HttpsCallable _call(String nome) => _fn.httpsCallable(
        nome,
        options: HttpsCallableOptions(timeout: const Duration(seconds: 30)),
      );

  static DateTime? _ms(Object? v) {
    final n = v is num ? v.toInt() : int.tryParse('${v ?? ''}');
    if (n == null || n <= 0) return null;
    return DateTime.fromMillisecondsSinceEpoch(n);
  }

  /// Link do Mercado Pago para o sócio autorizar a conta DELE.
  /// Lança [StateError] com a mensagem pronta para mostrar.
  static Future<String> gerarLinkAutorizacaoDivisao() async {
    try {
      final res = await _call('ctMpPartnerOAuthLink').call();
      final data = Map<String, dynamic>.from(res.data as Map);
      final url = (data['url'] ?? '').toString();
      if (url.isEmpty) throw StateError('O servidor não devolveu o link.');
      return url;
    } on FirebaseFunctionsException catch (e) {
      throw StateError(mpErroAmigavel(e));
    }
  }

  /// Conectado ou não, validade do token e se o usuário pode autorizar.
  static Future<StatusDivisaoMp> statusDivisao() async {
    try {
      final res = await _call('ctMpPartnerSplitStatus').call();
      final d = Map<String, dynamic>.from(res.data as Map);
      final pct = d['ownerNetPercent'];
      return StatusDivisaoMp(
        permitido: true,
        papel: (d['role'] ?? '').toString(),
        ligada: d['enabled'] == true,
        conectada: d['connected'] == true,
        validoAte: _ms(d['expiresAtMs']),
        conectadaEm: _ms(d['connectedAtMs']),
        diasRestantes: d['daysLeft'] is num ? (d['daysLeft'] as num).toInt() : null,
        percentualDono: pct is num ? pct.toDouble() : null,
        temErro: d['hasError'] == true,
      );
    } on FirebaseFunctionsException catch (e) {
      if (e.code == 'permission-denied' || e.code == 'unauthenticated') {
        return const StatusDivisaoMp(
          permitido: false,
          papel: '',
          ligada: false,
          conectada: false,
        );
      }
      return StatusDivisaoMp(
        permitido: false,
        papel: '',
        ligada: false,
        conectada: false,
        temErro: true,
        mensagem: mpErroAmigavel(e),
      );
    }
  }
}
