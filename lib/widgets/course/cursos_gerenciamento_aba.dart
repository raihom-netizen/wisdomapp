import 'dart:async';

import 'package:flutter/material.dart';

import '../../screens/admin_cursos_tab.dart';
import '../../services/compartilhar_item_service.dart' show PreviaCabecalho;
import '../../services/course_media_storage_cleanup.dart';
import '../../services/course_upload_queue_service.dart';
import '../../services/course_videos_cache_service.dart';
import '../../utils/admin_course_firestore_bridge.dart';
import '../../utils/course_media_url_resolver.dart';
import '../../utils/course_order.dart';
import '../../utils/youtube_url_helper.dart';
import '../course_media_preview.dart';
import 'course_yt_palette.dart';
import 'curso_capa_automatica.dart';
import 'curso_video_editor_page.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// Aba «Gerenciar» DENTRO do módulo Cursos (29/11/2026 — modernizada).
///
/// - «Novo vídeo» em tela cheia com passos ([CursoVideoEditorPage]).
/// - Lista em cartões coloridos: miniatura, duração, status (Publicado /
///   Oculto / Enviando x%) e ações rápidas (Editar, Trocar vídeo, Trocar
///   capa, Ocultar/Mostrar, Excluir com confirmação em tela cheia).
/// - Fila de envios ([CourseUploadQueue]) com progresso real, pausar,
///   retomar e cancelar — continua se sair da tela.
/// - «Ordem e ativação» (arrastar) e «Ferramentas avançadas» (o painel
///   completo [AdminCursosTab]: dicas com texto/galeria, validade, seleção
///   em lote) continuam disponíveis.
///
/// [somenteVideos] = editor de conteúdo (Tarley): o mesmo modo restrito do
/// painel (sem métricas de `course_stats` nem textos do módulo).
class CursosGerenciamentoAba extends StatefulWidget {
  const CursosGerenciamentoAba({super.key, required this.somenteVideos});

  final bool somenteVideos;

  @override
  State<CursosGerenciamentoAba> createState() => _CursosGerenciamentoAbaState();
}

enum _Filtro { todos, cursos, dicas, publicados, ocultos }

class _CursosGerenciamentoAbaState extends State<CursosGerenciamentoAba> {
  final _cache = CourseVideosCacheService.instance;
  final _fila = CourseUploadQueue.instance;
  final _buscaCtrl = TextEditingController();
  StreamSubscription<CursoEnvioJob>? _subFim;
  _Filtro _filtro = _Filtro.todos;
  final Map<String, bool> _publicadoLocal = {};
  final Set<String> _ocupados = {};

  @override
  void initState() {
    super.initState();
    _cache.addListener(_atualizar);
    _fila.addListener(_atualizar);
    _buscaCtrl.addListener(_atualizar);
    _subFim = _fila.finalizados.listen(_aoFinalizar);
    unawaited(_cache.ensureLoaded().catchError((_) {}));
  }

  @override
  void dispose() {
    _cache.removeListener(_atualizar);
    _fila.removeListener(_atualizar);
    _subFim?.cancel();
    _buscaCtrl.dispose();
    super.dispose();
  }

  void _atualizar() {
    if (mounted) setState(() {});
  }

