import 'package:flutter/material.dart';

import 'rotulo_botao_uma_linha.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// ✅ Baixa rápida À VISTA no cartão do lançamento (dono, 09/12/2026):
/// «Recebido» / «Pago» e «Receber Pix» grandes, coloridos, em degradê —
/// mesmo visual no Financeiro (a receber/a pagar) e no Meu Negócio.
/// Origem: Controle Total (lib/widgets/botoes_baixa_rapida.dart, f0fabb1d).
class LinhaBaixaRapida extends StatelessWidget {
  const LinhaBaixaRapida({
    super.key,
    required this.receita,
    required this.onBaixar,
    this.onPix,
    this.rotuloBaixa,
  });

  /// true = a receber (Recebido + Receber Pix); false = a pagar (Pago).
  final bool receita;
  final VoidCallback onBaixar;
  final VoidCallback? onPix;
  final String? rotuloBaixa;

  @override
  Widget build(BuildContext context) {
    final baixa = BotaoBaixaModerno(
      key: const ValueKey('baixa.rapida'),
      rotulo: rotuloBaixa ?? (receita ? 'Recebido' : 'Pago'),
      icone: Icons.check_circle_rounded,
      cores: receita ? const [Color(0xFF16A34A), Color(0xFF15803D)] : const [Color(0xFF2563EB), Color(0xFF1D4ED8)],
      onTap: onBaixar,
    );
    if (onPix == null) return baixa;
    return Row(children: [
      Expanded(child: baixa),
      const SizedBox(width: 8),
      Expanded(
        child: BotaoBaixaModerno(
          key: const ValueKey('baixa.pix'),
          rotulo: tr('Receber Pix'),
          icone: Icons.pix_rounded,
          cores: const [Color(0xFF14B8A6), Color(0xFF0F766E)],
          onTap: onPix!,
        ),
      ),
    ]);
  }
}

/// Botão em degradê com brilho de vidro, ícone branco e rótulo que encolhe
/// (nunca corta a 360 px).
class BotaoBaixaModerno extends StatelessWidget {
  const BotaoBaixaModerno({
    super.key,
    required this.rotulo,
    required this.icone,
    required this.cores,
    required this.onTap,
  });

  final String rotulo;
  final IconData icone;
  final List<Color> cores;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Ink(
          height: 46,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: cores),
            border: Border.all(color: Colors.white.withValues(alpha: 0.35)),
            boxShadow: [BoxShadow(color: cores.last.withValues(alpha: 0.35), blurRadius: 10, offset: const Offset(0, 4))],
          ),
          child: Stack(children: [
            // Brilho de vidro em cima.
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: 18,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.white.withValues(alpha: 0.28), Colors.white.withValues(alpha: 0)],
                  ),
                ),
              ),
            ),
            Center(
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(icone, size: 20, color: Colors.white),
                const SizedBox(width: 6),
                Flexible(
                  child: RotuloBotaoUmaLinha(rotulo,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 14.5)),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}
