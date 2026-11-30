import 'dart:async';
import 'dart:io';

import 'package:ffmpeg_kit_flutter_new_min_gpl/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_min_gpl/ffprobe_kit.dart';
import 'package:ffmpeg_kit_flutter_new_min_gpl/return_code.dart';
import 'package:path_provider/path_provider.dart';

bool get courseVideoPodeCompactar => Platform.isAndroid || Platform.isIOS;

/// Duração (segundos) do vídeo local, lida pelo FFprobe. `null` se não deu.
Future<double?> courseVideoDuracaoSegundos(String path) async {
  if (!courseVideoPodeCompactar) return null;
  try {
    final s = await FFprobeKit.getMediaInformation(path)
        .timeout(const Duration(seconds: 20));
    final d = s.getMediaInformation()?.getDuration();
    final v = double.tryParse((d ?? '').trim());
    return (v == null || v <= 0) ? null : v;
  } catch (_) {
    return null;
  }
}

/// Compacta para até 720p (H.264 + AAC, `faststart`). Devolve o caminho do
/// arquivo novo, ou `null` se falhou ou não ficou menor (aí envia o original).
Future<String?> courseVideoCompactar720(
  String entrada, {
  double? duracaoSeg,
  void Function(double progresso)? onProgresso,
  void Function(Future<void> Function() cancelar)? onCancelavel,
}) async {
  if (!courseVideoPodeCompactar) return null;
  final tmp = await getTemporaryDirectory();
  final saida =
      '${tmp.path}/curso_720_${DateTime.now().microsecondsSinceEpoch}.mp4';
  final fim = Completer<bool>();
  try {
    final args = <String>[
      '-y',
      '-i',
      entrada,
      '-vf',
      r'scale=w=-2:h=min(720\,ih)',
      '-c:v',
      'libx264',
      '-preset',
      'veryfast',
      '-crf',
      '26',
      '-c:a',
      'aac',
      '-b:a',
      '128k',
      '-movflags',
      '+faststart',
      saida,
    ];
    final sessao = await FFmpegKit.executeWithArgumentsAsync(
      args,
      (s) async {
        final rc = await s.getReturnCode();
        if (!fim.isCompleted) fim.complete(ReturnCode.isSuccess(rc));
      },
      null,
      (st) {
        final total = (duracaoSeg ?? 0) * 1000;
        if (total > 0) {
          onProgresso?.call((st.getTime() / total).clamp(0.0, 1.0));
        }
      },
    );
    onCancelavel?.call(() => FFmpegKit.cancel(sessao.getSessionId()));
    final ok = await fim.future.timeout(const Duration(minutes: 20));
    final f = File(saida);
    if (!ok || !f.existsSync() || f.lengthSync() == 0) {
      try {
        if (f.existsSync()) f.deleteSync();
      } catch (_) {}
      return null;
    }
    final original = await File(entrada).length();
    if (f.lengthSync() >= original) {
      try {
        f.deleteSync();
      } catch (_) {}
      return null;
    }
    return saida;
  } catch (_) {
    try {
      final f = File(saida);
      if (f.existsSync()) f.deleteSync();
    } catch (_) {}
    return null;
  }
}
