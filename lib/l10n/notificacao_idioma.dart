// 🔔 Notificação LOCAL no idioma do app (dono, 18/12/2026: «push, e-mail,
// tudo nos três idiomas»).
//
// Os textos das notificações locais (lembretes da agenda, escala, financeiro)
// são montados em português em `notification_message_builder.dart`. Aqui, na
// SAÍDA (`scale_notifications_service_io.dart`), só os PEDAÇOS FIXOS são
// trocados — o que é dado do usuário (título, cliente, local, valor) passa
// intacto. Mesmas regras do servidor (`functions/push_idioma.js`), para o push
// e a notificação local falarem igual.

import 'idioma_service.dart';
import 'traducoes.dart';

class _Regra {
  const _Regra(this.re, this.en, this.es);
  final String re;
  final String en;
  final String es;
}

// Do mais específico para o mais geral. `$1` = 1.º grupo.
const List<_Regra> _regras = [
  // Antecedência / tempo
  _Regra(r'\b1 dia antes\b', '1 day before', '1 día antes'),
  _Regra(r'\b(\d+) dias antes\b', r'$1 days before', r'$1 días antes'),
  _Regra(r'\b1 hora antes\b', '1 hour before', '1 hora antes'),
  _Regra(r'\b(\d+) horas antes\b', r'$1 hours before', r'$1 horas antes'),
  _Regra(r'\b1 minuto antes\b', '1 minute before', '1 minuto antes'),
  _Regra(r'\b(\d+) minutos antes\b', r'$1 minutes before', r'$1 minutos antes'),
  _Regra(r'\bem 1 hora\b', 'in 1 hour', 'en 1 hora'),
  _Regra(r'\bem (\d+) horas\b', r'in $1 hours', r'en $1 horas'),
  _Regra(r'\bem 1 minuto\b', 'in 1 minute', 'en 1 minuto'),
  _Regra(r'\bem (\d+) minutos\b', r'in $1 minutes', r'en $1 minutos'),
  _Regra(r'^Lembrete\b', 'Reminder', 'Recordatorio'),
  _Regra(r'⏰ Agora:', '⏰ Now:', '⏰ Ahora:'),
  _Regra(r'Está na hora \(', "It's time (", 'Es la hora ('),

  // Saudação
  _Regra(r'^Olá, ', 'Hello, ', 'Hola, '),
  _Regra(r'^Olá\b', 'Hello', 'Hola'),

  // Financeiro
  _Regra(r'Conta a pagar vence hoje:', 'Bill to pay due today:', 'Cuenta por pagar vence hoy:'),
  _Regra(r'Conta a pagar vence em ', 'Bill to pay due on ', 'Cuenta por pagar vence el '),
  _Regra(r'Conta a receber vence hoje:', 'Amount to receive due today:', 'Cuenta por cobrar vence hoy:'),
  _Regra(r'Conta a receber vence em ', 'Amount to receive due on ', 'Cuenta por cobrar vence el '),
  _Regra(r'💵 Valor: ', '💵 Amount: ', '💵 Valor: '),
  _Regra(r'💰 Valor: ', '💰 Amount: ', '💰 Valor: '),
  _Regra(r'✅ Pague pelo app e mantenha seu histórico em dia\.',
      '✅ Pay through the app and keep your history up to date.',
      '✅ Paga por la app y mantén tu historial al día.'),
  _Regra(r'✅ Registre o recebimento pelo app e mantenha seu histórico em dia\.',
      '✅ Record the payment received in the app and keep your history up to date.',
      '✅ Registra el cobro en la app y mantén tu historial al día.'),

  // Linhas fixas do corpo
  _Regra(r'Toque para abrir os detalhes\.', 'Tap to open the details.', 'Toca para abrir los detalles.'),
  _Regra(r'Toque para abrir a agenda\.', 'Tap to open the calendar.', 'Toca para abrir la agenda.'),
  _Regra(r'Toque para ver a escala\.', 'Tap to see the schedule.', 'Toca para ver el turno.'),
  _Regra(r'Toque para abrir o financeiro\.', 'Tap to open finances.', 'Toca para abrir las finanzas.'),
  _Regra(r'Toque em Encerrar quando fizer, ou Adiar\.', "Tap End when you're done, or Snooze.",
      'Toca Finalizar cuando lo hagas, o Posponer.'),
  _Regra(r'👤 Cliente: ', '👤 Client: ', '👤 Cliente: '),
  _Regra(r'📂 Nº SEI: ', '📂 SEI No.: ', '📂 N.º SEI: '),
  _Regra(r'🏷️ Nº Ocorrência: ', '🏷️ Incident No.: ', '🏷️ N.º de incidencia: '),
  _Regra(r'📍 PRESENCIAL\b', '📍 IN PERSON', '📍 PRESENCIAL'),
  _Regra(r'📍 ON LINE\b', '📍 ONLINE', '📍 EN LÍNEA'),
  _Regra(r'Endereço não informado', 'Address not provided', 'Dirección no indicada'),
  _Regra(r'\bVence hoje\b', 'Due today', 'Vence hoy'),
  _Regra(r'\bVence amanhã\b', 'Due tomorrow', 'Vence mañana'),
  _Regra(r'\bConta a pagar\b', 'Bill to pay', 'Cuenta por pagar'),
  _Regra(r'\bConta a receber\b', 'Amount to receive', 'Cuenta por cobrar'),
  _Regra(r'\bSem categoria\b', 'No category', 'Sin categoría'),
  _Regra(r'Mensagem do Raio', 'Message from Raio', 'Mensaje de Raio'),

  // Tipo no título: «1 hora antes — Compromisso: …», «Escala · 1 hora antes»
  _Regra(r'— Audiência(?=:| ·|$)', '— Hearing', '— Audiencia'),
  _Regra(r'— Compromisso(?=:| ·|$)', '— Appointment', '— Compromiso'),
  _Regra(r'— Escala(?=:| ·|$)', '— Shift', '— Turno'),
  _Regra(r'— Financeiro(?=:| ·|$)', '— Finances', '— Finanzas'),
  _Regra(r'— Agenda(?=:| ·|$)', '— Calendar', '— Agenda'),
  _Regra(r'^Audiência(?= ·|$)', 'Hearing', 'Audiencia'),
  _Regra(r'^Compromisso(?= ·|$)', 'Appointment', 'Compromiso'),
  _Regra(r'^Escala(?= ·|$)', 'Shift', 'Turno'),
  _Regra(r'^Financeiro(?= ·|$)', 'Finances', 'Finanzas'),
  _Regra(r'^Agenda(?= ·|$)', 'Calendar', 'Agenda'),
  _Regra(r'^Plantão$', 'Shift', 'Guardia'),
  _Regra(r'^Hoje\b', 'Today', 'Hoy'),
  _Regra(r'^Amanhã\b', 'Tomorrow', 'Mañana'),
];

/// Troca os pedaços fixos de [texto] (título ou corpo) pelo idioma [codigo]
/// ('pt' | 'en' | 'es'; padrão = idioma do app). Português volta igual.
String notificacaoNoIdioma(String texto, [String? codigo]) {
  final c = codigo ?? IdiomaService.instance.codigo;
  if ((c != 'en' && c != 'es') || texto.isEmpty) return texto;
  // Texto inteiro já conhecido no dicionário (chave exata; numa linha só,
  // também o modelo «… {0} …» — em várias linhas o modelo engoliria o resto).
  final inteiro = texto.contains('\n')
      ? traducaoExata(c, texto)
      : traduzirPara(c, texto);
  if (inteiro != null && inteiro != texto) return inteiro;
  var s = texto;
  for (final r in _regras) {
    final destino = c == 'en' ? r.en : r.es;
    s = s.replaceAllMapped(RegExp(r.re, multiLine: true), (m) {
      var out = destino;
      for (var g = m.groupCount; g >= 1; g--) {
        out = out.replaceAll('\$$g', m.group(g) ?? '');
      }
      return out;
    });
  }
  return s;
}
