import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:controle_total_premium/services/recorrentes_auto_service.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _c(String titulo, int dia,
        {String time = '07:00', String end = '08:00', String type = 'compromisso'}) =>
    {
      'title': titulo,
      'type': type,
      'agendaKind': 'compromisso_particular',
      'date': Timestamp.fromDate(DateTime(2026, 11, dia)),
      'time': time,
      'endTime': end,
    };

void main() {
  test('4 compromissos iguais viram recorrente; 3 não', () {
    final lista = [
      for (var d = 1; d <= 4; d++) _c('Academia', d),
      for (var d = 1; d <= 3; d++) _c('Dentista', d),
    ];
    final s = RecorrentesAutoService.sugerir(
      lista,
      existentes: const {},
      dispensados: const {},
    );
    expect(s.map((e) => e.nome), ['Academia']);
    expect(s.single.vezes, 4);
    expect(s.single.inicio, '07:00');
    expect(s.single.fim, '08:00');
  });

  test('título com acento/maiúscula/espaço conta como o mesmo', () {
    final lista = [
      _c('Reunião', 1),
      _c('reuniao', 2),
      _c('REUNIÃO ', 3),
      _c('Reunião  ', 4),
    ];
    final s = RecorrentesAutoService.sugerir(lista,
        existentes: const {}, dispensados: const {});
    expect(s.single.chave, 'reuniao');
  });

  test('já existe, dispensado, audiência e série anual não criam', () {
    final academia = [for (var d = 1; d <= 5; d++) _c('Academia', d)];
    expect(
      RecorrentesAutoService.sugerir(academia,
          existentes: {'academia'}, dispensados: const {}),
      isEmpty,
    );
    expect(
      RecorrentesAutoService.sugerir(academia,
          existentes: const {}, dispensados: {'academia'}),
      isEmpty,
    );
    final audiencias = [
      for (var d = 1; d <= 5; d++) _c('Audiência', d, type: 'audiencia')
    ];
    expect(
      RecorrentesAutoService.sugerir(audiencias,
          existentes: const {}, dispensados: const {}),
      isEmpty,
    );
    final anual = [
      for (var d = 1; d <= 5; d++) {..._c('Aniversário', d), 'repeatYearly': true}
    ];
    expect(
      RecorrentesAutoService.sugerir(anual,
          existentes: const {}, dispensados: const {}),
      isEmpty,
    );
  });

  test('id estável e cor pelo assunto', () {
    expect(RecorrentesAutoService.idAuto('academia do bairro'),
        'auto_academia_do_bairro');
    expect(RecorrentesAutoService.corPadraoHex('Culto de domingo'), '#E11D48');
    expect(RecorrentesAutoService.maisUmaHora('23:30'), '00:30');
  });

  test('chavesExistentes cobre nome atual e título de origem', () {
    final c = RecorrentesAutoService.chavesExistentes(const [
      CompromissoRecorrente(
        nome: 'Treino',
        inicio: '07:00',
        fim: '08:00',
        colorHex: '#059669',
        autoCriado: true,
        autoTitulo: 'academia',
      ),
    ]);
    expect(c, containsAll(['treino', 'academia']));
  });
}
