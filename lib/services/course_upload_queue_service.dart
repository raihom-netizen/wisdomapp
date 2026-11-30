import 'dart:async';
import 'dart:io';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';

import '../core/wisdom_storage_upload.dart';
import '../utils/admin_course_firestore_bridge.dart';
import '../utils/course_media_url_resolver.dart';
import 'course_video_local_tools.dart';
import 'course_video_poster.dart';
import 'course_videos_cache_service.dart';

/// Estado de um envio da fila dos Cursos.
enum CursoEnvioEstado {
  aguardando,
  compactando,
  enviando,
  pausado,
  gravando,
  capa,
  concluido,
  erro,
  cancelado,
}

/// Grava o documento DEPOIS que o vídeo chegou ao Storage (callable
/// `ctAdminUpsertCourseVideo`). Recebe o resultado do envio e a duração.
typedef CursoEnvioGravar = Future<void> Function(
  CourseMediaUploadResult resultado,
  double? duracaoSeg,
);

/// Um vídeo na fila (novo ou troca de vídeo de um curso existente).
class CursoEnvioJob {
  CursoEnvioJob._({
    required this.id,
    required this.docId,
    required this.titulo,
    required this.nomeArquivo,
    required this.mime,
    required this.tamanhoOriginal,
    required this.gravar,
    this.arquivo,
    this.bytes,
    this.compactar = false,
    this.gerarCapaDepois = true,
    this.posterPronto,
    this.duracaoSeg,
    this.troca = false,
  });

  final String id;
  final String docId;
  final String titulo;
  final String nomeArquivo;
  final String mime;
  final int tamanhoOriginal;
  final CursoEnvioGravar gravar;
  final File? arquivo;
  final Uint8List? bytes;
  final bool compactar;
  final bool gerarCapaDepois;
  final bool troca;
  Uint8List? posterPronto;
  double? duracaoSeg;

  CursoEnvioEstado estado = CursoEnvioEstado.aguardando;
  int transferidos = 0;
  int total = 0;
  double velocidadeBps = 0;
  double progressoCompactacao = 0;
  String? mensagem;
  DateTime criadoEm = DateTime.now();

  UploadTask? _task;
  Future<void> Function()? _cancelarCompactacao;
  CourseMediaUploadResult? _resultado;
  File? _arquivoTemp;
  bool _cancelado = false;

  double get progresso =>
      total <= 0 ? 0 : (transferidos / total).clamp(0.0, 1.0);

  /// Tempo restante estimado pela velocidade média recente.
  Duration? get restante {
    if (velocidadeBps <= 1 || total <= 0) return null;
    final faltam = total - transferidos;
    if (faltam <= 0) return Duration.zero;
    return Duration(seconds: (faltam / velocidadeBps).ceil());
  }

  bool get ativo => const {
        CursoEnvioEstado.aguardando,
        CursoEnvioEstado.compactando,
        CursoEnvioEstado.enviando,
        CursoEnvioEstado.pausado,
        CursoEnvioEstado.gravando,
        CursoEnvioEstado.capa,
      }.contains(estado);

  bool get podePausar => estado == CursoEnvioEstado.enviando;
  bool get podeRetomar => estado == CursoEnvioEstado.pausado;
  bool get podeTentarDeNovo => estado == CursoEnvioEstado.erro;

  /// Texto curto do estado para chips e banners.
  String get rotuloEstado {
    switch (estado) {
      case CursoEnvioEstado.aguardando:
        return 'Na fila';
      case CursoEnvioEstado.compactando:
        return 'Compactando ${(progressoCompactacao * 100).round()}%';
      case CursoEnvioEstado.enviando:
        return 'Enviando ${(progresso * 100).round()}%';
      case CursoEnvioEstado.pausado:
        return 'Pausado ${(progresso * 100).round()}%';
      case CursoEnvioEstado.gravando:
        return 'Publicando…';
      case CursoEnvioEstado.capa:
        return 'Gerando capa…';
      case CursoEnvioEstado.concluido:
        return troca ? 'Vídeo trocado' : 'Publicado';
      case CursoEnvioEstado.erro:
        return 'Falhou';
      case CursoEnvioEstado.cancelado:
        return 'Cancelado';
    }
  }
}

