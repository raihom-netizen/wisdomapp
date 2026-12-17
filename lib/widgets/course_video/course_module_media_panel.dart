import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/course_progress_service.dart';
import '../../utils/course_lessons.dart';
import '../../utils/course_media_url_resolver.dart';
import '../../utils/course_thumb_resolver.dart';
import '../../utils/youtube_url_helper.dart';
import '../course/course_yt_palette.dart';
import '../course/descricao_rica.dart';
import '../course_media_preview.dart';
import 'course_video_player_shell.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';
import 'package:controle_total_premium/l10n/traducao_conteudo.dart';

/// Conteúdo de curso/dica **dentro do módulo** — vídeo inline, fotos, detalhes modernos.
class CourseModuleMediaPanel extends StatefulWidget {
  const CourseModuleMediaPanel({
    super.key,
    required this.data,
    required this.accent,
    required this.accent2,
    required this.badge,
    this.onSelectRelated,
    this.related = const [],
    this.uid,
  });

  final Map<String, dynamic> data;
  final Color accent;
  final Color accent2;
  final String badge;
  final void Function(Map<String, dynamic> item)? onSelectRelated;
  final List<Map<String, dynamic>> related;
  final String? uid;

  static String? youtubeIdFrom(Map<String, dynamic> data) {
    return YoutubeUrlHelper.videoIdFromData(data);
  }

  static String? mp4From(Map<String, dynamic> data) {
    final u = (data['mp4Url'] ?? '').toString().trim();
    return u.isEmpty ? null : u;
  }

  static bool hasInlineVideo(Map<String, dynamic> data) {
    if (!CourseThumbResolver.isVideoContent(data)) return false;
    return mp4From(data) != null ||
        youtubeIdFrom(data) != null ||
        CourseMediaUrlResolver.collectVideoEntries(data).isNotEmpty;
  }

  static bool hasInlineDicaContent(Map<String, dynamic> data) {
    final type = (data['type'] ?? 'curso').toString().trim().toLowerCase();
    if (type != 'dica') return false;
    final body =
        (data['bodyText'] ?? data['description'] ?? '').toString().trim();
    return CourseMediaUrlResolver.hasResolvableImage(data) || body.isNotEmpty;
  }

  @override
  State<CourseModuleMediaPanel> createState() => _CourseModuleMediaPanelState();
}

