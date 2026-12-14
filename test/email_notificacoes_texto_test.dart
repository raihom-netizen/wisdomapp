// E-mail desligado por padrão (dono, 14/12/2026): o texto da tela avisa que
// licença e pagamento chegam sempre por e-mail.
import 'package:controle_total_premium/screens/local_notification_settings_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('desligado: texto exato pedido pelo dono', () {
    expect(
      textoEmailNotificacoes(false),
      'E-mail (desligado). Avisos da sua licença e pagamento chegam sempre por e-mail.',
    );
  });

  test('ligado: avisa que licença e pagamento continuam chegando', () {
    final t = textoEmailNotificacoes(true);
    expect(t, startsWith('E-mail (ligado).'));
    expect(t, contains('licença e pagamento'));
  });
}