/// Fila simples EM MEMÓRIA dos envios de vídeo dos Cursos (29/11/2026).
///
/// - Envio direto ao Storage (`putFile` no celular — lê do disco em partes e
///   é retomável; `putData` na web) com `contentType` e `cacheControl` longo.
/// - Progresso real (bytes, velocidade, tempo restante), pausar/retomar/
///   cancelar. Continua se o usuário sair da tela (singleton).
/// - Só DEPOIS do envio chama a callable para gravar os dados; a capa (quadro
///   do vídeo) é gerada/enviada por último, sem bloquear a publicação.
class CourseUploadQueue extends ChangeNotifier {
  CourseUploadQueue._();
  static final CourseUploadQueue instance = CourseUploadQueue._();

  static const _cacheControl = 'public, max-age=31536000, immutable';

  final List<CursoEnvioJob> _jobs = [];
  final _concluidos = StreamController<CursoEnvioJob>.broadcast();
  bool _rodando = false;
  DateTime _ultimoAviso = DateTime.fromMillisecondsSinceEpoch(0);

  List<CursoEnvioJob> get jobs => List.unmodifiable(_jobs);
  List<CursoEnvioJob> get ativos => _jobs.where((j) => j.ativo).toList();

  /// Envio terminado (concluído, erro ou cancelado) — para avisos na tela.
  Stream<CursoEnvioJob> get finalizados => _concluidos.stream;

  /// Envio em andamento de um curso (para o chip «Enviando x%» na lista).
  CursoEnvioJob? ativoDoCurso(String docId) {
    for (final j in _jobs.reversed) {
      if (j.docId == docId && j.ativo) return j;
    }
    return null;
  }

  CursoEnvioJob adicionar({
    required String docId,
    required String titulo,
    required String nomeArquivo,
    required String mime,
    required int tamanho,
    required CursoEnvioGravar gravar,
    File? arquivo,
    Uint8List? bytes,
    bool compactar = false,
    bool gerarCapaDepois = true,
    Uint8List? posterPronto,
    double? duracaoSeg,
    bool troca = false,
  }) {
    assert(arquivo != null || bytes != null);
    final job = CursoEnvioJob._(
      id: '${DateTime.now().microsecondsSinceEpoch}',
      docId: docId,
      titulo: titulo,
      nomeArquivo: nomeArquivo,
      mime: mime,
      tamanhoOriginal: tamanho,
      gravar: gravar,
      arquivo: arquivo,
      bytes: bytes,
      compactar: compactar && arquivo != null && courseVideoPodeCompactar,
      gerarCapaDepois: gerarCapaDepois,
      posterPronto: posterPronto,
      duracaoSeg: duracaoSeg,
      troca: troca,
    )..total = tamanho;
    _jobs.add(job);
    notifyListeners();
    unawaited(_processar());
    return job;
  }

