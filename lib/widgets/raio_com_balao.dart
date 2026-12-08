import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../assessor/raio_avisos.dart';

const _kMarinho = Color(0xFF0A2540);

/// Balão de conversa ao lado do Raio flutuante (padrão dos 4 apps desde
/// 08/12/2026 — copiado do Controle Total): «👋 Bom dia! Posso ajudar? Toque
/// em mim ⚡» ou «✨ 2 novidades para você».
/// Aparece UMA vez por sessão (e de novo quando chega aviso novo), some
/// sozinho em 7 s, toque abre o chat, «×» fecha. Nunca cobre o módulo: fica
/// encostado à esquerda do botão, largura máxima 210 px.
class RaioComBalao extends StatefulWidget {
  /// Ver [_RaioComBalaoState.falando].
  static ValueListenable<bool> get falando => _RaioComBalaoState.falando;

  const RaioComBalao({super.key, required this.child, required this.onTap});

  final Widget child;
  final VoidCallback onTap;

  @override
  State<RaioComBalao> createState() => _RaioComBalaoState();
}

class _RaioComBalaoState extends State<RaioComBalao> {
  /// `true` enquanto o balão está na tela.
  static final ValueNotifier<bool> falando = ValueNotifier(false);

  static bool _saudouNestaSessao = false;
  static int _ultimoN = 0;
  String _texto = '';
  bool _visivel = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    RaioAvisosService.instance.estado.addListener(_mudou);
    if (!_saudouNestaSessao) {
      _saudouNestaSessao = true;
      final h = DateTime.now().hour;
      final oi = h < 12 ? 'Bom dia' : (h < 18 ? 'Boa tarde' : 'Boa noite');
      _timer = Timer(const Duration(seconds: 2), () => _mostrar('👋 $oi! Posso ajudar? Toque em mim ⚡'));
    }
  }

  void _mudou() {
    final n = RaioAvisosService.instance.estado.value.naoLidas;
    if (n > _ultimoN && n > 0) {
      _mostrar(n == 1 ? '✨ 1 novidade para você' : '✨ $n novidades para você');
    }
    _ultimoN = n;
  }

  void _mostrar(String t) {
    if (!mounted) return;
    _timer?.cancel();
    setState(() {
      _texto = t;
      _visivel = true;
    });
    falando.value = true;
    _timer = Timer(const Duration(seconds: 7), _esconder);
  }

  void _esconder() {
    falando.value = false;
    if (mounted) setState(() => _visivel = false);
  }

  @override
  void dispose() {
    _timer?.cancel();
    falando.value = false;
    RaioAvisosService.instance.estado.removeListener(_mudou);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final escuro = Theme.of(context).brightness == Brightness.dark;
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          transitionBuilder: (c, a) => FadeTransition(
            opacity: a,
            child: SlideTransition(position: Tween(begin: const Offset(0.15, 0), end: Offset.zero).animate(a), child: c),
          ),
          child: !_visivel
              ? const SizedBox.shrink()
              : ConstrainedBox(
                  key: ValueKey(_texto),
                  constraints: const BoxConstraints(maxWidth: 210),
                  child: Material(
                    color: escuro ? const Color(0xFF1E293B) : Colors.white,
                    elevation: 4,
                    shadowColor: const Color(0x33051937),
                    borderRadius: const BorderRadius.only(
                      topLeft: Radius.circular(16),
                      topRight: Radius.circular(16),
                      bottomLeft: Radius.circular(16),
                      bottomRight: Radius.circular(4),
                    ),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () {
                        _esconder();
                        widget.onTap();
                      },
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                _texto,
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  height: 1.3,
                                  fontWeight: FontWeight.w600,
                                  color: escuro ? Colors.white : _kMarinho,
                                ),
                              ),
                            ),
                            InkResponse(
                              radius: 14,
                              onTap: _esconder,
                              child: Padding(
                                padding: const EdgeInsets.all(4),
                                child: Icon(Icons.close_rounded, size: 14, color: escuro ? Colors.white70 : Colors.black45),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
        ),
        const SizedBox(width: 6),
        widget.child,
      ],
    );
  }
}
