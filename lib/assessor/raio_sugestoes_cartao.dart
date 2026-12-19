import 'package:controle_total_premium/l10n/traducoes.dart';
import 'package:flutter/material.dart';

import 'raio_inteligente_service.dart';

/// Cartão «⚡ Sugestões para você» (Raio inteligente, 18/12/2026): o que a
/// rotina, o calendário e os seus dados indicam para AGORA. Padrão dos
/// cartões do Raio: faixa em degradê com emoji + título, cada item num bloco
/// claro com borda colorida à esquerda (cor pela origem) e, embaixo, o chip
/// «🧠 Memória do Raio». Cabe em 360 px (textos de até 2 linhas, nada cortado
/// no meio da palavra). Textos do servidor já vêm no idioma do app.
class RaioSugestoesCartao extends StatelessWidget {
  const RaioSugestoesCartao({
    super.key,
    required this.card,
    required this.onSugestao,
    this.onMemoria,
  });

  final RaioSugestoesCard card;
  final void Function(RaioSugestao s) onSugestao;
  final VoidCallback? onMemoria;

  static const _azul = Color(0xFF0C2D6B);
  static const _azulEscuro = Color(0xFF08214F);

  static Color corDaOrigem(String origem) {
    switch (origem) {
      case 'habito':
        return const Color(0xFF7C3AED); // roxo: aprendido com você
      case 'momento':
        return const Color(0xFFD97706); // âmbar: é hora
      case 'mais_usado':
        return const Color(0xFF2563EB); // azul: seus favoritos
      default:
        return const Color(0xFF059669); // verde: atalhos
    }
  }

  @override
  Widget build(BuildContext context) {
    final escuro = Theme.of(context).brightness == Brightness.dark;
    return Container(
      decoration: BoxDecoration(
        color: escuro ? const Color(0xFF0F2744) : Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 12, offset: Offset(0, 4))],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            decoration: const BoxDecoration(
              gradient: LinearGradient(colors: [_azulEscuro, _azul, Color(0xFF1E5BD6)]),
              border: Border(bottom: BorderSide(color: Color(0xB3D4AF37), width: 2)),
            ),
            child: Row(
              children: [
                const Text('⚡', style: TextStyle(fontSize: 22)),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        trv(card.titulo.isEmpty ? tr('Sugestões para você') : card.titulo),
                        maxLines: 2,
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 15.5),
                      ),
                      if (card.subtitulo.isNotEmpty || card.doCache)
                        Text(
                          trv(card.doCache ? tr('Sem conexão — mostrando as últimas sugestões guardadas.') : card.subtitulo),
                          maxLines: 2,
                          style: const TextStyle(color: Color(0xFFFFE08A), fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 4),
            child: Column(children: [for (final s in card.itens) _item(s, escuro)]),
          ),
          if (onMemoria != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 2, 10, 12),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ActionChip(
                    avatar: const Text('🧠'),
                    label: Text(
                      tr('Memória do Raio'),
                      style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF0A2540)),
                    ),
                    backgroundColor: const Color(0xFFFFF8E1),
                    side: const BorderSide(color: Color(0xFFD4AF37)),
                    shape: const StadiumBorder(),
                    onPressed: onMemoria,
                  ),
                ],
              ),
            ),
          if (card.rodape.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
              child: Text(
                trv(card.rodape),
                style: TextStyle(fontSize: 11.5, color: escuro ? Colors.white70 : const Color(0xFF64748B)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _item(RaioSugestao s, bool escuro) {
    final cor = corDaOrigem(s.origem);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: escuro ? const Color(0xFF173A6E) : cor.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => onSugestao(s),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border(left: BorderSide(color: cor, width: 4)),
            ),
            padding: const EdgeInsets.fromLTRB(10, 9, 8, 9),
            child: Row(
              children: [
                Text(trv(s.emoji), style: const TextStyle(fontSize: 20)),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        trv(s.rotulo),
                        maxLines: 2,
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 13.5,
                          color: escuro ? Colors.white : _azul,
                        ),
                      ),
                      if (s.motivo.isNotEmpty)
                        Text(
                          trv(s.motivo),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11.5, color: escuro ? Colors.white70 : const Color(0xFF475569)),
                        ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: cor),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
