import 'package:cloud_firestore/cloud_firestore.dart';

import '../utils/finance_line_opening.dart';
import '../utils/firestore_offline_ext.dart';
import '../utils/finance_transactions_hub.dart';

/// ➗ Dividir um lançamento JÁ FEITO em parcelas (dono, 09/12/2026): o
/// lançamento vira a parcela 1 e as demais nascem ao lado, pendentes, com o
/// mesmo cliente/fornecedor, banco e categoria — igual ao parcelado do
/// «Novo lançamento» (`installmentIndex`/`installmentCount`/`installmentGroupId`).
/// Origem: Controle Total (b581b87b). O WisdomApp não tem Vendas.
abstract final class FinanceDividirLancamentoService {
  static const _naoCopiar = {
    'paidAt',
    'effectiveDate',
    'status',
    'amount',
    'date',
    'createdAt',
    'updatedAt',
    'baixaParcial',
    'restanteDe',
    'receipt',
    'hasReceipt',
    'receiptUrl',
    'receiptPath',
    'receiptName',
    'receiptMime',
    'comprovanteUrl',
    'comprovantePath',
    'comprovanteTipo',
    'openFinanceExternalId',
    'openFinanceProvider',
    'openFinanceDescription',
    'conciliadoComVendaEm',
    'conciliadoAutomaticamente',
    'conciliadoEm',
    'conferidoNoBanco',
    'baixaAutomatica',
    'formaRecebimento',
    'paidFromFinanceAccountId',
    'installmentIndex',
    'installmentCount',
    'installmentGroupId',
    'installmentAcrescimo',
    'dueDate',
    'codigoBarras',
    'installments',
    'installmentStartIndex',
    'installmentValueIsPerParcel',
  };

  /// Pode dividir aqui? (pendente, valor positivo, sem recorrência/fixa,
  /// sem transferência, sem meta e sem pagamento de fatura).
  static bool aceita(Map<String, dynamic> d) {
    if ((d['status'] ?? '').toString() != 'pending') return false;
    final tipo = (d['type'] ?? '').toString();
    if (tipo != 'income' && tipo != 'expense') return false;
    if ((d['vendaId'] ?? '').toString().isNotEmpty) return false;
    if ((d['transferPairId'] ?? '').toString().isNotEmpty) return false;
    // Depósito de meta e pagamento de fatura têm conta própria: não dividir.
    if ((d['goalId'] ?? '').toString().isNotEmpty) return false;
    if (d['faturaPagamento'] == true) return false;
    final rec = (d['recurrence'] ?? 'none').toString();
    if (rec.isNotEmpty && rec != 'none') return false;
    if ((d['fixedIncomeId'] ?? d['fixedExpenseId'] ?? '').toString().isNotEmpty) return false;
    return ((d['amount'] as num?)?.toDouble() ?? 0) > 0;
  }

  /// As escritas (puro — testado): a atualização do original (parcela 1) e
  /// os lançamentos novos (parcelas 2…n). [ids] = ids das novas, na ordem.
  static ({Map<String, dynamic> original, List<Map<String, dynamic>> novas}) escritas(
    Map<String, dynamic> d, {
    required List<({double valor, DateTime vencimento})> plano,
    required String grupoId,
  }) {
    if (!aceita(d)) throw StateError('Este lançamento não pode ser dividido aqui.');
    if (plano.length < 2) throw StateError('Escolha 2 parcelas ou mais.');
    if (plano.any((p) => !(p.valor > 0))) throw StateError('Toda parcela precisa ter valor.');
    final n = plano.length;
    final desc = (d['description'] ?? '').toString().trim();
    // Dividir uma parcela de um parcelado antigo: o texto guarda de onde veio.
    final antigaN = (d['installmentCount'] as num?)?.toInt() ?? 1;
    final antigaI = (d['installmentIndex'] as num?)?.toInt() ?? 1;
    final origem = antigaN > 1 ? 'parcela $antigaI/$antigaN dividida' : '';
    final descricao = origem.isEmpty ? desc : (desc.isEmpty ? origem : '$desc · $origem');
    final valorOriginal = (d['amount'] as num?)?.toDouble() ?? 0;
    Map<String, dynamic> campos(int i) {
      final p = plano[i];
      final ts = Timestamp.fromDate(p.vencimento);
      return {
        'amount': (p.valor * 100).round() / 100,
        'status': 'pending',
        'date': ts,
        'effectiveDate': FinanceLineOpening.effectiveTimestampForWrite(date: p.vencimento),
        'description': descricao,
        'installmentIndex': i + 1,
        'installmentCount': n,
        'installmentGroupId': grupoId,
        'divididoDe': {'valorOriginal': valorOriginal, 'parcelas': n},
        'updatedAt': FieldValue.serverTimestamp(),
      };
    }

    return (
      original: campos(0),
      novas: [
        for (var i = 1; i < n; i++)
          {
            for (final e in d.entries)
              if (!_naoCopiar.contains(e.key)) e.key: e.value,
            ...campos(i),
            'createdAt': FieldValue.serverTimestamp(),
          },
      ],
    );
  }

  /// Divide e devolve os ids (original primeiro). [StateError] com a mensagem.
  static Future<List<String>> dividir({
    required DocumentReference<Map<String, dynamic>> txRef,
    required String uid,
    required List<({double valor, DateTime vencimento})> plano,
  }) async {
    final col = txRef.parent;
    final grupoId = col.doc().id;
    final refs = [for (var i = 1; i < plano.length; i++) col.doc()];
    final d = (await txRef.getOffline()).data();
    if (d == null) throw StateError('Lançamento não encontrado.');
    final w = escritas(d, plano: plano, grupoId: grupoId);
    final lote = FirebaseFirestore.instance.batch()..update(txRef, w.original);
    for (var i = 0; i < refs.length; i++) {
      lote.set(refs[i], w.novas[i]);
    }
    await lote.commit().semEsperarServidor();
    FinanceTransactionsHub.notifyMutated(uid: uid, effectiveDate: plano.first.vencimento, invalidateOpeningBalance: false);
    return [txRef.id, ...refs.map((r) => r.id)];
  }
}
