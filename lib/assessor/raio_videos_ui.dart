import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../utils/youtube_url_helper.dart';
import '../widgets/course_video/course_video_embed.dart';
import 'raio_cartao.dart';
import 'raio_modelo.dart';
import 'raio_videos_catalogo.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// «Vídeos — como usar» do Raio ⚡ (padrão Gestão YAHWEH / Controle Total):
/// card FIXO no chat com a grade de módulos → lista de temas do módulo →
/// página do tema com abas Vídeo · Prints · Texto. Prévias em tela cheia com
/// «Retornar»; Raio SOLTO (sem bolinha).

const _kAzul = Color(0xFF0C2D6B);
const _kAzulEscuro = Color(0xFF08214F);
const _kOuro = Color(0xFFF5B301);
const _kFundo = Color(0xFFF1F5FB);
const _kTexto = Color(0xFF0F172A);
const _kTextoSuave = Color(0xFF475569);
const _kAbaVideo = [Color(0xFF7C3AED), Color(0xFFDB2777)];
const _kAbaPrints = [Color(0xFF0EA5E9), Color(0xFF2563EB)];
const _kAbaTexto = [Color(0xFF16A34A), Color(0xFF0D9488)];

List<Color> _degradeDe(Color c) => [Color.lerp(c, Colors.white, 0.12)!, Color.lerp(c, _kAzul, 0.38)!];

// ═══════════════════════════════════════════════════════════════ card fixo

/// Card fixo do chat: «🎬 Vídeos — como usar» com TODOS os módulos.
class RaioVideosCard extends StatefulWidget {
  const RaioVideosCard({super.key});

  @override
  State<RaioVideosCard> createState() => _RaioVideosCardState();
}

class _RaioVideosCardState extends State<RaioVideosCard> {
  final _svc = RaioVideosService.instance;

  @override
  void initState() {
    super.initState();
    unawaited(_svc.carregar());
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: _svc.versao,
      builder: (context, _, __) {
        final temas = _svc.temasAtuais;
        final modulos = [
          for (final m in kRaioVideoModulos)
            if (temas.any((t) => t.modulo == m.chave)) m,
        ];
        final nVideos = temas.where((t) => t.temVideo).length;
        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: const Color(0xFFDB2777).withValues(alpha: 0.25)),
            boxShadow: [BoxShadow(color: _kAzul.withValues(alpha: 0.10), blurRadius: 14, offset: const Offset(0, 6))],
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(
              padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
              decoration: const BoxDecoration(
                gradient: LinearGradient(colors: [Color(0xFF7C3AED), Color(0xFFDB2777), Color(0xFFF97316)]),
              ),
              child: Row(children: [
                const Text('🎬', style: TextStyle(fontSize: 26)),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(tr('Vídeos — como usar'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16.5)),
                    Text(
                      trv('${temas.length} temas, tela por tela'
                      '${nVideos > 0 ? ' · $nVideos com vídeo' : ' · vídeos em breve'}'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Colors.white.withValues(alpha: 0.92), fontSize: 12.5, fontWeight: FontWeight.w600),
                    ),
                  ]),
                ),
                IconButton(
                  tooltip: tr('Procurar tema'),
                  onPressed: () => unawaited(abrirRaioVideosLista(context)),
                  icon: const Icon(Icons.search_rounded, color: Colors.white),
                ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
              child: LayoutBuilder(builder: (context, c) {
                final w = c.maxWidth;
                final colunas = w < 300 ? 3 : (w < 520 ? 4 : 5);
                final largura = (w - (colunas - 1) * 4) / colunas;
                return Wrap(spacing: 4, runSpacing: 6, children: [
                  for (final m in modulos)
                    SizedBox(
                      width: largura,
                      child: _ItemModulo(
                        modulo: m,
                        nTemas: temas.where((t) => t.modulo == m.chave).length,
                        nVideos: temas.where((t) => t.modulo == m.chave && t.temVideo).length,
                        onTap: () => unawaited(abrirRaioVideosLista(context, modulo: m.chave)),
                      ),
                    ),
                ]);
              }),
            ),
          ]),
        );
      },
    );
  }
}

