import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../utils/whatsapp_link.dart';
import 'raio_menu_ordem.dart';
import 'raio_modelo.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// Raio ⚡ (arte oficial dos 4 projetos): SOLTO — nunca com bolinha, círculo
/// ou sombra redonda atrás.
class RaioAvatar extends StatelessWidget {
  const RaioAvatar({super.key, this.tamanho = 40});

  final double tamanho;
  static const String asset = 'assets/images/raio_assessor.png';

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context).clamp(1.0, 3.0);
    return SizedBox(
      width: tamanho,
      height: tamanho,
      child: Image.asset(
        asset,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
        cacheWidth: (tamanho * dpr).round().clamp(32, 512),
        errorBuilder: (_, __, ___) => Icon(Icons.bolt_rounded, size: tamanho * 0.8, color: const Color(0xFFF5B301)),
      ),
    );
  }
}

/// Faixa «com Raio ⚡ Assessor Digital» (site, login, divulgação).
class RaioFaixa extends StatelessWidget {
  const RaioFaixa({super.key, this.fonte = 14});

  final double fonte;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: fonte * 1.05, vertical: fonte * 0.5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        gradient: const LinearGradient(colors: [Color(0xFF08214F), Color(0xFF0C2D6B), Color(0xFF1E5BD6)]),
        border: Border.all(color: const Color(0xFFF5B301).withValues(alpha: 0.7)),
      ),
      child: Text.rich(
        const TextSpan(children: [
          TextSpan(text: 'com '),
          TextSpan(text: 'Raio ⚡ Assessor Digital', style: TextStyle(color: Color(0xFFF5B301), fontWeight: FontWeight.w900)),
        ]),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: const Color(0xFFF8FAFC), fontSize: fonte, fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// Chips do rodapé de toda resposta: 📋 Copiar · 🟢 WhatsApp · 📤 Compartilhar.
class RaioAcoesResposta extends StatelessWidget {
  const RaioAcoesResposta({super.key, required this.texto});

  final String texto;

  @override
  Widget build(BuildContext context) {
    Widget chip(String rotulo, IconData icone, Color cor, VoidCallback onTap) {
      return Material(
        color: cor.withValues(alpha: 0.10),
        shape: StadiumBorder(side: BorderSide(color: cor.withValues(alpha: 0.35))),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icone, size: 16, color: cor),
              const SizedBox(width: 6),
              Text(trv(rotulo), style: TextStyle(color: cor, fontWeight: FontWeight.w800, fontSize: 12.5)),
            ]),
          ),
        ),
      );
    }

    return Wrap(spacing: 8, runSpacing: 8, children: [
      chip('Copiar', Icons.copy_rounded, const Color(0xFF475569), () async {
        await Clipboard.setData(ClipboardData(text: texto));
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Copiado ✅')), duration: Duration(seconds: 2)));
        }
      }),
      chip('WhatsApp', Icons.chat_rounded, const Color(0xFF16A34A), () {
        // Link central: web/Windows → WhatsApp Web (sem «�» em acento/emoji).
        WhatsAppLink.abrirTexto(texto);
      }),
      chip('Compartilhar', Icons.ios_share_rounded, const Color(0xFF2563EB), () {
        Share.share(texto);
      }),
    ]);
  }
}

/// Cartão colorido do Raio (padrão CT/MOOVAUP): faixa em degradê com emoji +
/// título, número grande no topo (tempo/total), linhas em blocos claros com
/// borda colorida à esquerda, dicas, e os chips Copiar · WhatsApp · Compartilhar.
class RaioCartao extends StatelessWidget {
  const RaioCartao({super.key, required this.card, this.onAbrirModulo});

  final RaioCard card;
  final void Function(String modulo)? onAbrirModulo;

