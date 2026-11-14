import 'package:cloud_firestore/cloud_firestore.dart';

import '../constants/date_time_formats.dart';
import '../services/finance_parceiros_service.dart';
import '../services/relatorio_service.dart';

/// Fonte ÚNICA das linhas do PDF financeiro (pedido do dono, 14/11/2026):
/// o Financeiro, o painel inicial e a ficha da conta montam o PDF com esta
/// mesma função — mesmo título, categoria, observação, pessoa/empresa e
/// ordem. Antes cada tela tinha a sua cópia.
///
/// Os TOTAIS continuam vindo de cada tela (cada uma já mostra os seus);
/// aqui só se monta o que vai em cada linha.
List<Map<String, dynamic>> linhasPdfFinanceiro(
  Iterable<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
) {
  int sortMs(Object? ts) {
    if (ts is Timestamp) return ts.toDate().millisecondsSinceEpoch;
    if (ts is DateTime) return ts.millisecondsSinceEpoch;
    return 0;
  }

  String data(Object? ts) {
    if (ts is Timestamp) return DateTimeFormats.dateBR.format(ts.toDate());
    if (ts is DateTime) return DateTimeFormats.dateBR.format(ts);
    return '';
  }

  double valor(Object? v) {
    if (v is num) return v.toDouble();
    final t = (v ?? '').toString().trim();
    return double.tryParse(t.replaceAll(',', '.')) ?? 0;
  }

  final out = <Map<String, dynamic>>[];
  for (final doc in docs) {
    final e = doc.data();
    final isIncome = (e['type'] ?? 'expense').toString() == 'income';
    final cat = (e['category'] ?? '').toString().trim();
    final desc = (e['description'] ?? '').toString().trim();
    final rawDesc = (cat.isNotEmpty ? 'Categoria: $cat' : '') +
        (cat.isNotEmpty && desc.isNotEmpty ? ' — ' : '') +
        (desc.isNotEmpty ? 'Descrição: $desc' : (cat.isEmpty ? (isIncome ? 'Receita' : 'Despesa') : ''));
    final parceiro = FinanceParceirosService.doLancamento(e);
    final titulo = desc.isNotEmpty ? desc : (isIncome ? 'Receita' : 'Despesa');
    out.add({
      'sortMs': sortMs(e['date']),
      'data': data(e['date']),
      'categoria': cat,
      // Pessoa/empresa no título quando houver («Padaria Sol · Pão»).
      'titulo': parceiro == null ? titulo : '${parceiro.nome} · $titulo',
      'descricao': rawDesc.trim().isEmpty
          ? (isIncome ? 'Receita' : 'Despesa')
          : RelatorioService.sanitizeForReport(rawDesc),
      'tipo': isIncome ? 'receita' : 'despesa',
      'valor': valor(e['amount']),
      'status': (e['status'] ?? 'paid').toString(),
      'observacao': (e['observacao'] ?? '').toString().trim(),
    });
  }
  out.sort((a, b) => (a['sortMs'] as int).compareTo(b['sortMs'] as int));
  return out;
}