  void _aviso(String msg, {bool erro = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      backgroundColor: erro ? const Color(0xFFB91C1C) : const Color(0xFF166534),
      content: Row(
        children: [
          Icon(erro ? Icons.error_outline_rounded : Icons.check_circle_rounded,
              color: Colors.white),
          const SizedBox(width: 10),
          Expanded(child: Text(trv(msg))),
        ],
      ),
    ));
  }

  void _aoFinalizar(CursoEnvioJob j) {
    switch (j.estado) {
      case CursoEnvioEstado.concluido:
        _aviso(j.troca
            ? 'Vídeo de «${j.titulo}» trocado com sucesso!'
            : '«${j.titulo}» publicado com sucesso!');
      case CursoEnvioEstado.erro:
        _aviso('«${j.titulo}»: ${j.mensagem ?? 'não foi possível enviar.'}',
            erro: true);
      case CursoEnvioEstado.cancelado:
        _aviso('Envio de «${j.titulo}» cancelado — nada foi publicado.');
      default:
        break;
    }
  }

  // ───────────────────────── ações ─────────────────────────

  Future<void> _abrirEditor({CourseVideoDoc? doc, int passo = 0}) async {
    final r = await Navigator.of(context).push<CursoEditorResultado>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => CursoVideoEditorPage(existente: doc, passoInicial: passo),
      ),
    );
    if (r != null) _aviso(r.mensagem);
  }

  Future<void> _abrirOrdem() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const CursosOrdemPage()),
    );
    unawaited(_cache.ensureLoaded(forceServer: true).catchError((_) {}));
  }

  Future<void> _abrirAvancado() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (ctx) => Scaffold(
          backgroundColor: CourseYt.background(ctx),
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PreviaCabecalho(
                titulo: tr('Ferramentas avançadas'),
                subtitulo: tr('Dicas com texto e galeria, validade, seleção em '
                    'lote e prévias'),
                icone: Icons.tune_rounded,
                cor: const Color(0xFF334155),
                topo: MediaQuery.paddingOf(ctx).top,
              ),
              Expanded(
                child: AdminCursosTab(
                  somenteVideos: widget.somenteVideos,
                  embutido: true,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    unawaited(_cache.ensureLoaded(forceServer: true).catchError((_) {}));
  }

  Future<void> _alternarPublicado(CourseVideoDoc d) async {
    final atual = _publicadoLocal[d.id] ?? (d.data['published'] != false);
    setState(() {
      _publicadoLocal[d.id] = !atual;
      _ocupados.add(d.id);
    });
    try {
      await AdminCourseFirestoreBridge.upsertCourseVideo(
        docId: d.id,
        data: {'published': !atual},
      );
      await _cache.ensureLoaded(forceServer: true);
      _aviso(!atual
          ? 'Agora aparece na vitrine dos alunos.'
          : 'Ocultado — só a equipe vê.');
    } catch (e) {
      setState(() => _publicadoLocal[d.id] = atual);
      _aviso(cursoMensagemAmigavel(e), erro: true);
    } finally {
      if (mounted) {
        setState(() {
          _ocupados.remove(d.id);
          _publicadoLocal.remove(d.id);
        });
      }
    }
  }

  Future<void> _excluir(CourseVideoDoc d) async {
    final ok = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => _ConfirmarExclusaoPage(doc: d),
      ),
    );
    if (ok != true || !mounted) return;
    final envio = _fila.ativoDoCurso(d.id);
    if (envio != null) await _fila.cancelar(envio);
    setState(() => _ocupados.add(d.id));
    try {
      await CourseMediaStorageCleanup.deleteForCourseDoc(d.id, data: d.data);
      await AdminCourseFirestoreBridge.deleteCourseVideos([d.id]);
      await _cache.ensureLoaded(forceServer: true);
      _aviso('«${_titulo(d)}» foi excluído.');
    } catch (e) {
      _aviso(cursoMensagemAmigavel(e), erro: true);
    } finally {
      if (mounted) setState(() => _ocupados.remove(d.id));
    }
  }

  static String _titulo(CourseVideoDoc d) {
    final t = (d.data['title'] ?? '').toString().trim();
    return t.isEmpty ? 'Sem título' : t;
  }

  // ───────────────────────── lista ─────────────────────────

  List<CourseVideoDoc> _filtrados() {
    final q = _buscaCtrl.text.trim().toLowerCase();
    final l = _cache.docs.where((d) {
      final tipo = (d.data['type'] ?? 'curso').toString().toLowerCase();
      final pub = _publicadoLocal[d.id] ?? (d.data['published'] != false);
      switch (_filtro) {
        case _Filtro.cursos:
          if (tipo == 'dica') return false;
        case _Filtro.dicas:
          if (tipo != 'dica') return false;
        case _Filtro.publicados:
          if (!pub) return false;
        case _Filtro.ocultos:
          if (pub) return false;
        case _Filtro.todos:
          break;
      }
      if (q.isEmpty) return true;
      final alvo = '${d.data['title'] ?? ''} ${d.data['description'] ?? ''}'
          .toLowerCase();
      return alvo.contains(q);
    }).toList()
      ..sort((a, b) => CourseOrder.compare(a.data, b.data));
    return l;
  }

  int _conta(_Filtro f) {
    var n = 0;
    for (final d in _cache.docs) {
      final tipo = (d.data['type'] ?? 'curso').toString().toLowerCase();
      final pub = d.data['published'] != false;
      final ok = switch (f) {
        _Filtro.todos => true,
        _Filtro.cursos => tipo != 'dica',
        _Filtro.dicas => tipo == 'dica',
        _Filtro.publicados => pub,
        _Filtro.ocultos => !pub,
      };
      if (ok) n++;
    }
    return n;
  }

  @override
  Widget build(BuildContext context) {
    final lista = _filtrados();
    final jobs = _fila.jobs.reversed.toList();
    return RefreshIndicator(
      onRefresh: () => _cache.ensureLoaded(forceServer: true),
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _BotaoNovoVideo(onTap: () => _abrirEditor()),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: _AtalhoGestao(
                          icone: Icons.swap_vert_rounded,
                          rotulo: tr('Ordem e ativação'),
                          cor: const Color(0xFF0EA5E9),
                          onTap: _abrirOrdem,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _AtalhoGestao(
                          icone: Icons.tune_rounded,
                          rotulo: tr('Avançado'),
                          cor: const Color(0xFF475569),
                          onTap: _abrirAvancado,
                        ),
                      ),
                    ],
                  ),
                  if (jobs.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    _PainelFila(fila: _fila, jobs: jobs),
                  ],
                  const SizedBox(height: 10),
                  TextField(
                    controller: _buscaCtrl,
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: tr('Buscar por título ou descrição'),
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: _buscaCtrl.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: tr('Limpar'),
                              icon: const Icon(Icons.close_rounded),
                              onPressed: _buscaCtrl.clear,
                            ),
                      filled: true,
                      fillColor: CourseYt.card(context),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: CourseYt.border(context)),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 40,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        for (final f in const [
                          (_Filtro.todos, 'Todos', Color(0xFF1E3A8A)),
                          (_Filtro.cursos, 'Cursos', Color(0xFF2563EB)),
                          (_Filtro.dicas, 'Dicas', Color(0xFFF59E0B)),
                          (_Filtro.publicados, 'Publicados', Color(0xFF16A34A)),
                          (_Filtro.ocultos, 'Ocultos', Color(0xFF64748B)),
                        ])
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              label: Text(trv('${f.$2} · ${_conta(f.$1)}')),
                              selected: _filtro == f.$1,
                              selectedColor: f.$3,
                              labelStyle: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: _filtro == f.$1 ? Colors.white : f.$3,
                              ),
                              showCheckmark: false,
                              side: BorderSide(color: f.$3.withValues(alpha: 0.4)),
                              onSelected: (_) => setState(() => _filtro = f.$1),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                ],
              ),
            ),
          ),
          if (_cache.showInitialLoading)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(child: CircularProgressIndicator()),
            )
          else if (lista.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.video_library_outlined,
                        size: 56, color: CourseYt.textMuted(context)),
                    const SizedBox(height: 8),
                    Text(
                      trv(_cache.docs.isEmpty
                          ? tr('Nenhum vídeo ainda. Toque em «Novo vídeo».')
                          : tr('Nada encontrado com esse filtro.')),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: CourseYt.textSecondary(context)),
                    ),
                  ],
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 96),
              sliver: SliverLayoutBuilder(
                builder: (context, c) {
                  final colunas =
                      (c.crossAxisExtent / 330).floor().clamp(1, 4);
                  final linhas = (lista.length / colunas).ceil();
                  return SliverList.builder(
                    itemCount: linhas,
                    itemBuilder: (context, i) {
                      final itens =
                          lista.skip(i * colunas).take(colunas).toList();
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (var k = 0; k < colunas; k++) ...[
                              if (k > 0) const SizedBox(width: 12),
                              Expanded(
                                child: k < itens.length
                                    ? _cartao(itens[k])
                                    : const SizedBox.shrink(),
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _cartao(CourseVideoDoc d) {
    final pub = _publicadoLocal[d.id] ?? (d.data['published'] != false);
    return _CartaoVideoGestao(
      key: ValueKey('gestao-${d.id}'),
      doc: d,
      publicado: pub,
      envio: _fila.ativoDoCurso(d.id),
      ocupado: _ocupados.contains(d.id),
      onEditar: () => _abrirEditor(doc: d, passo: 1),
      onTrocarVideo: () => _abrirEditor(doc: d, passo: 0),
      onTrocarCapa: () => _abrirEditor(doc: d, passo: 2),
      onAlternar: () => _alternarPublicado(d),
      onExcluir: () => _excluir(d),
    );
  }
}

// ───────────────────────── peças ─────────────────────────

class _BotaoNovoVideo extends StatelessWidget {
  const _BotaoNovoVideo({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFF16A34A), Color(0xFF0EA5E9), Color(0xFF7C3AED)],
          ),
        ),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                Icon(Icons.video_call_rounded, color: Colors.white, size: 30),
                SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(tr('Novo vídeo'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w900,
                              fontSize: 17)),
                      Text(tr('Arquivo ou YouTube · envio rápido em segundo plano'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              TextStyle(color: Colors.white70, fontSize: 12.5)),
                    ],
                  ),
                ),
                Icon(Icons.add_circle_rounded, color: Colors.white, size: 28),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PainelFila extends StatelessWidget {
  const _PainelFila({required this.fila, required this.jobs});

  final CourseUploadQueue fila;
  final List<CursoEnvioJob> jobs;

  @override
  Widget build(BuildContext context) {
    final ativos = jobs.where((j) => j.ativo).length;
    return Container(
      decoration: BoxDecoration(
        color: CourseYt.card(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF2563EB).withValues(alpha: 0.35)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
            decoration: const BoxDecoration(
              gradient:
                  LinearGradient(colors: [Color(0xFF1E3A8A), Color(0xFF2563EB)]),
            ),
            child: Row(
              children: [
                const Icon(Icons.cloud_upload_rounded, color: Colors.white),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    trv(ativos > 0
                        ? tr('Envios em andamento · {0}', [ativos])
                        : tr('Envios recentes')),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w900),
                  ),
                ),
                if (jobs.any((j) => !j.ativo))
                  TextButton(
                    onPressed: fila.limparFinalizados,
                    style: TextButton.styleFrom(foregroundColor: Colors.white),
                    child: Text(tr('Limpar')),
                  ),
              ],
            ),
          ),
          for (final j in jobs.take(6)) _LinhaEnvio(fila: fila, job: j),
        ],
      ),
    );
  }
}