  @override
  Widget build(BuildContext context) {
    final cor = card.cor;
    final escuro = Color.lerp(cor, const Color(0xFF0C2D6B), 0.45)!;
    final linhas = <Widget>[];
    var secao = '';
    for (final l in card.linhas) {
      if (l.secao.isNotEmpty && l.secao != secao) {
        secao = l.secao;
        linhas.add(Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 2),
          child: Text(trv(secao), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: escuro)),
        ));
      }
      linhas.add(_linha(l, cor));
    }
    final abrir = card.acaoModulo.isNotEmpty && onAbrirModulo != null;
    final ehTexto = card.tipo == 'texto';
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: cor.withValues(alpha: 0.35)),
        boxShadow: [BoxShadow(color: cor.withValues(alpha: 0.14), blurRadius: 16, offset: const Offset(0, 6))],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(gradient: LinearGradient(colors: [cor, escuro])),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Text(trv(card.emoji), style: const TextStyle(fontSize: 22)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(trv(card.titulo),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15.5)),
              ),
            ]),
            if (card.topoGrande.isNotEmpty || card.topoTexto.isNotEmpty) ...[
              const SizedBox(height: 10),
              Row(children: [
                if (card.topoEmoji.isNotEmpty) Text(trv(card.topoEmoji), style: const TextStyle(fontSize: 34)),
                if (card.topoGrande.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Flexible(
                    flex: 0,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(trv(card.topoGrande),
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 30)),
                    ),
                  ),
                ],
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if (card.topoTexto.isNotEmpty)
                      Text(trv(card.topoTexto),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13.5)),
                    if (card.topoDetalhe.isNotEmpty)
                      Text(trv(card.topoDetalhe),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 12)),
                  ]),
                ),
              ]),
            ],
            if (card.subtitulo.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(trv(card.subtitulo), style: TextStyle(color: Colors.white.withValues(alpha: 0.9), fontSize: 12.5)),
            ],
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (card.mensagem.isNotEmpty)
              ehTexto
                  ? _blocosDeTexto(card.mensagem, cor)
                  : Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(trvLinhas(card.mensagem), style: const TextStyle(fontSize: 14.5, height: 1.35)),
                    ),
            ...linhas,
            for (final d in card.dicas)
              Container(
                margin: const EdgeInsets.only(top: 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF8E1),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0x73F5B301)),
                ),
                child: Text(trv(d), style: const TextStyle(fontSize: 13, height: 1.35, color: Color(0xFF5B4A0E))),
              ),
            if (card.rodape.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(trv(card.rodape), style: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8))),
              ),
            if (abrir)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.icon(
                    onPressed: () => onAbrirModulo!(card.acaoModulo),
                    style: FilledButton.styleFrom(
                      backgroundColor: escuro,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: const Icon(Icons.bolt_rounded, color: Color(0xFFFFD54F)),
                    label: Text(trv(card.acaoRotulo.isEmpty ? 'Abrir' : card.acaoRotulo)),
                  ),
                ),
              ),
            if (card.botoes.isNotEmpty && onAbrirModulo != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                // 📱 No celular um botão por linha, letra normal, nunca «…»
                // nem miúda (dono, 08/12/2026, padrão CT).
                child: RaioBotoesLegiveis(children: [
                  for (final b in card.botoes)
                    FilledButton(
                      onPressed: () => onAbrirModulo!(b.comando),
                      style: FilledButton.styleFrom(
                        backgroundColor: b.cor,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(0, 46),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      child: RaioRotuloLegivel(
                        [b.emoji, b.rotulo].where((x) => x.isNotEmpty).join(' '),
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                      ),
                    ),
                ]),
              ),
          ]),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          margin: const EdgeInsets.only(top: 8),
          decoration: BoxDecoration(
            color: const Color(0xFFF8FAFC),
            border: Border(top: BorderSide(color: cor.withValues(alpha: 0.18))),
          ),
          child: RaioAcoesResposta(texto: card.textoCompartilhar),
        ),
      ]),
    );
  }

  /// Resposta de texto: cada parágrafo/item num bloco claro com borda colorida.
  Widget _blocosDeTexto(String texto, Color cor) {
    final partes = texto
        .split(RegExp(r'\n\s*\n|\n(?=\s*(?:\d+[.)]|[•\-–]) )'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final p in partes)
        Container(
          margin: const EdgeInsets.only(top: 6),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: cor.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(12),
            border: Border(left: BorderSide(color: cor, width: 3)),
          ),
          child: SelectableText(trv(p), style: const TextStyle(fontSize: 14.5, height: 1.4, color: Color(0xFF0F172A))),
        ),
    ]);
  }

  Widget _linha(RaioCardLinha l, Color cor) {
    final destaque = l.destaque;
    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: destaque ? const Color(0xFFFEF2F2) : cor.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(12),
        border: Border(left: BorderSide(color: destaque ? const Color(0xFFDC2626) : cor, width: 3)),
      ),
      child: Row(children: [
        if (l.emoji.isNotEmpty) ...[
          Text(trv(l.emoji), style: const TextStyle(fontSize: 17)),
          const SizedBox(width: 8),
        ],
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(trv(l.texto),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: Color(0xFF0F172A))),
            if (l.detalhe.isNotEmpty)
              Text(trv(l.detalhe), style: const TextStyle(fontSize: 12, color: Color(0xFF64748B))),
          ]),
        ),
        if (l.valor.isNotEmpty) ...[
          const SizedBox(width: 8),
          Text(trv(l.valor),
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 13.5,
                color: destaque ? const Color(0xFFB91C1C) : Color.lerp(cor, Colors.black, 0.25),
              )),
        ],
      ]),
    );
  }
}
