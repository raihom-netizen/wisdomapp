import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../services/backup_automatico_service.dart';
import '../../services/backup_destino.dart';
import '../../theme/theme_context.dart';
import '../../widgets/backup_ui.dart';
import 'backup_exportar_screen.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';
import 'package:controle_total_premium/l10n/erro_amigavel.dart';

/// Backup automático em tela cheia: liga/desliga, frequência, horário,
/// destino (pasta do aparelho / Google Drive), último backup e «Fazer agora».
class BackupAutomaticoScreen extends StatefulWidget {
  const BackupAutomaticoScreen({
    super.key,
    required this.uid,
    this.configParaTeste,
    this.pastaParaTeste,
  });

  final String uid;

  @visibleForTesting
  final ConfigBackup? configParaTeste;
  @visibleForTesting
  final String? pastaParaTeste;

  @override
  State<BackupAutomaticoScreen> createState() => _BackupAutomaticoScreenState();
}

class _BackupAutomaticoScreenState extends State<BackupAutomaticoScreen> {
  bool _carregando = true;
  bool _salvando = false;
  late ConfigBackup _cfg;
  bool _ativo = false;
  String _frequencia = 'daily';
  int _hora = 22;
  List<int> _dias = [1];
  String _destino = DestinoBackup.pasta;
  String? _pasta;

  bool get _teste => widget.configParaTeste != null;

  @override
  void initState() {
    super.initState();
    if (_teste) {
      _aplicar(widget.configParaTeste!, widget.pastaParaTeste);
    } else {
      _carregar();
    }
  }

  void _aplicar(ConfigBackup c, String? pasta) {
    _cfg = c;
    _ativo = c.ativo;
    _frequencia = c.frequencia;
    _hora = c.ultimaExecucao == null && !c.ativo ? 22 : c.hora;
    _dias = List.of(c.diasSemana);
    _destino = c.destino;
    if (!backupDriveDisponivel) _destino = DestinoBackup.pasta;
    _pasta = pasta;
    _carregando = false;
  }

  Future<void> _carregar() async {
    final c = await BackupAutomaticoService.carregar(widget.uid);
    final p = await BackupAutomaticoService.pastaLocal();
    if (!mounted) return;
    setState(() => _aplicar(c, p));
  }

  Future<void> _escolherPasta() async {
    final p = await escolherPastaBackup();
    if (p == null || !mounted) return;
    setState(() => _pasta = p);
  }