class _LinhaEnvio extends StatelessWidget {
  const _LinhaEnvio({required this.fila, required this.job});

  final CourseUploadQueue fila;
  final CursoEnvioJob job;

  Color get _cor {
    switch (job.estado) {
      case CursoEnvioEstado.concluido:
        return const Color(0xFF16A34A);
      case CursoEnvioEstado.erro:
        return const Color(0xFFDC2626);
      case CursoEnvioEstado.cancelado:
        return const Color(0xFF64748B);
      case CursoEnvioEstado.pausado:
        return const Color(0xFFD97706);
      case CursoEnvioEstado.compactando:
        return const Color(0xFF7C3AED);
      default:
        return const Color(0xFF2563EB);
    }
  }

  @override
  Widget build(BuildContext context) {
    final j = job;
    final cor = _cor;
    String detalhe;
    double? valor;
    switch (j.estado) {
      case CursoEnvioEstado.enviando:
      case CursoEnvioEstado.pausado:
        valor = j.progresso;
        final partes = <String>[
          '${cursoFormatarBytes(j.transferidos)} de ${cursoFormatarBytes(j.total)}',
          if (j.estado == CursoEnvioEstado.enviando && j.velocidadeBps > 0)
            '${cursoFormatarBytes(j.velocidadeBps)}/s',
          if (j.estado == CursoEnvioEstado.enviando && j.restante != null)
            'faltam ${cursoFormatarDuracao(j.restante!)}',
        ];
        detalhe = partes.join(' · ');
      case CursoEnvioEstado.compactando:
        valor = j.progressoCompactacao > 0 ? j.progressoCompactacao : null;
        detalhe = 'Deixando o vídeo menor para enviar mais rápido…';
      case CursoEnvioEstado.aguardando:
        detalhe = 'Aguardando a vez · ${cursoFormatarBytes(j.tamanhoOriginal)}';
      case CursoEnvioEstado.gravando:
        valor = null;
        detalhe = 'Vídeo enviado — gravando os dados…';
      case CursoEnvioEstado.capa:
        valor = null;
        detalhe = 'Publicado — preparando a capa automática…';
      case CursoEnvioEstado.concluido:
        valor = 1;
        detalhe = j.troca ? 'Vídeo novo no ar.' : 'Já aparece no módulo Cursos.';
      case CursoEnvioEstado.erro:
        detalhe = j.mensagem ?? 'Não foi possível enviar.';
      case CursoEnvioEstado.cancelado:
        detalhe = 'Nada foi publicado.';
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: cor,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(trv(j.rotuloEstado),
                    style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 11.5)),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(trv(j.titulo),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: CourseYt.text(context))),
              ),
              if (j.podePausar)
                IconButton(
                  tooltip: tr('Pausar'),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => fila.pausar(j),
                  icon: const Icon(Icons.pause_circle_filled_rounded,
                      color: Color(0xFFD97706)),
                ),
              if (j.podeRetomar)
                IconButton(
                  tooltip: tr('Retomar'),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => fila.retomar(j),
                  icon: const Icon(Icons.play_circle_fill_rounded,
                      color: Color(0xFF16A34A)),
                ),
              if (j.podeTentarDeNovo)
                IconButton(
                  tooltip: tr('Tentar de novo'),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => fila.tentarDeNovo(j),
                  icon: const Icon(Icons.refresh_rounded,
                      color: Color(0xFF2563EB)),
                ),
              if (j.ativo && j.estado != CursoEnvioEstado.gravando &&
                  j.estado != CursoEnvioEstado.capa)
                IconButton(
                  tooltip: tr('Cancelar envio'),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => fila.cancelar(j),
                  icon: const Icon(Icons.cancel_rounded,
                      color: Color(0xFFDC2626)),
                )
              else if (!j.ativo)
                IconButton(
                  tooltip: tr('Tirar da lista'),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => fila.remover(j),
                  icon: Icon(Icons.close_rounded,
                      color: CourseYt.textMuted(context)),
                ),
            ],
          ),
          const SizedBox(height: 6),
          if (j.ativo || j.estado == CursoEnvioEstado.concluido)
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: valor,
                minHeight: 7,
                color: cor,
                backgroundColor: cor.withValues(alpha: 0.15),
              ),
            ),
          const SizedBox(height: 4),
          Text(trv(detalhe),
              style: TextStyle(
                  fontSize: 12,
                  color: j.estado == CursoEnvioEstado.erro
                      ? const Color(0xFFDC2626)
                      : CourseYt.textSecondary(context))),
        ],
      ),
    );
  }
}

