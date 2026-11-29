import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Capa AUTOMÁTICA do curso/dica (dono, 29/11/2026): quando o gestor não envia
/// capa, monta uma moderna no padrão azul e dourado — logo do WISDOMAPP
/// FLUTUANDO (efeito suspenso, como um GIF), «SABEDORIA FINANCEIRA» e o nome
/// «JOHNATHAN TARLEY» (sem o Raio). Tudo desenhado na hora (nítido em qualquer
/// resolução) com uma única imagem leve (`capa_logo_wisdom.webp`, ~48 KB).
class CursoCapaAutomatica extends StatefulWidget {
  const CursoCapaAutomatica({super.key, this.titulo = '', this.dica = false});

  final String titulo;
  final bool dica;

  @override
  State<CursoCapaAutomatica> createState() => _CursoCapaAutomaticaState();
}

class _CursoCapaAutomaticaState extends State<CursoCapaAutomatica>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3200),
  );

  @override
  void initState() {
    super.initState();
    // Respeita «reduzir movimento» do aparelho.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final reduzir = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
      if (!reduzir) _anim.repeat();
    });
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final h = c.maxHeight.isFinite ? c.maxHeight : 180.0;
      final w = c.maxWidth.isFinite ? c.maxWidth : h * 16 / 9;
      final logo = (h * 0.44).clamp(30.0, 140.0);
      final dpr = MediaQuery.devicePixelRatioOf(context).clamp(1.0, 3.0);
      final grande = h >= 110;
      final fTag = (h * 0.055).clamp(7.0, 13.0);
      final fNome = (h * 0.07).clamp(8.0, 16.0);
      return RepaintBoundary(
        child: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(0, -0.25),
              radius: 1.15,
              colors: [Color(0xFF0E2A63), Color(0xFF071A3F), Color(0xFF020810)],
            ),
          ),
          child: Stack(fit: StackFit.expand, children: [
            // Linhas douradas finas nos cantos (moldura moderna).
            Positioned.fill(
              child: CustomPaint(painter: _MolduraDourada()),
            ),
            AnimatedBuilder(
              animation: _anim,
              builder: (context, _) {
                final t = _anim.value * 2 * math.pi;
                final sobe = math.sin(t) * h * 0.035; // flutua
                final giro = math.sin(t) * 0.07; // leve 3D
                final sombra = 0.75 + 0.25 * math.cos(t);
                return Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Transform.translate(
                      offset: Offset(0, -sobe.abs() - h * 0.01),
                      child: Transform(
                        alignment: Alignment.center,
                        transform: Matrix4.identity()
                          ..setEntry(3, 2, 0.0015)
                          ..rotateY(giro),
                        child: Container(
                          decoration: BoxDecoration(
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFFD4AF37).withValues(alpha: 0.35),
                                blurRadius: logo * 0.35,
                              ),
                            ],
                          ),
                          child: Image.asset(
                            'assets/images/capa_logo_wisdom.webp',
                            width: logo,
                            height: logo,
                            fit: BoxFit.contain,
                            filterQuality: FilterQuality.high,
                            cacheWidth: (logo * dpr).round().clamp(64, 512),
                          ),
                        ),
                      ),
                    ),
                    // sombra no «chão» que respira com a flutuação
                    Container(
                      width: logo * 0.55 * sombra,
                      height: math.max(3.0, h * 0.025),
                      margin: EdgeInsets.only(top: h * 0.015, bottom: h * 0.03),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(999),
                        gradient: RadialGradient(colors: [
                          Colors.black.withValues(alpha: 0.55 * sombra),
                          Colors.black.withValues(alpha: 0),
                        ]),
                      ),
                    ),
                    Text(
                      'SABEDORIA FINANCEIRA',
                      style: TextStyle(
                        color: const Color(0xFFD4AF37),
                        fontSize: fTag,
                        fontWeight: FontWeight.w800,
                        letterSpacing: fTag * 0.35,
                      ),
                    ),
                    SizedBox(height: h * 0.015),
                    Text(
                      'JOHNATHAN TARLEY',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.92),
                        fontSize: fNome,
                        fontWeight: FontWeight.w900,
                        letterSpacing: fNome * 0.22,
                      ),
                    ),
                    if (grande && widget.titulo.trim().isNotEmpty) ...[
                      SizedBox(height: h * 0.03),
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: w * 0.08),
                        child: Text(
                          widget.titulo.trim(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: const Color(0xFFFFE08A),
                            fontSize: (h * 0.06).clamp(9.0, 15.0),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
          ]),
        ),
      );
    });
  }
}

class _MolduraDourada extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = const Color(0xFFD4AF37).withValues(alpha: 0.55)
      ..strokeWidth = 1.4
      ..style = PaintingStyle.stroke;
    final m = size.shortestSide * 0.06;
    final l = size.shortestSide * 0.16;
    final r = Rect.fromLTWH(m, m, size.width - 2 * m, size.height - 2 * m);
    canvas
      ..drawLine(r.topLeft, r.topLeft + Offset(l, 0), p)
      ..drawLine(r.topLeft, r.topLeft + Offset(0, l), p)
      ..drawLine(r.topRight, r.topRight - Offset(l, 0), p)
      ..drawLine(r.topRight, r.topRight + Offset(0, l), p)
      ..drawLine(r.bottomLeft, r.bottomLeft + Offset(l, 0), p)
      ..drawLine(r.bottomLeft, r.bottomLeft - Offset(0, l), p)
      ..drawLine(r.bottomRight, r.bottomRight - Offset(l, 0), p)
      ..drawLine(r.bottomRight, r.bottomRight - Offset(0, l), p);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
