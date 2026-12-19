import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/course_media_storage_cleanup.dart';
import '../utils/admin_course_firestore_bridge.dart';
import '../widgets/acoes_card.dart';
import '../services/course_upload_queue_service.dart';
import '../widgets/course/curso_video_editor_page.dart';
import '../models/wisdom_courses_module_config.dart';
import '../theme/app_colors.dart';
import '../services/course_videos_cache_service.dart';
import '../utils/course_video_validity.dart';
import '../utils/course_content_link_helper.dart';
import '../utils/course_thumb_resolver.dart';
import '../utils/youtube_url_helper.dart';
import '../utils/course_media_url_resolver.dart';
import '../utils/course_order.dart';
import '../utils/cursos_gestao_acesso.dart';
import '../services/course_progress_service.dart';
import '../widgets/course_media_preview.dart';
import '../widgets/course_video/course_module_media_panel.dart';
import '../widgets/course_video/course_youtube_feed_card.dart';
import '../widgets/course/course_showcase_card.dart';
import '../widgets/course/course_yt_palette.dart';
import '../widgets/course/curso_capa_automatica.dart';
import '../widgets/course/cursos_acessos_painel.dart';
import '../widgets/course/cursos_gerenciamento_aba.dart';
import 'course_detail_screen.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';
import 'package:controle_total_premium/l10n/traducao_conteudo.dart';

/// Filtros da vitrine de cursos.
enum _CourseFilter { todos, andamento, concluidos, novos, curtidos }

BoxFit _courseThumbFit(Map<String, dynamic> data) {
  final type = (data['type'] ?? 'curso').toString();
  if (type == 'dica' && (data['imageUrl'] ?? '').toString().trim().isNotEmpty) {
    return BoxFit.contain;
  }
  return BoxFit.cover;
}

/// Módulo **Cursos** — vídeos YouTube publicados pelo admin (`course_videos`).
class CursosVideosScreen extends StatefulWidget {
  const CursosVideosScreen({
    super.key,
    required this.uid,
    this.shellScrollController,
    this.role = '',
    this.adminLevel,
    this.adminCapability,
  });

  final String uid;
  final ScrollController? shellScrollController;

  /// Papel do perfil (`users/{uid}.role`) — decide as abas de gestão
  /// (dono ou editor de conteúdo, ver [CursosGestaoAcesso]).
  final String role;
  final String? adminLevel;
  final String? adminCapability;

  @override
  State<CursosVideosScreen> createState() => _CursosVideosScreenState();
}

/// Seções do módulo para quem gere os cursos.
enum _SecaoCursos { assistir, gerenciar, acessos }