class _CartaoVideoGestao extends StatelessWidget {
  const _CartaoVideoGestao({
    super.key,
    required this.doc,
    required this.publicado,
    required this.envio,
    required this.ocupado,
    required this.onEditar,
    required this.onTrocarVideo,
    required this.onTrocarCapa,
    required this.onAlternar,
    required this.onExcluir,
  });

  final CourseVideoDoc doc;
  final bool publicado;
  final CursoEnvioJob? envio;
  final bool ocupado;
  final VoidCallback onEditar;
  final VoidCallback onTrocarVideo;
  final VoidCallback onTrocarCapa;
  final VoidCallback onAlternar;
  final VoidCallback onExcluir;

  @override
  Widget build(BuildContext context) {
    final d = doc.data;
    final titulo = (d['title'] ?? '').toString().trim();
    final dica = (d['type'] ?? 'curso').toString().toLowerCase() == 'dica';
    final dur = d['videoDurationSec'];
    final ehYoutube = YoutubeUrlHelper.videoIdFromData(d) != null &&
        CourseMediaUrlResolver.collectVideoEntries(d).isEmpty;
    final (String status, Color corStatus) = envio != null
        ? (envio!.rotuloEstado, const Color(0xFF2563EB))
        : (publicado
            ? ('Publicado', const Color(0xFF16A34A))
            : ('Oculto', const Color(0xFF64748B)));
    return DecoratedBox(
      decoration: CourseYt.cardDecoration(context, radius: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Opacity(
                    opacity: publicado ? 1 : 0.5,
                    child: CourseMediaThumbnail.fromData(
                      {...d, 'id': doc.id},
                      fit: BoxFit.cover,
                      showPlayButton: false,
                      fallback: CursoCapaAutomatica(titulo: titulo, dica: dica),
                    ),
                  ),
                  Positioned(
                    left: 8,
                    top: 8,
                    child: _Pilula(texto: status, cor: corStatus),
                  ),
                  Positioned(
                    right: 8,
                    top: 8,
                    child: _Pilula(
                      texto: dica ? 'Dica' : (ehYoutube ? 'YouTube' : 'Curso'),
                      cor: dica
                          ? const Color(0xFFF59E0B)
                          : (ehYoutube
                              ? const Color(0xFFDC2626)
                              : const Color(0xFF2563EB)),
                    ),
                  ),
                  if (dur is num && dur > 0)
                    Positioned(
                      right: 8,
                      bottom: 8,
                      child: _Pilula(
                        texto: cursoFormatarDuracao(
                            Duration(seconds: dur.round())),
                        cor: Colors.black87,
                      ),
                    ),
                  if (envio != null)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: LinearProgressIndicator(
                        value: envio!.estado == CursoEnvioEstado.enviando ||
                                envio!.estado == CursoEnvioEstado.pausado
                            ? envio!.progresso
                            : null,
                        minHeight: 5,
                      ),
                    ),
                  if (ocupado)
                    const ColoredBox(
                      color: Colors.black38,
                      child: Center(
                          child:
                              CircularProgressIndicator(color: Colors.white)),
                    ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
            child: Text(
              trv(titulo.isEmpty ? 'Sem título' : titulo),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontWeight: FontWeight.w900,
                  fontSize: 14.5,
                  color: CourseYt.text(context)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 10),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _AcaoRapida(
                    icone: Icons.edit_rounded,
                    rotulo: tr('Editar'),
                    cor: const Color(0xFF2563EB),
                    onTap: ocupado ? null : onEditar),
                if (!dica)
                  _AcaoRapida(
                      icone: Icons.video_file_rounded,
                      rotulo: tr('Trocar vídeo'),
                      cor: const Color(0xFF7C3AED),
                      onTap: ocupado || envio != null ? null : onTrocarVideo),
                _AcaoRapida(
                    icone: Icons.image_rounded,
                    rotulo: tr('Trocar capa'),
                    cor: const Color(0xFFF59E0B),
                    onTap: ocupado ? null : onTrocarCapa),
                _AcaoRapida(
                    icone: publicado
                        ? Icons.visibility_off_rounded
                        : Icons.visibility_rounded,
                    rotulo: trv(publicado ? tr('Ocultar') : tr('Mostrar')),
                    cor: publicado
                        ? const Color(0xFF64748B)
                        : const Color(0xFF16A34A),
                    onTap: ocupado ? null : onAlternar),
                _AcaoRapida(
                    icone: Icons.delete_rounded,
                    rotulo: tr('Excluir'),
                    cor: const Color(0xFFDC2626),
                    onTap: ocupado ? null : onExcluir),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AcaoRapida extends StatelessWidget {
  const _AcaoRapida({
    required this.icone,
    required this.rotulo,
    required this.cor,
    required this.onTap,
  });

  final IconData icone;
  final String rotulo;
  final Color cor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = onTap == null ? cor.withValues(alpha: 0.4) : cor;
    return Material(
      color: c.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icone, size: 16, color: c),
              const SizedBox(width: 4),
              Text(trv(rotulo),
                  style: TextStyle(
                      color: c, fontWeight: FontWeight.w800, fontSize: 12)),
            ],
          ),
        ),
      ),
    );
  }
}