class _ItemModulo extends StatelessWidget {
  const _ItemModulo({required this.modulo, required this.nTemas, required this.nVideos, required this.onTap});

  final RaioVideoModulo modulo;
  final int nTemas;
  final int nVideos;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Stack(clipBehavior: Clip.none, children: [
            RaioIconeModulo(icone: modulo.icone, cor: modulo.cor, tamanho: 46),
            if (nVideos > 0)
              Positioned(
                right: -5,
                top: -5,
                child: Container(
                  padding: const EdgeInsets.all(1.5),
                  decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                  child: const Icon(Icons.play_circle_fill_rounded, size: 17, color: Color(0xFFDC2626)),
                ),
              ),
          ]),
          const SizedBox(height: 6),
          Text(trv(modulo.titulo),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: _kTexto)),
          Text(trv('$nTemas tema${nTemas == 1 ? '' : 's'}'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 10.5, color: _kTextoSuave, fontWeight: FontWeight.w600)),
        ]),
      ),
    );
  }
}

/// Ícone do módulo em degradê com brilho (estilo «apps do Google»).
class RaioIconeModulo extends StatelessWidget {
  const RaioIconeModulo({super.key, required this.icone, required this.cor, this.tamanho = 52});

  final IconData icone;
  final Color cor;
  final double tamanho;

  @override
  Widget build(BuildContext context) {
    final cores = _degradeDe(cor);
    return Container(
      width: tamanho,
      height: tamanho,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(tamanho * 0.3),
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: cores),
        boxShadow: [BoxShadow(color: cores.first.withValues(alpha: 0.35), blurRadius: 10, offset: const Offset(0, 4))],
      ),
      child: Stack(children: [
        Positioned(
          left: tamanho * 0.08,
          top: tamanho * 0.06,
          right: tamanho * 0.08,
          height: tamanho * 0.42,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(tamanho * 0.25),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.white.withValues(alpha: 0.32), Colors.white.withValues(alpha: 0.0)],
              ),
            ),
          ),
        ),
        Center(child: Icon(icone, color: Colors.white, size: tamanho * 0.52)),
      ]),
    );
  }
}

// ═══════════════════════════════════════════════════════════════ topo padrão

/// Topo padrão das telas do Raio: degradê azul, «← Retornar», Raio solto.
class RaioTopoTela extends StatelessWidget {
  const RaioTopoTela({super.key, required this.titulo, this.subtitulo = '', this.preto = false, this.acoes = const []});

  final String titulo;
  final String subtitulo;
  final bool preto;
  final List<Widget> acoes;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: preto ? Colors.black : null,
        gradient: preto ? null : const LinearGradient(colors: [_kAzulEscuro, _kAzul, Color(0xFF0E7490)]),
        border: Border(bottom: BorderSide(color: _kOuro.withValues(alpha: preto ? 0.3 : 0.7), width: 2)),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 6, 8, 8),
          child: Row(children: [
            TextButton.icon(
              onPressed: () => Navigator.of(context).maybePop(),
              style: TextButton.styleFrom(
                foregroundColor: Colors.white,
                backgroundColor: Colors.white.withValues(alpha: 0.12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(22),
                  side: BorderSide(color: _kOuro.withValues(alpha: 0.55)),
                ),
              ),
              icon: const Icon(Icons.arrow_back_rounded, size: 19),
              label: Text(tr('Retornar'), style: TextStyle(fontWeight: FontWeight.w800)),
            ),
            const SizedBox(width: 8),
            if (!preto) ...[const RaioAvatar(tamanho: 38), const SizedBox(width: 8)],
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(trv(titulo),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16.5)),
                if (subtitulo.isNotEmpty)
                  Text(trv(subtitulo),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Color(0xFFFFE08A), fontSize: 12, fontWeight: FontWeight.w600)),
              ]),
            ),
            ...acoes,
          ]),
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════ lista de temas

/// Lista de temas de um módulo (ou de todos, com busca, quando [modulo] é nulo).
Future<void> abrirRaioVideosLista(BuildContext context, {String? modulo}) {
  return Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => RaioVideosListaPage(modulo: modulo)));
}

