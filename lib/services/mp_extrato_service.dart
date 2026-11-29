import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';

import '../models/finance_account.dart';
import 'delegate_access_service.dart';

/// «Conectar ao meu Mercado Pago» — OAuth oficial do Mercado Pago (sem custo).
///
/// Todo o trabalho é no servidor (`functions/mp_extrato_oauth.js`): o app só
/// pede o link de autorização, manda sincronizar e lê o resumo que o servidor
/// grava em `finance_accounts/{id}.mpExtrato`. Token só no servidor
/// (`users/{uid}/private/…`, negado ao cliente).
class MpExtratoService {
  MpExtratoService._();
  static final MpExtratoService instance = MpExtratoService._();

  final FirebaseFunctions _fn = FirebaseFunctions.instanceFor(region: 'us-central1');

  /// A conta é a do Mercado Pago? (preset do cadastro ou apelido).
  static bool ehContaMercadoPago(FinanceAccount a) {
    if (a.presetId == 'mercadopago') return true;
    final n = (a.nickname ?? '').toLowerCase();
    return n.contains('mercado pago') || n.contains('mercadopago');
  }

  Future<Map<String, dynamic>> _chamar(
    String nome,
    Map<String, dynamic> dados, {
    Duration timeout = const Duration(seconds: 60),
  }) async {
    // Sub-login (usa o Financeiro do titular): age NO TITULAR — a mesma
    // conexão do Mercado Pago, nunca uma segunda (o servidor confere).
    final titular = DelegateAccessService.dataOwnerUid?.trim() ?? '';
    final res = await _fn
        .httpsCallable(nome, options: HttpsCallableOptions(timeout: timeout))
        .call<dynamic>({...dados, if (titular.isNotEmpty) 'titularUid': titular});
    final d = res.data;
    // Web: o mapa chega como LinkedMap<Object?, Object?> — nunca cast direto.
    return d is Map ? Map<String, dynamic>.from(d) : <String, dynamic>{};
  }

  /// Link de autorização do Mercado Pago (15 min, uso único). Sem [contaId],
  /// o servidor usa/cria a conta «Mercado Pago» do usuário no retorno.
  Future<String> gerarLinkConexao({String? contaId}) async {
    final m = await _chamar('ctMpExtratoConectar', {
      if (contaId != null && contaId.isNotEmpty) 'contaId': contaId,
    });
    final u = (m['url'] ?? '').toString().trim();
    if (u.isEmpty) throw StateError('O servidor não devolveu o link do Mercado Pago.');
    return u;
  }

  /// Sócio: reaproveita a autorização da DIVISÃO (mesma aplicação) — sem
  /// novo login no Mercado Pago.
  Future<Map<String, dynamic>> conectarComAutorizacaoDaDivisao({String? contaId}) =>
      _chamar('ctMpExtratoConectar', {
        'usarDivisao': true,
        if (contaId != null && contaId.isNotEmpty) 'contaId': contaId,
      }, timeout: const Duration(seconds: 120));

  Future<Map<String, dynamic>> sincronizar({required String contaId}) =>
      _chamar('ctMpExtratoSincronizar', {'contaId': contaId}, timeout: const Duration(seconds: 120));

  Future<Map<String, dynamic>> desconectar({required String contaId}) =>
      _chamar('ctMpExtratoDesconectar', {'contaId': contaId});

  /// Desliga a divisão automática 50/50 (`ctMpPartnerDisconnect`, só master no
  /// servidor). Só com confirmação EXPLÍCITA na tela de desconectar.
  Future<Map<String, dynamic>> desligarDivisao() =>
      _chamar('ctMpPartnerDisconnect', const {}, timeout: const Duration(seconds: 30));
}

/// Leitura do mapa `mpExtrato` gravado pelo servidor na conta.
class MpExtratoResumo {
  MpExtratoResumo._(this.raw);
  final Map<String, dynamic> raw;

  static MpExtratoResumo? de(Map<String, dynamic>? contaDoc) {
    final m = contaDoc?['mpExtrato'];
    if (m is! Map) return null;
    return MpExtratoResumo._(Map<String, dynamic>.from(m));
  }

  String get status => (raw['status'] ?? '').toString();
  bool get conectado => status == 'conectado';
  bool get precisaReconectar => status == 'reconectar' || status == 'desconectado';
  bool get viaDivisao => raw['fonte'] == 'divisao';
  DateTime? get sincronizadoEm => _dt(raw['sincronizadoEm']);
  String get erro => (raw['erro'] ?? '').toString();
  String get nome => (raw['nome'] ?? '').toString();
  String get email => (raw['email'] ?? '').toString();
  int get novosUltima => raw['novosUltima'] is num ? (raw['novosUltima'] as num).toInt() : 0;
  DateTime? get importarDesde =>
      raw['importarDesdeMs'] is num ? DateTime.fromMillisecondsSinceEpoch((raw['importarDesdeMs'] as num).toInt()) : null;

  Map<String, dynamic> get conciliacao =>
      raw['conciliacao'] is Map ? Map<String, dynamic>.from(raw['conciliacao'] as Map) : const {};
  double conc(String k) => conciliacao[k] is num ? (conciliacao[k] as num).toDouble() : 0;
  int concQtd(String k) => conciliacao[k] is num ? (conciliacao[k] as num).toInt() : 0;

  List<Map<String, dynamic>> get movimentosRecentes => raw['movimentosRecentes'] is List
      ? (raw['movimentosRecentes'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
      : const [];

  static DateTime? _dt(dynamic v) => v is Timestamp ? v.toDate() : null;
}
