import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../assessor/raio_videos_catalogo.dart' show RaioPrintMidia, RaioVideoMidia;
import '../assessor/raio_videos_ui.dart' show abrirRaioPrints, abrirRaioVideoPlayer;
import 'logos_app_raio.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';
import 'package:controle_total_premium/l10n/traducao_conteudo.dart';

/// 📣 Mídias da DIVULGAÇÃO (dono, 13/12/2026: «divulgar novidades com links,
/// imagens e vídeos») — igual Controle Total. Visualizador e player = os do
/// WisdomApp (prints com zoom do Raio e player de vídeo do app). Gravadas em `system/config.maintenanceMidias` como
/// [{tipo: imagem|video|link, url, rotulo}].
class AvisoMidia {
  const AvisoMidia({required this.tipo, required this.url, this.rotulo = ''});

  final String tipo;
  final String url;
  final String rotulo;

  Map<String, String> toMap() => {'tipo': tipo, 'url': url, 'rotulo': rotulo};

  static List<AvisoMidia> daLista(Object? v) => [
        if (v is List)
          for (final m in v)
            if (m is Map && '${m['url'] ?? ''}'.startsWith('http'))
              AvisoMidia(tipo: '${m['tipo'] ?? 'link'}', url: '${m['url']}', rotulo: '${m['rotulo'] ?? ''}'),
      ];

  /// Vídeo que o player do app toca (arquivo MP4 ou YouTube — o player do
  /// WisdomApp toca os dois); Instagram/TikTok/Vimeo/Drive viram link.
  bool get videoTocavel {
    final u = url.toLowerCase();
    if (RegExp(r'vimeo|instagram|tiktok|drive\.google').hasMatch(u)) return false;
    return tipo == 'video';
  }
}

/// Botão «🎬 Ver imagens e vídeos» que abre a prévia em tela cheia.
class BotaoVerMidias extends StatelessWidget {
  const BotaoVerMidias({super.key, required this.midias, this.claro = false});

  final List<AvisoMidia> midias;
  final bool claro;

