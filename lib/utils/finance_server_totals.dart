import '../services/functions_service.dart';

/// Totais financeiros via Cloud Function (buckets + paginação no servidor).
class FinanceServerTotals {
  FinanceServerTotals._();

  static final Map<String, _FinanceServerTotalsCacheEntry> _cache = {};

  static String _cacheKey({
    required String uid,
    required DateTime from,
    required DateTime to,
    required String statusFilter,
    required String typeFilter,
  }) {
    final f = DateTime(from.year, from.month, from.day);
    final t = DateTime(to.year, to.month, to.day);
    return '$uid|${f.toIso8601String()}|${t.toIso8601String()}|$statusFilter|$typeFilter';
  }

  static FinanceServerTotalsResult? peekCached({
    required String uid,
    required DateTime from,
    required DateTime to,
    String statusFilter = 'paid',
    String typeFilter = 'all',
    Duration maxAge = const Duration(minutes: 3),
  }) {
    if (uid.isEmpty) return null;
    final key = _cacheKey(
      uid: uid,
      from: from,
      to: to,
      statusFilter: statusFilter,
      typeFilter: typeFilter,
    );
    final hit = _cache[key];
    if (hit == null || DateTime.now().difference(hit.at) > maxAge) return null;
    return hit.result;
  }

  /// Sobe a cada invalidação: uma chamada que já estava em andamento ANTES da
  /// exclusão/edição não regrava o resultado velho no cache como se fosse novo
  /// (a 2.ª camada que ninguém limpava — mesmo defeito do Gestão Yahweh).
  static int _generation = 0;

  static void invalidateForUser(String uid) {
    if (uid.isEmpty) return;
    _generation++;
    _cache.removeWhere((k, _) => k.startsWith('$uid|'));
    _inFlight.removeWhere((k, _) => k.startsWith('$uid|'));
  }

  static Future<FinanceServerTotalsResult> load({
    required String uid,
    required DateTime from,
    required DateTime to,
    String statusFilter = 'paid',
    String typeFilter = 'all',
    Duration cacheTtl = const Duration(minutes: 3),
  }) async {
    if (uid.isEmpty) {
      return const FinanceServerTotalsResult(
        openingTotal: 0,
        openingByAccount: {},
        income: 0,
        expense: 0,
        periodByAccount: {},
        pendingExpenseCount: 0,
      );
    }
    final key = _cacheKey(
      uid: uid,
      from: from,
      to: to,
      statusFilter: statusFilter,
      typeFilter: typeFilter,
    );
    final hit = _cache[key];
    if (hit != null && DateTime.now().difference(hit.at) < cacheTtl) {
      return hit.result;
    }
    // Mesma consulta já em andamento (vários FutureBuilders do Financeiro
    // pedem os mesmos totais no mesmo redesenho): reaproveita a chamada em vez
    // de disparar a função de novo — e com prazo, para nenhum card girar para
    // sempre (quem chama cai no cálculo local ou mostra «Tentar de novo»).
    final running = _inFlight[key];
    if (running != null) return running;
    final fut = _loadFromServer(
      key: key,
      from: from,
      to: to,
      statusFilter: statusFilter,
      typeFilter: typeFilter,
    ).timeout(const Duration(seconds: 45));
    _inFlight[key] = fut;
    try {
      return await fut;
    } finally {
      if (identical(_inFlight[key], fut)) _inFlight.remove(key);
    }
  }

  static final Map<String, Future<FinanceServerTotalsResult>> _inFlight = {};

  static Future<FinanceServerTotalsResult> _loadFromServer({
    required String key,
    required DateTime from,
    required DateTime to,
    required String statusFilter,
    required String typeFilter,
  }) async {
    final gen = _generation;
    final raw = await FunctionsService().financePeriodTotals(
      from: from,
      to: to,
      statusFilter: statusFilter,
      typeFilter: typeFilter,
    );
    final openingByAccount = <String, double>{};
    final periodByAccount = <String, double>{};
    final openRaw = raw['openingByAccount'];
    if (openRaw is Map) {
      openRaw.forEach((k, v) {
        if (v is num) openingByAccount[k.toString()] = v.toDouble();
      });
    }
    final periodRaw = raw['periodByAccount'];
    if (periodRaw is Map) {
      periodRaw.forEach((k, v) {
        if (v is num) periodByAccount[k.toString()] = v.toDouble();
      });
    }
    final result = FinanceServerTotalsResult(
      openingTotal: (raw['openingTotal'] as num?)?.toDouble() ?? 0,
      openingByAccount: openingByAccount,
      income: (raw['income'] as num?)?.toDouble() ?? 0,
      expense: (raw['expense'] as num?)?.toDouble() ?? 0,
      periodByAccount: periodByAccount,
      pendingExpenseCount: (raw['pendingExpenseCount'] as num?)?.toInt() ?? 0,
      // Servidor novo: ajuste inteiro (meta + fatura + transferência própria);
      // servidor antigo: só a meta.
      goalReserveNet: ((raw['ajusteSaldoForaDosTotais'] ?? raw['goalReserveNet']) as num?)?.toDouble() ?? 0,
    );
    // Invalidado durante a chamada (houve gravação): devolve, mas não guarda.
    if (gen == _generation) {
      _cache[key] =
          _FinanceServerTotalsCacheEntry(result: result, at: DateTime.now());
    }
    return result;
  }
}

class FinanceServerTotalsResult {
  const FinanceServerTotalsResult({
    required this.openingTotal,
    required this.openingByAccount,
    required this.income,
    required this.expense,
    required this.periodByAccount,
    required this.pendingExpenseCount,
    this.goalReserveNet = 0,
  });

  final double openingTotal;
  final Map<String, double> openingByAccount;
  final double income;
  final double expense;
  final Map<String, double> periodByAccount;
  final int pendingExpenseCount;

  /// Líquido PAGO do que ficou FORA de [income]/[expense] mas mexe no saldo
  /// (`financeForaDosTotais`): depósito (−) / resgate (+) de meta, pagamento
  /// de fatura e transferência própria — 02/10/2026. O nome ficou por
  /// compatibilidade (antes era só a meta).
  final double goalReserveNet;

  double get balance => openingTotal + income - expense + goalReserveNet;
}

class _FinanceServerTotalsCacheEntry {
  _FinanceServerTotalsCacheEntry({required this.result, required this.at});

  final FinanceServerTotalsResult result;
  final DateTime at;
}