class _CourseModuleMediaPanelState extends State<CourseModuleMediaPanel>
    with AutomaticKeepAliveClientMixin {
  String? _resolvedMp4;
  String? _resolvedStoragePath;
  var _mp4Loading = false;
  // A descrição completa já abre visível, como solicitado para o catálogo.
  var _descExpanded = true;
  String? _panelDocId;
  CourseProgress _progress = const CourseProgress();
  StreamSubscription<String>? _progressSub;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _panelDocId = widget.data['id']?.toString();
    final uid = widget.uid;
    if (uid != null && uid.isNotEmpty) {
      unawaited(CourseProgressService.instance.bindUser(uid));
    }
    _progress = CourseProgressService.instance.of(_panelDocId ?? '');
    _progressSub = CourseProgressService.instance.changes.listen((id) {
      if (id == _panelDocId && mounted) {
        setState(() => _progress = CourseProgressService.instance.of(id));
      }
    });
    _loadMp4();
  }

  @override
  void dispose() {
    _progressSub?.cancel();
    final id = _panelDocId;
    if (id != null) unawaited(CourseProgressService.instance.flush(id));
    super.dispose();
  }

  /// Aula tocada aqui (mesma chave da tela do curso — progresso único).
  String? get _lessonKey => CourseLessons.lessonKeyFor(
        widget.data,
        mp4Url: _resolvedMp4,
        storagePath: _resolvedStoragePath,
      );

  /// Retoma de onde parou (mesma regra da tela do curso).
  double get _resumeAt {
    final key = _lessonKey;
    if (key == null) return 0;
    final lp = _progress.lesson(key);
    return lp.canResume ? lp.positionSeconds : 0;
  }

  void _onProgress(double position, double duration) {
    final id = _panelDocId;
    final key = _lessonKey;
    if (id == null || id.isEmpty || key == null) return;
    unawaited(CourseProgressService.instance.recordLessonProgress(
      id,
      key,
      positionSeconds: position,
      durationSeconds: duration,
      title: _title,
      type: _isDica ? 'dica' : 'curso',
    ));
  }

  @override
  void didUpdateWidget(covariant CourseModuleMediaPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final newId = widget.data['id']?.toString();
    if (newId != _panelDocId) {
      final oldId = _panelDocId;
      if (oldId != null) unawaited(CourseProgressService.instance.flush(oldId));
      _resolvedStoragePath = null;
      _panelDocId = newId;
      _descExpanded = true;
      _progress = CourseProgressService.instance.of(newId ?? '');
      _resolvedMp4 = CourseModuleMediaPanel.mp4From(widget.data);
      _loadMp4();
    }
  }

  Future<void> _loadMp4() async {
    final direct = CourseModuleMediaPanel.mp4From(widget.data);
    if (direct != null) {
      if (_resolvedMp4 != direct) {
        setState(() => _resolvedMp4 = direct);
      }
      return;
    }
    if (CourseMediaUrlResolver.collectVideoEntries(widget.data).isEmpty) return;
    if (!_mp4Loading) setState(() => _mp4Loading = true);
    try {
      final entries =
          await CourseMediaUrlResolver.resolveVideoEntries(widget.data);
      if (!mounted) return;
      setState(() {
        _resolvedMp4 = entries.isNotEmpty ? entries.first.url : null;
        _resolvedStoragePath =
            entries.isNotEmpty ? entries.first.storagePath : null;
        _mp4Loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _mp4Loading = false);
    }
  }

  String get _title => (widget.data['title'] ?? 'Conteúdo').toString();

  String get _description {
    final body = (widget.data['bodyText'] ?? '').toString().trim();
    if (body.isNotEmpty) return body;
    return (widget.data['description'] ?? '').toString().trim();
  }

  String? get _youtubeId => CourseModuleMediaPanel.youtubeIdFrom(widget.data);

  bool get _isDica =>
      (widget.data['type'] ?? 'curso').toString().trim().toLowerCase() ==
      'dica';

  bool get _showVideo =>
      CourseModuleMediaPanel.hasInlineVideo(widget.data) &&
      (_youtubeId != null || _resolvedMp4 != null || _mp4Loading);

  bool get _showGallery =>
      CourseMediaUrlResolver.hasResolvableImage(widget.data);

  Future<void> _openFullscreen() async {
    await showDialog<void>(
      context: context,
      barrierColor: Colors.black87,
      builder: (ctx) => Dialog.fullscreen(
        backgroundColor: Colors.black,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Center(
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: CourseVideoPlayerShell(
                  embedKey:
                      ValueKey('fs-${_youtubeId ?? ''}|${_resolvedMp4 ?? ''}'),
                  posterData: widget.data,
                  youtubeVideoId: _youtubeId,
                  mp4Url: _resolvedMp4,
                  courseId: widget.data['id']?.toString(),
                  startAtSeconds: _resumeAt,
                  onProgress: _onProgress,
                  autoplay: true,
                  accent: widget.accent,
                  accent2: widget.accent2,
                ),
              ),
            ),
            Positioned(
              top: MediaQuery.paddingOf(ctx).top + 8,
              right: 12,
              child: IconButton.filled(
                style: IconButton.styleFrom(backgroundColor: Colors.white24),
                onPressed: () => Navigator.pop(ctx),
                icon: const Icon(Icons.close_rounded, color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    );
    final id = _panelDocId;
    if (id != null) unawaited(CourseProgressService.instance.flush(id));
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final screenW = MediaQuery.sizeOf(context).width;
    final maxW = screenW > 960 ? 720.0 : screenW;

    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxW),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: LinearGradient(
              colors: [
                widget.accent.withValues(alpha: 0.08),
                widget.accent2.withValues(alpha: 0.04),
                CourseYt.card(context),
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            border: Border.all(color: widget.accent.withValues(alpha: 0.18)),
            boxShadow: [
              BoxShadow(
                color: widget.accent.withValues(alpha: 0.14),
                blurRadius: 22,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _ModernHeader(
                  title: trc(_title),
                  badge: widget.badge,
                  accent: widget.accent,
                  accent2: widget.accent2,
                  isDica: _isDica,
                ),
                if (_showVideo) ...[
                  Stack(
                    children: [
                      AspectRatio(
                        aspectRatio: 16 / 9,
                        child: ColoredBox(
                          color: const Color(0xFF0F0F0F),
                          child: _mp4Loading
                              ? const Center(
                                  child: CircularProgressIndicator(
                                    color: Colors.white54,
                                    strokeWidth: 2.5,
                                  ),
                                )
                              : RepaintBoundary(
                                  child: CourseVideoPlayerShell(
                                    embedKey: ValueKey(
                                      'mod-${widget.data['id']}|${_youtubeId ?? ''}|${_resolvedMp4 ?? ''}',
                                    ),
                                    posterData: widget.data,
                                    youtubeVideoId: _youtubeId,
                                    mp4Url: _resolvedMp4,
                                    courseId: widget.data['id']?.toString(),
                                    startAtSeconds: _resumeAt,
                                    onProgress: _onProgress,
                                    autoplay: false,
                                    accent: widget.accent,
                                    accent2: widget.accent2,
                                  ),
                                ),
                        ),
                      ),
                      Positioned(
                        right: 10,
                        bottom: 10,
                        child: Material(
                          color: Colors.black54,
                          borderRadius: BorderRadius.circular(999),
                          child: InkWell(
                            onTap: _openFullscreen,
                            borderRadius: BorderRadius.circular(999),
                            child: const Padding(
                              padding: EdgeInsets.all(9),
                              child: Icon(
                                Icons.open_in_full_rounded,
                                color: Colors.white,
                                size: 20,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ] else if (_showGallery) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 0),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: CoursePhotoGallery(
                        data: widget.data,
                        height: 260,
                        fit: BoxFit.contain,
                        title: _title,
                        accent: widget.accent,
                      ),
                    ),
                  ),
                ],
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
                  child: Row(
                    children: [
                      Material(
                        color: _progress.liked
                            ? const Color(0xFFFF0000).withValues(alpha: 0.12)
                            : (CourseYt.isDark(context)
                                ? CourseYt.surfaceAlt(context)
                                : Colors.grey.shade100),
                        borderRadius: BorderRadius.circular(999),
                        child: InkWell(
                          onTap: () async {
                            final id = widget.data['id']?.toString() ?? '';
                            await CourseProgressService.instance.toggleLike(
                              id,
                              title: _title,
                              type: _isDica ? 'dica' : 'curso',
                            );
                            if (mounted) {
                              setState(() {
                                _progress =
                                    CourseProgressService.instance.of(id);
                              });
                            }
                          },
                          borderRadius: BorderRadius.circular(999),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  _progress.liked
                                      ? Icons.thumb_up_alt_rounded
                                      : Icons.thumb_up_off_alt_rounded,
                                  size: 18,
                                  color: _progress.liked
                                      ? const Color(0xFFFF0000)
                                      : (CourseYt.isDark(context)
                                          ? CourseYt.textSecondary(context)
                                          : Colors.grey.shade700),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  tr('Gostei'),
                                  style: TextStyle(
                                    color: _progress.liked
                                        ? (CourseYt.isDark(context)
                                            ? CourseYt.progressText(context)
                                            : const Color(0xFFB91C1C))
                                        : (CourseYt.isDark(context)
                                            ? CourseYt.text(context)
                                            : Colors.grey.shade800),
                                    fontWeight: FontWeight.w800,
                                    fontSize: 13,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const Spacer(),
                      if (_showVideo)
                        TextButton.icon(
                          onPressed: _openFullscreen,
                          icon: Icon(Icons.fullscreen_rounded,
                              size: 18, color: widget.accent),
                          label: Text(
                            tr('Ampliar'),
                            style: TextStyle(
                              fontWeight: FontWeight.w900,
                              color: widget.accent,
                            ),
                          ),
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                          ),
                        ),
                    ],
                  ),
                ),
                if (_description.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
                    child: _DescriptionCard(
                      text: trc(_description),
                      expanded: _descExpanded,
                      accent: widget.accent,
                      onToggle: () =>
                          setState(() => _descExpanded = !_descExpanded),
                    ),
                  ),
                if (widget.related.isNotEmpty && widget.onSelectRelated != null)
                  _RelatedStrip(
                    related: widget.related,
                    currentId: widget.data['id']?.toString(),
                    accent: widget.accent,
                    onSelect: widget.onSelectRelated!,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ModernHeader extends StatelessWidget {
  const _ModernHeader({
    required this.title,
    required this.badge,
    required this.accent,
    required this.accent2,
    required this.isDica,
  });

  final String title;
  final String badge;
  final Color accent;
  final Color accent2;
  final bool isDica;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [accent, accent2],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.22),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: Colors.white38),
                ),
                child: Text(
                  trc(badge),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
              const Spacer(),
              Icon(
                isDica ? Icons.lightbulb_rounded : Icons.school_rounded,
                color: Colors.amber.shade200,
                size: 22,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            trc(title),
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w900,
              fontSize: 18,
              height: 1.22,
              letterSpacing: -0.2,
            ),
          ),
        ],
      ),
    );
  }
}

class _DescriptionCard extends StatelessWidget {
  const _DescriptionCard({
    required this.text,
    required this.expanded,
    required this.accent,
    required this.onToggle,
  });

  final String text;
  final bool expanded;
  final Color accent;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onToggle,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: CourseYt.isDark(context)
              ? CourseYt.card(context)
              : CourseYt.surfaceAlt(context),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: CourseYt.border(context)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.auto_awesome_rounded, size: 16, color: accent),
                const SizedBox(width: 6),
                Text(
                  tr('Sobre este conteúdo'),
                  style: TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 13,
                    color: accent,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            DescricaoRicaTexto(
              text,
              maxLines: expanded ? null : 4,
              selecionavel: true,
              style: TextStyle(
                fontSize: 14,
                height: 1.5,
                color: CourseYt.isDark(context)
                    ? Colors.grey.shade300
                    : CourseYt.text(context),
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              trc(expanded ? tr('Ver menos') : tr('Ver mais')),
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 12,
                color: accent,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RelatedStrip extends StatelessWidget {
  const _RelatedStrip({
    required this.related,
    required this.currentId,
    required this.accent,
    required this.onSelect,
  });

  final List<Map<String, dynamic>> related;
  final String? currentId;
  final Color accent;
  final void Function(Map<String, dynamic> item) onSelect;

  @override
  Widget build(BuildContext context) {
    final items =
        related.where((r) => r['id']?.toString() != currentId).take(8).toList();
    if (items.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr('Mais conteúdos'),
            style: TextStyle(
              fontWeight: FontWeight.w900,
              fontSize: 14,
              color: accent,
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 88,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: items.length,
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (context, i) {
                final item = items[i];
                final title = (item['title'] ?? 'Vídeo').toString();
                return Material(
                  color: CourseYt.isDark(context)
                      ? CourseYt.surfaceAlt(context)
                      : Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => onSelect(item),
                    child: SizedBox(
                      width: 140,
                      child: Row(
                        children: [
                          SizedBox(
                            width: 56,
                            height: 56,
                            child: CourseMediaThumbnail.fromData(
                              item,
                              fit: BoxFit.cover,
                              showPlayButton:
                                  CourseThumbResolver.isVideoContent(item),
                            ),
                          ),
                          Expanded(
                            child: Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 6),
                              child: Text(
                                trc(title),
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  height: 1.2,
                                  color: CourseYt.text(context),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Painel inline para curso (vídeo) ou dica (fotos/texto).
bool courseShowModulePanel(Map<String, dynamic> data) =>
    CourseModuleMediaPanel.hasInlineVideo(data) ||
    CourseModuleMediaPanel.hasInlineDicaContent(data);
