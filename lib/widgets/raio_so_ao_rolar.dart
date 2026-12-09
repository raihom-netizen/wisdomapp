import 'package:flutter/material.dart';

import '../assessor/raio_avisos.dart';
import 'raio_com_balao.dart';

/// 👁️ Raio ⚡ igual à seta «subir ao topo» (dono, 09/12/2026, padrão Controle
/// Total): só aparece quando a tela é rolada — não fica fixo em cima do
/// conteúdo. Exceções: mensagem nova do Raio (pisca com o contador) e o balão
/// «Bom dia! Posso ajudar?» enquanto fala. Escondido, não recebe toque.
class RaioSoAoRolar extends StatefulWidget {
  const RaioSoAoRolar({super.key, required this.controller, required this.child, this.showAfter = 100});

  /// Lista do módulo aberto (`null` = nenhuma: só as exceções mostram o Raio).
  final ScrollController? controller;
  final Widget child;
  final double showAfter;

  @override
  State<RaioSoAoRolar> createState() => _RaioSoAoRolarState();
}

class _RaioSoAoRolarState extends State<RaioSoAoRolar> {
  bool _rolou = false;

  @override
  void initState() {
    super.initState();
    widget.controller?.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) => _onScroll());
  }

  @override
  void didUpdateWidget(RaioSoAoRolar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller?.removeListener(_onScroll);
      widget.controller?.addListener(_onScroll);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _onScroll());
  }

  @override
  void dispose() {
    widget.controller?.removeListener(_onScroll);
    super.dispose();
  }

  void _onScroll() {
    final c = widget.controller;
    final show = c != null && c.positions.length == 1 && c.offset > widget.showAfter;
    if (show != _rolou && mounted) setState(() => _rolou = show);
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<RaioAvisosEstado>(
      valueListenable: RaioAvisosService.instance.estado,
      builder: (context, e, _) => ValueListenableBuilder<bool>(
        valueListenable: RaioComBalao.falando,
        builder: (context, falando, _) {
          final v = _rolou || e.naoLidas > 0 || falando;
          return IgnorePointer(
            ignoring: !v,
            child: AnimatedOpacity(
              opacity: v ? 1 : 0,
              duration: const Duration(milliseconds: 160),
              child: AnimatedScale(
                scale: v ? 1 : 0.88,
                duration: const Duration(milliseconds: 160),
                curve: Curves.easeOutCubic,
                child: widget.child,
              ),
            ),
          );
        },
      ),
    );
  }
}
