import 'package:flutter/material.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// Botão moderno e colorido da barra superior (configurações, admin,
/// notificações, sair): quadrado arredondado com degradê, ícone branco e
/// sombra leve. Pedido do dono, 24/11/2026.
class BotaoTopoColorido extends StatelessWidget {
  const BotaoTopoColorido({
    super.key,
    required this.icone,
    required this.cores,
    required this.dica,
    required this.onTap,
    this.tamanho = 38,
    this.selo,
    this.ativo = false,
  });

  final IconData icone;
  final List<Color> cores;
  final String dica;
  final VoidCallback? onTap;
  final double tamanho;

  /// Contador opcional (ex.: notificações pendentes).
  final int? selo;

  /// Realce quando a tela do botão está aberta.
  final bool ativo;

  static const configuracoes = [Color(0xFF6366F1), Color(0xFF8B5CF6)];
  static const admin = [Color(0xFF0EA5E9), Color(0xFF6366F1)];
  static const notificacoes = [Color(0xFFF59E0B), Color(0xFFF97316)];
  static const sair = [Color(0xFFF43F5E), Color(0xFFDC2626)];

  @override
  Widget build(BuildContext context) {
    final n = selo ?? 0;
    final botao = Container(
      width: tamanho,
      height: tamanho,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(tamanho * 0.32),
        gradient: LinearGradient(colors: cores, begin: Alignment.topLeft, end: Alignment.bottomRight),
        border: Border.all(color: Colors.white.withValues(alpha: ativo ? 0.95 : 0.35), width: ativo ? 2 : 1),
        boxShadow: [
          BoxShadow(color: cores.last.withValues(alpha: 0.45), blurRadius: 8, offset: const Offset(0, 3)),
        ],
      ),
      child: Icon(icone, color: Colors.white, size: tamanho * 0.55),
    );
    return Tooltip(
      message: trv(dica),
      child: Semantics(
        button: true,
        label: trv(n > 0 ? '$dica, $n pendente${n == 1 ? '' : 's'}' : dica),
        child: InkResponse(
          onTap: onTap,
          radius: tamanho * 0.8,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 5),
            child: n > 0
                ? Badge(
                    label: Text(trv(n > 99 ? '99+' : '$n'),
                        style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800)),
                    backgroundColor: const Color(0xFFEF4444),
                    child: botao,
                  )
                : botao,
          ),
        ),
      ),
    );
  }
}
