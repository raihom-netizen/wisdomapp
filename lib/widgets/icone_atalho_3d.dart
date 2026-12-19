import 'package:flutter/material.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// Ícone «3D» de atalho (emoji num quadrado arredondado em degradê, brilho de
/// vidro, borda clara e sombra colorida) — cópia do Controle Total
/// (`vendas_atalhos_profissao.dart`), 07/12/2026.
class IconeAtalho3D extends StatelessWidget {
  const IconeAtalho3D({super.key, required this.emoji, required this.cor, this.tamanho = 36});

  final String emoji;
  final Color cor;
  final double tamanho;

  @override
  Widget build(BuildContext context) {
    final hsl = HSLColor.fromColor(cor);
    Color luz(double d) => hsl.withLightness((hsl.lightness + d).clamp(0.0, 1.0)).toColor();
    final raio = BorderRadius.circular(tamanho * 0.3);
    return Container(
      width: tamanho,
      height: tamanho,
      decoration: BoxDecoration(
        borderRadius: raio,
        gradient: LinearGradient(
          colors: [luz(0.18), cor, luz(-0.14)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        border: Border.all(color: Colors.white.withValues(alpha: 0.7), width: 1.2),
        boxShadow: [
          BoxShadow(color: luz(-0.2).withValues(alpha: 0.45), blurRadius: 6, offset: const Offset(0, 3)),
        ],
      ),
      child: Stack(alignment: Alignment.center, children: [
        // Brilho de vidro na metade de cima.
        Positioned(
          top: 1,
          left: 3,
          right: 3,
          height: tamanho * 0.42,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.vertical(top: Radius.circular(tamanho * 0.26), bottom: Radius.circular(tamanho * 0.5)),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.white.withValues(alpha: 0.55), Colors.white.withValues(alpha: 0.0)],
              ),
            ),
          ),
        ),
        Text(
          trv(emoji),
          style: TextStyle(
            fontSize: tamanho * 0.5,
            shadows: const [Shadow(color: Color(0x59000000), blurRadius: 3, offset: Offset(0, 1.5))],
          ),
        ),
      ]),
    );
  }
}
