import 'dart:async';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_picker/file_picker.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../../assessor/raio_cartao.dart';
import '../../assessor/raio_videos_catalogo.dart';
import '../../assessor/raio_videos_ui.dart';
import '../../constants/admin_master_config.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// Painel MASTER › «Vídeos do Raio ⚡» (29/11/2026, modelo do Gestão YAHWEH
/// `admin_assessor_digital_page.dart`): por TEMA, sobe o vídeo (em pé, o
/// mesmo dos Reels) e os prints, edita o passo a passo e liga/desliga.
///
/// Firestore `assessor_ajuda/{chave}` (escrita só master — `isMaster()`).
/// Storage `assessor_midia/{chave}/{timestamp}_{arquivo}` (leitura pública,
/// escrita só master). O chat do Raio lê daí (card «Vídeos — como usar»).
class AdminRaioVideosPage extends StatefulWidget {
  const AdminRaioVideosPage({super.key});

  @override
  State<AdminRaioVideosPage> createState() => _AdminRaioVideosPageState();
}

const _kMaxVideoBytes = 250 * 1024 * 1024;
const _kMaxPrintBytes = 15 * 1024 * 1024;

CollectionReference<Map<String, dynamic>> get _col =>
    FirebaseFirestore.instance.collection(RaioVideosService.colecao);

RaioVideoTema? _base(String chave) {
  for (final t in kRaioVideoTemas) {
    if (t.chave == chave) return t;
  }
  return null;
}

class _AdminRaioVideosPageState extends State<AdminRaioVideosPage> {
  bool _carregando = true;
  String? _erro;
  Map<String, Map<String, dynamic>> _docs = {};
  String _filtro = '';

  @override
  void initState() {
    super.initState();
    unawaited(_carregar());
  }

  Future<void> _carregar() async {
    setState(() {
      _carregando = true;
      _erro = null;
    });
    try {
      final q = await _col.get().timeout(const Duration(seconds: 15));
      _docs = {for (final d in q.docs) d.id: d.data()};
    } catch (e) {
      _erro = 'Não carregou os temas: $e';
    }
    if (mounted) setState(() => _carregando = false);
  }

  /// Todos os temas (base local + docs novos, inclusive os desativados).
  List<RaioVideoTema> get _temas {
    final ativos = <Map<String, dynamic>>[
      for (final e in _docs.entries) {...e.value, 'chave': e.key, 'ativo': true},
    ];
    return RaioVideosService.mesclar(kRaioVideoTemas, ativos);
  }