  @override
  Widget build(BuildContext context) {
    if (midias.isEmpty) return const SizedBox.shrink();
    return FilledButton.icon(
      key: const ValueKey('aviso.midias'),
      onPressed: () => AvisoMidiasTela.abrir(context, midias),
      icon: const Icon(Icons.play_circle_fill_rounded, size: 20),
      label: Text(tr('Ver novidades ({0})', [midias.length]), style: const TextStyle(fontWeight: FontWeight.w800)),
      style: FilledButton.styleFrom(
        backgroundColor: claro ? Colors.white : const Color(0xFF7C3AED),
        foregroundColor: claro ? const Color(0xFF0A2540) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }
}

/// Prévia em TELA CHEIA com «← Retornar»: imagens, vídeos (player do app) e links.
class AvisoMidiasTela extends StatelessWidget {
  const AvisoMidiasTela({super.key, required this.midias, this.titulo = 'Novidades'});

  final List<AvisoMidia> midias;
  final String titulo;

  static Future<void> abrir(BuildContext context, List<AvisoMidia> midias) =>
      Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => AvisoMidiasTela(midias: midias),
      ));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FB),
      body: Column(children: [
        Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(colors: [Color(0xFF071A33), Color(0xFF0A2540), Color(0xFF173A6E)]),
            border: Border(bottom: BorderSide(color: Color(0xFFE0B341), width: 3)),
          ),
          child: SafeArea(
            bottom: false,
            child: SizedBox(
              height: 54,
              child: Row(children: [
                TextButton.icon(
                  key: const ValueKey('midias.retornar'),
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                  label: Text(tr('Retornar'),
                      style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15)),
                ),
                const Spacer(),
                Padding(
                  padding: EdgeInsets.only(right: 16),
                  child: Text(tr('📣 NOVIDADES'),
                      style: TextStyle(color: Color(0xFFF0CF84), fontWeight: FontWeight.w900, letterSpacing: 1.1, fontSize: 12.5)),
                ),
              ]),
            ),
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            children: [
              const Center(child: LogosAppRaio(tamanho: 56, tipo: TipoAviso.melhorias)),
              const SizedBox(height: 14),
              // Seções na ordem: 🖼️ imagens · 🎬 vídeos · 🔗 links.
              for (final sec in const [('imagem', '🖼️ Imagens'), ('video', '🎬 Vídeos'), ('link', '🔗 Links')])
                if (midias.any((m) => m.tipo == sec.$1)) ...[
                  Padding(
                    padding: const EdgeInsets.only(left: 4, bottom: 8, top: 4),
                    child: Text(trc(sec.$2),
                        style: const TextStyle(
                            fontWeight: FontWeight.w900, fontSize: 15, color: Color(0xFF0A2540), fontFamilyFallback: ['Emoji'])),
                  ),
                  for (final m in midias.where((m) => m.tipo == sec.$1)) ...[
                    _item(context, m),
                    const SizedBox(height: 12),
                  ],
                ],
            ],
          ),
        ),
      ]),
    );
  }

  Widget _item(BuildContext context, AvisoMidia m) {
    if (m.tipo == 'imagem') {
      // Toque = visualizador em tela cheia com zoom (mesmo dos módulos).
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        GestureDetector(
          key: ValueKey('midias.foto.${m.url.hashCode}'),
          onTap: () => abrirRaioPrints(context, [RaioPrintMidia(url: m.url, legenda: m.rotulo)]),
          child: Stack(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Image.network(m.url, fit: BoxFit.cover, width: double.infinity, errorBuilder: (_, __, ___) => _linkCard(m)),
            ),
            Positioned(
              right: 10,
              bottom: 10,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.55), borderRadius: BorderRadius.circular(20)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.zoom_out_map_rounded, color: Colors.white, size: 16),
                  SizedBox(width: 4),
                  Text(tr('Ampliar'), style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12)),
                ]),
              ),
            ),
          ]),
        ),
        if (m.rotulo.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 4),
            child: Text(trc(m.rotulo), style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF0A2540))),
          ),
      ]);
    }
    if (m.videoTocavel) {
      // Player do app em tela cheia (mesmo dos vídeos do Raio).
      return _videoCard(context, m);
    }
    return _linkCard(m);
  }

  Widget _videoCard(BuildContext context, AvisoMidia m) {
    final shorts = m.url.contains('/shorts/') || !m.url.toLowerCase().contains('youtu');
    return Material(
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey('midias.video.${m.url.hashCode}'),
        onTap: () => abrirRaioVideoPlayer(
          context,
          RaioVideoMidia(url: m.url, titulo: m.rotulo, vertical: shorts),
          titulo: m.rotulo,
        ),
        child: Ink(
          height: 170,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xFF071A33), Color(0xFF0A2540), Color(0xFF173A6E)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: Stack(children: [
            const Center(child: Icon(Icons.play_circle_fill_rounded, color: Colors.white, size: 64)),
            Positioned(
              left: 14,
              right: 14,
              bottom: 12,
              child: Row(children: [
                Expanded(
                  child: Text(trc(m.rotulo.isNotEmpty ? m.rotulo : tr('Assistir vídeo')),
                      maxLines: 2,
                      style: const TextStyle(
                          color: Colors.white, fontWeight: FontWeight.w800, fontSize: 14, fontFamilyFallback: ['Emoji'])),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.45), borderRadius: BorderRadius.circular(20)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.fullscreen_rounded, color: Colors.white, size: 16),
                    SizedBox(width: 4),
                    Text(tr('Tela cheia'), style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12)),
                  ]),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _linkCard(AvisoMidia m) {
    final video = m.tipo == 'video';
    final cor = video ? const Color(0xFFDC2626) : const Color(0xFF2563EB);
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => launchUrl(Uri.parse(m.url), mode: LaunchMode.externalApplication),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border(left: BorderSide(color: cor, width: 4)),
          ),
          child: Row(children: [
            Icon(video ? Icons.smart_display_rounded : Icons.link_rounded, color: cor, size: 28),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(trc(m.rotulo.isNotEmpty ? m.rotulo : (video ? 'Assistir vídeo' : 'Abrir link')),
                    style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF0A2540))),
                Text(trv(m.url), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B))),
              ]),
            ),
            Icon(Icons.open_in_new_rounded, color: cor),
          ]),
        ),
      ),
    );
  }
}
