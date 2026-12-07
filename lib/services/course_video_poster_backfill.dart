import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;

import '../utils/admin_course_firestore_bridge.dart';
import '../utils/course_media_url_resolver.dart';
import '../utils/course_thumb_resolver.dart';
import 'course_video_poster.dart';
import 'user_profile_startup_cache.dart';

/// Capas automáticas dos vídeos dos Cursos GRAVADAS no curso (dono,
/// 07/12/2026: «as capas automáticas dos vídeos não aparecem nos telefones,
/// só na web»).
///
/// Vídeos enviados antes da prévia (ou cujo quadro não saiu no envio) não
/// têm `videoPosterUrl` / `mp4Urls[i].posterUrl`. A web desenha o quadro na
/// hora (canvas), mas no celular isso depende do FFmpeg baixar o começo do
/// MP4 — e lá a capa não aparecia. Aqui, quando quem PODE editar os Cursos
/// (admin, gestor, master, editor de conteúdo) vê a vitrine, o quadro gerado
/// sobe para o Storage (`poster_*.jpg`) e fica gravado no curso: a partir
/// daí TODOS os aparelhos mostram uma imagem comum, sem gerar nada.
///
/// 💰 Uma vez por curso: depois de gravado, o curso não precisa mais
/// (o [precisa] devolve false). Quem não edita conteúdo nunca chama nada.
abstract final class CourseVideoPosterBackfill {
  CourseVideoPosterBackfill._();

  /// Cursos já tentados nesta sessão do app (sucesso ou falha).
  static final Set<String> _tentados = <String>{};

  /// Um curso por vez (cada um pode ter até 5 vídeos).
  static Future<void> _fila = Future<void>.value();

  /// Quem está logado pode gravar a capa no curso?
  static bool get podeGravar {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (uid.isEmpty) return false;
    final p = UserProfileStartupCache.getSync(uid);
    if (p == null) return false;
    return p.isAdmin || p.isGestor || p.isContentEditor;
  }

  /// O curso tem vídeo MP4 sem quadro gravado? (YouTube já tem capa.)
  static bool precisa(Map<String, dynamic> data) {
    if (CourseThumbResolver.videoIdFromData(data) != null) return false;
    final entries = CourseMediaUrlResolver.collectVideoEntries(data);
    if (entries.isEmpty) return false;
    if ((data['videoPosterUrl'] ?? '').toString().trim().isEmpty) return true;
    return entries.any((e) => (e.posterUrl ?? '').isEmpty);
  }

  /// Agenda a gravação das capas que faltam no curso [docId] (idempotente).
  static void agendar(String docId, Map<String, dynamic> data) {
    final id = docId.trim();
    if (id.isEmpty || _tentados.contains(id)) return;
    if (!precisa(data) || !podeGravar) return;
    _tentados.add(id);
    _fila = _fila.then((_) => _gravar(id)).catchError((Object e) {
      if (kDebugMode) debugPrint('CourseVideoPosterBackfill($id): $e');
    });
  }

  static Future<void> _gravar(String docId) async {
    // Dados FRESCOS do servidor: a lista de aulas é regravada inteira.
    final snap = await FirebaseFirestore.instance
        .collection('course_videos')
        .doc(docId)
        .get(const GetOptions(source: Source.server))
        .timeout(const Duration(seconds: 15));
    final data = snap.data();
    if (data == null || !precisa(data)) return;

    final entries =
        await CourseMediaUrlResolver.resolveVideoEntries(data, docId: docId);
    if (entries.isEmpty) return;

    final patch = <String, dynamic>{};
    final ts = DateTime.now().millisecondsSinceEpoch;
    String? primeiro;

    final lista = data['mp4Urls'];
    if (lista is List && lista.isNotEmpty) {
      final nova = <dynamic>[];
      var mudou = false;
      for (var i = 0; i < lista.length; i++) {
        final item = lista[i];
        final mapa =
            item is Map ? Map<String, dynamic>.from(item) : <String, dynamic>{};
        final temPoster = (mapa['posterUrl'] ?? '').toString().trim().isNotEmpty;
        if (item is Map && !temPoster) {
          final link = await _linkDoItem(mapa);
          final p = link == null
              ? null
              : await _enviarQuadro(docId, i, ts, link);
          if (p != null) {
            mapa['posterUrl'] = p.url;
            mapa['posterStoragePath'] = p.path;
            mudou = true;
          }
        }
        final pu = (mapa['posterUrl'] ?? '').toString().trim();
        if (primeiro == null && pu.isNotEmpty) primeiro = pu;
        nova.add(item is Map ? mapa : item);
      }
      if (mudou) patch['mp4Urls'] = nova;
    }

    if ((data['videoPosterUrl'] ?? '').toString().trim().isEmpty) {
      if (primeiro == null) {
        final p = await _enviarQuadro(docId, 0, ts, entries.first.url);
        primeiro = p?.url;
      }
      if (primeiro != null) patch['videoPosterUrl'] = primeiro;
    }

    if (patch.isEmpty) return;
    await AdminCourseFirestoreBridge.upsertCourseVideo(
      docId: docId,
      data: patch,
    );
    if (kDebugMode) {
      debugPrint('CourseVideoPosterBackfill: capa gravada em $docId');
    }
  }

  /// Link (https) do vídeo de um item de `mp4Urls` — `null` se não der.
  static Future<String?> _linkDoItem(Map<String, dynamic> item) async {
    final u = (item['url'] ?? item['mp4Url'] ?? item['downloadUrl'] ?? '')
        .toString()
        .trim();
    if (CourseMediaUrlResolver.looksLikeHttpUrl(u)) return u;
    final sp = (item['storagePath'] ?? '').toString().trim();
    final path = sp.isNotEmpty
        ? CourseMediaUrlResolver.normalizeStoragePath(sp)
        : (CourseMediaUrlResolver.looksLikeStoragePath(u)
            ? CourseMediaUrlResolver.normalizeStoragePath(u)
            : '');
    if (path.isEmpty) return null;
    try {
      return await FirebaseStorage.instance
          .ref(path)
          .getDownloadURL()
          .timeout(const Duration(seconds: 12));
    } catch (_) {
      return null;
    }
  }

  /// Quadro do vídeo → `wisdomapp/course_videos/{docId}/poster_{i}_{ts}.jpg`.
  static Future<({String url, String path})?> _enviarQuadro(
    String docId,
    int index,
    int ts,
    String videoUrl,
  ) async {
    try {
      final jpeg = await courseVideoFrameBytes(videoUrl)
          .timeout(const Duration(seconds: 90));
      if (jpeg == null || jpeg.isEmpty) return null;
      final path = 'wisdomapp/course_videos/$docId/poster_${index}_$ts.jpg';
      final ref = FirebaseStorage.instance.ref(path);
      await ref
          .putData(
            jpeg,
            SettableMetadata(
              contentType: 'image/jpeg',
              cacheControl: 'public, max-age=31536000, immutable',
            ),
          )
          .timeout(const Duration(seconds: 60));
      final url =
          await ref.getDownloadURL().timeout(const Duration(seconds: 15));
      return (url: url, path: path);
    } catch (e) {
      if (kDebugMode) debugPrint('CourseVideoPosterBackfill.quadro: $e');
      return null;
    }
  }
}
