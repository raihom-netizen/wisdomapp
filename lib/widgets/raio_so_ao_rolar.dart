import 'package:flutter/material.dart';

import '../assessor/raio_avisos.dart';

/// 👁️ Raio ⚡ igual à seta «subir ao topo» (dono, 09/12/2026, padrão Controle
/// Total): só aparece quando a tela é rolada — não fica fixo em cima do
/// conteúdo. Exceção: mensagem nova do Raio (pisca com o contador). Sem balão
/// de saudação (dono, 10/12/2026). Escondido, não recebe toque.
///
/// 🤝 Conjunto com a seta (dono, 10/12/2026): `rolou` vem da própria seta
/// (`ScrollToTopArea.acima`) — os dois aparecem juntos e arrastam juntos.
class RaioSoAoRolar extends StatelessWidget {
  const RaioSoAoRolar({super.key, required this.rolou, required this.child});

  /// A seta verde está visível (a tela foi rolada).
  final bool rolou;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<RaioAvisosEstado>(
      valueListenable: RaioAvisosService.instance.estado,
      builder: (context, e, _) {
        final v = rolou || e.naoLidas > 0;
        return IgnorePointer(
          ignoring: !v,
          child: AnimatedOpacity(
            opacity: v ? 1 : 0,
            duration: const Duration(milliseconds: 160),
            child: AnimatedScale(
              scale: v ? 1 : 0.88,
              duration: const Duration(milliseconds: 160),
              curve: Curves.easeOutCubic,
              child: child,
            ),
          ),
        );
      },
    );
  }
}
