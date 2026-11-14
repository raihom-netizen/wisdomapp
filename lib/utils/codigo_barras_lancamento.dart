/// Código de barras / linha digitável gravado no lançamento (igual ao
/// Controle Total): `codigoBarras` do boleto ou `chaveFiscal` da nota.
library;

String codigoBarrasDoLancamento(Map<String, dynamic>? d) {
  if (d == null) return '';
  for (final campo in ['codigoBarras', 'chaveFiscal']) {
    final v = (d[campo] ?? '').toString().replaceAll(RegExp(r'\D'), '');
    if (v.length >= 20) return v;
  }
  return '';
}