Future<void> abrirRaioVideoTema(BuildContext context, RaioVideoTema tema) {
  return Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => RaioVideoTemaPage(tema: tema)));
}

class RaioVideosListaPage extends StatefulWidget {
  const RaioVideosListaPage({super.key, this.modulo});

  final String? modulo;

  @override
  State<RaioVideosListaPage> createState() => _RaioVideosListaPageState();
}

class _RaioVideosListaPageState extends State<RaioVideosListaPage> {
  final _svc = RaioVideosService.instance;
  String _filtro = '';

  @override
  void initState() {
    super.initState();
    unawaited(_svc.carregar());
  }

  @override
  Widget build(BuildContext context) {
    final mod = widget.modulo == null ? null : raioModuloPorChave(widget.modulo!);
    return Scaffold(
      backgroundColor: _kFundo,
      body: Column(children: [
        RaioTopoTela(
          titulo: mod == null ? '🎬 Vídeos — como usar' : '${mod.emoji} ${mod.titulo}',
          subtitulo: mod == null ? tr('Todos os módulos, tela por tela') : tr('Toque num tema: vídeo, prints e passo a passo'),
        ),
        Expanded(
          child: ValueListenableBuilder<int>(
            valueListenable: _svc.versao,
            builder: (context, _, __) {
              final f = raioSemAcento(_filtro);
              final temas = _svc.temasAtuais.where((t) {
                if (widget.modulo != null && t.modulo != widget.modulo) return false;
                if (f.isEmpty) return true;
                return raioSemAcento('${t.titulo} ${t.moduloInfo.titulo} ${t.passos.join(' ')}').contains(f);
              }).toList();
              return Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 820),
                  child: ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 28), children: [
                    TextField(
                      onChanged: (v) => setState(() => _filtro = v),
                      decoration: InputDecoration(
                        hintText: trv(mod == null ? tr('Procurar tema (ex.: despesa fixa, lixeira)…') : tr('Procurar em {0}…', [mod.titulo])),
                        prefixIcon: const Icon(Icons.search_rounded),
                        filled: true,
                        fillColor: Colors.white,
                        isDense: true,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (temas.isEmpty)
                      Padding(
                        padding: EdgeInsets.all(28),
                        child: Text(tr('Nenhum tema com esse nome.'),
                            textAlign: TextAlign.center, style: TextStyle(color: _kTextoSuave)),
                      ),
                    for (final t in temas)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _CartaoTema(tema: t, mostrarModulo: mod == null, onTap: () => unawaited(abrirRaioVideoTema(context, t))),
                      ),
                  ]),
                ),
              );
            },
          ),
        ),
      ]),
    );
  }
}

class _CartaoTema extends StatelessWidget {
  const _CartaoTema({required this.tema, required this.onTap, this.mostrarModulo = false});

  final RaioVideoTema tema;
  final VoidCallback onTap;
  final bool mostrarModulo;

  @override
  Widget build(BuildContext context) {
    final m = tema.moduloInfo;
    final nPrints = tema.imagens.where((i) => !i.vazio).length;
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border(left: BorderSide(color: m.cor, width: 5)),
            gradient: LinearGradient(colors: [m.cor.withValues(alpha: 0.10), Colors.white]),
          ),
          padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
          child: Row(children: [
            Container(
              width: 46,
              height: 46,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                gradient: LinearGradient(colors: _degradeDe(m.cor)),
              ),
              child: Text(trv(tema.emoji), style: const TextStyle(fontSize: 22)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(trv(tema.titulo),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: _kTexto)),
                const SizedBox(height: 6),
                Wrap(spacing: 6, runSpacing: 4, children: [
                  if (mostrarModulo) _selo('${m.emoji} ${m.titulo}', m.cor),
                  tema.temVideo ? _selo('▶ Vídeo', const Color(0xFFDB2777)) : _selo('🎬 vídeo em breve', const Color(0xFF94A3B8)),
                  if (nPrints > 0) _selo('🖼️ $nPrints print${nPrints == 1 ? '' : 's'}', const Color(0xFF2563EB)),
                  _selo('📝 ${tema.passos.length} passos', const Color(0xFF16A34A)),
                ]),
              ]),
            ),
            Icon(Icons.chevron_right_rounded, color: m.cor),
          ]),
        ),
      ),
    );
  }
}

