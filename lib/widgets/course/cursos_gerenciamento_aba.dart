import 'dart:async';

import 'package:flutter/material.dart';

import '../../screens/admin_cursos_tab.dart';
import '../../services/compartilhar_item_service.dart' show PreviaCabecalho;
import '../../services/course_videos_cache_service.dart';
import '../../utils/admin_course_firestore_bridge.dart';
import '../../utils/course_order.dart';
import '../course_media_preview.dart';
import 'course_yt_palette.dart';
import 'curso_capa_automatica.dart';

/// Aba «Gerenciamento de cursos» DENTRO do módulo Cursos (29/11/2026).
///
/// Reaproveita o [AdminCursosTab] do Painel Admin (incluir curso/vídeo,
/// editar título/descrição/detalhes, trocar vídeo e capa, publicar/ocultar,
/// excluir, prévias) — sem duplicar a lógica. Aqui só entra o que faltava:
/// a ORDEM dos cursos (campo `order`), numa tela cheia com «Retornar».
///
/// [somenteVideos] = editor de conteúdo (Tarley): o mesmo modo restrito do
/// painel (sem métricas de `course_stats` nem textos do módulo, que as regras
/// negam a esse papel).
class CursosGerenciamentoAba extends StatefulWidget {
  const CursosGerenciamentoAba({super.key, required this.somenteVideos});

  final bool somenteVideos;

  @override
  State<CursosGerenciamentoAba> createState() => _CursosGerenciamentoAbaState();
}

class _CursosGerenciamentoAbaState extends State<CursosGerenciamentoAba> {
  /// Muda ao voltar da tela de ordem: a biblioteca recarrega já na ordem nova.
  int _geracao = 0;

  Future<void> _abrirOrdem() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const CursosOrdemPage()),
    );
    if (mounted) setState(() => _geracao++);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: Row(
            children: [
              Expanded(
                child: _AtalhoGestao(
                  icone: Icons.swap_vert_rounded,
                  rotulo: 'Ordem e ativação',
                  cor: const Color(0xFF0EA5E9),
                  onTap: _abrirOrdem,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: AdminCursosTab(
            key: ValueKey('gestao-cursos-$_geracao'),
            somenteVideos: widget.somenteVideos,
            embutido: true,
          ),
        ),
      ],
    );
  }
}

class _AtalhoGestao extends StatelessWidget {
  const _AtalhoGestao({
    required this.icone,
    required this.rotulo,
    required this.cor,
    required this.onTap,
  });

