import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_picker/file_picker.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../services/compartilhar_item_service.dart' show PreviaCabecalho;
import '../../services/course_media_storage_cleanup.dart';
import '../../services/course_upload_queue_service.dart';
import '../../services/course_video_file_service.dart';
import '../../services/course_video_image_service.dart';
import '../../services/course_video_local_tools.dart';
import '../../services/course_video_poster.dart';
import '../../services/course_videos_cache_service.dart';
import '../../services/youtube_oembed_service.dart';
import '../../utils/admin_course_firestore_bridge.dart';
import '../../utils/course_media_url_resolver.dart';
import '../../utils/course_thumb_resolver.dart';
import '../../utils/course_video_validity.dart';
import '../../utils/youtube_url_helper.dart';
import '../course_media_preview.dart';
import '../course_video/course_video_player_shell.dart';
import 'course_yt_palette.dart';
import 'curso_capa_automatica.dart';
import 'descricao_rica.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// Resultado devolvido ao fechar o editor (para a lista mostrar o aviso).
class CursoEditorResultado {
  const CursoEditorResultado(this.mensagem, {this.emFila = false});
  final String mensagem;
  final bool emFila;
}

/// Tela cheia «Novo vídeo» / «Editar vídeo» do módulo Cursos (29/11/2026).
///
/// Passos: 1 vídeo (arquivo ou YouTube) · 2 título, tipo e descrição ·
/// 3 capa (automática ou enviar) · 4 revisar e publicar.
/// O arquivo vai DIRETO ao Storage pela [CourseUploadQueue] (continua em
/// segundo plano); só depois a callable grava o documento.
class CursoVideoEditorPage extends StatefulWidget {
  const CursoVideoEditorPage({super.key, this.existente, this.passoInicial = 0});

  final CourseVideoDoc? existente;
  final int passoInicial;

  @override
  State<CursoVideoEditorPage> createState() => _CursoVideoEditorPageState();
}

enum _Origem { arquivo, youtube }

enum _Capa { automatica, enviar, atual }

class _CursoVideoEditorPageState extends State<CursoVideoEditorPage> {
  late int _passo = widget.passoInicial.clamp(0, 3);

  // Passo 1 — vídeo.
  _Origem _origem = _Origem.arquivo;
  final _ytCtrl = TextEditingController();
  String? _ytId;
  bool _ytTocando = false;
  File? _arquivo;
  Uint8List? _bytes;
  String _nome = '';
  String _mime = 'video/mp4';
  int _tamanho = 0;
  double? _lendo; // progresso da leitura na web (0..1)
  Uint8List? _quadro;
  bool _gerandoQuadro = false;
  double? _duracao;
  bool _compactar = false;

  // Passo 2 — dados.
  final _tituloCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  String _tipo = 'curso';
  bool _publicado = true;
  String _tituloAuto = '';

  // Passo 3 — capa.
  _Capa _capa = _Capa.automatica;
  Uint8List? _capaBytes;
  String _capaMime = 'image/jpeg';

  bool _salvando = false;

  bool get _editando => widget.existente != null;
  Map<String, dynamic> get _dados => widget.existente?.data ?? const {};
  bool get _temArquivoNovo => _arquivo != null || _bytes != null;
  bool get _temVideoAtual =>
      CourseMediaUrlResolver.collectVideoEntries(_dados).isNotEmpty;
  bool get _temCapaAtual => CourseMediaUrlResolver.collectHttpUrls(_dados)
      .where((u) => !YoutubeUrlHelper.isYoutubeThumbUrl(u))
      .isNotEmpty;