  @override
  Widget build(BuildContext context) {
    if (!AdminMasterConfig.currentUserIsMaster()) {
      return Scaffold(
        body: Column(children: [
          RaioTopoTela(titulo: tr('🎬 Vídeos do Raio ⚡')),
          Expanded(child: Center(child: Text(tr('Só o master pode enviar vídeos e prints do Raio.')))),
        ]),
      );
    }
    final f = _filtro.trim().toLowerCase();
    final temas = _temas.where((t) => f.isEmpty || '${t.titulo} ${t.chave} ${t.moduloInfo.titulo}'.toLowerCase().contains(f)).toList();
    final comVideo = _temas.where((t) => t.temVideo).length;
    return Scaffold(
      backgroundColor: const Color(0xFFF1F5FB),
      body: Column(children: [
        RaioTopoTela(
          titulo: tr('🎬 Vídeos do Raio ⚡'),
          subtitulo: tr('{0} de {1} temas com vídeo', [comVideo, _temas.length]),
          acoes: [
            IconButton(
              tooltip: tr('Recarregar'),
              onPressed: _carregando ? null : _carregar,
              icon: const Icon(Icons.refresh_rounded, color: Colors.white),
            ),
          ],
        ),
        Expanded(
          child: _carregando
              ? const Center(child: CircularProgressIndicator())
              : Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 900),
                    child: ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 30), children: [
                      if (_erro != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Text(_erro!, style: const TextStyle(color: Color(0xFFDC2626), fontWeight: FontWeight.w700)),
                        ),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFF8E1),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: const Color(0xFFF5B301).withValues(alpha: 0.5)),
                        ),
                        child: Text(
                          tr('💡 Vídeo padrão: o MESMO em pé dos Reels (1080×1920, MP4). Prints: capturas da tela, na ordem '
                          'dos passos. Tema sem vídeo mostra o texto e o selo «vídeo em breve».'),
                          style: TextStyle(color: Color(0xFF5B4A0E), height: 1.35),
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        onChanged: (v) => setState(() => _filtro = v),
                        decoration: InputDecoration(
                          hintText: tr('Procurar tema ou chave…'),
                          prefixIcon: const Icon(Icons.search_rounded),
                          filled: true,
                          fillColor: Colors.white,
                          isDense: true,
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
                        ),
                      ),
                      const SizedBox(height: 10),
                      for (final m in kRaioVideoModulos)
                        if (temas.any((t) => t.modulo == m.chave)) ...[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(4, 12, 4, 6),
                            child: Row(children: [
                              RaioIconeModulo(icone: m.icone, cor: m.cor, tamanho: 28),
                              const SizedBox(width: 8),
                              Text(m.titulo, style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: m.cor)),
                            ]),
                          ),
                          for (final t in temas.where((t) => t.modulo == m.chave)) _linha(t),
                        ],
                    ]),
                  ),
                ),
        ),
      ]),
    );
  }

  Widget _linha(RaioVideoTema t) {
    final doc = _docs[t.chave];
    final desativado = doc?['ativo'] == false;
    final nP = t.imagens.where((i) => !i.vazio).length;
    final nV = t.videos.where((v) => !v.vazio).length;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: t.moduloInfo.cor.withValues(alpha: 0.3)),
      ),
      child: ListTile(
        leading: Text(t.emoji, style: const TextStyle(fontSize: 24)),
        title: Text(t.titulo,
            maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)),
        subtitle: Text(
          'chave: ${t.chave} · ${nV > 0 ? '▶ $nV vídeo' : 'sem vídeo'} · $nP print${nP == 1 ? '' : 's'}'
          '${desativado ? ' · DESATIVADO' : ''}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: desativado ? const Color(0xFFDC2626) : const Color(0xFF475569), fontSize: 12),
        ),
        trailing: Icon(nV > 0 ? Icons.check_circle_rounded : Icons.upload_rounded,
            color: nV > 0 ? const Color(0xFF16A34A) : t.moduloInfo.cor),
        onTap: () async {
          final mudou = await Navigator.of(context).push<bool>(MaterialPageRoute(
            builder: (_) => _EditorTema(tema: t, doc: doc),
          ));
          if (mudou == true) {
            RaioVideosService.instance.limparCache();
            unawaited(RaioVideosService.instance.carregar(forcar: true));
            unawaited(_carregar());
          }
        },
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════ editor

class _Midia {
  _Midia({this.url = '', this.path = '', this.titulo = '', this.vertical = true});

  String url;
  String path;
  String titulo;
  bool vertical;
}

class _EditorTema extends StatefulWidget {
  const _EditorTema({required this.tema, required this.doc});

  final RaioVideoTema tema;
  final Map<String, dynamic>? doc;

  @override
  State<_EditorTema> createState() => _EditorTemaState();
}

class _EditorTemaState extends State<_EditorTema> {
  late final RaioVideoTema _t = widget.tema;
  late final _passos = TextEditingController(text: _t.passos.join('\n'));
  late final _dica = TextEditingController(text: _t.dica);
  late bool _ativo = widget.doc?['ativo'] != false;
  late final List<_Midia> _videos = [
    for (final v in _t.videos) _Midia(url: v.url, path: v.path, titulo: v.titulo, vertical: v.vertical),
  ];
  late final List<_Midia> _prints = [
    for (final i in _t.imagens) _Midia(url: i.url, path: i.path, titulo: i.legenda),
  ];
  final _apagarAoSalvar = <String>[];
  double? _progresso;
  String _enviando = '';
  bool _salvando = false;
  bool _sujo = false;

