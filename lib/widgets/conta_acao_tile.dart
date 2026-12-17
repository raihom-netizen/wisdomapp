import 'package:flutter/material.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// Ação do card da conta nas Configurações: ícone, título, explicação e seta,
/// em vidro sobre o degradê. O texto quebra em linhas em vez de ser cortado,
/// para caber em celular estreito e com a fonte do sistema aumentada.
///
/// [destaque] pinta o fundo de branco: é a ação principal do card.
class ContaAcaoTile extends StatelessWidget {
  const ContaAcaoTile({
    super.key,
    required this.icone,
    required this.titulo,
    required this.texto,
    required this.onTap,
    this.destaque = false,
  });

  final IconData icone;
  final String titulo;
  final String texto;

  /// Null desativa (ex.: o perfil ainda não carregou).
  final VoidCallback? onTap;
  final bool destaque;

  static const _azul = Color(0xFF1E3A8A);

  @override
  Widget build(BuildContext context) {
    final frente = destaque ? _azul : Colors.white;
    return Semantics(
      button: true,
      enabled: onTap != null,
      child: Opacity(
        opacity: onTap == null ? 0.55 : 1,
        child: Material(
          color: destaque ? Colors.white : Colors.white.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(16),
            child: Container(
              constraints: const BoxConstraints(minHeight: 56),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: Colors.white.withValues(alpha: destaque ? 0 : 0.30),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: destaque
                          ? _azul.withValues(alpha: 0.10)
                          : Colors.white.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(icone, color: frente, size: 21),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          trv(titulo),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: frente,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          trv(texto),
                          style: TextStyle(
                            fontSize: 11.5,
                            height: 1.3,
                            color: frente.withValues(alpha: 0.82),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(Icons.chevron_right_rounded, color: frente.withValues(alpha: 0.85)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
