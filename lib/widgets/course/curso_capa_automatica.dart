import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';
import 'package:controle_total_premium/l10n/traducao_conteudo.dart';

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

  // Desempenho (29/11/2026): a flutuação só roda com a capa NA TELA. Antes
  // cada capa de uma lista animava sem parar (60 quadros/s × N cards, mesmo
  // fora da rolagem). Agora: pausa fora da tela, retoma ao voltar.
  final List<ScrollPosition> _posicoes = [];
  bool _verificacaoAgendada = false;
  bool _reduzirMovimento = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduzirMovimento = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    _ligarRolagens();
    _agendarVerificacao();
  }

  void _ligarRolagens() {
    final novas = <ScrollPosition>[];
    for (final eixo in Axis.values) {
      final pos = Scrollable.maybeOf(context, axis: eixo)?.position;
      if (pos != null && !novas.contains(pos)) novas.add(pos);
    }
    for (final p in _posicoes) {
      if (!novas.contains(p)) p.removeListener(_agendarVerificacao);
    }
    for (final p in novas) {
      if (!_posicoes.contains(p)) p.addListener(_agendarVerificacao);
    }
    _posicoes
      ..clear()
      ..addAll(novas);
  }

  /// Uma verificação por quadro, no máximo (a rolagem chama muitas vezes).
  void _agendarVerificacao() {
    if (_verificacaoAgendada) return;
    _verificacaoAgendada = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _verificacaoAgendada = false;
      if (mounted) _aplicarVisibilidade();
    });
  }

  bool _naTela() {
    final ro = context.findRenderObject();
    if (ro is! RenderBox || !ro.attached || !ro.hasSize) return false;
    final tela = Offset.zero & MediaQuery.sizeOf(context);
    final r = ro.localToGlobal(Offset.zero) & ro.size;
    return r.overlaps(tela);
  }

  void _aplicarVisibilidade() {
    final animar = !_reduzirMovimento && _naTela();
    if (animar && !_anim.isAnimating) {
      _anim.repeat();
    } else if (!animar && _anim.isAnimating) {
      _anim.stop();
    }
  }

  @override
  void dispose() {
    for (final p in _posicoes) {
      p.removeListener(_agendarVerificacao);
    }
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      // Mudou o tamanho/posição (ex.: grade reorganizada): confere de novo.
      _agendarVerificacao();
      final h = c.maxHeight.isFinite ? c.maxHeight : 180.0;
      final w = c.maxWidth.isFinite ? c.maxWidth : h * 16 / 9;
      final logo = (h * 0.44).clamp(30.0, 140.0);
      final dpr = MediaQuery.devicePixelRatioOf(context).clamp(1.0, 3.0);
      final grande = h >= 110;
      final fTag = (h * 0.055).clamp(7.0, 13.0);
      final fNome = (h * 0.07).clamp(8.0, 16.0);
      // Logo + brilho desenhados UMA vez (RepaintBoundary): a animação só
      // move/gira a camada pronta — antes a sombra com desfoque e os textos
      // eram refeitos a cada quadro.
      final logoPronto = RepaintBoundary(
        child: DecoratedBox(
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
            filterQuality: FilterQuality.medium,
            cacheWidth: (logo * dpr).round().clamp(64, 512),
          ),
        ),
      );
      final sombraChao = DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          gradient: RadialGradient(colors: [
            Colors.black.withValues(alpha: 0.55),
            Colors.black.withValues(alpha: 0),
          ]),
        ),
        child: SizedBox(width: logo * 0.55, height: math.max(3.0, h * 0.025)),
      );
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
            const Positioned.fill(
              child: CustomPaint(painter: _MolduraDourada()),
            ),
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AnimatedBuilder(
                  animation: _anim,
                  child: logoPronto,
                  builder: (context, child) {
                    final t = _anim.value * 2 * math.pi;
                    final sobe = math.sin(t) * h * 0.035; // flutua
                    final giro = math.sin(t) * 0.07; // leve 3D
                    return Transform.translate(
                      offset: Offset(0, -sobe.abs() - h * 0.01),
                      child: Transform(
                        alignment: Alignment.center,
                        transform: Matrix4.identity()
                          ..setEntry(3, 2, 0.0015)
                          ..rotateY(giro),
                        child: child,
                      ),
                    );
                  },
                ),
                // sombra no «chão» que respira com a flutuação (só escala e
                // opacidade — sem refazer o layout)
                Padding(
                  padding: EdgeInsets.only(top: h * 0.015, bottom: h * 0.03),
                  child: AnimatedBuilder(
                    animation: _anim,
                    child: sombraChao,
                    builder: (context, child) {
                      final t = _anim.value * 2 * math.pi;
                      final sombra = 0.75 + 0.25 * math.cos(t);
                      return Opacity(
                        opacity: sombra.clamp(0.0, 1.0),
                        child: Transform.scale(scaleX: sombra, child: child),
                      );
                    },
                  ),
                ),
                Text(
                  tr('SABEDORIA FINANCEIRA'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: const Color(0xFFD4AF37),
                    fontSize: fTag,
                    fontWeight: FontWeight.w800,
                    letterSpacing: fTag * 0.35,
                  ),
                ),
                SizedBox(height: h * 0.015),
                Text(
                  tr('JOHNATHAN TARLEY'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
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
                      trc(widget.titulo.trim()),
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
            ),
          ]),
        ),
      );
    });
  }
}

class _MolduraDourada extends CustomPainter {
  const _MolduraDourada();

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