  @override
  void dispose() {
    _passos.dispose();
    _dica.dispose();
    super.dispose();
  }

  void _snack(String m) => ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(m)));

  String _slug(String s) => raioSlug(s);

  Future<void> _enviar({required bool video}) async {
    final FilePickerResult? r;
    try {
      r = await FilePicker.platform.pickFiles(
        type: video ? FileType.custom : FileType.image,
        allowedExtensions: video ? const ['mp4', 'mov', 'm4v', 'webm'] : null,
        allowMultiple: !video,
        withData: kIsWeb,
      );
    } catch (e) {
      _snack('Não abriu a escolha de arquivo: $e');
      return;
    }
    if (r == null || r.files.isEmpty) return;
    for (final f in r.files) {
      final limite = video ? _kMaxVideoBytes : _kMaxPrintBytes;
      if (f.size > limite) {
        _snack('${f.name}: ${(f.size / (1024 * 1024)).toStringAsFixed(0)} MB — o limite é ${limite ~/ (1024 * 1024)} MB.');
        continue;
      }
      final ext = (f.extension ?? (video ? 'mp4' : 'jpg')).toLowerCase();
      final mime = video
          ? (ext == 'mov' ? 'video/quicktime' : (ext == 'webm' ? 'video/webm' : 'video/mp4'))
          : (ext == 'png' ? 'image/png' : (ext == 'webp' ? 'image/webp' : 'image/jpeg'));
      final base = f.name.contains('.') ? f.name.substring(0, f.name.lastIndexOf('.')) : f.name;
      final ts = DateTime.now().millisecondsSinceEpoch;
      // Vídeo leva «video_vertical» no nome (padrão dos Reels, igual ao Yahweh).
      final nome = video ? '${ts}_video_vertical.$ext' : '${ts}_${_slug(base).isEmpty ? 'print' : _slug(base)}.$ext';
      final path = '${RaioVideosService.pastaStorage}/${_t.chave}/$nome';
      setState(() {
        _progresso = 0;
        _enviando = f.name;
      });
      try {
        final ref = FirebaseStorage.instance.ref(path);
        final meta = SettableMetadata(contentType: mime, cacheControl: 'public, max-age=31536000');
        final UploadTask task;
        if (f.bytes != null && f.bytes!.isNotEmpty) {
          task = ref.putData(f.bytes!, meta);
        } else if (!kIsWeb && f.path != null) {
          task = ref.putFile(File(f.path!), meta);
        } else {
          throw StateError('arquivo sem conteúdo');
        }
        final sub = task.snapshotEvents.listen((s) {
          if (s.totalBytes > 0 && mounted) setState(() => _progresso = s.bytesTransferred / s.totalBytes);
        }, onError: (_) {});
        try {
          await task;
        } finally {
          await sub.cancel();
        }
        var url = '';
        try {
          url = await ref.getDownloadURL().timeout(const Duration(seconds: 10));
        } catch (_) {
          url = RaioVideosService.urlDe(path: path) ?? '';
        }
        setState(() {
          if (video) {
            for (final v in _videos) {
              if (v.path.startsWith('${RaioVideosService.pastaStorage}/')) _apagarAoSalvar.add(v.path);
            }
            _videos
              ..clear()
              ..add(_Midia(url: url, path: path, titulo: tr('Como fazer: {0}', [_t.titulo])));
          } else {
            _prints.add(_Midia(url: url, path: path));
          }
          _sujo = true;
        });
      } catch (e) {
        _snack('Falhou o envio de ${f.name}: $e');
      } finally {
        if (mounted) setState(() => _progresso = null);
      }
    }
    if (mounted) _snack('Enviado. Toque em «Salvar» para publicar no app.');
  }

  Future<void> _colarLink() async {
    final c = TextEditingController();
    final link = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Link do vídeo')),
        content: TextField(
          controller: c,
          autofocus: true,
          decoration: InputDecoration(hintText: tr('https://youtube.com/shorts/… ou link MP4')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Cancelar'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: Text(tr('Usar'))),
        ],
      ),
    );
    c.dispose();
    if (link == null || !link.startsWith('http')) return;
    setState(() {
      for (final v in _videos) {
        if (v.path.startsWith('${RaioVideosService.pastaStorage}/')) _apagarAoSalvar.add(v.path);
      }
      _videos
        ..clear()
        ..add(_Midia(url: link, titulo: tr('Como fazer: {0}', [_t.titulo]), vertical: !link.contains('watch?v=')));
      _sujo = true;
    });
  }

  void _remover(List<_Midia> l, int i) {
    setState(() {
      final m = l.removeAt(i);
      if (m.path.startsWith('${RaioVideosService.pastaStorage}/')) _apagarAoSalvar.add(m.path);
      _sujo = true;
    });
  }

  Future<void> _salvar() async {
    final passos = _passos.text.split('\n').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    final base = _base(_t.chave);
    final passosIguais = base != null && passos.join('\n') == base.passos.join('\n');
    final dados = <String, dynamic>{
      'chave': _t.chave,
      'titulo': _t.titulo,
      'modulo': _t.modulo,
      'emoji': _t.emoji,
      'ordem': _t.ordem,
      'ativo': _ativo,
      // Passos iguais à base local não são gravados: o texto do app continua
      // a ser atualizado pelas próximas versões.
      'passos': passosIguais ? FieldValue.delete() : passos,
      'dica': (base != null && _dica.text.trim() == base.dica) ? FieldValue.delete() : _dica.text.trim(),
      'videos': [
        for (final v in _videos)
          if (v.url.isNotEmpty || v.path.isNotEmpty)
            RaioVideoMidia(url: v.url, path: v.path, titulo: v.titulo, vertical: v.vertical).toMap(),
      ],
      'imagens': [
        for (final p in _prints)
          if (p.url.isNotEmpty || p.path.isNotEmpty) RaioPrintMidia(url: p.url, path: p.path, legenda: p.titulo).toMap(),
      ],
      'atualizadoEm': FieldValue.serverTimestamp(),
    };
    setState(() => _salvando = true);
    try {
      await _col.doc(_t.chave).set(dados, SetOptions(merge: true)).timeout(const Duration(seconds: 20));
      for (final p in _apagarAoSalvar) {
        unawaited(FirebaseStorage.instance.ref(p).delete().then((_) {}, onError: (_) {}));
      }
      _apagarAoSalvar.clear();
      _sujo = false;
      if (!mounted) return;
      _snack('Salvo ✅ — já aparece no Raio.');
      Navigator.of(context).pop(true);
    } catch (e) {
      _snack('Não salvou: $e');
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cor = _t.moduloInfo.cor;
    return PopScope(
      canPop: !_sujo,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final sair = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(tr('Sair sem salvar?')),
            content: Text(tr('Os arquivos enviados só aparecem no app depois de «Salvar».')),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Continuar editando'))),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Sair'))),
            ],
          ),
        );
        if (sair == true && context.mounted) {
          _sujo = false;
          Navigator.of(context).pop(false);
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFFF1F5FB),
        body: Column(children: [
          RaioTopoTela(
            titulo: '${_t.emoji} ${_t.titulo}',
            subtitulo: tr('chave: {0} · Storage assessor_midia/{1}/', [_t.chave, _t.chave]),
            acoes: [
              IconButton(
                tooltip: tr('Ver como fica no app'),
                onPressed: () => unawaited(abrirRaioVideoTema(
                  context,
                  _t.copyWith(
                    passos: _passos.text.split('\n').map((e) => e.trim()).where((e) => e.isNotEmpty).toList(),
                    dica: _dica.text.trim(),
                    videos: [for (final v in _videos) RaioVideoMidia(url: v.url, path: v.path, titulo: v.titulo, vertical: v.vertical)],
                    imagens: [for (final p in _prints) RaioPrintMidia(url: p.url, path: p.path, legenda: p.titulo)],
                  ),
                )),
                icon: const Icon(Icons.visibility_rounded, color: Colors.white),
              ),
            ],
          ),
          if (_progresso != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('Enviando {0}… {1}%', [_enviando, ((_progresso ?? 0) * 100).toStringAsFixed(0)]),
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                LinearProgressIndicator(value: _progresso),
              ]),
            ),
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 820),
                child: ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 30), children: [
                  SwitchListTile(
                    value: _ativo,
                    onChanged: (v) => setState(() {
                      _ativo = v;
                      _sujo = true;
                    }),
                    title: Text(tr('Tema visível no Raio'), style: TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: Text(tr('Desligado = some do card «Vídeos — como usar».')),
                  ),
                  _secao('🎬 Vídeo (em pé, 9:16)', const Color(0xFF7C3AED)),
                  if (_videos.isEmpty)
                    Text(tr('Sem vídeo — o app mostra o texto e o selo «vídeo em breve».'),
                        style: TextStyle(color: Color(0xFF475569))),
                  for (var i = 0; i < _videos.length; i++)
                    Card(
                      child: Column(children: [
                        ListTile(
                          leading: const Icon(Icons.smart_display_rounded, color: Color(0xFFDB2777)),
                          title: Text(_videos[i].path.isNotEmpty ? _videos[i].path.split('/').last : _videos[i].url,
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text(_videos[i].vertical ? tr('Em pé (9:16)') : tr('Deitado (16:9)')),
                          trailing: Wrap(children: [
                            IconButton(
                              tooltip: tr('Assistir'),
                              icon: const Icon(Icons.play_arrow_rounded),
                              onPressed: () => unawaited(abrirRaioVideoPlayer(
                                context,
                                RaioVideoMidia(url: _videos[i].url, path: _videos[i].path, vertical: _videos[i].vertical),
                                titulo: _t.titulo,
                              )),
                            ),
                            IconButton(
                              tooltip: tr('Remover'),
                              icon: const Icon(Icons.delete_outline_rounded, color: Color(0xFFDC2626)),
                              onPressed: () => _remover(_videos, i),
                            ),
                          ]),
                        ),
                        SwitchListTile(
                          dense: true,
                          value: _videos[i].vertical,
                          title: Text(tr('Vídeo em pé (Reels)')),
                          onChanged: (v) => setState(() {
                            _videos[i].vertical = v;
                            _sujo = true;
                          }),
                        ),
                      ]),
                    ),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    FilledButton.icon(
                      onPressed: _progresso != null ? null : () => _enviar(video: true),
                      style: FilledButton.styleFrom(backgroundColor: const Color(0xFF7C3AED)),
                      icon: const Icon(Icons.upload_rounded),
                      label: Text(_videos.isEmpty ? tr('Enviar vídeo (MP4)') : tr('Trocar vídeo (MP4)')),
                    ),
                    OutlinedButton.icon(
                      onPressed: _progresso != null ? null : _colarLink,
                      icon: const Icon(Icons.link_rounded),
                      label: Text(tr('Colar link (YouTube)')),
                    ),
                  ]),
                  _secao('🖼️ Prints (na ordem dos passos)', const Color(0xFF2563EB)),
                  for (var i = 0; i < _prints.length; i++)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          GestureDetector(
                            onTap: () => unawaited(abrirRaioPrints(
                              context,
                              [for (final p in _prints) RaioPrintMidia(url: p.url, path: p.path, legenda: p.titulo)],
                              inicial: i,
                            )),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: SizedBox(
                                width: 64,
                                height: 96,
                                child: Image.network(
                                  RaioVideosService.urlDe(url: _prints[i].url, path: _prints[i].path) ?? '',
                                  fit: BoxFit.cover,
                                  cacheWidth: 200,
                                  errorBuilder: (_, __, ___) => const ColoredBox(
                                    color: Color(0xFFE2E8F0),
                                    child: Icon(Icons.broken_image_rounded),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextFormField(
                              initialValue: _prints[i].titulo,
                              maxLines: 3,
                              minLines: 1,
                              decoration: InputDecoration(labelText: tr('Legenda do print {0} (opcional)', [i + 1])),
                              onChanged: (v) {
                                _prints[i].titulo = v.trim();
                                _sujo = true;
                              },
                            ),
                          ),
                          Column(children: [
                            IconButton(
                              tooltip: tr('Subir'),
                              icon: const Icon(Icons.arrow_upward_rounded),
                              onPressed: i == 0
                                  ? null
                                  : () => setState(() {
                                        final m = _prints.removeAt(i);
                                        _prints.insert(i - 1, m);
                                        _sujo = true;
                                      }),
                            ),
                            IconButton(
                              tooltip: tr('Remover'),
                              icon: const Icon(Icons.delete_outline_rounded, color: Color(0xFFDC2626)),
                              onPressed: () => _remover(_prints, i),
                            ),
                          ]),
                        ]),
                      ),
                    ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton.icon(
                      onPressed: _progresso != null ? null : () => _enviar(video: false),
                      style: FilledButton.styleFrom(backgroundColor: const Color(0xFF2563EB)),
                      icon: const Icon(Icons.add_photo_alternate_rounded),
                      label: Text(tr('Enviar prints')),
                    ),
                  ),
                  _secao('📝 Passo a passo (um passo por linha)', const Color(0xFF16A34A)),
                  TextField(
                    controller: _passos,
                    minLines: 5,
                    maxLines: 14,
                    onChanged: (_) => _sujo = true,
                    decoration: const InputDecoration(border: OutlineInputBorder(), filled: true, fillColor: Colors.white),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _dica,
                    minLines: 1,
                    maxLines: 4,
                    onChanged: (_) => _sujo = true,
                    decoration: InputDecoration(
                      labelText: tr('💡 Dica (opcional)'),
                      border: OutlineInputBorder(),
                      filled: true,
                      fillColor: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    height: 50,
                    child: FilledButton.icon(
                      onPressed: (_salvando || _progresso != null) ? null : _salvar,
                      style: FilledButton.styleFrom(backgroundColor: cor),
                      icon: _salvando
                          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                          : const Icon(Icons.save_rounded),
                      label: Text(tr('Salvar e publicar no Raio'), style: TextStyle(fontWeight: FontWeight.w900)),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(children: [
                    RaioAvatar(tamanho: 30),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(tr('O card «Vídeos — como usar» do chat do Raio lê este tema na hora (cache de 5 min).'),
                          style: TextStyle(color: Color(0xFF475569), fontSize: 12.5)),
                    ),
                  ]),
                ]),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _secao(String t, Color cor) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 8),
        child: Text(t, style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: cor)),
      );
}

/// Nome de arquivo seguro (sem acento, espaço nem símbolo).
String raioSlug(String s) {
  const de = 'áàâãäéèêëíìîïóòôõöúùûüçÁÀÂÃÄÉÈÊËÍÌÎÏÓÒÔÕÖÚÙÛÜÇ';
  const para = 'aaaaaeeeeiiiiooooouuuucAAAAAEEEEIIIIOOOOOUUUUC';
  final b = StringBuffer();
  for (final ch in s.split('')) {
    final i = de.indexOf(ch);
    b.write(i >= 0 ? para[i] : ch);
  }
  return b
      .toString()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
}
