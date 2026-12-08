import 'dart:async';

import 'package:flutter/material.dart';

/// 🖐️ Botão flutuante que o usuário arrasta para longe (dono, 06/12/2026).
///
/// O Raio ⚡ e a seta verde «subir» às vezes ficam em cima do botão que a
/// pessoa quer tocar. Agora dá para arrastá-los para cima ou para o lado:
/// ficam ali alguns segundos (o tempo de tocar no que estava embaixo) e
/// voltam sozinhos, com animação, para o lugar de origem. O toque normal
/// continua funcionando (arrastar só começa quando o dedo se move).
class ArrastaEVolta extends StatefulWidget {
  const ArrastaEVolta({super.key, required this.child, this.volta = const Duration(seconds: 6), this.livre = false});

  /// 🕊️ Raio «mais livre» (dono, 08/12/2026, padrão Controle Total): fica ONDE
  /// o usuário soltar (não volta sozinho) e o lugar vale para todas as telas.
  /// Dois toques = volta ao canto.
  final bool livre;

  final Widget child;

  /// Quanto tempo fica fora do lugar antes de voltar.
  final Duration volta;

  /// Atalho para `floatingActionButton:` que pode ser nulo.
  static Widget? fab(Widget? child) => child == null ? null : ArrastaEVolta(child: child);

  @override
  State<ArrastaEVolta> createState() => _ArrastaEVoltaState();
}

class _ArrastaEVoltaState extends State<ArrastaEVolta> {
  static Offset _livreSalvo = Offset.zero;
  late Offset _d = widget.livre ? _livreSalvo : Offset.zero;
  bool _arrastando = false;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  /// Não deixa sair da tela (o botão fica no canto de baixo à direita).
  Offset _limitar(Offset o) {
    final t = MediaQuery.sizeOf(context);
    return Offset(o.dx.clamp(-(t.width - 90).clamp(0.0, double.infinity), 12.0),
        o.dy.clamp(-(t.height - 200).clamp(0.0, double.infinity), 12.0));
  }

  void _voltar() {
    _timer?.cancel();
    if (!mounted || _d == Offset.zero) return;
    if (widget.livre) _livreSalvo = Offset.zero;
    setState(() => _d = Offset.zero);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: _arrastando ? Duration.zero : const Duration(milliseconds: 420),
      curve: Curves.easeOutBack,
      transform: Matrix4.translationValues(_d.dx, _d.dy, 0),
      child: GestureDetector(
        onPanStart: (_) {
          _timer?.cancel();
          setState(() => _arrastando = true);
        },
        onPanUpdate: (e) => setState(() => _d = _limitar(_d + e.delta)),
        onPanEnd: (_) {
          setState(() => _arrastando = false);
          _timer?.cancel();
          if (widget.livre) {
            _livreSalvo = _d;
          } else {
            _timer = Timer(widget.volta, _voltar);
          }
        },
        onPanCancel: () => setState(() => _arrastando = false),
        // Dois toques rápidos enquanto está fora do lugar: volta na hora.
        onDoubleTap: _d == Offset.zero ? null : _voltar,
        child: AnimatedScale(
          scale: _arrastando ? 1.08 : 1,
          duration: const Duration(milliseconds: 120),
          child: widget.child,
        ),
      ),
    );
  }
}
