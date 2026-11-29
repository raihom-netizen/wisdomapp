import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Android e desktop: dá para escolher uma pasta e gravar nela sem perguntar
/// de novo. iOS não deixa o app guardar acesso a uma pasta — lá o arquivo é
/// salvo com o seletor «Salvar em…» (o usuário confirma o local).
bool get backupPodeEscolherPasta =>
    defaultTargetPlatform == TargetPlatform.android ||
    defaultTargetPlatform == TargetPlatform.windows ||
    defaultTargetPlatform == TargetPlatform.linux ||
    defaultTargetPlatform == TargetPlatform.macOS;

/// O automático com destino «pasta» grava sozinho (sem tela)?
bool get backupPastaSalvaSozinha => backupPodeEscolherPasta;

/// Compartilhar para o Google Drive existe nesta plataforma?
bool get backupDriveDisponivel => true;

/// Abre o seletor de pastas. `null` se o usuário cancelar.
Future<String?> escolherPastaBackup() async {
  try {
    final p = await FilePicker.platform.getDirectoryPath(
      dialogTitle: 'Escolha a pasta do backup',
    );
    if (p == null || p.trim().isEmpty || p == '/') return null;
    return p;
  } catch (e) {
    debugPrint('[Backup] seletor de pasta: $e');
    return null;
  }
}

Future<String> _pastaPadrao() async {
  if (defaultTargetPlatform == TargetPlatform.android) {
    return '/storage/emulated/0/Download/WisdomApp';
  }
  final dl = await getDownloadsDirectory();
  if (dl != null) return '${dl.path}${Platform.pathSeparator}WisdomApp';
  final docs = await getApplicationDocumentsDirectory();
  return '${docs.path}${Platform.pathSeparator}Backups_WisdomApp';
}

Future<String?> _gravar(String pasta, String nome, Uint8List bytes) async {
  try {
    final dir = Directory(pasta);
    if (!await dir.exists()) await dir.create(recursive: true);
    final f = File('${dir.path}${Platform.pathSeparator}$nome');
    await f.writeAsBytes(bytes, flush: true);
    return f.path;
  } catch (e) {
    debugPrint('[Backup] não gravou em $pasta: $e');
    return null;
  }
}

/// Grava o backup na [pasta] escolhida (ou na padrão: Download/WisdomApp
/// no Android). Retorna o caminho do arquivo, ou `null` se não conseguiu
/// (no Android algumas pastas não aceitam gravação direta).
Future<String?> salvarBackupNaPasta(
  String nome,
  String json, {
  String? pasta,
}) async {
  final bytes = Uint8List.fromList(utf8.encode(json));
  if (pasta != null && pasta.isNotEmpty) {
    final ok = await _gravar(pasta, nome, bytes);
    if (ok != null) return ok;
  }
  return _gravar(await _pastaPadrao(), nome, bytes);
}

/// «Salvar em…»: o sistema pergunta onde salvar (Arquivos, Downloads, Drive…).
/// Retorna `false` se o usuário cancelar.
Future<bool> salvarBackupEscolhendoLocal(String nome, String json) async {
  final bytes = Uint8List.fromList(utf8.encode(json));
  final desktop = defaultTargetPlatform == TargetPlatform.windows ||
      defaultTargetPlatform == TargetPlatform.linux ||
      defaultTargetPlatform == TargetPlatform.macOS;
  if (desktop) {
    final path = await FilePicker.platform.saveFile(
      dialogTitle: 'Salvar backup',
      fileName: nome,
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
    if (path == null || path.isEmpty) return false;
    final alvo = path.toLowerCase().endsWith('.json') ? path : '$path.json';
    await File(alvo).writeAsBytes(bytes, flush: true);
    return true;
  }
  final picked = await FilePicker.platform.saveFile(
    dialogTitle: 'Salvar backup em…',
    fileName: nome,
    type: FileType.custom,
    allowedExtensions: const ['json'],
    bytes: bytes,
  );
  return picked != null && picked.isNotEmpty;
}

/// Google Drive: abre o compartilhamento do sistema com o arquivo — o usuário
/// toca em «Drive» / «Salvar no Drive». Retorna `false` se ele fechar sem
/// escolher (quando o sistema informa).
Future<bool> enviarBackupCompartilhando(String nome, String json) async {
  final bytes = Uint8List.fromList(utf8.encode(json));
  final r = await Share.shareXFiles(
    [XFile.fromData(bytes, name: nome, mimeType: 'application/json')],
    subject: 'Backup WISDOMAPP',
    text: 'Backup dos seus dados do WISDOMAPP. '
        'Escolha «Drive» para guardar no Google Drive.',
  );
  return r.status != ShareResultStatus.dismissed;
}