  final IconData icone;
  final String rotulo;
  final Color cor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: [
            Color.lerp(cor, Colors.black, 0.25)!,
            cor,
          ]),
        ),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            child: Row(
              children: [
                Icon(icone, color: Colors.white, size: 20),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    rotulo,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                const Icon(Icons.chevron_right_rounded, color: Colors.white),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Tela cheia: arrastar para ordenar cursos/dicas e ativar/desativar.
/// Grava `order` (0, 1, 2…) só nos que mudaram, pela mesma callable do
/// painel (`ctAdminUpsertCourseVideo` — aceita dono e editor de conteúdo).
class CursosOrdemPage extends StatefulWidget {
  const CursosOrdemPage({super.key});

  @override
  State<CursosOrdemPage> createState() => _CursosOrdemPageState();
}

class _CursosOrdemPageState extends State<CursosOrdemPage> {
  final _cache = CourseVideosCacheService.instance;
  String _tipo = 'curso';
  List<CourseVideoDoc> _lista = const [];
  final Map<String, bool> _publicado = {};
  bool _carregando = true;
  bool _salvando = false;
  bool _mudou = false;

  @override
  void initState() {
    super.initState();
    unawaited(_carregar());
  }

  Future<void> _carregar({bool forcar = false}) async {
    setState(() => _carregando = true);
    try {
      await _cache.ensureLoaded(forceServer: forcar);
    } catch (_) {}
    if (!mounted) return;
    _montar();
    setState(() => _carregando = false);
  }

  void _montar() {
    final docs = _cache.docs
        .where((d) =>
            (d.data['type'] ?? 'curso').toString().trim().toLowerCase() ==
            _tipo)
        .toList()
      ..sort((a, b) => CourseOrder.compare(a.data, b.data));
    _lista = docs;
    _publicado
      ..clear()
      ..addAll({for (final d in docs) d.id: d.data['published'] != false});
    _mudou = false;
  }

  Future<void> _salvar() async {
    setState(() => _salvando = true);
    var gravados = 0;
    try {
      for (var i = 0; i < _lista.length; i++) {
        final d = _lista[i];
        final antes = CourseOrder.of(d.data);
        final pub = _publicado[d.id] ?? true;
        final mudouPub = (d.data['published'] != false) != pub;
        if (antes == i && !mudouPub) continue;
        await AdminCourseFirestoreBridge.upsertCourseVideo(
          docId: d.id,
          data: {
            CourseOrder.field: i,
            if (mudouPub) 'published': pub,
          },
        );
        gravados++;
      }
      await _cache.ensureLoaded(forceServer: true);
      if (!mounted) return;
      _montar();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(gravados == 0
            ? 'Nada mudou.'
            : 'Ordem salva ($gravados ${gravados == 1 ? 'item' : 'itens'}).'),
      ));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Não foi possível salvar: $e')),
      );
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final topo = MediaQuery.paddingOf(context).top;
    return Scaffold(
      backgroundColor: CourseYt.background(context),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PreviaCabecalho(
            titulo: 'Ordem dos cursos',
            subtitulo: 'Arraste para ordenar · chave liga/desliga na vitrine',
            icone: Icons.swap_vert_rounded,
            cor: const Color(0xFF0369A1),
            topo: topo,
            trailing: IconButton(
              tooltip: 'Recarregar',
              onPressed: _carregando ? null : () => _carregar(forcar: true),
              icon: const Icon(Icons.refresh_rounded, color: Colors.white),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
            child: Wrap(
              spacing: 8,
              children: [
                for (final t in const [('curso', 'Cursos'), ('dica', 'Dicas')])
                  ChoiceChip(
                    label: Text(t.$2),
                    selected: _tipo == t.$1,
                    onSelected: _salvando
                        ? null
                        : (_) => setState(() {
                              _tipo = t.$1;
                              _montar();
                            }),
                  ),
              ],
            ),
          ),
          Expanded(
            child: _carregando
                ? const Center(child: CircularProgressIndicator())
                : _lista.isEmpty
                    ? Center(
                        child: Text(
                          'Nenhum conteúdo deste tipo.',
                          style: TextStyle(color: CourseYt.textMuted(context)),
                        ),
                      )
                    : ReorderableListView.builder(
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 96),
                        itemCount: _lista.length,
                        buildDefaultDragHandles: false,
                        onReorderItem: (de, para) => setState(() {
                          final l = [..._lista];
                          final item = l.removeAt(de);
                          l.insert(para, item);
                          _lista = l;
                          _mudou = true;
                        }),
                        itemBuilder: (context, i) {
                          final d = _lista[i];
                          final pub = _publicado[d.id] ?? true;
                          return Padding(
                            key: ValueKey('ordem-${d.id}'),
                            padding: const EdgeInsets.only(bottom: 8),
                            child: _LinhaOrdem(
                              posicao: i + 1,
                              doc: d,
                              publicado: pub,
                              indice: i,
                              onPublicado: (v) => setState(() {
                                _publicado[d.id] = v;
                                _mudou = true;
                              }),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
      floatingActionButton: _mudou
          ? FloatingActionButton.extended(
              onPressed: _salvando ? null : _salvar,
              backgroundColor: const Color(0xFF16A34A),
              foregroundColor: Colors.white,
              icon: _salvando
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.save_rounded),
              label: const Text('Salvar ordem'),
            )
          : null,
    );
  }
}

class _LinhaOrdem extends StatelessWidget {
  const _LinhaOrdem({
    required this.posicao,
    required this.doc,
    required this.publicado,
    required this.indice,
    required this.onPublicado,
  });

  final int posicao;
  final CourseVideoDoc doc;
  final bool publicado;
  final int indice;
  final ValueChanged<bool> onPublicado;

  @override
  Widget build(BuildContext context) {
    final titulo = (doc.data['title'] ?? 'Sem título').toString();
    return DecoratedBox(
      decoration: CourseYt.cardDecoration(context, radius: 14),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Row(
          children: [
            Container(
              width: 28,
              height: 28,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: const Color(0xFF0369A1).withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                '$posicao',
                style: const TextStyle(
                  fontWeight: FontWeight.w900,
                  color: Color(0xFF0369A1),
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 96,
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Opacity(
                    opacity: publicado ? 1 : 0.45,
                    child: CourseMediaThumbnail.fromData(
                      {...doc.data, 'id': doc.id},
                      fit: BoxFit.cover,
                      showPlayButton: false,
                      fallback: CursoCapaAutomatica(titulo: titulo),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    titulo,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: CourseYt.text(context),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    publicado ? 'Ativo na vitrine' : 'Desativado (oculto)',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: publicado
                          ? const Color(0xFF16A34A)
                          : CourseYt.textMuted(context),
                    ),
                  ),
                ],
              ),
            ),
            Switch(
              value: publicado,
              activeTrackColor: const Color(0xFF16A34A),
              onChanged: onPublicado,
            ),
            ReorderableDragStartListener(
              index: indice,
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Icon(Icons.drag_indicator_rounded,
                    color: CourseYt.textSecondary(context)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