Widget _selo(String texto, Color cor) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: cor.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: cor.withValues(alpha: 0.35)),
      ),
      child: Text(trv(texto), style: TextStyle(color: Color.lerp(cor, Colors.black, 0.25), fontSize: 11, fontWeight: FontWeight.w800)),
    );

// ═══════════════════════════════════════════════════════════════ página do tema

enum _Aba { video, prints, texto }

/// Página do tema: abas coloridas Vídeo · Prints · Texto.
class RaioVideoTemaPage extends StatefulWidget {
  const RaioVideoTemaPage({super.key, required this.tema});

  final RaioVideoTema tema;

  @override
  State<RaioVideoTemaPage> createState() => _RaioVideoTemaPageState();
}

class _RaioVideoTemaPageState extends State<RaioVideoTemaPage> {
  late final RaioVideoTema _t = raioTemaParaPlataforma(widget.tema);
  late _Aba _aba = _t.temVideo ? _Aba.video : _Aba.texto;
  final _carrossel = PageController();
  int _print = 0;

  List<RaioVideoMidia> get _videos => _t.videos.where((v) => !v.vazio).toList();
  List<RaioPrintMidia> get _imagens => _t.imagens.where((i) => !i.vazio).toList();
  Color get _cor => _t.moduloInfo.cor;