  @override
  void initState() {
    super.initState();
    final d = _dados;
    if (_editando) {
      _tituloCtrl.text = (d['title'] ?? '').toString();
      _descCtrl.text = (d['description'] ?? '').toString();
      _tipo = (d['type'] ?? 'curso').toString().toLowerCase() == 'dica'
          ? 'dica'
          : 'curso';
      _publicado = d['published'] != false;
      final yt = YoutubeUrlHelper.videoIdFromData(d);
      if (yt != null && !_temVideoAtual) {
        _origem = _Origem.youtube;
        _ytCtrl.text = YoutubeUrlHelper.watchUrl(yt);
        _ytId = yt;
      }
      _capa = _temCapaAtual ? _Capa.atual : _Capa.automatica;
      final dur = d['videoDurationSec'];
      if (dur is num) _duracao = dur.toDouble();
    }
    _ytCtrl.addListener(_ytMudou);
    _tituloCtrl.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _ytCtrl.dispose();
    _tituloCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  // ───────────────────────── avisos ─────────────────────────

  void _aviso(String msg, {bool erro = false}) {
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

  // ───────────────────────── passo 1 ─────────────────────────

  void _ytMudou() {
    final raw = _ytCtrl.text.trim();
    final id = raw.isEmpty ? null : YoutubeUrlHelper.extractVideoId(raw);
    if (id == _ytId) return;
    setState(() {
      _ytId = id;
      _ytTocando = false;
    });
    if (id != null) unawaited(_tituloDoYoutube(id));
  }

  Future<void> _tituloDoYoutube(String id) async {
    final info = await YoutubeOembedService.fetch(id);
    if (!mounted || info.title.trim().isEmpty) return;
    final atual = _tituloCtrl.text.trim();
    if (atual.isEmpty || atual == _tituloAuto) {
      _tituloAuto = info.title.trim();
      _tituloCtrl.text = _tituloAuto;
    }
  }

  Future<void> _escolherVideo() async {
    if (kIsWeb) return _escolherArquivo();
    final escolha = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Row(
            children: [
              Expanded(
                child: _OpcaoGrande(
                  icone: Icons.video_library_rounded,
                  rotulo: tr('Galeria / arquivos'),
                  cor: const Color(0xFF2563EB),
                  onTap: () => Navigator.pop(ctx, 'arquivo'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _OpcaoGrande(
                  icone: Icons.videocam_rounded,
                  rotulo: tr('Gravar agora'),
                  cor: const Color(0xFFDC2626),
                  onTap: () => Navigator.pop(ctx, 'camera'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (escolha == 'arquivo') await _escolherArquivo();
    if (escolha == 'camera') await _gravarCamera();
  }

  Future<void> _escolherArquivo() async {
    try {
      final pick = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: CourseVideoFileService.allowedExtensions,
        withData: false,
        withReadStream: kIsWeb,
      );
      if (pick == null || pick.files.isEmpty) return;
      final f = pick.files.first;
      final invalido =
          CourseVideoFileService.validate(name: f.name, sizeBytes: f.size);
      if (invalido != null) {
        _aviso(invalido, erro: true);
        return;
      }
      final mime = CourseUploadQueue.mimeDeNome(f.name);
      if (kIsWeb) {
        final stream = f.readStream;
        if (stream == null) {
          _aviso('Não foi possível ler este arquivo. Tente outro.', erro: true);
          return;
        }
        setState(() {
          _limparVideo();
          _nome = f.name;
          _tamanho = f.size;
          _mime = mime;
          _lendo = 0;
        });
        // Lê em partes, sem travar a tela, com progresso.
        final b = BytesBuilder(copy: false);
        var lidos = 0;
        await for (final parte in stream) {
          b.add(parte);
          lidos += parte.length;
          if (mounted && f.size > 0) {
            setState(() => _lendo = (lidos / f.size).clamp(0.0, 1.0));
          }
        }
        if (!mounted) return;
        setState(() {
          _bytes = b.takeBytes();
          _lendo = null;
        });
      } else {
        final path = f.path;
        if (path == null) return;
        final file = File(path);
        setState(() {
          _limparVideo();
          _arquivo = file;
          _nome = f.name;
          _tamanho = f.size;
          _mime = mime;
        });
      }
      _depoisDeEscolher();
    } catch (_) {
      if (mounted) {
        setState(() => _lendo = null);
        _aviso('Não foi possível abrir o vídeo. Tente de novo.', erro: true);
      }
    }
  }

  Future<void> _gravarCamera() async {
    try {
      final v = await ImagePicker().pickVideo(
        source: ImageSource.camera,
        maxDuration: const Duration(minutes: 15),
      );
      if (v == null) return;
      final file = File(v.path);
      final size = await file.length();
      final invalido =
          CourseVideoFileService.validate(name: v.name, sizeBytes: size);
      if (invalido != null) {
        _aviso(invalido, erro: true);
        return;
      }
      setState(() {
        _limparVideo();
        _arquivo = file;
        _nome = v.name;
        _tamanho = size;
        _mime = CourseUploadQueue.mimeDeNome(v.path);
      });
      _depoisDeEscolher();
    } catch (_) {
      _aviso('Não foi possível usar a câmera agora.', erro: true);
    }
  }

  void _limparVideo() {
    _arquivo = null;
    _bytes = null;
    _quadro = null;
    _duracao = null;
    _tamanho = 0;
    _nome = '';
    _lendo = null;
  }

  void _depoisDeEscolher() {
    // Título a partir do nome do arquivo (se vazio).
    if (_tituloCtrl.text.trim().isEmpty || _tituloCtrl.text == _tituloAuto) {
      final base = _nome.replaceAll(RegExp(r'\.[A-Za-z0-9]+$'), '');
      final limpo = base.replaceAll(RegExp(r'[_\-]+'), ' ').trim();
      if (limpo.isNotEmpty && !RegExp(r'^\d+$').hasMatch(limpo)) {
        _tituloAuto = limpo;
        _tituloCtrl.text = limpo;
      }
    }
    // Sugestão: compactar arquivos grandes no celular.
    _compactar = courseVideoPodeCompactar && _tamanho > 100 * 1024 * 1024;
    // Quadro e duração em segundo plano (não trava).
    unawaited(_gerarQuadro());
  }

  Future<void> _gerarQuadro() async {
    setState(() => _gerandoQuadro = true);
    Uint8List? q;
    double? d;
    try {
      if (_arquivo != null && !kIsWeb) {
        final r = await Future.wait<Object?>([
          courseVideoPosterFromFilePath(_arquivo!.path),
          courseVideoDuracaoSegundos(_arquivo!.path),
        ]);
        q = r[0] as Uint8List?;
        d = r[1] as double?;
      } else if (_bytes != null) {
        q = await courseVideoPosterFromBytes(_bytes!, _mime);
      }
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _quadro = q;
      _duracao = d ?? _duracao;
      _gerandoQuadro = false;
    });
  }

  String? _validarPasso(int p) {
    if (p == 0) {
      if (_lendo != null) return 'Aguarde terminar de carregar o arquivo.';
      if (_origem == _Origem.youtube) {
        final raw = _ytCtrl.text.trim();
        if (raw.isEmpty) return 'Cole o link do vídeo do YouTube.';
        if (_ytId == null) {
          return YoutubeUrlHelper.validationMessage(raw) ??
              'Esse link não parece ser de um vídeo do YouTube.';
        }
      } else if (!_temArquivoNovo && !(_editando && _temVideoAtual)) {
        return 'Escolha o vídeo que vai enviar.';
      }
      if (_tipo == 'dica' && _origem == _Origem.arquivo && _temArquivoNovo) {
        return 'Dicas aceitam só link do YouTube. Mude o tipo para «Curso».';
      }
    }
    if (p == 1) {
      final t = _tituloCtrl.text.trim();
      if (t.isEmpty) return 'Dê um título ao vídeo.';
      if (t.length < 3) return 'O título está muito curto.';
      if (_tipo == 'dica' && _origem == _Origem.arquivo && _temArquivoNovo) {
        return 'Dicas aceitam só link do YouTube. Escolha «Curso».';
      }
    }
    if (p == 2 && _capa == _Capa.enviar && _capaBytes == null) {
      return 'Escolha a imagem da capa ou use a capa automática.';
    }
    return null;
  }

  void _avancar() {
    final erro = _validarPasso(_passo);
    if (erro != null) {
      _aviso(erro, erro: true);
      return;
    }
    if (_passo < 3) setState(() => _passo++);
  }

  void _irPara(int p) {
    if (p <= _passo) {
      setState(() => _passo = p);
      return;
    }
    for (var i = _passo; i < p; i++) {
      final erro = _validarPasso(i);
      if (erro != null) {
        setState(() => _passo = i);
        _aviso(erro, erro: true);
        return;
      }
    }
    setState(() => _passo = p);
  }

  // ───────────────────────── passo 3 ─────────────────────────

  Future<void> _escolherCapa() async {
    try {
      final pick = await FilePicker.platform.pickFiles(
        type: FileType.image,
        withData: true,
      );
      final f = pick?.files.firstOrNull;
      final b = f?.bytes;
      if (f == null || b == null || b.isEmpty) return;
      if (b.lengthInBytes > CourseVideoImageService.maxBytes) {
        _aviso('Imagem acima de 12 MB. Escolha uma menor.', erro: true);
        return;
      }
      final ext = (f.extension ?? 'jpg').toLowerCase();
      setState(() {
        _capaBytes = b;
        _capaMime = ext == 'png'
            ? 'image/png'
            : (ext == 'webp' ? 'image/webp' : 'image/jpeg');
        _capa = _Capa.enviar;
      });
    } catch (_) {
      _aviso('Não foi possível abrir a imagem.', erro: true);
    }
  }

  // ───────────────────────── publicar ─────────────────────────

  Future<void> _publicar() async {
    for (var i = 0; i < 3; i++) {
      final erro = _validarPasso(i);
      if (erro != null) {
        setState(() => _passo = i);
        _aviso(erro, erro: true);
        return;
      }
    }
    setState(() => _salvando = true);
    try {
      final r = _editando ? await _salvarEdicao() : await _criarNovo();
      if (!mounted) return;
      Navigator.of(context).pop(r);
    } catch (e) {
      if (mounted) _aviso(cursoMensagemAmigavel(e), erro: true);
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  Map<String, dynamic> _textos() => {
        'title': _tituloCtrl.text.trim(),
        'description': _descCtrl.text.trim(),
        'type': _tipo,
        'published': _publicado,
      };

  Future<Map<String, dynamic>> _subirCapa(String docId) async {
    final up = await CourseVideoImageService.uploadCover(
      bytes: _capaBytes!,
      mimeType: _capaMime,
      docId: docId,
    );
    return CourseMediaUrlResolver.imageFieldsFromUploads([up]);
  }

  Future<CursoEditorResultado> _criarNovo() async {
    final docId =
        FirebaseFirestore.instance.collection('course_videos').doc().id;
    final user = FirebaseAuth.instance.currentUser;
    final base = <String, dynamic>{
      ..._textos(),
      'bodyText': '',
      ...CourseVideoValidity.firestoreFields(permanent: true),
      'authorUid': user?.uid ?? '',
      'authorEmail': user?.email?.trim() ?? '',
    };
    final enviarCapa = _capa == _Capa.enviar && _capaBytes != null;

    if (_origem == _Origem.youtube) {
      final id = _ytId!;
      final watch = YoutubeUrlHelper.watchUrl(id);
      final capa = enviarCapa ? await _subirCapa(docId) : const {};
      await AdminCourseFirestoreBridge.upsertCourseVideo(
        docId: docId,
        create: true,
        data: CourseMediaUrlResolver.finalizeImageFields({
          ...base,
          'source': 'youtube',
          'videoUrl': watch,
          'youtubeUrl': watch,
          'youtubeVideoId': id,
          if (_tipo == 'dica') ...{'linkUrl': watch, 'externalUrl': watch},
          'thumbnailUrl': YoutubeUrlHelper.thumbnailUrl(id),
          ...capa,
        }),
      );
      unawaited(CourseVideosCacheService.instance
          .ensureLoaded(forceServer: true)
          .catchError((_) {}));
      return CursoEditorResultado(_publicado
          ? 'Vídeo publicado! Já aparece no módulo Cursos.'
          : 'Vídeo salvo como oculto.');
    }

    // Arquivo: vai para a fila; o documento só nasce DEPOIS do envio.
    final capaBytes = enviarCapa ? _capaBytes : null;
    final capaMime = _capaMime;
    CourseUploadQueue.instance.adicionar(
      docId: docId,
      titulo: _tituloCtrl.text.trim(),
      nomeArquivo: _nome,
      mime: _mime,
      tamanho: _tamanho,
      arquivo: _arquivo,
      bytes: _bytes,
      compactar: _compactar,
      gerarCapaDepois: true,
      posterPronto: _quadro,
      duracaoSeg: _duracao,
      gravar: (res, dur) async {
        Map<String, dynamic> capa = const {};
        if (capaBytes != null) {
          try {
            final up = await CourseVideoImageService.uploadCover(
              bytes: capaBytes,
              mimeType: capaMime,
              docId: docId,
            );
            capa = CourseMediaUrlResolver.imageFieldsFromUploads([up]);
          } catch (_) {}
        }
        await AdminCourseFirestoreBridge.upsertCourseVideo(
          docId: docId,
          create: true,
          data: CourseMediaUrlResolver.finalizeImageFields({
            ...base,
            'source': 'upload',
            ...CourseMediaUrlResolver.videoFieldsFromUploads([res]),
            if (dur != null) 'videoDurationSec': dur.round(),
            ...capa,
          }),
        );
      },
    );
    return const CursoEditorResultado(
      'Envio iniciado! Pode sair desta tela — o vídeo continua subindo e é '
      'publicado ao terminar.',
      emFila: true,
    );
  }

  Future<CursoEditorResultado> _salvarEdicao() async {
    final ex = widget.existente!;
    final d = ex.data;
    final del = AdminCourseFirestoreBridge.cfDelete;
    final patch = <String, dynamic>{..._textos()};

    // Vídeo do YouTube (troca ou mudança de arquivo → YouTube).
    if (_origem == _Origem.youtube && _ytId != null) {
      final watch = YoutubeUrlHelper.watchUrl(_ytId!);
      patch.addAll({
        'videoUrl': watch,
        'youtubeUrl': watch,
        'youtubeVideoId': _ytId,
        'source': 'youtube',
        if (_tipo == 'dica') ...{'linkUrl': watch, 'externalUrl': watch},
      });
      if (_temVideoAtual) {
        await CourseMediaStorageCleanup.deleteMediaFromDoc(d, videos: true);
        patch.addAll({
          'mp4Url': del,
          'mp4Urls': del,
          'mp4StoragePath': del,
          'videoPosterUrl': del,
          'videoDurationSec': del,
        });
      }
    }

    // Capa.
    if (_capa == _Capa.enviar && _capaBytes != null) {
      await CourseMediaStorageCleanup.deleteMediaFromDoc(d, images: true);
      patch.addAll(await _subirCapa(ex.id));
    } else if (_capa == _Capa.automatica && _temCapaAtual) {
      await CourseMediaStorageCleanup.deleteMediaFromDoc(d, images: true);
      patch.addAll({
        'imageUrl': del,
        'coverUrl': del,
        'imageUrls': del,
        'imageStoragePaths': del,
        'coverStoragePath': del,
      });
    }
    // Capa de lista (thumbnailUrl) coerente com o que ficou.
    final img = patch['imageUrl'];
    final ytMudou = _origem == _Origem.youtube &&
        _ytId != YoutubeUrlHelper.videoIdFromData(d);
    final capaSaiu = _capa == _Capa.automatica && _temCapaAtual;
    if (img is String && img != del) {
      patch['thumbnailUrl'] = img;
    } else if (_capa == _Capa.automatica && (capaSaiu || ytMudou)) {
      final yt = _origem == _Origem.youtube ? _ytId : null;
      patch['thumbnailUrl'] =
          yt != null ? YoutubeUrlHelper.thumbnailUrl(yt) : del;
    }

    await AdminCourseFirestoreBridge.upsertCourseVideo(
      docId: ex.id,
      data: patch,
    );

    if (_origem == _Origem.arquivo && _temArquivoNovo) {
      final antigo = Map<String, dynamic>.from(d);
      CourseUploadQueue.instance.adicionar(
        docId: ex.id,
        titulo: _tituloCtrl.text.trim(),
        nomeArquivo: _nome,
        mime: _mime,
        tamanho: _tamanho,
        arquivo: _arquivo,
        bytes: _bytes,
        compactar: _compactar,
        gerarCapaDepois: true,
        posterPronto: _quadro,
        duracaoSeg: _duracao,
        troca: true,
        gravar: (res, dur) async {
          await AdminCourseFirestoreBridge.upsertCourseVideo(
            docId: ex.id,
            data: {
              ...CourseMediaUrlResolver.videoFieldsFromUploads([res]),
              'source': 'upload',
              'videoDurationSec': dur != null ? dur.round() : del,
              'videoPosterUrl': del,
              'videoUrl': del,
              'youtubeUrl': del,
              'youtubeVideoId': del,
            },
          );
          // Só depois de gravado o novo: apaga o arquivo antigo.
          await CourseMediaStorageCleanup.deleteMediaFromDoc(antigo,
              videos: true);
        },
      );
      return const CursoEditorResultado(
        'Alterações salvas! O vídeo novo está subindo em segundo plano.',
        emFila: true,
      );
    }
    unawaited(CourseVideosCacheService.instance
        .ensureLoaded(forceServer: true)
        .catchError((_) {}));
    return const CursoEditorResultado('Alterações salvas!');
  }

  // ───────────────────────── interface ─────────────────────────

  static const _passos = [
    ('Vídeo', Icons.movie_rounded, Color(0xFF2563EB)),
    ('Dados', Icons.edit_rounded, Color(0xFF7C3AED)),
    ('Capa', Icons.image_rounded, Color(0xFFF59E0B)),
    ('Publicar', Icons.rocket_launch_rounded, Color(0xFF16A34A)),
  ];

  @override
  Widget build(BuildContext context) {
    final topo = MediaQuery.paddingOf(context).top;
    final cor = _passos[_passo].$3;
    return PopScope(
      canPop: !_salvando,
      child: Scaffold(
        backgroundColor: CourseYt.background(context),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PreviaCabecalho(
              titulo: trv(_editando ? tr('Editar vídeo') : tr('Novo vídeo')),
              subtitulo:
                  tr('Passo {0} de 4 · {1}', [_passo + 1, _passos[_passo].$1]),
              icone: _editando
                  ? Icons.edit_note_rounded
                  : Icons.video_call_rounded,
              cor: const Color(0xFF1E3A8A),
              topo: topo,
            ),
            _BarraPassos(
              atual: _passo,
              passos: _passos,
              onTap: _salvando ? null : _irPara,
            ),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                    children: [
                      if (_passo == 0) ..._passoVideo(),
                      if (_passo == 1) ..._passoDados(),
                      if (_passo == 2) ..._passoCapa(),
                      if (_passo == 3) ..._passoPublicar(),
                    ],
                  ),
                ),
              ),
            ),
            SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                decoration: BoxDecoration(
                  color: CourseYt.card(context),
                  border: Border(
                      top: BorderSide(color: CourseYt.border(context))),
                ),
                child: Row(
                  children: [
                    if (_passo > 0)
                      OutlinedButton.icon(
                        onPressed:
                            _salvando ? null : () => setState(() => _passo--),
                        icon: const Icon(Icons.arrow_back_rounded),
                        label: Text(tr('Voltar')),
                      ),
                    const Spacer(),
                    if (_passo < 3)
                      FilledButton.icon(
                        onPressed: _avancar,
                        style: FilledButton.styleFrom(backgroundColor: cor),
                        icon: const Icon(Icons.arrow_forward_rounded),
                        label: Text(tr('Continuar')),
                      )
                    else
                      FilledButton.icon(
                        onPressed: _salvando ? null : _publicar,
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF16A34A),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 20, vertical: 14),
                        ),
                        icon: _salvando
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2, color: Colors.white),
                              )
                            : Icon(_editando
                                ? Icons.save_rounded
                                : Icons.rocket_launch_rounded),
                        label: Text(trv(_editando
                            ? 'Salvar alterações'
                            : (_publicado ? 'Publicar' : 'Salvar oculto'))),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _titulo(String t, {String? sub}) => Padding(
        padding: const EdgeInsets.only(bottom: 10, top: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(trv(t),
                style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                    color: CourseYt.text(context))),
            if (sub != null)
              Text(trv(sub),
                  style: TextStyle(
                      fontSize: 13, color: CourseYt.textSecondary(context))),
          ],
        ),
      );

  List<Widget> _passoVideo() {
    return [
      _titulo('De onde vem o vídeo?',
          sub: 'Envie um arquivo (MP4, MOV ou WebM, até 250 MB) ou cole um '
              'link do YouTube.'),
      Row(
        children: [
          Expanded(
            child: _OpcaoGrande(
              icone: Icons.cloud_upload_rounded,
              rotulo: tr('Enviar arquivo'),
              cor: const Color(0xFF2563EB),
              selecionado: _origem == _Origem.arquivo,
              onTap: () => setState(() => _origem = _Origem.arquivo),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _OpcaoGrande(
              icone: Icons.smart_display_rounded,
              rotulo: tr('Link do YouTube'),
              cor: const Color(0xFFDC2626),
              selecionado: _origem == _Origem.youtube,
              onTap: () => setState(() => _origem = _Origem.youtube),
            ),
          ),
        ],
      ),
      const SizedBox(height: 16),
      if (_origem == _Origem.arquivo) ..._blocoArquivo() else ..._blocoYoutube(),
    ];
  }

  List<Widget> _blocoArquivo() {
    final temNovo = _temArquivoNovo || _lendo != null;
    return [
      if (!temNovo && _editando && _temVideoAtual)
        _CartaoInfo(
          cor: const Color(0xFF0EA5E9),
          icone: Icons.check_circle_rounded,
          texto: trv('Este curso já tem vídeo. Escolha outro só se quiser '
              'TROCAR — o antigo é apagado depois que o novo subir.'),
        ),
      if (!temNovo)
        _AreaSoltar(onTap: _escolherVideo)
      else
        _CartaoArquivo(
          nome: trv(_nome),
          tamanho: _tamanho,
          duracao: _duracao,
          quadro: _quadro,
          gerandoQuadro: _gerandoQuadro,
          lendo: _lendo,
          onTrocar: _lendo != null ? null : _escolherVideo,
          onRemover: _lendo != null ? null : () => setState(_limparVideo),
        ),
      if (_temArquivoNovo && courseVideoPodeCompactar) ...[
        const SizedBox(height: 12),
        _CartaoChave(
          cor: const Color(0xFF7C3AED),
          icone: Icons.compress_rounded,
          titulo: tr('Compactar para 720p antes de enviar'),
          subtitulo: trv(_tamanho > 100 * 1024 * 1024
              ? tr('Recomendado: arquivo grande — envio bem mais rápido.')
              : tr('Deixa o arquivo menor; leva alguns instantes no aparelho.')),
          valor: _compactar,
          onChanged: (v) => setState(() => _compactar = v),
        ),
      ],
    ];
  }

  List<Widget> _blocoYoutube() {
    return [
      TextField(
        controller: _ytCtrl,
        keyboardType: TextInputType.url,
        decoration: InputDecoration(
          labelText: tr('Link do YouTube'),
          hintText: 'https://youtu.be/…',
          prefixIcon: const Icon(Icons.link_rounded),
          suffixIcon: _ytCtrl.text.isEmpty
              ? null
              : IconButton(
                  tooltip: tr('Limpar'),
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => _ytCtrl.clear(),
                ),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
          errorText: _ytCtrl.text.trim().isNotEmpty && _ytId == null
              ? 'Link não reconhecido como vídeo do YouTube.'
              : null,
        ),
      ),
      const SizedBox(height: 12),
      if (_ytId != null)
        ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: _ytTocando
                ? CourseVideoPlayerShell(
                    youtubeVideoId: _ytId,
                    autoplay: true,
                    posterData: {
                      'thumbnailUrl': YoutubeUrlHelper.thumbnailUrl(_ytId!),
                      'title': _tituloCtrl.text,
                    },
                  )
                : InkWell(
                    onTap: () => setState(() => _ytTocando = true),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Image.network(
                          YoutubeUrlHelper.thumbnailUrl(_ytId!),
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) =>
                              CursoCapaAutomatica(titulo: _tituloCtrl.text),
                        ),
                        const Center(
                          child: CircleAvatar(
                            radius: 30,
                            backgroundColor: Color(0xFFDC2626),
                            child: Icon(Icons.play_arrow_rounded,
                                color: Colors.white, size: 38),
                          ),
                        ),
                        const Positioned(
                          left: 10,
                          bottom: 10,
                          child: _Selo(
                              texto: 'Toque para assistir a prévia',
                              cor: Colors.black87),
                        ),
                      ],
                    ),
                  ),
          ),
        ),
    ];
  }

