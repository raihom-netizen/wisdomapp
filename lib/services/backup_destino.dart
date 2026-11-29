/// Onde o arquivo de backup é salvo (pasta do aparelho, Google Drive via
/// compartilhamento do sistema ou download do navegador).
///
/// Implementações: [backup_destino_io.dart] (Android/iOS/desktop) e
/// [backup_destino_web.dart] (navegador).
library;

export 'backup_destino_io.dart' if (dart.library.html) 'backup_destino_web.dart';

/// Destino escolhido para o backup automático (`settings/backup.destino`).
abstract final class DestinoBackup {
  /// Pasta do aparelho (Android/desktop: pasta escolhida; web: download).
  static const String pasta = 'pasta';

  /// Google Drive pelo compartilhamento do sistema («Salvar no Drive»).
  static const String drive = 'drive';

  static String normalizar(Object? v) => v == drive ? drive : pasta;
}
