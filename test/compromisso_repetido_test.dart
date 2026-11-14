import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:controle_total_premium/services/yearly_commitment_repeat_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// Compromissos idênticos (série anual duplicada) contam como o mesmo.
void main() {
  test('título igual ignorando acento, maiúsculas e espaços', () {
    expect(YearlyCommitmentRepeatService.tituloComparavel('ANIVERSÁRIO  CASAMENTO'),
        YearlyCommitmentRepeatService.tituloComparavel('aniversario casamento'));
  });

  test('mesma chave no mesmo dia e horário; outro horário é outro compromisso', () {
    final d = Timestamp.fromDate(DateTime(2026, 11, 26, 9));
    final a = {'title': 'ANIVERSÁRIO CASAMENTO', 'date': d, 'time': '09:00'};
    final b = {'title': 'Aniversario casamento', 'date': d, 'time': '09:00'};
    final c = {'title': 'CASAMENTO', 'date': d, 'time': '08:00'};
    expect(YearlyCommitmentRepeatService.chaveCompromissoRepetido(a),
        YearlyCommitmentRepeatService.chaveCompromissoRepetido(b));
    expect(YearlyCommitmentRepeatService.chaveCompromissoRepetido(a) ==
        YearlyCommitmentRepeatService.chaveCompromissoRepetido(c), isFalse);
  });
}
