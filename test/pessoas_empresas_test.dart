import 'package:controle_total_premium/services/finance_parceiros_service.dart';
import 'package:controle_total_premium/utils/br_masks.dart';
import 'package:flutter_test/flutter_test.dart';

/// Cadastro de pessoas/empresas: máscaras e campos do lançamento.
void main() {
  test('CPF, CNPJ e telefone com máscara', () {
    expect(formatarCpfCnpj('12345678901'), '123.456.789-01');
    expect(formatarCpfCnpj('12345678000199'), '12.345.678/0001-99');
    expect(formatarTelefone('11987654321'), '(11) 98765-4321');
    expect(formatarTelefone('1132654321'), '(11) 3265-4321');
  });

  test('lançamento guarda e lê a pessoa/empresa', () {
    const p = FinanceParceiro(id: 'a1', nome: 'Padaria Sol', tipo: 'empresa');
    final campos = FinanceParceirosService.camposNovos(p);
    final lido = FinanceParceirosService.doLancamento(campos);
    expect(lido?.nome, 'Padaria Sol');
    expect(lido?.empresa, isTrue);
    expect(FinanceParceirosService.camposNovos(null), isEmpty);
  });
}
