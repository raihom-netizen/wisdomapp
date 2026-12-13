import 'package:flutter/material.dart';

/// Tipo do aviso → selo moderno abaixo das logos (dono, 13/12/2026:
/// «manutenção com ícone de ferramenta moderno, melhorias com foguete»).
enum TipoAviso { manutencao, melhorias }

/// 📖⚡ Logo do WisdomApp + Raio lado a lado — padrão dos avisos de
/// manutenção, melhorias, novidades e nova versão (igual Controle Total,
/// dono, 13/12/2026). Com [tipo], o selo do tipo aparece ABAIXO das logos.
class LogosAppRaio extends StatelessWidget {
  const LogosAppRaio({super.key, this.tamanho = 44, this.vertical = false, this.tipo});

  final double tamanho;
  final bool vertical;
  final TipoAviso? tipo;

  @override
  Widget build(BuildContext context) {
    final app = ClipRRect(
      borderRadius: BorderRadius.circular(tamanho * 0.24),
      child: Image.asset('assets/images/icon.png', width: tamanho, height: tamanho, fit: BoxFit.cover),
    );
    final raio = Image.asset('assets/images/raio_assessor.png', width: tamanho, height: tamanho);
    final gap = SizedBox(width: tamanho * 0.12, height: tamanho * 0.12);
    final logos = vertical
        ? Column(mainAxisSize: MainAxisSize.min, children: [app, gap, raio])
        : Row(mainAxisSize: MainAxisSize.min, children: [app, gap, raio]);
    final t = tipo;
    if (t == null) return logos;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      logos,
      SizedBox(height: tamanho * 0.18),
      SeloTipoAviso(tipo: t, tamanho: tamanho * 0.86),
    ]);
  }
}

/// Selo «3D» do tipo: quadrado arredondado em degradê, brilho de vidro e
/// ícone branco — 🔧 manutenção (âmbar) · 🚀 melhorias/novidades (roxo-azul).
class SeloTipoAviso extends StatelessWidget {
  const SeloTipoAviso({super.key, required this.tipo, this.tamanho = 40});

  final TipoAviso tipo;
  final double tamanho;

  @override
  Widget build(BuildContext context) {
    final (cores, icone) = switch (tipo) {
      TipoAviso.manutencao => (const [Color(0xFFF59E0B), Color(0xFFD97706), Color(0xFFB45309)], Icons.handyman_rounded),
      TipoAviso.melhorias => (const [Color(0xFF8B5CF6), Color(0xFF6D28D9), Color(0xFF2563EB)], Icons.rocket_launch_rounded),
    };
    return Container(
      key: ValueKey('selo.${tipo.name}'),
      width: tamanho,
      height: tamanho,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(tamanho * 0.3),
        gradient: LinearGradient(colors: cores, begin: Alignment.topLeft, end: Alignment.bottomRight),
        border: Border.all(color: Colors.white.withValues(alpha: 0.7), width: 1.4),
        boxShadow: [BoxShadow(color: cores[1].withValues(alpha: 0.45), blurRadius: 10, offset: const Offset(0, 4))],
      ),
      child: Stack(alignment: Alignment.center, children: [
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: tamanho * 0.45,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.vertical(top: Radius.circular(tamanho * 0.3)),
              gradient: LinearGradient(
                colors: [Colors.white.withValues(alpha: 0.35), Colors.white.withValues(alpha: 0.0)],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
            ),
          ),
        ),
        Icon(icone, color: Colors.white, size: tamanho * 0.56),
      ]),
    );
  }
}