  @override
  void dispose() {
    _carrossel.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _kFundo,
      body: Column(children: [
        RaioTopoTela(titulo: '💡 ${_t.titulo}', subtitulo: tr('{0} {1} · como usar', [_t.moduloInfo.emoji, _t.moduloInfo.titulo])),
        Expanded(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: ListView(padding: const EdgeInsets.fromLTRB(14, 14, 14, 30), children: [
                _cabecalho(),
                const SizedBox(height: 14),
                _abas(),
                const SizedBox(height: 14),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  child: KeyedSubtree(
                    key: ValueKey(_aba),
                    child: switch (_aba) {
                      _Aba.video => _abaVideo(),
                      _Aba.prints => _abaPrints(),
                      _Aba.texto => _abaTexto(),
                    },
                  ),
                ),
              ]),
            ),
          ),
        ),
      ]),
    );
  }

  Widget _cabecalho() {
    final nV = _videos.length;
    final nP = _imagens.length;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: _cor.withValues(alpha: 0.25)),
        gradient: LinearGradient(colors: [_cor.withValues(alpha: 0.16), Colors.white]),
      ),
      child: Row(children: [
        RaioIconeModulo(icone: _t.moduloInfo.icone, cor: _cor, tamanho: 56),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(trv('${_t.emoji} ${_t.titulo}'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 18.5, fontWeight: FontWeight.w900, color: _kTexto)),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 4, children: [
              _selo('📝 ${_t.passos.length} passos', const Color(0xFF16A34A)),
              nV > 0 ? _selo('▶ $nV vídeo${nV == 1 ? '' : 's'}', const Color(0xFFDB2777)) : _selo('🎬 vídeo em breve', const Color(0xFFD97706)),
              if (nP > 0) _selo('🖼️ $nP print${nP == 1 ? '' : 's'}', const Color(0xFF2563EB)),
            ]),
          ]),
        ),
      ]),
    );
  }

  Widget _abas() {
    Widget botao(_Aba a, String rotulo, IconData icone, List<Color> cores) {
      final ativa = _aba == a;
      return Expanded(
        child: Padding(
          padding: EdgeInsets.only(right: a == _Aba.texto ? 0 : 6),
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () => setState(() => _aba = a),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                gradient: ativa
                    ? LinearGradient(colors: cores, begin: Alignment.topLeft, end: Alignment.bottomRight)
                    : LinearGradient(colors: [cores.first.withValues(alpha: 0.10), cores.last.withValues(alpha: 0.06)]),
                border: Border.all(color: cores.first.withValues(alpha: ativa ? 0 : 0.35), width: 1.4),
                boxShadow: ativa
                    ? [BoxShadow(color: cores.last.withValues(alpha: 0.40), blurRadius: 14, offset: const Offset(0, 6))]
                    : null,
              ),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    color: ativa ? Colors.white.withValues(alpha: 0.22) : null,
                    gradient: ativa ? null : LinearGradient(colors: cores),
                  ),
                  child: Icon(icone, size: 24, color: Colors.white),
                ),
                const SizedBox(height: 6),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(trv(rotulo),
                      style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: ativa ? Colors.white : cores.first)),
                ),
              ]),
            ),
          ),
        ),
      );
    }

    final nV = _videos.length;
    final nP = _imagens.length;
    return Row(children: [
      botao(_Aba.video, nV > 1 ? 'Vídeo $nV' : 'Vídeo', Icons.play_circle_fill_rounded, _kAbaVideo),
      botao(_Aba.prints, nP > 0 ? 'Prints $nP' : 'Prints', Icons.photo_library_rounded, _kAbaPrints),
      botao(_Aba.texto, 'Texto', Icons.format_list_numbered_rounded, _kAbaTexto),
    ]);
  }

  Widget _emBreve(IconData icone, String texto, List<Color> cores) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: cores.first.withValues(alpha: 0.25)),
      ),
      child: Column(children: [
        Icon(icone, size: 42, color: cores.first.withValues(alpha: 0.7)),
        const SizedBox(height: 10),
        Text(trv(texto),
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, color: _kTextoSuave)),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: () => setState(() => _aba = _Aba.texto),
          style: FilledButton.styleFrom(backgroundColor: _kAbaTexto.first, shape: const StadiumBorder()),
          icon: const Icon(Icons.format_list_numbered_rounded),
          label: Text(tr('Ver o passo a passo em texto')),
        ),
      ]),
    );
  }

  Widget _abaVideo() {
    final videos = _videos;
    if (videos.isEmpty) {
      return _emBreve(Icons.smart_display_rounded, '🎬 Vídeo em breve\nEnquanto isso, veja o passo a passo em texto.', _kAbaVideo);
    }
    final capa = _imagens.isNotEmpty ? _imagens.first : null;
    return Column(children: [
      for (final v in videos)
        Padding(padding: const EdgeInsets.only(bottom: 12), child: _cartaoVideo(v, capa)),
    ]);
  }

  Widget _cartaoVideo(RaioVideoMidia v, RaioPrintMidia? capa) {
    final titulo = v.titulo.isNotEmpty ? v.titulo : tr('Assistir: {0}', [_t.titulo]);
    final cores = _degradeDe(_cor);
    final urlCapa = capa == null ? null : RaioVideosService.urlDe(url: capa.url, path: capa.path);
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => unawaited(abrirRaioVideoPlayer(context, v, titulo: titulo)),
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: Stack(fit: StackFit.expand, children: [
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: cores, begin: Alignment.topLeft, end: Alignment.bottomRight),
              ),
              child: Stack(children: [
                Positioned(
                  right: -18,
                  top: -18,
                  child: Icon(_t.moduloInfo.icone, size: 150, color: Colors.white.withValues(alpha: 0.16)),
                ),
              ]),
            ),
            if (urlCapa != null)
              Image.network(urlCapa,
                  fit: BoxFit.cover,
                  cacheWidth: 900,
                  errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                  loadingBuilder: (_, child, p) => p == null ? child : const SizedBox.shrink()),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.black.withValues(alpha: 0.10), Colors.black.withValues(alpha: 0.60)],
                ),
              ),
            ),
            Center(
              child: Container(
                width: 68,
                height: 68,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.92),
                  boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 16)],
                ),
                child: const Icon(Icons.play_arrow_rounded, size: 46, color: Color(0xFFDB2777)),
              ),
            ),
            Positioned(
              left: 14,
              right: 14,
              bottom: 12,
              child: Text(trv(titulo),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                      shadows: [Shadow(color: Colors.black54, blurRadius: 6)])),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _abaPrints() {
    final imagens = _imagens;
    if (imagens.isEmpty) {
      return _emBreve(Icons.photo_library_rounded, '🖼️ Prints da tela em breve', _kAbaPrints);
    }
    final legenda = imagens[_print.clamp(0, imagens.length - 1)].legenda;
    return Column(children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: AspectRatio(
          aspectRatio: 3 / 4,
          child: Stack(children: [
            PageView.builder(
              controller: _carrossel,
              itemCount: imagens.length,
              onPageChanged: (i) => setState(() => _print = i),
              itemBuilder: (_, i) => GestureDetector(
                onTap: () => unawaited(abrirRaioPrints(context, imagens, inicial: i)),
                child: ColoredBox(color: const Color(0xFFE2E8F0), child: _RaioImagemRede(imagem: imagens[i], fit: BoxFit.contain)),
              ),
            ),
            Positioned(
              right: 8,
              bottom: 8,
              child: IgnorePointer(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(color: _kAbaPrints.last, borderRadius: BorderRadius.circular(10)),
                  child: Text(tr('{0}/{1} · toque para ampliar', [_print + 1, imagens.length]),
                      style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
                ),
              ),
            ),
          ]),
        ),
      ),
      if (imagens.length > 1) ...[
        const SizedBox(height: 10),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (var i = 0; i < imagens.length; i++)
            GestureDetector(
              onTap: () => _carrossel.animateToPage(i, duration: const Duration(milliseconds: 260), curve: Curves.easeOut),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: i == _print ? 20 : 8,
                height: 8,
                decoration: BoxDecoration(
                  color: i == _print ? _kAbaPrints.last : const Color(0xFFCBD5E1),
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
            ),
        ]),
      ],
      if (legenda.isNotEmpty) ...[
        const SizedBox(height: 10),
        Text(trv(legenda), textAlign: TextAlign.center, style: const TextStyle(color: _kTextoSuave, height: 1.35)),
      ],
    ]);
  }

  Widget _abaTexto() {
    final escuro = Color.lerp(_cor, _kAzul, 0.4)!;
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _cor.withValues(alpha: 0.22)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(gradient: LinearGradient(colors: [_cor, escuro])),
          child: Text(tr('📝 Passo a passo — {0}', [_t.titulo]),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 15)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (_t.passos.isEmpty)
              Text(tr('O passo a passo deste tema chega em breve.'), style: TextStyle(color: _kTextoSuave)),
            for (var i = 0; i < _t.passos.length; i++)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
                decoration: BoxDecoration(
                  color: _cor.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(12),
                  border: Border(left: BorderSide(color: _cor, width: 4)),
                ),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  CircleAvatar(
                    radius: 12,
                    backgroundColor: _cor,
                    child: Text(trv('${i + 1}'), style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(trv(_t.passos[i]), style: const TextStyle(color: Color(0xFF1E293B), fontSize: 14.5, height: 1.35)),
                  ),
                ]),
              ),
            if (_t.dica.isNotEmpty)
              Container(
                margin: const EdgeInsets.only(top: 4),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF8E1),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: _kOuro.withValues(alpha: 0.45)),
                ),
                child: Text(trv('💡 ${_t.dica}'), style: const TextStyle(color: Color(0xFF5B4A0E), height: 1.35)),
              ),
            const SizedBox(height: 12),
            RaioAcoesResposta(texto: _t.textoCompartilhar),
          ]),
        ),
      ]),
    );
  }
}

