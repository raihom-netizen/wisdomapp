import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../screens/backup/backup_automatico_screen.dart';
import '../screens/backup/backup_exportar_screen.dart';
import '../screens/restore_data_screen.dart';
import '../services/backup_automatico_service.dart';
import '../services/backup_destino.dart';
import '../services/user_settings_docs_cache.dart';
import '../theme/theme_context.dart';
import 'backup_ui.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// Bloco «Backup e dados» das Configurações: destino, exportar agora,
/// automático e restaurar — cards coloridos com selo de estado.
class BackupDadosSection extends StatefulWidget {
  const BackupDadosSection({
    super.key,
    required this.uid,
    required this.bloqueado,
    required this.onBloqueado,
    this.configParaTeste,
  });

  /// Id do doc do usuário (`users/{uid}`).
  final String uid;

  /// Licença inativa: os toques mostram o aviso em vez de abrir.
  final bool bloqueado;
  final void Function(BuildContext context) onBloqueado;

  @visibleForTesting
  final ConfigBackup? configParaTeste;

  @override
  State<BackupDadosSection> createState() => _BackupDadosSectionState();
}

class _BackupDadosSectionState extends State<BackupDadosSection> {
  ConfigBackup _cfg = const ConfigBackup();
  String? _pasta;

  @override
  void initState() {
    super.initState();
    if (widget.configParaTeste != null) {
      _cfg = widget.configParaTeste!;
    } else {
      _cfg = ConfigBackup.doMapa(UserSettingsDocsCache.peek(widget.uid, 'backup'));
      _recarregar();
    }
  }

  Future<void> _recarregar() async {
    if (widget.configParaTeste != null) return;
    final c = await BackupAutomaticoService.carregar(widget.uid);
    final p = await BackupAutomaticoService.pastaLocal();
    if (!mounted) return;
    setState(() {
      _cfg = c;
      _pasta = p;
    });
  }

  Future<void> _abrir(Widget tela) async {
    if (widget.bloqueado) {
      widget.onBloqueado(context);
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => tela));
    await _recarregar();
  }

  String get _seloAuto {
    if (!_cfg.ativo) return 'Automático: desligado';
    final freq = _cfg.frequencia == 'weekly' ? 'semanal' : 'diário';
    return 'Automático: ligado · $freq · ${descreverDestino(_cfg.destino, pasta: _pasta)}';
  }

  String get _seloUltimo {
    final u = _cfg.ultimoBackupEm;
    return u == null
        ? 'Nenhum backup feito ainda'
        : 'Último backup: ${formatarDataHoraBackup(u)}';
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      key: const ValueKey('backup_dados_section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _destinoCard(context),
        const SizedBox(height: 12),
        _CardAcao(
          key: const ValueKey('backup_card_exportar'),
          icone: Icons.cloud_upload_rounded,
          gradiente: kGradBackupAzul,
          titulo: tr('Backup (Exportar dados)'),
          subtitulo: trv(kIsWeb
              ? tr('Baixe uma cópia de todos os seus dados.')
              : tr('Salve uma cópia na pasta do aparelho ou no Google Drive.')),
          selo: _seloUltimo,
          seloCor: _cfg.ultimoBackupEm == null
              ? const Color(0xFFD97706)
              : const Color(0xFF059669),
          onTap: () => _abrir(BackupExportarScreen(uid: widget.uid)),
        ),
        _CardAcao(
          key: const ValueKey('backup_card_automatico'),
          icone: Icons.schedule_rounded,
          gradiente: const [Color(0xFF0D9488), Color(0xFF22D3EE)],
          titulo: tr('Backup automático'),
          subtitulo: tr('Diário ou semanal, na pasta ou no Google Drive.'),
          selo: _cfg.ativo ? descreverFrequencia(_cfg) : 'Desligado',
          seloCor: _cfg.ativo ? const Color(0xFF0D9488) : const Color(0xFF64748B),
          onTap: () => _abrir(BackupAutomaticoScreen(uid: widget.uid)),
        ),
        _CardAcao(
          key: const ValueKey('backup_card_restaurar'),
          icone: Icons.settings_backup_restore_rounded,
          gradiente: kGradBackupRoxo,
          titulo: tr('Restaurar dados'),
          subtitulo: tr('Traga de volta os dados de um arquivo de backup, com '
              'prévia antes.'),
          selo: 'Não apaga nada do que já existe',
          seloCor: const Color(0xFF7C3AED),
          onTap: () => _abrir(RestoreDataScreen(uid: widget.uid)),
        ),
      ],
    );
  }

  Widget _destinoCard(BuildContext context) {
    final drive = _cfg.destino == DestinoBackup.drive;
    final grad = drive ? kGradBackupDrive : const [Color(0xFF1E3A8A), Color(0xFF2563EB)];
    return Container(
      key: const ValueKey('backup_card_destino'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: grad,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: grad.last.withValues(alpha: 0.3),
            blurRadius: 14,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                    drive ? Icons.add_to_drive_rounded : Icons.folder_rounded,
                    color: Colors.white,
                    size: 26),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tr('Destino do backup'),
                        style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.85),
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700)),
                    Text(trv(descreverDestino(_cfg.destino, pasta: _pasta)),
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w900)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _seloBranco(_seloAuto, Icons.schedule_rounded),
          const SizedBox(height: 6),
          _seloBranco(_seloUltimo, Icons.history_rounded),
          const SizedBox(height: 10),
          Text(
            tr('O arquivo fica com você. Os dados online continuam no servidor e '
            'as fotos e PDFs no armazenamento da conta.'),
            style: TextStyle(
                color: Colors.white.withValues(alpha: 0.88),
                fontSize: 12.5,
                height: 1.4),
          ),
        ],
      ),
    );
  }

  Widget _seloBranco(String texto, IconData i) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(i, color: Colors.white, size: 16),
          const SizedBox(width: 6),
          Expanded(
            child: Text(trv(texto),
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }
}

class _CardAcao extends StatelessWidget {
  const _CardAcao({
    super.key,
    required this.icone,
    required this.gradiente,
    required this.titulo,
    required this.subtitulo,
    required this.selo,
    required this.seloCor,
    required this.onTap,
  });

  final IconData icone;
  final List<Color> gradiente;
  final String titulo;
  final String subtitulo;
  final String selo;
  final Color seloCor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: context.appSurface,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: gradiente.first.withValues(alpha: 0.28)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                BackupIcone(icone, gradiente, tamanho: 48),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(trv(titulo),
                          style: const TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w900,
                              height: 1.2)),
                      const SizedBox(height: 3),
                      Text(trv(subtitulo),
                          style: TextStyle(
                              fontSize: 12.5,
                              height: 1.35,
                              color: context.appTextSecondary)),
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 9, vertical: 4),
                        decoration: BoxDecoration(
                          color: seloCor.withValues(
                              alpha: context.isDarkMode ? 0.25 : 0.1),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(trv(selo),
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: seloCor)),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                Icon(Icons.chevron_right_rounded, color: context.appTextMuted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
