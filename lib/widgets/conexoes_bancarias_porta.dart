import 'package:flutter/material.dart';

import '../constants/conexoes_bancarias.dart';

/// Porta ÚNICA de qualquer card/botão/menu/aviso NOVO de conectar banco ou
/// Mercado Pago (porte do Controle Total, 08/12/2026).
///
/// Chave [ConexoesBancarias.ligadas] desligada → não desenha nada
/// (`SizedBox.shrink`), nem constrói o [builder]. Ligada → mostra o conteúdo.
class ConexoesBancariasPorta extends StatelessWidget {
  const ConexoesBancariasPorta({super.key, required this.builder});

  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) {
    if (!ConexoesBancarias.ligadas) return const SizedBox.shrink();
    return builder(context);
  }
}