// ═══════════════════════════════════════════════════════════════ mídia

class _RaioImagemRede extends StatelessWidget {
  const _RaioImagemRede({required this.imagem, this.fit = BoxFit.cover});

  final RaioPrintMidia imagem;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final u = RaioVideosService.urlDe(url: imagem.url, path: imagem.path);
    const quebrada = Center(child: Icon(Icons.broken_image_rounded, color: Color(0xFF94A3B8), size: 36));
    if (u == null) return quebrada;
    return Image.network(
      u,
      fit: fit,
      errorBuilder: (_, __, ___) => quebrada,
      loadingBuilder: (_, child, p) => p == null
          ? child
          : const Center(child: SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.2))),
    );
  }
}

/// Prints em tela cheia, com zoom (pinça / duplo toque) e deslizar.
Future<void> abrirRaioPrints(BuildContext context, List<RaioPrintMidia> imagens, {int inicial = 0}) {
  if (imagens.isEmpty) return Future.value();
  return Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(
    fullscreenDialog: true,
    builder: (_) => _PrintsTelaCheia(imagens: imagens, inicial: inicial),
  ));
}

class _PrintsTelaCheia extends StatefulWidget {
  const _PrintsTelaCheia({required this.imagens, required this.inicial});

  final List<RaioPrintMidia> imagens;
  final int inicial;

