import 'backup_save_web.dart' as web_save;

/// Navegador: não dá para escolher pasta — o arquivo vai para a pasta de
/// downloads do navegador (ou ele pergunta onde salvar, conforme o ajuste).
bool get backupPodeEscolherPasta => false;

/// Na web NÃO exporta sozinho ao abrir: juntar todas as coleções e baixar o
/// arquivo trava o navegador do celular (relato do dono, 10.05+40). Mostra o
/// aviso «Fazer agora» e o backup só roda com o toque da pessoa.
bool get backupPastaSalvaSozinha => false;

/// Na web o «Salvar no Drive» é feito baixando e enviando em drive.google.com.
bool get backupDriveDisponivel => false;

Future<String?> escolherPastaBackup() async => null;

Future<String?> salvarBackupNaPasta(
  String nome,
  String json, {
  String? pasta,
}) async {
  await web_save.saveBackupFile(nome, json);
  return 'Downloads do navegador';
}

Future<bool> salvarBackupEscolhendoLocal(String nome, String json) async {
  await web_save.saveBackupFile(nome, json);
  return true;
}

Future<bool> enviarBackupCompartilhando(String nome, String json) async {
  await web_save.saveBackupFile(nome, json);
  return true;
}
