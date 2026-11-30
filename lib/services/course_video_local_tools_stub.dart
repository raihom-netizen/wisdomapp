/// Web/sem FFmpeg: nada a medir nem compactar.
bool get courseVideoPodeCompactar => false;

Future<double?> courseVideoDuracaoSegundos(String path) async => null;

/// Sem suporte: devolve `null` (usa o arquivo original).
Future<String?> courseVideoCompactar720(
  String entrada, {
  double? duracaoSeg,
  void Function(double progresso)? onProgresso,
  void Function(Future<void> Function() cancelar)? onCancelavel,
}) async =>
    null;