  @override
  State<_PrintsTelaCheia> createState() => _PrintsTelaCheiaState();
}

class _PrintsTelaCheiaState extends State<_PrintsTelaCheia> {
  late final PageController _pagina = PageController(initialPage: widget.inicial.clamp(0, widget.imagens.length - 1));
  late int _atual = widget.inicial.clamp(0, widget.imagens.length - 1);

  @override
  void dispose() {
    _pagina.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final legenda = widget.imagens[_atual].legenda;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Column(children: [
        RaioTopoTela(
          titulo: tr('🖼️ Print {0} de {1}', [_atual + 1, widget.imagens.length]),
          subtitulo: tr('Pinça para ampliar · deslize para o lado'),
          preto: true,
        ),
        Expanded(
          child: PageView.builder(
            controller: _pagina,
            itemCount: widget.imagens.length,
            onPageChanged: (i) => setState(() => _atual = i),
            itemBuilder: (_, i) => InteractiveViewer(
              maxScale: 5,
              child: Center(child: _RaioImagemRede(imagem: widget.imagens[i], fit: BoxFit.contain)),
            ),
          ),
        ),
        if (legenda.isNotEmpty)
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
              child: Text(trv(legenda), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, height: 1.35)),
            ),
          ),
      ]),
    );
  }
}

/// Toca o vídeo em tela cheia (padrão: em pé 9:16, o mesmo dos Reels).
/// YouTube toca no player embutido; MP4 do Storage no player do app.
Future<void> abrirRaioVideoPlayer(BuildContext context, RaioVideoMidia video, {String titulo = ''}) async {
  final url = RaioVideosService.urlDe(url: video.url, path: video.path);
  if (url == null || url.isEmpty) {
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(tr('Não consegui abrir o vídeo agora. Tente de novo.'))));
    return;
  }
  await Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(
    fullscreenDialog: true,
    builder: (_) => _RaioVideoTelaCheia(url: url, titulo: titulo, vertical: video.vertical),
  ));
}

class _RaioVideoTelaCheia extends StatelessWidget {
  const _RaioVideoTelaCheia({required this.url, required this.titulo, required this.vertical});

  final String url;
  final String titulo;
  final bool vertical;

  @override
  Widget build(BuildContext context) {
    final yt = YoutubeUrlHelper.extractVideoId(url);
    final proporcao = yt != null && !url.contains('/shorts/') ? 16 / 9 : (vertical ? 9 / 16 : 16 / 9);
    return Scaffold(
      backgroundColor: Colors.black,
      body: Column(children: [
        RaioTopoTela(titulo: '🎬 ${titulo.isEmpty ? 'Vídeo' : titulo}', subtitulo: tr('Raio ⚡ · como usar o WisdomApp'), preto: true),
        Expanded(
          child: LayoutBuilder(builder: (context, c) {
            var w = c.maxWidth;
            var h = w / proporcao;
            if (h > c.maxHeight) {
              h = c.maxHeight;
              w = h * proporcao;
            }
            return Center(
              child: SizedBox(
                width: math.max(1, w),
                height: math.max(1, h),
                child: yt != null ? CourseVideoEmbed(youtubeVideoId: yt) : CourseVideoEmbed(mp4Url: url),
              ),
            );
          }),
        ),
      ]),
    );
  }
}