class _CursosVideosScreenState extends State<CursosVideosScreen>
    with AutomaticKeepAliveClientMixin {
  int _tabIndex = 0;
  var _secao = _SecaoCursos.assistir;

  /// Paginação da vitrine/feed (29/11/2026): 12 cards por vez — capas e
  /// players só nascem quando a pessoa pede mais (antes: todos de uma vez).
  static const _kPagina = 12;
  int _limite = _kPagina;

  bool get _podeGerenciar => CursosGestaoAcesso.podeGerenciar(
        role: widget.role,
        uidDoPerfil: widget.uid,
        adminLevel: widget.adminLevel,
        adminCapability: widget.adminCapability,
      );
  int _retryGen = 0;
  Map<String, dynamic>? _activeCurso;
  Map<String, dynamic>? _activeDica;
  final _cache = CourseVideosCacheService.instance;
  String _cacheFingerprint = '';

  /// Vitrine (padrão) × feed antigo com player inline (mantido como opção).
  var _feedMode = false;
  var _query = '';
  var _filter = _CourseFilter.todos;
  final _searchCtrl = TextEditingController();
  StreamSubscription<String>? _progressSub;
  Timer? _searchDebounce;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _cache.addListener(_onCacheUpdate);
    unawaited(_cache.ensureLoaded());
    unawaited(CourseProgressService.instance.bindUser(widget.uid));
    // Só a vitrine reage ao progresso: no feed, reconstruir pararia o vídeo inline.
    _progressSub = CourseProgressService.instance.changes.listen((_) {
      if (!mounted || _feedMode || _tabIndex != 0) return;
      if (_secao != _SecaoCursos.assistir) return;
      setState(() {});
    });
  }

  @override
  void dispose() {
    _cache.removeListener(_onCacheUpdate);
    _progressSub?.cancel();
    _searchDebounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  String _fingerprint() {
    final ids = _cache.docs.map((d) => d.id).join(',');
    return '$ids|${_cache.config.showTipsSection}|${_cache.refreshing}|${_cache.hasServerSync}';
  }

  void _onCacheUpdate() {
    if (!mounted) return;
    final fp = _fingerprint();

    final published = _cache.docs.where((d) => _isPublished(d.data)).toList();
    final cursos = _filterAndSort(published, 'curso');
    final dicas = _filterAndSort(published, 'dica');
    var changed = false;
    if (_activeCurso == null && cursos.isNotEmpty) {
      final d = cursos.first;
      _activeCurso = {...d.data, 'id': d.id};
      changed = true;
    }
    if (_activeDica == null && dicas.isNotEmpty) {
      final d = dicas.first;
      _activeDica = {...d.data, 'id': d.id};
      changed = true;
    }
    if (!changed && fp == _cacheFingerprint) return;
    _cacheFingerprint = fp;
    setState(() {});
  }

  String _contentType(Map<String, dynamic> data) =>
      (data['type'] ?? 'curso').toString().trim().toLowerCase();

  bool _isPublished(Map<String, dynamic> data) {
    if (!CourseVideoValidity.isStillValid(data)) return false;
    if (data['published'] == false) return false;
    if (_contentType(data) == 'curso') return _isPublishedCurso(data);
    return _isPublishedDica(data);
  }

  bool _isPublishedCurso(Map<String, dynamic> data) {
    if (CourseMediaUrlResolver.collectVideoEntries(data).isNotEmpty) {
      return true;
    }
    if (_mp4Url(data) != null) return true;
    if (_videoId(data) != null) return true;
    final source = (data['source'] ?? '').toString().toLowerCase();
    if (source.isNotEmpty && source != 'youtube' && !source.contains('upload')) {
      return false;
    }
    return false;
  }

  String? _mp4Url(Map<String, dynamic> data) {
    final u = (data['mp4Url'] ?? '').toString().trim();
    return u.isEmpty ? null : u;
  }

  bool _isPublishedDica(Map<String, dynamic> data) {
    if (_videoId(data) != null) return true;
    final link = _externalLink(data);
    if (link != null && CourseContentLinkHelper.isValidHttpUrl(link)) {
      return true;
    }
    if ((data['bodyText'] ?? '').toString().trim().isNotEmpty) return true;
    if (CourseMediaUrlResolver.hasResolvableImage(data)) return true;
    return (data['description'] ?? '').toString().trim().isNotEmpty;
  }

  String? _videoId(Map<String, dynamic> data) {
    return YoutubeUrlHelper.videoIdFromData(data);
  }

  String? _externalLink(Map<String, dynamic> data) {
    final link =
        (data['linkUrl'] ?? data['externalUrl'] ?? '').toString().trim();
    return link.isEmpty ? null : link;
  }

  String? _thumbUrl(Map<String, dynamic> data) =>
      CourseThumbResolver.resolveBest(data);

  List<CourseVideoDoc> _filterAndSort(
    List<CourseVideoDoc> docs,
    String type,
  ) {
    // Quem chama já passa só os publicados (antes: `_isPublished` rodava
    // duas vezes por doc a cada build da vitrine).
    final out = docs.where((d) => _contentType(d.data) == type).toList();

    // Ordem definida na aba «Gerenciamento» (`order`); sem ela, o mais novo.
    out.sort((a, b) => CourseOrder.compare(a.data, b.data));
    return out;
  }

  void _retryLoad() {
    setState(() => _retryGen++);
    unawaited(_cache.ensureLoaded(forceServer: true));
  }

  void _selectModuleContent(Map<String, dynamic> data, {required bool isDica}) {
    setState(() {
      if (isDica) {
        _activeDica = data;
      } else {
        _activeCurso = data;
      }
    });
  }

  Map<String, dynamic>? _panelData(
    List<CourseVideoDoc> docs,
    Map<String, dynamic>? active,
  ) {
    if (docs.isEmpty) return null;
    if (active != null) {
      final activeId = active['id']?.toString();
      if (activeId != null && activeId.isNotEmpty) {
        for (final d in docs) {
          if (d.id == activeId) return active;
        }
      } else {
        return active;
      }
    }
    final first = docs.first;
    return {...first.data, 'id': first.id};
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    // ignore: unused_local_variable
    final _ = _retryGen;

    final cfg = _cache.config;
    final allDocs = _cache.docs;
    final published = allDocs.where((d) => _isPublished(d.data)).toList();
    final cursos = _filterAndSort(published, 'curso');
    final dicas = _filterAndSort(published, 'dica');
    final syncing = _cache.showInitialLoading;

    // Gestão (dono / editor de conteúdo): barra de seções no topo.
    final gestao = _podeGerenciar;
    if (gestao && _secao != _SecaoCursos.assistir) {
      return ColoredBox(
        color: CourseYt.background(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _barraSecoes(),
            Expanded(
              child: _secao == _SecaoCursos.gerenciar
                  ? CursosGerenciamentoAba(
                      somenteVideos: !CursosGestaoAcesso.ehDono(),
                    )
                  : CursosAcessosPainel(master: CursosGestaoAcesso.ehDono()),
            ),
          ],
        ),
      );
    }

    // Carga falhou/passou do prazo e não há nada em cache: erro visível com
    // «Tentar novamente» (antes a tela ficava vazia/girando).
    if (!syncing && allDocs.isEmpty && _cache.lastError != null) {
      return ColoredBox(
        color: CourseYt.background(context),
        child: gestao
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _barraSecoes(),
                  Expanded(child: _errorView(cfg, _cache.lastError)),
                ],
              )
            : _errorView(cfg, _cache.lastError),
      );
    }

    // Lista PLANA e preguiçosa (29/11/2026): cada card é um filho direto da
    // ListView — só os visíveis são montados/pintados (antes a vitrine e o
    // feed eram uma Column única com todos os cards dentro).
    List<Widget> montarItens(double largura) => <Widget>[
      if (gestao) _barraSecoes(),
      _buildHero(cfg, syncing && !_cache.hasCachedData),
      if (cfg.showTipsSection) ...[
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: _YouTubeTabSelector(
            index: _tabIndex,
            cursosCount: cursos.length,
            dicasCount: dicas.length,
            onChanged: (i) => setState(() {
              _tabIndex = i;
              _limite = _kPagina;
              if (i == 1 && _activeDica == null && dicas.isNotEmpty) {
                final d = dicas.first;
                _activeDica = {...d.data, 'id': d.id};
              }
              if (i == 0 && _activeCurso == null && cursos.isNotEmpty) {
                final d = cursos.first;
                _activeCurso = {...d.data, 'id': d.id};
              }
            }),
          ),
        ),
        const SizedBox(height: 14),
        if (_tabIndex == 0 && !_feedMode)
          ..._cursosShowcaseItems(
            cfg: cfg,
            docs: cursos,
            syncing: syncing,
            largura: largura,
          )
        else if (_tabIndex == 0)
          ..._sectionItems(
            cfg: cfg,
            docs: cursos,
            syncing: syncing,
            accent: CourseYt.red,
            label: tr('Cursos'),
          )
        else
          ..._sectionItems(
            cfg: cfg,
            docs: dicas,
            syncing: syncing,
            accent: CourseYt.red,
            label: tr('Dicas'),
          ),
      ] else if (!_feedMode) ...[
        const SizedBox(height: 12),
        ..._cursosShowcaseItems(
            cfg: cfg,
            docs: cursos,
            syncing: syncing,
            largura: largura,
          ),
      ] else ...[
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              Expanded(child: _sectionTitle(cfg.sectionTitle)),
              _viewToggle(),
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (cursos.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: _emptyState(cfg, syncing, AppColors.primary),
          )
        else ...[
          for (final doc in cursos.take(_limite))
            Padding(
              key: ValueKey('curso-solo-${doc.id}'),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: CourseYoutubeFeedCard(
                data: {...doc.data, 'id': doc.id},
                uid: widget.uid,
                isActive:
                    (_activeCurso?['id'] ?? cursos.first.id) == doc.id,
                onActivate: () => _selectModuleContent(
                  {...doc.data, 'id': doc.id},
                  isDica: false,
                ),
                accent: CourseYt.red,
                accent2: CourseYt.redDark,
              ),
            ),
          if (cursos.length > _limite) _carregarMais(cursos.length - _limite),
        ],
      ],
    ];

    return RefreshIndicator(
      onRefresh: () => _cache.ensureLoaded(forceServer: true),
      color: CourseYt.red,
      child: ColoredBox(
        // Claro: fundo cinza bem claro (estilo YouTube); escuro: #0F0F0F.
        color: CourseYt.background(context),
        child: LayoutBuilder(
          builder: (context, box) => ListView(
            controller: widget.shellScrollController,
            physics: const AlwaysScrollableScrollPhysics(
              parent: BouncingScrollPhysics(),
            ),
            padding: const EdgeInsets.fromLTRB(0, 0, 0, 28),
            children: montarItens(box.maxWidth),
          ),
        ),
      ),
    );
  }

  /// «Assistir · Gerenciar · Acessos» — só para quem gere os cursos.
  Widget _barraSecoes() {
    Widget pill(_SecaoCursos s, String rotulo, IconData icone, Color cor) {
      final sel = _secao == s;
      return Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: Material(
            color: sel ? cor : CourseYt.card(context),
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => setState(() => _secao = s),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: sel ? cor : cor.withValues(alpha: 0.35),
                  ),
                  gradient: sel
                      ? LinearGradient(colors: [
                          Color.lerp(cor, Colors.black, 0.2)!,
                          cor,
                        ])
                      : null,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icone, size: 18, color: sel ? Colors.white : cor),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        trc(rotulo),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                          color: sel ? Colors.white : CourseYt.text(context),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(9, 10, 9, 2),
      child: Row(
        children: [
          pill(_SecaoCursos.assistir, 'Assistir', Icons.play_circle_rounded,
              const Color(0xFFDC2626)),
          pill(_SecaoCursos.gerenciar, 'Gerenciar',
              Icons.video_settings_rounded, const Color(0xFF2563EB)),
          pill(_SecaoCursos.acessos, 'Acessos', Icons.insights_rounded,
              const Color(0xFF7C3AED)),
        ],
      ),
    );
  }

  Widget _carregarMais(int restantes) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: Center(
        child: OutlinedButton.icon(
          onPressed: () => setState(() => _limite += _kPagina),
          icon: const Icon(Icons.expand_more_rounded),
          label: Text(
            tr('Carregar mais ({0})', [restantes]),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          style: OutlinedButton.styleFrom(
            foregroundColor: CourseYt.red,
            side: BorderSide(color: CourseYt.red.withValues(alpha: 0.5)),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(999),
            ),
          ),
        ),
      ),
    );
  }

  Widget _errorView(WisdomCoursesModuleConfig cfg, Object? error) {
    return ListView(
      controller: widget.shellScrollController,
      padding: const EdgeInsets.all(20),
      children: [
        _buildHero(cfg, false),
        const SizedBox(height: 24),
        Icon(Icons.cloud_off_rounded,
            size: 48, color: CourseYt.textMuted(context)),
        const SizedBox(height: 12),
        Text(
          tr('Não foi possível carregar os vídeos.'),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 16,
            color: CourseYt.text(context),
          ),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _retryLoad,
          icon: const Icon(Icons.refresh_rounded),
          label: Text(tr('Tentar novamente')),
          style: FilledButton.styleFrom(
            backgroundColor: CourseYt.red,
          ),
        ),
      ],
    );
  }

  Widget _buildHero(WisdomCoursesModuleConfig cfg, bool syncing) {
    // Topo azul e dourado (padrão CT, 29/11/2026).
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: const LinearGradient(
          colors: [Color(0xFF061428), Color(0xFF0B1F4B), Color(0xFF1E5BD6)],
        ),
        border: Border.all(color: CourseYt.gold.withValues(alpha: 0.6)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0B1F4B).withValues(alpha: 0.25),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: CourseYt.gold.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.play_circle_fill_rounded,
                    color: CourseYt.gold, size: 26),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  trc(cfg.heroTitle),
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                    height: 1.25,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            trc(cfg.heroMessage),
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.85),
              height: 1.35,
              fontWeight: FontWeight.w500,
              fontSize: 13,
            ),
          ),
          if (syncing) ...[
            const SizedBox(height: 10),
            LinearProgressIndicator(
              minHeight: 2,
              color: CourseYt.gold,
              backgroundColor: Colors.white24,
            ),
          ],
        ],
      ),
    );
  }

  Widget _sectionTitle(String title) {
    return Row(
      children: [
        Container(
          width: 3,
          height: 18,
          decoration: BoxDecoration(
            color: CourseYt.red,
            borderRadius: BorderRadius.circular(4),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          trc(title),
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: CourseYt.text(context),
          ),
        ),
      ],
    );
  }

  /// Feed (cursos/dicas) como itens PLANOS da ListView, paginados.
  List<Widget> _sectionItems({
    required WisdomCoursesModuleConfig cfg,
    required List<CourseVideoDoc> docs,
    required bool syncing,
    required Color accent,
    required String label,
  }) {
    final isDicas = label == 'Dicas';
    if (docs.isEmpty) {
      return [
        _emptyState(
          cfg,
          syncing,
          accent,
          emptyHint: isDicas
              ? 'Nenhuma dica publicada no momento. Volte em breve!'
              : null,
        ),
      ];
    }
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        child: Row(
          children: [
            Expanded(
              child: _sectionTitle(
                isDicas ? 'Todas as dicas' : 'Todos os cursos',
              ),
            ),
            if (!isDicas) _viewToggle(),
          ],
        ),
      ),
      for (final doc in docs.take(_limite))
        Padding(
          key: ValueKey('${isDicas ? 'dica' : 'curso'}-${doc.id}'),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: CourseYoutubeFeedCard(
            data: {...doc.data, 'id': doc.id},
            uid: widget.uid,
            isActive: isDicas
                ? (_activeDica?['id'] ?? docs.first.id) == doc.id
                : (_activeCurso?['id'] ?? docs.first.id) == doc.id,
            onActivate: () => _selectModuleContent(
              {...doc.data, 'id': doc.id},
              isDica: isDicas,
            ),
            accent: CourseYt.red,
            accent2: CourseYt.redDark,
          ),
        ),
      if (docs.length > _limite) _carregarMais(docs.length - _limite),
    ];
  }

  // ── Vitrine de cursos ────────────────────────────────────────────────

  Widget _viewToggle() {
    return Tooltip(
      message: trc(_feedMode ? tr('Ver vitrine de cursos') : tr('Ver como feed (player na lista)')),
      child: IconButton(
        onPressed: () => setState(() => _feedMode = !_feedMode),
        icon: Icon(
          _feedMode ? Icons.grid_view_rounded : Icons.view_agenda_rounded,
          color: CourseYt.textSecondary(context),
        ),
      ),
    );
  }

  static String _fold(String s) {
    const from = 'áàâãäéèêëíìîïóòôõöúùûüçñ';
    const to = 'aaaaaeeeeiiiiooooouuuucn';
    final low = s.toLowerCase();
    final b = StringBuffer();
    for (final ch in low.split('')) {
      final i = from.indexOf(ch);
      b.write(i >= 0 ? to[i] : ch);
    }
    return b.toString();
  }

  bool _matchesQuery(Map<String, dynamic> data) {
    final q = _fold(_query.trim());
    if (q.isEmpty) return true;
    final hay = _fold(
      '${data['title'] ?? ''} ${data['description'] ?? ''} ${data['bodyText'] ?? ''}',
    );
    return q.split(RegExp(r'\s+')).every(hay.contains);
  }

  bool _matchesFilter(CourseShowcaseInfo i) {
    switch (_filter) {
      case _CourseFilter.todos:
        return true;
      case _CourseFilter.andamento:
        return i.inProgress;
      case _CourseFilter.concluidos:
        return i.completed;
      case _CourseFilter.novos:
        return i.isNew;
      case _CourseFilter.curtidos:
        return i.liked;
    }
  }

  void _openCourse(CourseShowcaseInfo info, {bool resume = false}) {
    openCourseDetail(
      context,
      data: {...info.data},
      uid: widget.uid,
      continueWhereStopped: resume,
    );
  }

  List<Widget> _cursosShowcaseItems({
    required WisdomCoursesModuleConfig cfg,
    required List<CourseVideoDoc> docs,
    required bool syncing,
    required double largura,
  }) {
    final progress = CourseProgressService.instance;
    final infos = [
      for (final d in docs)
        CourseShowcaseInfo({...d.data, 'id': d.id}, progress.of(d.id)),
    ];
    final counts = {
      _CourseFilter.todos: infos.length,
      _CourseFilter.andamento: infos.where((i) => i.inProgress).length,
      _CourseFilter.concluidos: infos.where((i) => i.completed).length,
      _CourseFilter.novos: infos.where((i) => i.isNew).length,
      _CourseFilter.curtidos: infos.where((i) => i.liked).length,
    };
    final visible = infos
        .where((i) => _matchesQuery(i.data) && _matchesFilter(i))
        .toList();
    final continuing = infos.where((i) => i.inProgress).toList()
      ..sort((a, b) => b.lastOpenedMs.compareTo(a.lastOpenedMs));
    final showContinue = continuing.isNotEmpty &&
        _query.trim().isEmpty &&
        _filter == _CourseFilter.todos;

    return [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  // Debounce: filtra 250 ms depois da última tecla (antes
                  // reconstruía a vitrine inteira a cada letra).
                  onChanged: (v) {
                    _searchDebounce?.cancel();
                    _searchDebounce = Timer(
                      const Duration(milliseconds: 250),
                      () {
                        if (mounted && _query != v) {
                          setState(() {
                            _query = v;
                            _limite = _kPagina;
                          });
                        }
                      },
                    );
                  },
                  style: TextStyle(color: CourseYt.text(context)),
                  cursorColor: CourseYt.red,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    isDense: true,
                    filled: true,
                    fillColor: CourseYt.card(context),
                    hintText: tr('Buscar curso…'),
                    hintStyle:
                        TextStyle(color: CourseYt.textMuted(context)),
                    prefixIcon: Icon(Icons.search_rounded,
                        color: CourseYt.textSecondary(context)),
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                            icon: Icon(Icons.close_rounded,
                                color: CourseYt.textSecondary(context)),
                            onPressed: () => setState(() {
                              _searchDebounce?.cancel();
                              _query = '';
                              _searchCtrl.clear();
                            }),
                          ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(999),
                      borderSide:
                          BorderSide(color: CourseYt.border(context)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(999),
                      borderSide: BorderSide(
                        color: CourseYt.isDark(context)
                            ? CourseYt.border(context)
                            : const Color(0xFFD3D3D3),
                      ),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(999),
                      borderSide:
                          const BorderSide(color: CourseYt.red, width: 1.4),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              _viewToggle(),
            ],
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 36,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            children: [
              for (final f in _CourseFilter.values)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: _FilterPill(
                    label: _filterLabel(f),
                    icon: _filterIcon(f),
                    count: counts[f] ?? 0,
                    selected: _filter == f,
                    onTap: () => setState(() {
                      _filter = f;
                      _limite = _kPagina;
                    }),
                  ),
                ),
            ],
          ),
        ),
        if (showContinue) ...[
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: _sectionTitle('Continuar assistindo'),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 205,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              itemCount: continuing.length,
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (_, i) => CourseContinueCard(
                info: continuing[i],
                onTap: () => _openCourse(continuing[i], resume: true),
              ),
            ),
          ),
        ],
        const SizedBox(height: 14),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: _sectionTitle(
            _filter == _CourseFilter.todos && _query.trim().isEmpty
                ? cfg.sectionTitle
                : '${visible.length} ${visible.length == 1 ? 'curso' : 'cursos'}',
          ),
        ),
        const SizedBox(height: 10),
        if (docs.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: _emptyState(cfg, syncing, AppColors.primary),
          )
        else if (visible.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: _emptyState(
              cfg,
              false,
              AppColors.primary,
              emptyHint: _query.trim().isNotEmpty
                  ? 'Nenhum curso encontrado para «${_query.trim()}».'
                  : 'Nenhum curso neste filtro.',
            ),
          )
        else ...[
          ..._linhasDaGrade(visible.take(_limite).toList(), largura - 24),
          if (visible.length > _limite) _carregarMais(visible.length - _limite),
        ],
    ];
  }

  /// Grade da vitrine em LINHAS independentes (cada uma é um item da
  /// ListView: monta/pinta só as visíveis; RepaintBoundary por linha).
  List<Widget> _linhasDaGrade(List<CourseShowcaseInfo> lista, double w) {
    final cols = w >= 1150 ? 4 : (w >= 820 ? 3 : (w >= 480 ? 2 : 1));
    final rows = <Widget>[];
    for (var r = 0; r < lista.length; r += cols) {
      final slice = lista.skip(r).take(cols).toList();
      rows.add(RepaintBoundary(
        key: ValueKey('vitrine-linha-${slice.first.id}'),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var k = 0; k < cols; k++) ...[
                if (k > 0) const SizedBox(width: 12),
                Expanded(
                  child: k < slice.length
                      ? CourseShowcaseCard(
                          key: ValueKey('vitrine-${slice[k].id}'),
                          info: slice[k],
                          onTap: () => _openCourse(slice[k]),
                          onEditar: _podeGerenciar
                              ? () => _editarCurso(slice[k], 0)
                              : null,
                          onCapa: _podeGerenciar
                              ? () => _editarCurso(slice[k], 2)
                              : null,
                          onExcluir: _podeGerenciar
                              ? () => _excluirCurso(slice[k])
                              : null,
                        )
                      : const SizedBox.shrink(),
                ),
              ],
            ],
          ),
        ),
      ));
    }
    return rows;
  }

  /// Excluir direto do cartão (gestores), com confirmação.
  Future<void> _excluirCurso(CourseShowcaseInfo info) async {
    final titulo = (info.data['title'] ?? '').toString().trim();
    final ok = await confirmarExclusaoPadrao(context,
        titulo: tr('Excluir curso?'),
        mensagem: tr('«{0}» sai do app para todos os usuários, com os vídeos e a capa. Não dá para desfazer.', [titulo]));
    if (!ok || !mounted) return;
    try {
      await CourseMediaStorageCleanup.deleteForCourseDoc(info.id, data: info.data);
      await AdminCourseFirestoreBridge.deleteCourseVideos([info.id]);
      await _cache.ensureLoaded(forceServer: true);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(tr('Curso excluído.'))));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(cursoMensagemAmigavel(e))));
      }
    }
  }

  /// Editar / trocar capa direto do cartão (passo 0 = dados, 2 = capa).
  Future<void> _editarCurso(CourseShowcaseInfo info, int passo) async {
    final r = await Navigator.of(context).push<CursoEditorResultado>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => CursoVideoEditorPage(
            existente: CourseVideoDoc(id: info.id, data: info.data),
            passoInicial: passo),
      ),
    );
    if (r != null && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(trv(r.mensagem))));
      unawaited(_cache.ensureLoaded(forceServer: true).catchError((_) {}));
    }
  }

    String _filterLabel(_CourseFilter f) {
    switch (f) {
      case _CourseFilter.todos:
        return 'Todos';
      case _CourseFilter.andamento:
        return 'Em andamento';
      case _CourseFilter.concluidos:
        return 'Concluídos';
      case _CourseFilter.novos:
        return 'Novos';
      case _CourseFilter.curtidos:
        return 'Curtidos';
    }
  }

  IconData _filterIcon(_CourseFilter f) {
    switch (f) {
      case _CourseFilter.todos:
        return Icons.apps_rounded;
      case _CourseFilter.andamento:
        return Icons.play_circle_outline_rounded;
      case _CourseFilter.concluidos:
        return Icons.verified_rounded;
      case _CourseFilter.novos:
        return Icons.fiber_new_rounded;
      case _CourseFilter.curtidos:
        return Icons.thumb_up_alt_rounded;
    }
  }

  Future<void> _openContent(
    BuildContext context,
    Map<String, dynamic> data, {
    List<Map<String, dynamic>> related = const [],
    required bool isDica,
  }) async {
    if (courseShowModulePanel(data)) {
      _selectModuleContent(data, isDica: isDica);
      return;
    }
    final type = (data['type'] ?? 'curso').toString();
    final link = _externalLink(data);
    if (link != null && CourseContentLinkHelper.isValidHttpUrl(link)) {
      final uri = Uri.parse(link.startsWith('http') ? link : 'https://$link');
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
      return;
    }
    if (type == 'dica') {
      _selectModuleContent(data, isDica: true);
    }
  }

  Widget _buildDicasGrid({
    required WisdomCoursesModuleConfig cfg,
    required List<CourseVideoDoc> docs,
    required List<CourseVideoDoc> allDocs,
    required bool syncing,
    required Color accent,
    required Color accent2,
    bool showEmptyWhenNoFeatured = true,
  }) {
    if (docs.isEmpty && showEmptyWhenNoFeatured) {
      return _emptyState(cfg, syncing, accent);
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final crossAxisCount = constraints.maxWidth >= 720 ? 3 : 2;
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: crossAxisCount,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 0.72,
          ),
          itemCount: docs.length,
          itemBuilder: (context, i) {
            final data = docs[i].data;
            final related =
                allDocs.map((d) => {...d.data, 'id': d.id}).toList();
            return _DicaGridCard(
              data: {...data, 'id': docs[i].id},
              index: i,
              videoId: _videoId(data),
              thumbUrl: _thumbUrl(data),
              accent: accent,
              accent2: accent2,
              selected: (_activeDica?['id'] ??
                      (allDocs.isNotEmpty ? allDocs.first.id : '')) ==
                  docs[i].id,
              onTap: () => _openContent(
                context,
                {...data, 'id': docs[i].id},
                related: related,
                isDica: true,
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildListBody({
    required WisdomCoursesModuleConfig cfg,
    required List<CourseVideoDoc> docs,
    required List<CourseVideoDoc> allDocs,
    required bool syncing,
    required Color accent,
    required Color accent2,
    bool showEmptyWhenNoFeatured = true,
  }) {
    if (docs.isEmpty && showEmptyWhenNoFeatured) {
      return _emptyState(cfg, syncing, accent);
    }
    return Column(
      children: [
        for (var i = 0; i < docs.length; i++)
          _ModernVideoCard(
            data: {...docs[i].data, 'id': docs[i].id},
            index: i,
            videoId: _videoId(docs[i].data),
            thumbUrl: _thumbUrl(docs[i].data),
            accent: accent,
            accent2: accent2,
            selected: (_activeCurso?['id'] ??
                    (allDocs.isNotEmpty ? allDocs.first.id : '')) ==
                docs[i].id,
            onTap: () => _openContent(
              context,
              {...docs[i].data, 'id': docs[i].id},
              related: allDocs.map((d) => {...d.data, 'id': d.id}).toList(),
              isDica: false,
            ),
          ),
      ],
    );
  }

  Widget _emptyState(
    WisdomCoursesModuleConfig cfg,
    bool syncing,
    Color accent, {
    String? emptyHint,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
      decoration: CourseYt.cardDecoration(context, radius: 16),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: CourseYt.red.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.ondemand_video_rounded,
                size: 36, color: CourseYt.red),
          ),
          const SizedBox(height: 14),
          Text(
            trc(syncing ? 'A carregar conteúdo…' : (emptyHint ?? cfg.emptyMessage)),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: CourseYt.textSecondary(context),
              height: 1.45,
              fontWeight: FontWeight.w600,
              fontSize: 14,
            ),
          ),
        ],
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.icon,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const accent = CourseYt.red;
    return Material(
      color: selected ? accent : CourseYt.surfaceAlt(context),
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon,
                  size: 15,
                  color: selected
                      ? Colors.white
                      : CourseYt.textSecondary(context)),
              const SizedBox(width: 5),
              Text(
                trc(count > 0 ? '$label · $count' : label),
                style: TextStyle(
                  color: selected ? Colors.white : CourseYt.text(context),
                  fontWeight: FontWeight.w800,
                  fontSize: 12.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _YouTubeTabSelector extends StatelessWidget {
  const _YouTubeTabSelector({
    required this.index,
    required this.cursosCount,
    required this.dicasCount,
    required this.onChanged,
  });

  final int index;
  final int cursosCount;
  final int dicasCount;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: CourseYt.card(context),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: CourseYt.border(context)),
        boxShadow: CourseYt.cardShadow(context),
      ),
      child: Row(
        children: [
          Expanded(
            child: _YTPill(
              label: tr('Cursos'),
              icon: Icons.school_rounded,
              count: cursosCount,
              selected: index == 0,
              accent: CourseYt.red,
              onTap: () => onChanged(0),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: _YTPill(
              label: tr('Dicas'),
              icon: Icons.lightbulb_rounded,
              count: dicasCount,
              selected: index == 1,
              accent: CourseYt.red,
              onTap: () => onChanged(1),
            ),
          ),
        ],
      ),
    );
  }
}

class _YTPill extends StatelessWidget {
  const _YTPill({
    required this.label,
    required this.icon,
    required this.count,
    required this.selected,
    required this.onTap,
    this.accent = CourseYt.red,
  });

  final String label;
  final IconData icon;
  final int count;
  final bool selected;
  final VoidCallback onTap;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            // Ativa: degradê azul com borda dourada (padrão CT, 29/11/2026).
            gradient: selected
                ? const LinearGradient(colors: [CourseYt.redDark, CourseYt.red])
                : null,
            border: selected
                ? Border.all(color: CourseYt.gold.withValues(alpha: 0.8))
                : null,
            color: selected ? null : Colors.transparent,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 18,
                color: selected
                    ? Colors.white
                    : CourseYt.textSecondary(context),
              ),
              const SizedBox(width: 6),
              Text(
                trc(label),
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                  color: selected ? Colors.white : CourseYt.text(context),
                ),
              ),
              if (count > 0) ...[
                const SizedBox(width: 6),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    color: selected
                        ? Colors.white.withValues(alpha: 0.25)
                        : CourseYt.surfaceAlt(context),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    trc('$count'),
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: selected
                          ? Colors.white
                          : CourseYt.textSecondary(context),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _FeaturedVideoHighlight extends StatelessWidget {
  const _FeaturedVideoHighlight({
    required this.data,
    required this.videoId,
    required this.thumbUrl,
    required this.accent,
    required this.accent2,
    required this.badge,
    required this.onTap,
  });

  final Map<String, dynamic> data;
  final String? videoId;
  final String? thumbUrl;
  final Color accent;
  final Color accent2;
  final String badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final title = (data['title'] ?? 'Vídeo').toString();
    final description = (data['description'] ?? '').toString();
    final body = (data['bodyText'] ?? '').toString();
    final preview = body.isNotEmpty ? body : description;
    final thumbFit = _courseThumbFit(data);
    final isVideo = CourseThumbResolver.isVideoContent(data);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          decoration: CourseYt.cardDecoration(context, radius: 14),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AspectRatio(
                aspectRatio: 16 / 9,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    CourseMediaThumbnail.fromData(
                      data,
                      fit: thumbFit,
                      fallback: _coverPlaceholder(context),
                      showPlayButton: isVideo,
                      playIconSize: 56,
                    ),
                    Positioned(
                      left: 10,
                      top: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: CourseYt.red.withValues(alpha: 0.9),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          trc(badge),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.3,
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      right: 10,
                      bottom: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.8),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          trc(videoId != null ? tr('YouTube') : tr('MP4')),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      trc(title),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: CourseYt.text(context),
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                        height: 1.25,
                      ),
                    ),
                    if (preview.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        trc(preview),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: CourseYt.textSecondary(context),
                          height: 1.35,
                          fontWeight: FontWeight.w500,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _coverPlaceholder(BuildContext context) {
    return CursoCapaAutomatica(titulo: (data['title'] ?? '').toString());
  }
}

class _ModernVideoCard extends StatelessWidget {
  const _ModernVideoCard({
    required this.data,
    required this.index,
    required this.videoId,
    required this.thumbUrl,
    required this.accent,
    required this.accent2,
    required this.onTap,
    this.selected = false,
  });

  final Map<String, dynamic> data;
  final int index;
  final String? videoId;
  final String? thumbUrl;
  final Color accent;
  final Color accent2;
  final VoidCallback onTap;
  final bool selected;

  String? _localMp4() {
    final u = (data['mp4Url'] ?? '').toString().trim();
    return u.isEmpty ? null : u;
  }

  String _sourceLabel() {
    if (_localMp4() != null) return 'MP4';
    if (videoId != null) return 'YouTube';
    final link = (data['linkUrl'] ?? data['externalUrl'] ?? '').toString();
    if (link.isNotEmpty) return CourseContentLinkHelper.linkLabel(link);
    return 'Conteúdo';
  }

  IconData _overlayIcon() {
    if (_localMp4() != null || videoId != null) {
      return Icons.play_circle_fill_rounded;
    }
    final link = (data['linkUrl'] ?? data['externalUrl'] ?? '').toString();
    if (link.isNotEmpty) return Icons.open_in_new_rounded;
    return Icons.article_rounded;
  }

  @override
  Widget build(BuildContext context) {
    final title = (data['title'] ?? 'Vídeo').toString();
    final description = (data['description'] ?? '').toString();
    final body = (data['bodyText'] ?? '').toString();
    final preview = body.isNotEmpty ? body : description;
    final type = (data['type'] ?? 'curso').toString();
    final hasThumb = CourseThumbResolver.hasVisualThumb(data);
    final isVideo = CourseThumbResolver.isVideoContent(data);
    final thumbFit = _courseThumbFit(data);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: SizedBox(
                    width: 160,
                    height: 90,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (hasThumb)
                          CourseMediaThumbnail.fromData(
                            data,
                            fit: thumbFit,
                            fallback: _coverFallback(context),
                            showPlayButton: isVideo,
                            playIconSize: 36,
                          )
                        else if (isVideo)
                          CourseMediaThumbnail.fromData(
                            data,
                            fit: BoxFit.cover,
                            fallback: _coverFallback(context),
                            showPlayButton: true,
                            playIconSize: 36,
                          )
                        else
                          _coverFallback(context),
                        if (!hasThumb && !isVideo)
                          Center(
                            child: Icon(
                              _overlayIcon(),
                              color: Colors.white.withValues(alpha: 0.85),
                              size: 36,
                            ),
                          ),
                        Positioned(
                          right: 4,
                          bottom: 4,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 4, vertical: 1),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.8),
                              borderRadius: BorderRadius.circular(3),
                            ),
                            child: Text(
                              trv(_sourceLabel()),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 9,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        trc(title),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: CourseYt.text(context),
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                          height: 1.25,
                        ),
                      ),
                      if (preview.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          trc(preview),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: CourseYt.textSecondary(context),
                            fontSize: 12,
                            height: 1.3,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                      const SizedBox(height: 4),
                      Text(
                        trc(type == 'dica' ? tr('Dica Wisdom') : tr('Wisdom Cursos')),
                        style: TextStyle(
                          color: CourseYt.textMuted(context),
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.more_vert_rounded,
                  color: CourseYt.textMuted(context),
                  size: 20,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _coverFallback(BuildContext context) {
    // Capa automática com a logo do WISDOMAPP (dono, 29/11/2026).
    return CursoCapaAutomatica(
      titulo: (data['title'] ?? '').toString(),
      dica: (data['type'] ?? '').toString() == 'dica',
    );
  }
}

class _DicaGridCard extends StatelessWidget {
  const _DicaGridCard({
    required this.data,
    required this.index,
    required this.videoId,
    required this.thumbUrl,
    required this.accent,
    required this.accent2,
    required this.onTap,
    this.selected = false,
  });

  final Map<String, dynamic> data;
  final int index;
  final String? videoId;
  final String? thumbUrl;
  final Color accent;
  final Color accent2;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final title = (data['title'] ?? 'Dica').toString();
    final body = (data['bodyText'] ?? data['description'] ?? '').toString();
    final thumbFit = _courseThumbFit(data);
    final hasThumb = CourseThumbResolver.hasVisualThumb(data);
    final isVideo = CourseThumbResolver.isVideoContent(data);
    final overlayIcon = videoId != null
        ? Icons.play_circle_fill_rounded
        : ((data['linkUrl'] ?? data['externalUrl'] ?? '').toString().isNotEmpty
            ? Icons.open_in_new_rounded
            : Icons.article_rounded);
    final sourceLabel = videoId != null
        ? 'YouTube'
        : ((data['linkUrl'] ?? data['externalUrl'] ?? '').toString().isNotEmpty
            ? 'Link'
            : 'Texto');

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          decoration: CourseYt.cardDecoration(
            context,
            radius: 12,
            borderColor: selected ? CourseYt.red : null,
            borderWidth: selected ? 1.5 : 1,
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AspectRatio(
                aspectRatio: 16 / 10,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (hasThumb)
                      CourseMediaThumbnail.fromData(
                        data,
                        fit: thumbFit,
                        fallback: _fallback(context),
                        showPlayButton: isVideo,
                        playIconSize: 36,
                      )
                    else
                      _fallback(context),
                    if (!hasThumb)
                      Center(
                        child: Icon(
                          overlayIcon,
                          color: Colors.white.withValues(alpha: 0.85),
                          size: 36,
                        ),
                      ),
                    Positioned(
                      right: 4,
                      bottom: 4,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 4, vertical: 1),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.8),
                          borderRadius: BorderRadius.circular(3),
                        ),
                        child: Text(
                          trc(sourceLabel),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 9,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        trc(title),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: CourseYt.text(context),
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          height: 1.2,
                        ),
                      ),
                      if (body.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Expanded(
                          child: Text(
                            trc(body),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              height: 1.3,
                              color: CourseYt.textSecondary(context),
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _fallback(BuildContext context) {
    return CursoCapaAutomatica(titulo: (data['title'] ?? '').toString(), dica: true);
  }
}
