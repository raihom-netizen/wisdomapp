/// Ferramentas locais para o envio de vídeos dos Cursos (29/11/2026):
/// duração do arquivo e compactação opcional (720p) ANTES do envio.
///
/// Android/iOS usam o FFmpeg já presente no app; web/desktop devolvem `null`
/// (envio do arquivo original, sem travar a interface).
library;

export 'course_video_local_tools_stub.dart'
    if (dart.library.io) 'course_video_local_tools_io.dart';