  Future<void> pausar(CursoEnvioJob j) async {
    if (!j.podePausar) return;
    try {
      final ok = await j._task?.pause() ?? false;
      if (ok) {
        j.estado = CursoEnvioEstado.pausado;
        j.velocidadeBps = 0;
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> retomar(CursoEnvioJob j) async {
    if (!j.podeRetomar) return;
    try {
      final ok = await j._task?.resume() ?? false;
      if (ok) {
        j.estado = CursoEnvioEstado.enviando;
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> cancelar(CursoEnvioJob j) async {
    if (!j.ativo) return;
    j._cancelado = true;
    try {
      await j._cancelarCompactacao?.call();
    } catch (_) {}
    try {
      await j._task?.cancel();
    } catch (_) {}
    if (j.estado == CursoEnvioEstado.aguardando) {
      j.estado = CursoEnvioEstado.cancelado;
      _avisarFim(j);
    }
    notifyListeners();
  }

  /// Tenta de novo um envio que falhou (se o vídeo já subiu, só regrava).
  void tentarDeNovo(CursoEnvioJob j) {
    if (!j.podeTentarDeNovo) return;
    j
      ..estado = CursoEnvioEstado.aguardando
      ..mensagem = null
      .._cancelado = false;
    notifyListeners();
    unawaited(_processar());
  }

  void remover(CursoEnvioJob j) {
    if (j.ativo) return;
    _jobs.remove(j);
    notifyListeners();
  }

  void limparFinalizados() {
    _jobs.removeWhere((j) => !j.ativo);
    notifyListeners();
  }

  void _avisoThrottled() {
    final agora = DateTime.now();
    if (agora.difference(_ultimoAviso).inMilliseconds < 180) return;
    _ultimoAviso = agora;
    notifyListeners();
  }

  void _avisarFim(CursoEnvioJob j) {
    if (!_concluidos.isClosed) _concluidos.add(j);
  }

  Future<void> _processar() async {
    if (_rodando) return;
    _rodando = true;
    try {
      while (true) {
        final prox = _jobs
            .where((j) => j.estado == CursoEnvioEstado.aguardando)
            .firstOrNull;
        if (prox == null) break;
        await _executar(prox);
      }
    } finally {
      _rodando = false;
    }
  }

  Future<void> _executar(CursoEnvioJob j) async {
    try {
      if (j._resultado == null) {
        var arquivo = j.arquivo;
        // 1) Compactação opcional (só celular, com FFmpeg).
        if (j.compactar && arquivo != null && j._arquivoTemp == null) {
          j.estado = CursoEnvioEstado.compactando;
          notifyListeners();
          j.duracaoSeg ??= await courseVideoDuracaoSegundos(arquivo.path);
          final novo = await courseVideoCompactar720(
            arquivo.path,
            duracaoSeg: j.duracaoSeg,
            onProgresso: (p) {
              j.progressoCompactacao = p;
              _avisoThrottled();
            },
            onCancelavel: (c) => j._cancelarCompactacao = c,
          );
          j._cancelarCompactacao = null;
          if (j._cancelado) throw const _Cancelado();
          if (novo != null) j._arquivoTemp = File(novo);
        }
        arquivo = j._arquivoTemp ?? arquivo;
        if (arquivo != null) {
          j.duracaoSeg ??= await courseVideoDuracaoSegundos(arquivo.path);
        }
        // 2) Envio direto ao Storage.
        j._resultado = await _enviar(j, arquivo);
      }
      if (j._cancelado) throw const _Cancelado();

      // 3) Grava os dados (callable) só depois do vídeo no Storage.
      j.estado = CursoEnvioEstado.gravando;
      notifyListeners();
      await j.gravar(j._resultado!, j.duracaoSeg);

      // 4) Capa do 1.º quadro por último — nunca derruba a publicação.
      if (j.gerarCapaDepois) {
        j.estado = CursoEnvioEstado.capa;
        notifyListeners();
        await _capaDepois(j);
      }
      j.estado = CursoEnvioEstado.concluido;
      _limparTemp(j);
      unawaited(CourseVideosCacheService.instance
          .ensureLoaded(forceServer: true)
          .catchError((_) {}));
    } on _Cancelado {
      j.estado = CursoEnvioEstado.cancelado;
      _limparTemp(j);
    } catch (e) {
      if (j._cancelado ||
          (e is FirebaseException && e.code == 'canceled')) {
        j.estado = CursoEnvioEstado.cancelado;
        _limparTemp(j);
      } else {
        j.estado = CursoEnvioEstado.erro;
        j.mensagem = cursoMensagemAmigavel(e);
      }
    }
    j.velocidadeBps = 0;
    notifyListeners();
    _avisarFim(j);
  }

  void _limparTemp(CursoEnvioJob j) {
    final t = j._arquivoTemp;
    j._arquivoTemp = null;
    if (t == null) return;
    try {
      if (t.existsSync()) t.deleteSync();
    } catch (_) {}
  }

  static String _extDe(String nome, String mime) {
    final n = nome.toLowerCase();
    if (n.endsWith('.webm') || mime.contains('webm')) return 'webm';
    if (n.endsWith('.mov') || mime.contains('quicktime')) return 'mov';
    return 'mp4';
  }

  static String mimeDeNome(String nome) {
    final n = nome.toLowerCase();
    if (n.endsWith('.webm')) return 'video/webm';
    if (n.endsWith('.mov')) return 'video/quicktime';
    return 'video/mp4';
  }

  Future<CourseMediaUploadResult> _enviar(
      CursoEnvioJob j, File? arquivo) async {
    // Compactado vira sempre MP4.
    final compactado = j._arquivoTemp != null;
    final mime = compactado ? 'video/mp4' : j.mime;
    final ext = compactado ? 'mp4' : _extDe(j.nomeArquivo, j.mime);
    final ts = DateTime.now().millisecondsSinceEpoch;
    final path = 'wisdomapp/course_videos/${j.docId}/video_0_$ts.$ext';
    final ref = FirebaseStorage.instance.ref(path);
    final md = SettableMetadata(
      contentType: mime,
      cacheControl: _cacheControl,
    );
    Object? ultimoErro;
    for (var tentativa = 0; tentativa < 3; tentativa++) {
      if (j._cancelado) throw const _Cancelado();
      if (tentativa > 0) {
        await Future<void>.delayed(Duration(seconds: 2 * tentativa));
      }
      final task = (!kIsWeb && arquivo != null)
          ? ref.putFile(arquivo, md)
          : ref.putData(j.bytes ?? await arquivo!.readAsBytes(), md);
      j._task = task;
      j.estado = CursoEnvioEstado.enviando;
      j.transferidos = 0;
      notifyListeners();
      var ultimoBytes = 0;
      var ultimoT = DateTime.now();
      final sub = task.snapshotEvents.listen((s) {
        j.total = s.totalBytes > 0 ? s.totalBytes : j.total;
        j.transferidos = s.bytesTransferred;
        final agora = DateTime.now();
        final dt = agora.difference(ultimoT).inMilliseconds;
        if (dt >= 400) {
          final inst = (s.bytesTransferred - ultimoBytes) * 1000 / dt;
          j.velocidadeBps = j.velocidadeBps <= 0
              ? inst
              : j.velocidadeBps * 0.7 + inst * 0.3;
          ultimoBytes = s.bytesTransferred;
          ultimoT = agora;
        }
        if (s.state == TaskState.paused) {
          j.estado = CursoEnvioEstado.pausado;
        } else if (s.state == TaskState.running &&
            j.estado == CursoEnvioEstado.pausado) {
          j.estado = CursoEnvioEstado.enviando;
        }
        _avisoThrottled();
      }, onError: (_) {});
      try {
        await task;
        await sub.cancel();
        ultimoErro = null;
        break;
      } catch (e) {
        await sub.cancel();
        if (j._cancelado || (e is FirebaseException && e.code == 'canceled')) {
          try {
            await ref.delete();
          } catch (_) {}
          throw const _Cancelado();
        }
        ultimoErro = e;
        if (!WisdomStorageUpload.isRetryableError(e)) rethrow;
      } finally {
        j._task = null;
      }
    }
    if (ultimoErro != null) throw ultimoErro;
    j.transferidos = j.total;
    final url = await _urlComTentativas(ref);
    return CourseMediaUploadResult(downloadUrl: url, storagePath: path);
  }

  static Future<String> _urlComTentativas(Reference ref) async {
    Object? erro;
    for (var i = 0; i < 5; i++) {
      if (i > 0) await Future<void>.delayed(Duration(seconds: 1 << (i - 1)));
      try {
        final u =
            await ref.getDownloadURL().timeout(const Duration(seconds: 12));
        if (u.trim().isNotEmpty) return u;
      } catch (e) {
        erro = e;
      }
    }
    throw erro ?? StateError('sem link');
  }

  Future<void> _capaDepois(CursoEnvioJob j) async {
    try {
      var jpeg = j.posterPronto;
      if (jpeg == null || jpeg.isEmpty) {
        final f = j._arquivoTemp ?? j.arquivo;
        jpeg = (!kIsWeb && f != null)
            ? await courseVideoPosterFromFilePath(f.path)
            : (j.bytes != null
                ? await courseVideoPosterFromBytes(j.bytes!, j.mime)
                : null);
      }
      if (jpeg == null || jpeg.isEmpty) return;
      final ts = DateTime.now().millisecondsSinceEpoch;
      final path = 'wisdomapp/course_videos/${j.docId}/poster_0_$ts.jpg';
      final ref = FirebaseStorage.instance.ref(path);
      await ref
          .putData(
            jpeg,
            SettableMetadata(
                contentType: 'image/jpeg', cacheControl: _cacheControl),
          )
          .timeout(const Duration(seconds: 90));
      final url = await _urlComTentativas(ref);
      final r = j._resultado!;
      await AdminCourseFirestoreBridge.upsertCourseVideo(
        docId: j.docId,
        data: {
          'videoPosterUrl': url,
          'mp4Urls': [
            {
              'url': r.downloadUrl,
              'storagePath': r.storagePath,
              'label': 'Vídeo 1',
              'posterUrl': url,
              'posterStoragePath': path,
            }
          ],
        },
      );
    } catch (_) {}
  }
}

class _Cancelado implements Exception {
  const _Cancelado();
}

/// Mensagem em português, sem códigos técnicos, para erros de envio/gravação.
String cursoMensagemAmigavel(Object e) {
  if (e is FirebaseFunctionsException) {
    switch (e.code) {
      case 'permission-denied':
        return 'Sua conta não tem permissão para publicar cursos.';
      case 'unauthenticated':
        return 'Sua sessão expirou. Entre de novo e tente outra vez.';
      case 'not-found':
        return 'O servidor ainda não está pronto para gravar. Tente mais tarde.';
      case 'deadline-exceeded':
      case 'unavailable':
      case 'internal':
        return 'O servidor demorou a responder. Tente de novo em instantes.';
      case 'invalid-argument':
        return 'Algum dado ficou inválido. Confira os campos e tente de novo.';
    }
    return 'Não foi possível gravar agora. Tente de novo.';
  }
  if (e is FirebaseException) {
    final c = e.code.toLowerCase();
    if (c.contains('unauthorized') || c.contains('permission')) {
      return 'Sua conta não tem permissão para enviar vídeos (ou o arquivo '
          'passa de 250 MB).';
    }
    if (c.contains('quota')) {
      return 'O espaço de armazenamento acabou. Avise o administrador.';
    }
    if (c.contains('retry-limit') ||
        c.contains('network') ||
        c.contains('timeout') ||
        c.contains('unavailable')) {
      return 'A conexão caiu durante o envio. Verifique a internet e toque '
          'em «Tentar de novo».';
    }
  }
  if (e is TimeoutException) {
    return 'Demorou demais para responder. Verifique a internet e tente de novo.';
  }
  if (WisdomStorageUpload.isRetryableError(e)) {
    return 'A conexão caiu. Verifique a internet e tente de novo.';
  }
  return 'Não foi possível concluir. Tente de novo.';
}

/// «12,4 MB», «850 KB».
String cursoFormatarBytes(num b) {
  if (b >= 1024 * 1024 * 1024) {
    return '${(b / (1024 * 1024 * 1024)).toStringAsFixed(2).replaceAll('.', ',')} GB';
  }
  if (b >= 1024 * 1024) {
    return '${(b / (1024 * 1024)).toStringAsFixed(1).replaceAll('.', ',')} MB';
  }
  if (b >= 1024) return '${(b / 1024).round()} KB';
  return '${b.round()} B';
}

/// «1:05:09», «4:32».
String cursoFormatarDuracao(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60);
  final s = d.inSeconds.remainder(60);
  final ss = s.toString().padLeft(2, '0');
  if (h > 0) return '$h:${m.toString().padLeft(2, '0')}:$ss';
  return '$m:$ss';
}
