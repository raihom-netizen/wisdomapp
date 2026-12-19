import 'package:controle_total_premium/services/alteracoes_sync_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('mexeuEm: coleção e documento de settings', () {
    AlteracoesSyncService.ultimasColecoes = {'fixed_expenses', 'settings'};
    AlteracoesSyncService.ultimosSettings = {'custom_categories'};
    expect(AlteracoesSyncService.mexeuEm({'fixed_expenses'}), isTrue);
    expect(AlteracoesSyncService.mexeuEm({'reminders'}), isFalse);
    expect(
        AlteracoesSyncService.mexeuEm({'settings/custom_categories'}), isTrue);
    expect(AlteracoesSyncService.mexeuEm({'settings/ocorrencias_naturezas'}),
        isFalse);
  });

  test('Financeiro cobre lançamentos, fixas, bancos e objetivos', () {
    for (final c in [
      'transactions',
      'fixed_expenses',
      'fixed_incomes',
      'finance_accounts',
      'goals',
    ]) {
      expect(AlteracoesSyncService.colecoesFinanceiro.contains(c), isTrue,
          reason: c);
    }
  });
}