  Future<void> _salvar() async {
    setState(() => _salvando = true);
    try {
      if (!_teste) {
        await BackupAutomaticoService.salvarConfig(widget.uid, {
          'enabled': _ativo,
        // Escolha feita aqui pela própria pessoa (o padrão é desligado).
        'ativadoPeloUsuario': _ativo,
          'frequency': _frequencia,
          'dailyHour': _hora,
          'weeklyDays': _dias,
          'destino': _destino,
        });
        await BackupAutomaticoService.salvarPastaLocal(_pasta);
      }
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
        content: Text(trv(_ativo
            ? tr('Backup automático ligado: {0}.', [descreverFrequencia(_cfgAtual)])
            : tr('Backup automático desligado.'))),
      ));
      Navigator.of(context).maybePop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _salvando = false);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
          content: Text(trv('Erro ao salvar: ${erroAmigavel(e)}'))));
    }
  }

  ConfigBackup get _cfgAtual => ConfigBackup(
        ativo: _ativo,
        frequencia: _frequencia,
        hora: _hora,
        diasSemana: _dias,
        destino: _destino,
      );

  void _fazerAgora() {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => BackupExportarScreen(
        uid: widget.uid,
        destinoInicial: _destino == DestinoBackup.drive
            ? DestinoExportacao.drive
            : DestinoExportacao.pasta,
      ),
    ));
  }

  String get _textoPasta {
    if (kIsWeb) return 'O navegador salva na pasta de downloads.';
    if (!backupPastaSalvaSozinha) {
      return 'No iPhone o sistema pede o local a cada backup: na hora '
          'marcada aparece o aviso «Fazer agora».';
    }
    return _pasta == null
        ? 'Sem pasta escolhida: vai para Download › WisdomApp.'
        : 'Pasta: $_pasta';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: const ValueKey('backup_auto_tela'),
      body: Column(
        children: [
          BackupTopo(
            chaveRetornar: const ValueKey('backup_auto_retornar'),
            titulo: tr('Backup automático'),
            subtitulo: tr('O app faz a cópia sozinho, no dia e na hora que você '
                'escolher.'),
            icone: Icons.schedule_rounded,
            gradiente: const [Color(0xFF0D9488), Color(0xFF22D3EE)],
          ),
          Expanded(
            child: _carregando
                ? const Center(child: CircularProgressIndicator())
                : SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
                    child: _corpo(context),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _corpo(BuildContext context) {
    final ultimo = _cfg.ultimoBackupEm;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BackupCaixa(
          child: Row(
            children: [
              BackupIcone(
                  ultimo == null
                      ? Icons.history_toggle_off_rounded
                      : Icons.history_rounded,
                  ultimo == null ? kGradBackupLaranja : kGradBackupVerde),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      trv(ultimo == null
                          ? tr('Nenhum backup feito ainda')
                          : tr('Último backup: {0}', [formatarDataHoraBackup(ultimo)])),
                      key: const ValueKey('backup_auto_ultimo'),
                      style: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w900),
                    ),
                    if (_cfg.ultimoOnde != null)
                      Text(
                        trv([
                          if (_cfg.ultimosItens != null)
                            '${_cfg.ultimosItens} itens',
                          _cfg.ultimoOnde!,
                        ].join(' · ')),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 12.5, color: context.appTextMuted),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        BackupCaixa(
          padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
          child: Material(
            type: MaterialType.transparency,
            child: SwitchListTile(
            key: const ValueKey('backup_auto_switch'),
            contentPadding: EdgeInsets.zero,
            value: _ativo,
            onChanged: (v) => setState(() => _ativo = v),
            title: Text(tr('Ativar backup automático'),
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15.5)),
            subtitle: Text(trv(_ativo ? descreverFrequencia(_cfgAtual) : 'Desligado'),
                style: TextStyle(color: context.appTextSecondary)),
            ),
          ),
        ),
        AnimatedOpacity(
          duration: const Duration(milliseconds: 200),
          opacity: _ativo ? 1 : 0.45,
          child: IgnorePointer(
            ignoring: !_ativo,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 12),
                const BackupSecao('Frequência'),
                BackupOpcaoCard(
                  key: const ValueKey('backup_auto_diario'),
                  icone: Icons.today_rounded,
                  gradiente: kGradBackupAzul,
                  titulo: tr('Diário'),
                  subtitulo: tr('Uma cópia por dia, no horário escolhido.'),
                  selecionado: _frequencia == 'daily',
                  onTap: () => setState(() => _frequencia = 'daily'),
                ),
                BackupOpcaoCard(
                  key: const ValueKey('backup_auto_semanal'),
                  icone: Icons.date_range_rounded,
                  gradiente: kGradBackupRoxo,
                  titulo: tr('Semanal'),
                  subtitulo: tr('Nos dias da semana que você marcar.'),
                  selecionado: _frequencia == 'weekly',
                  onTap: () => setState(() => _frequencia = 'weekly'),
                  rodape: _frequencia == 'weekly'
                      ? Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final e in kDiasSemanaCurto.entries)
                              FilterChip(
                                label: Text(trv(e.value)),
                                selected: _dias.contains(e.key),
                                onSelected: (_) => setState(() {
                                  if (_dias.contains(e.key)) {
                                    if (_dias.length > 1) _dias.remove(e.key);
                                  } else {
                                    _dias = [..._dias, e.key]..sort();
                                  }
                                }),
                              ),
                          ],
                        )
                      : null,
                ),
                BackupCaixa(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Row(
                    children: [
                      const Icon(Icons.access_time_rounded),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(tr('A partir de'),
                            style: TextStyle(
                                fontSize: 15, fontWeight: FontWeight.w700)),
                      ),
                      DropdownButton<int>(
                        key: const ValueKey('backup_auto_hora'),
                        value: _hora,
                        underline: const SizedBox.shrink(),
                        items: [
                          for (var i = 0; i < 24; i++)
                            DropdownMenuItem(
                                value: i,
                                child: Text(trv('${i.toString().padLeft(2, '0')}:00'),
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w800))),
                        ],
                        onChanged: (v) => setState(() => _hora = v ?? _hora),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  tr('O backup roda quando o app estiver aberto depois desse '
                  'horário — no máximo uma vez por período.'),
                  style: TextStyle(fontSize: 12, color: context.appTextMuted),
                ),
                const SizedBox(height: 16),
                const BackupSecao('Onde salvar'),
                BackupOpcaoCard(
                  key: const ValueKey('backup_auto_destino_pasta'),
                  icone: Icons.folder_rounded,
                  gradiente: kGradBackupLaranja,
                  titulo: trv(kIsWeb ? tr('Downloads do computador') : tr('Pasta do aparelho')),
                  subtitulo: trv(_textoPasta),
                  selecionado: _destino == DestinoBackup.pasta,
                  onTap: () => setState(() => _destino = DestinoBackup.pasta),
                  rodape: _destino == DestinoBackup.pasta &&
                          backupPodeEscolherPasta
                      ? Align(
                          alignment: Alignment.centerLeft,
                          child: OutlinedButton.icon(
                            key: const ValueKey('backup_auto_escolher_pasta'),
                            onPressed: _escolherPasta,
                            icon: const Icon(Icons.drive_folder_upload_rounded),
                            label: Text(trv(_pasta == null
                                ? tr('Escolher pasta')
                                : tr('Trocar pasta'))),
                          ),
                        )
                      : null,
                ),
                if (backupDriveDisponivel)
                  BackupOpcaoCard(
                    key: const ValueKey('backup_auto_destino_drive'),
                    icone: Icons.add_to_drive_rounded,
                    gradiente: kGradBackupDrive,
                    titulo: tr('Google Drive'),
                    subtitulo: tr('Na hora marcada aparece o aviso «Fazer agora»: '
                        'um toque abre o compartilhamento e você escolhe «Drive».'),
                    selecionado: _destino == DestinoBackup.drive,
                    onTap: () => setState(() => _destino = DestinoBackup.drive),
                  )
                else
                  BackupAviso(
                    texto: trv('Para guardar no Google Drive pelo computador, '
                        'arraste o arquivo baixado para drive.google.com.'),
                    icone: Icons.add_to_drive_rounded,
                    cor: Color(0xFF1A73E8),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        BackupBotao(
          key: const ValueKey('backup_auto_salvar'),
          rotulo: trv(_salvando ? tr('Salvando…') : tr('Salvar')),
          icone: Icons.check_rounded,
          gradiente: const [Color(0xFF0D9488), Color(0xFF22D3EE)],
          onPressed: _salvando ? null : _salvar,
        ),
        const SizedBox(height: 12),
        BackupBotaoContorno(
          key: const ValueKey('backup_auto_fazer_agora'),
          rotulo: tr('Fazer backup agora'),
          icone: Icons.cloud_upload_rounded,
          onPressed: _fazerAgora,
        ),
      ],
    );
  }
}
