/// Vencimento do lançamento — campo próprio, separado da data do lançamento.
/// ============================================================================
/// Pedido do dono (24/10/2026): o lançamento passa a ter **duas datas** — a do
/// lançamento (que já vem automática) e a de **vencimento** —, e a segunda só
/// aparece quando ele é **pendente**. Num lançamento pago não há vencimento a
/// discutir: ele já aconteceu.
///
/// Por que um campo novo em vez de reaproveitar o `date`: hoje o `date` faz
/// tudo sozinho — é a data que entra nos totais, no saldo, no mês do relatório
/// e no calendário. Quem paga um boleto hoje com vencimento daqui a dez dias
/// precisa que a despesa seja de HOJE e o aviso seja do dia 10; com um campo
/// só, uma das duas coisas sai errada.
///
/// **Regra única, para não haver duas verdades:** o vencimento é o `dueDate`
/// quando existe e, não existindo, é o próprio `date`. Assim nada muda para os
/// milhares de lançamentos antigos, que nunca terão `dueDate` — eles continuam
/// vencendo na data deles, exatamente como hoje.
library;

import 'package:cloud_firestore/cloud_firestore.dart';

/// Nome do campo no Firestore.
const String kFinanceDueDateField = 'dueDate';

DateTime? _comoData(Object? v) {
  if (v == null) return null;
  if (v is DateTime) return v;
  if (v is Timestamp) return v.toDate();
  if (v is num) return DateTime.fromMillisecondsSinceEpoch(v.toInt());
  if (v is String) return DateTime.tryParse(v);
  return null;
}

/// A data do próprio lançamento (quando ele aconteceu / foi registrado).
DateTime? financeDataDoLancamento(Map<String, dynamic>? d) =>
    _comoData(d?['date']);

/// O vencimento GRAVADO, sem substituto. Nulo quando não há.
DateTime? financeVencimentoGravado(Map<String, dynamic>? d) =>
    _comoData(d?[kFinanceDueDateField]);

/// O vencimento que vale: o gravado ou, na falta dele, a data do lançamento.
///
/// É esta que deve ser usada para avisar, cobrar e ordenar «a pagar» — nunca
/// o campo cru, senão o lançamento antigo (sem `dueDate`) ficaria sem
/// vencimento nenhum.
DateTime? financeVencimentoEfetivo(Map<String, dynamic>? d) =>
    financeVencimentoGravado(d) ?? financeDataDoLancamento(d);

/// Mostrar as duas datas neste lançamento?
///
/// Só quando é **pendente** E o vencimento é de fato outro dia: repetir a
/// mesma data duas vezes na tela é ruído, não informação.
bool financeMostrarVencimento(Map<String, dynamic>? d) {
  if ((d?['status'] ?? 'paid').toString() != 'pending') return false;
  final venc = financeVencimentoGravado(d);
  if (venc == null) return false;
  final lanc = financeDataDoLancamento(d);
  if (lanc == null) return true;
  return !_mesmoDia(venc, lanc);
}

bool _mesmoDia(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// Campos para gravar: só entra quando é pendente e há data escolhida.
///
/// Pago NÃO guarda vencimento — e, ao passar de pendente para pago, o campo é
/// APAGADO. Deixá-lo lá faria a conta já paga continuar aparecendo como «vence
/// em…» em qualquer lugar que olhe o campo sem olhar o status.
Map<String, dynamic> financeCamposVencimento({
  required String status,
  required DateTime? vencimento,
  required bool edicao,
}) {
  final vale = status == 'pending' && vencimento != null;
  if (vale) return {kFinanceDueDateField: vencimento};
  return edicao ? {kFinanceDueDateField: FieldValue.delete()} : {};
}