  List<Widget> _passoDados() {
    return [
      _titulo('Sobre o vídeo'),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          _ChipCor(
            rotulo: tr('Curso'),
            icone: Icons.school_rounded,
            cor: const Color(0xFF2563EB),
            selecionado: _tipo == 'curso',
            onTap: () => setState(() => _tipo = 'curso'),
          ),
          _ChipCor(
            rotulo: tr('Dica'),
            icone: Icons.lightbulb_rounded,
            cor: const Color(0xFFF59E0B),
            selecionado: _tipo == 'dica',
            onTap: () => setState(() => _tipo = 'dica'),
          ),
          _ChipCor(
            rotulo: trv(_publicado ? tr('Publicado') : tr('Oculto')),
            icone: _publicado
                ? Icons.visibility_rounded
                : Icons.visibility_off_rounded,
            cor: _publicado ? const Color(0xFF16A34A) : const Color(0xFF64748B),
            selecionado: true,
            onTap: () => setState(() => _publicado = !_publicado),
          ),
        ],
      ),
      const SizedBox(height: 14),
      TextField(
        controller: _tituloCtrl,
        maxLength: 120,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(
          labelText: tr('Título'),
          hintText: tr('Ex.: Como montar sua reserva de emergência'),
          prefixIcon: const Icon(Icons.title_rounded),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
      const SizedBox(height: 6),
      DescricaoRicaEditor(
        controller: _descCtrl,
        tituloDoConteudo: _tituloCtrl.text,
      ),
    ];
  }

