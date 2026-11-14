import 'package:controle_total_premium/utils/pdf_financeiro_super_extrato.dart';
import 'package:flutter_test/flutter_test.dart';

/// PDF financeiro: analítico × sintético, tudo/receitas/despesas (14/11/2026).
void main() {
  final linhas = <Map<String, dynamic>>[
    for (var i = 0; i < 40; i++)
      {
        'sortMs': DateTime(2026, 9 + (i % 3), 1 + i % 27).millisecondsSinceEpoch,
        'data': '${(1 + i % 27).toString().padLeft(2, '0')}/${(9 + i % 3).toString().padLeft(2, '0')}/2026',
        'categoria': ['Mercado', 'Salário', 'Combustível', 'Aluguel'][i % 4],
        'titulo': 'Lançamento $i',
        'tipo': i % 4 == 1 ? 'receita' : 'despesa',
        'valor': 10.0 + i,
        'status': i % 5 == 0 ? 'pending' : 'paid',
      },
  ];

  for (final modo in ['analitico', 'sintetico']) {
    for (final so in ['', 'receita', 'despesa']) {
      test('gera PDF $modo ${so.isEmpty ? 'tudo' : so}', () async {
        final bytes = await gerarPdfFinanceiroSuperExtrato(
          transacoes: linhas,
          nomeUsuario: 'Teste',
          conta: '',
          periodo: '01/09/2026 a 30/11/2026',
          saldoAbertura: 100,
          totalReceitas: 500,
          totalDespesas: 900,
          modo: modo,
          soTipo: so,
        );
        expect(bytes.length, greaterThan(1500));
        expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
      });
    }
  }
}
