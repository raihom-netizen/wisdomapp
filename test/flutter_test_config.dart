// Configuração global dos testes: o ambiente de teste do Flutter finge um
// aparelho en_US; sem isto a regra automática de idioma (lib/l10n) traduziria
// as telas para o inglês e os testes que procuram textos em português
// falhariam. Os testes de idioma escolhem o idioma explicitamente.
import 'dart:async';

import 'package:controle_total_premium/l10n/idioma_service.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  IdiomaService.instance.definirParaTeste(IdiomaPreferencia.ptBR);
  await testMain();
}