  Widget _imagemCapa() {
    if (_capa == _Capa.enviar && _capaBytes != null) {
      return Image.memory(_capaBytes!, fit: BoxFit.cover);
    }
    if (_capa == _Capa.atual && _editando) {
      return CourseMediaThumbnail.fromData(
        {..._dados, 'id': widget.existente!.id},
        fit: BoxFit.cover,
        showPlayButton: false,
        fallback: CursoCapaAutomatica(titulo: _tituloCtrl.text),
      );
    }
    if (_quadro != null) return Image.memory(_quadro!, fit: BoxFit.cover);
    if (_origem == _Origem.youtube && _ytId != null) {
      return Image.network(
        YoutubeUrlHelper.thumbnailUrl(_ytId!),
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) =>
            CursoCapaAutomatica(titulo: _tituloCtrl.text),
      );
    }
    if (_editando && !_temArquivoNovo) {
      final poster = (_dados['videoPosterUrl'] ?? '').toString();
      final best = poster.isNotEmpty
          ? poster
          : (CourseThumbResolver.resolveBest(_dados) ?? '');
      if (best.isNotEmpty) {
        return Image.network(best,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) =>
                CursoCapaAutomatica(titulo: _tituloCtrl.text));
      }
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        CursoCapaAutomatica(titulo: _tituloCtrl.text, dica: _tipo == 'dica'),
        if (_gerandoQuadro)
          const Center(child: CircularProgressIndicator(color: Colors.white)),
      ],
    );
  }

  List<Widget> _passoCapa() {
    return [
      _titulo('Capa do vídeo',
          sub: 'A automática usa um quadro do próprio vídeo (ou a do '
              'YouTube). Prefere uma arte? Envie a sua.'),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          _ChipCor(
            rotulo: tr('Automática'),
            icone: Icons.auto_awesome_rounded,
            cor: const Color(0xFF0EA5E9),
            selecionado: _capa == _Capa.automatica,
            onTap: () => setState(() => _capa = _Capa.automatica),
          ),
          _ChipCor(
            rotulo: trv(_capaBytes == null ? tr('Enviar imagem') : tr('Minha imagem')),
            icone: Icons.add_photo_alternate_rounded,
            cor: const Color(0xFFF59E0B),
            selecionado: _capa == _Capa.enviar,
            onTap: _capaBytes == null
                ? _escolherCapa
                : () => setState(() => _capa = _Capa.enviar),
          ),
          if (_editando && _temCapaAtual)
            _ChipCor(
              rotulo: tr('Manter a atual'),
              icone: Icons.check_rounded,
              cor: const Color(0xFF16A34A),
              selecionado: _capa == _Capa.atual,
              onTap: () => setState(() => _capa = _Capa.atual),
            ),
        ],
      ),
      const SizedBox(height: 14),
      ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: AspectRatio(aspectRatio: 16 / 9, child: _imagemCapa()),
      ),
      const SizedBox(height: 10),
      if (_capa == _Capa.enviar)
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: _escolherCapa,
            icon: const Icon(Icons.swap_horiz_rounded),
            label: Text(tr('Escolher outra imagem')),
          ),
        ),
      if (_capa == _Capa.automatica && _origem == _Origem.arquivo)
        const _CartaoInfo(
          cor: Color(0xFF0EA5E9),
          icone: Icons.info_outline_rounded,
          texto: 'A capa automática é gravada logo depois do envio do vídeo '
              '— não atrasa a publicação.',
        ),
    ];
  }

  List<Widget> _passoPublicar() {
    final titulo = _tituloCtrl.text.trim();
    final desc = _descCtrl.text.trim();
    final chips = <Widget>[
      _Selo(
          texto: trv(_tipo == 'dica' ? 'Dica' : 'Curso'),
          cor: _tipo == 'dica'
              ? const Color(0xFFF59E0B)
              : const Color(0xFF2563EB)),
      _Selo(
          texto: trv(_publicado ? 'Publicado' : 'Oculto'),
          cor: _publicado ? const Color(0xFF16A34A) : const Color(0xFF64748B)),
      if (_origem == _Origem.youtube)
        const _Selo(texto: 'YouTube', cor: Color(0xFFDC2626))
      else if (_temArquivoNovo) ...[
        _Selo(
            texto: trv(cursoFormatarBytes(_tamanho)), cor: const Color(0xFF0EA5E9)),
        if (_compactar)
          const _Selo(texto: 'Compactar 720p', cor: Color(0xFF7C3AED)),
      ],
      if (_duracao != null)
        _Selo(
            texto: trv(cursoFormatarDuracao(Duration(seconds: _duracao!.round()))),
            cor: Colors.black87),
    ];
    return [
      _titulo(_editando ? 'Revise e salve' : 'Tudo pronto?',
          sub: 'É assim que o vídeo vai aparecer para os alunos.'),
      DecoratedBox(
        decoration: CourseYt.cardDecoration(context, radius: 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ClipRRect(
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(18)),
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _imagemCapa(),
                    const Center(
                      child: CircleAvatar(
                        radius: 26,
                        backgroundColor: Colors.black54,
                        child: Icon(Icons.play_arrow_rounded,
                            color: Colors.white, size: 34),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    trv(titulo.isEmpty ? 'Sem título' : titulo),
                    style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w900,
                        color: CourseYt.text(context)),
                  ),
                  const SizedBox(height: 8),
                  Wrap(spacing: 6, runSpacing: 6, children: chips),
                  if (desc.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    DescricaoRicaTexto(
                      desc,
                      style: TextStyle(
                          fontSize: 13.5,
                          height: 1.45,
                          color: CourseYt.textSecondary(context)),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      _CartaoChave(
        cor: const Color(0xFF16A34A),
        icone: Icons.visibility_rounded,
        titulo: tr('Mostrar na vitrine dos alunos'),
        subtitulo: trv(_publicado
            ? tr('Aparece assim que terminar.')
            : tr('Fica oculto — só a equipe vê.')),
        valor: _publicado,
        onChanged: (v) => setState(() => _publicado = v),
      ),
      if (_origem == _Origem.arquivo && _temArquivoNovo) ...[
        const SizedBox(height: 12),
        const _CartaoInfo(
          cor: Color(0xFF2563EB),
          icone: Icons.cloud_sync_rounded,
          texto: 'O envio acontece em segundo plano, com pausa e retomada. '
              'Você pode sair desta tela e acompanhar na fila.',
        ),
      ],
    ];
  }
}

// ───────────────────────── peças visuais ─────────────────────────

class _BarraPassos extends StatelessWidget {
  const _BarraPassos({
    required this.atual,
    required this.passos,
    required this.onTap,
  });

  final int atual;
  final List<(String, IconData, Color)> passos;
  final ValueChanged<int>? onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: CourseYt.card(context),
      padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
      child: Row(
        children: [
          for (var i = 0; i < passos.length; i++)
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: onTap == null ? null : () => onTap!(i),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Column(
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: i <= atual
                              ? passos[i].$3
                              : passos[i].$3.withValues(alpha: 0.14),
                        ),
                        child: Icon(
                          i < atual ? Icons.check_rounded : passos[i].$2,
                          size: 19,
                          color: i <= atual ? Colors.white : passos[i].$3,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        trv('${i + 1}. ${passos[i].$1}'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight:
                              i == atual ? FontWeight.w900 : FontWeight.w600,
                          color: i == atual
                              ? passos[i].$3
                              : CourseYt.textSecondary(context),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _OpcaoGrande extends StatelessWidget {
  const _OpcaoGrande({
    required this.icone,
    required this.rotulo,
    required this.cor,
    required this.onTap,
    this.selecionado = false,
  });

  final IconData icone;
  final String rotulo;
  final Color cor;
  final VoidCallback onTap;
  final bool selecionado;

  @override
  Widget build(BuildContext context) {
    return Material(
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      color: selecionado ? null : cor.withValues(alpha: 0.10),
      child: Ink(
        decoration: selecionado
            ? BoxDecoration(
                gradient: LinearGradient(
                    colors: [Color.lerp(cor, Colors.black, 0.25)!, cor]),
              )
            : null,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 10),
            child: Column(
              children: [
                Icon(icone, size: 32, color: selecionado ? Colors.white : cor),
                const SizedBox(height: 6),
                Text(
                  trv(rotulo),
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w900,
                    color: selecionado ? Colors.white : cor,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AreaSoltar extends StatelessWidget {
  const _AreaSoltar({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 34, horizontal: 16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          gradient: LinearGradient(colors: [
            const Color(0xFF2563EB).withValues(alpha: 0.10),
            const Color(0xFF7C3AED).withValues(alpha: 0.10),
          ]),
          border: Border.all(
              color: const Color(0xFF2563EB).withValues(alpha: 0.45),
              width: 1.6),
        ),
        child: Column(
          children: [
            const Icon(Icons.cloud_upload_rounded,
                size: 52, color: Color(0xFF2563EB)),
            const SizedBox(height: 8),
            Text(tr('Toque para escolher o vídeo'),
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                    color: CourseYt.text(context))),
            const SizedBox(height: 4),
            Text(tr('MP4, MOV ou WebM · até 250 MB'),
                textAlign: TextAlign.center,
                style: TextStyle(color: CourseYt.textSecondary(context))),
          ],
        ),
      ),
    );
  }
}

class _CartaoArquivo extends StatelessWidget {
  const _CartaoArquivo({
    required this.nome,
    required this.tamanho,
    required this.duracao,
    required this.quadro,
    required this.gerandoQuadro,
    required this.lendo,
    required this.onTrocar,
    required this.onRemover,
  });

  final String nome;
  final int tamanho;
  final double? duracao;
  final Uint8List? quadro;
  final bool gerandoQuadro;
  final double? lendo;
  final VoidCallback? onTrocar;
  final VoidCallback? onRemover;

  @override
  Widget build(BuildContext context) {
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
                  if (quadro != null)
                    Image.memory(quadro!, fit: BoxFit.cover)
                  else
                    Container(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(colors: [
                          Color(0xFF1E3A8A),
                          Color(0xFF7C3AED),
                        ]),
                      ),
                      child: Center(
                        child: lendo != null || gerandoQuadro
                            ? const CircularProgressIndicator(
                                color: Colors.white)
                            : const Icon(Icons.movie_rounded,
                                size: 54, color: Colors.white70),
                      ),
                    ),
                  if (duracao != null)
                    Positioned(
                      right: 8,
                      bottom: 8,
                      child: _Selo(
                        texto: trv(cursoFormatarDuracao(
                            Duration(seconds: duracao!.round()))),
                        cor: Colors.black87,
                      ),
                    ),
                  const Positioned(
                    left: 8,
                    top: 8,
                    child: _Selo(texto: 'Prévia', cor: Color(0xFF16A34A)),
                  ),
                ],
              ),
            ),
          ),
          if (lendo != null)
            LinearProgressIndicator(value: lendo, minHeight: 5),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(trv(nome),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontWeight: FontWeight.w800,
                              color: CourseYt.text(context))),
                      Text(
                        trv(lendo != null
                            ? 'Carregando arquivo… ${(lendo! * 100).round()}%'
                            : cursoFormatarBytes(tamanho)),
                        style: TextStyle(
                            fontSize: 12.5,
                            color: CourseYt.textSecondary(context)),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: tr('Trocar arquivo'),
                  onPressed: onTrocar,
                  icon: const Icon(Icons.swap_horiz_rounded,
                      color: Color(0xFF2563EB)),
                ),
                IconButton(
                  tooltip: tr('Remover'),
                  onPressed: onRemover,
                  icon: const Icon(Icons.delete_outline_rounded,
                      color: Color(0xFFDC2626)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CartaoChave extends StatelessWidget {
  const _CartaoChave({
    required this.cor,
    required this.icone,
    required this.titulo,
    required this.subtitulo,
    required this.valor,
    required this.onChanged,
  });

  final Color cor;
  final IconData icone;
  final String titulo;
  final String subtitulo;
  final bool valor;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
      decoration: BoxDecoration(
        color: cor.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border(left: BorderSide(color: cor, width: 4)),
      ),
      child: Row(
        children: [
          Icon(icone, color: cor),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(trv(titulo),
                    style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: CourseYt.text(context))),
                Text(trv(subtitulo),
                    style: TextStyle(
                        fontSize: 12.5,
                        color: CourseYt.textSecondary(context))),
              ],
            ),
          ),
          Switch(value: valor, activeTrackColor: cor, onChanged: onChanged),
        ],
      ),
    );
  }
}

class _CartaoInfo extends StatelessWidget {
  const _CartaoInfo({
    required this.cor,
    required this.icone,
    required this.texto,
  });

  final Color cor;
  final IconData icone;
  final String texto;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cor.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border(left: BorderSide(color: cor, width: 4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icone, color: cor, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(trv(texto),
                style: TextStyle(
                    fontSize: 13,
                    height: 1.35,
                    color: CourseYt.text(context))),
          ),
        ],
      ),
    );
  }
}

class _ChipCor extends StatelessWidget {
  const _ChipCor({
    required this.rotulo,
    required this.icone,
    required this.cor,
    required this.selecionado,
    required this.onTap,
  });

  final String rotulo;
  final IconData icone;
  final Color cor;
  final bool selecionado;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selecionado ? cor : cor.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icone, size: 18, color: selecionado ? Colors.white : cor),
              const SizedBox(width: 6),
              Text(trv(rotulo),
                  style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: selecionado ? Colors.white : cor)),
            ],
          ),
        ),
      ),
    );
  }
}

class _Selo extends StatelessWidget {
  const _Selo({required this.texto, required this.cor});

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
