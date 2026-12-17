import 'package:flutter/material.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// Rótulo de botão que NUNCA quebra no meio da palavra.
///
/// Fica sempre em UMA linha e, se a largura do botão não couber o texto
/// (ex.: dois botões lado a lado em `Expanded` num celular de 360 px),
/// encolhe a fonte em vez de virar «Compartilha / r».
///
/// Uso: `label: const RotuloBotaoUmaLinha('Compartilhar')`.
class RotuloBotaoUmaLinha extends StatelessWidget {
  const RotuloBotaoUmaLinha(this.texto, {super.key, this.style});

  final String texto;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      // Traduz pelo dicionário (lib/l10n/traducoes.dart); sem entrada = pt.
      child: Text(
        tr(texto),
        style: style,
        maxLines: 1,
        softWrap: false,
      ),
    );
  }
}