class _Pilula extends StatelessWidget {
  const _Pilula({required this.texto, required this.cor});

  final String texto;
  final Color cor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: cor,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(trv(texto),
          style: const TextStyle(
              color: Colors.white, fontWeight: FontWeight.w800, fontSize: 11.5)),
    );
  }
}

/// Confirmação de exclusão em tela cheia (moderna, sem caixinha).
class _ConfirmarExclusaoPage extends StatelessWidget {
  const _ConfirmarExclusaoPage({required this.doc});

  final CourseVideoDoc doc;

  @override
  Widget build(BuildContext context) {
    final titulo = (doc.data['title'] ?? '').toString().trim();
    final topo = MediaQuery.paddingOf(context).top;
    return Scaffold(
      backgroundColor: CourseYt.background(context),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PreviaCabecalho(
            titulo: tr('Excluir vídeo?'),
            subtitulo: tr('Confira antes — não dá para desfazer'),
            icone: Icons.delete_forever_rounded,
            cor: const Color(0xFFB91C1C),
            topo: topo,
          ),
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: AspectRatio(
                        aspectRatio: 16 / 9,
                        child: CourseMediaThumbnail.fromData(
                          {...doc.data, 'id': doc.id},
                          fit: BoxFit.cover,
                          showPlayButton: false,
                          fallback: CursoCapaAutomatica(titulo: titulo),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      trv(titulo.isEmpty ? 'Sem título' : titulo),
                      style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                          color: CourseYt.text(context)),
                    ),
                    const SizedBox(height: 12),
                    for (final t in const [
                      'Sai da vitrine de todos os alunos na hora.',
                      'O vídeo e as capas enviados são apagados do servidor.',
                      'O progresso dos alunos neste vídeo deixa de aparecer.',
                    ])
                      Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFDC2626).withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(12),
                          border: const Border(
                              left: BorderSide(
                                  color: Color(0xFFDC2626), width: 4)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.warning_amber_rounded,
                                color: Color(0xFFDC2626)),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(trv(t),
                                  style: TextStyle(
                                      color: CourseYt.text(context))),
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0EA5E9).withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.lightbulb_rounded,
                              color: Color(0xFF0EA5E9)),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              tr('Só quer tirar da vitrine por um tempo? Use '
                              '«Ocultar» — dá para mostrar de novo depois.'),
                              style: TextStyle(color: CourseYt.text(context)),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => Navigator.pop(context, false),
                      style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14)),
                      icon: const Icon(Icons.arrow_back_rounded),
                      label: Text(tr('Manter')),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () => Navigator.pop(context, true),
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFFDC2626),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      icon: const Icon(Icons.delete_forever_rounded),
                      label: Text(tr('Excluir de vez')),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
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
                    trv(rotulo),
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
        content: Text(trv(gravados == 0
            ? 'Nada mudou.'
            : 'Ordem salva ($gravados ${gravados == 1 ? 'item' : 'itens'}).')),
      ));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(trv(cursoMensagemAmigavel(e)))),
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
            titulo: tr('Ordem dos cursos'),
            subtitulo: tr('Arraste para ordenar · chave liga/desliga na vitrine'),
            icone: Icons.swap_vert_rounded,
            cor: const Color(0xFF0369A1),
            topo: topo,
            trailing: IconButton(
              tooltip: tr('Recarregar'),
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
                    label: Text(trv(t.$2)),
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
                          tr('Nenhum conteúdo deste tipo.'),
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
              label: Text(tr('Salvar ordem')),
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
                trv('$posicao'),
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
                    trv(titulo),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: CourseYt.text(context),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    trv(publicado ? tr('Ativo na vitrine') : tr('Desativado (oculto)')),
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
