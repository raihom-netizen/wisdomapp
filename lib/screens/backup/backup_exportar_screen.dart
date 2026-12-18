import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../services/backup_automatico_service.dart';
import '../../services/backup_destino.dart';
import '../../services/user_backup_format.dart';
import '../../services/user_backup_service.dart';
import '../../theme/theme_context.dart';
import '../../widgets/backup_ui.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';
import 'package:controle_total_premium/l10n/erro_amigavel.dart';

/// Opções de destino desta exportação.
enum DestinoExportacao { pasta, drive, compartilhar }

typedef ExportarBackupFn = Future<Map<String, dynamic>> Function(
  void Function(BackupProgresso p) onProgresso,
  BackupCancelamento cancelamento,
);

typedef SalvarBackupFn = Future<String?> Function(
  DestinoExportacao destino,
  String nome,
  String json,
);

enum _Etapa { destino, progresso, sucesso, erro }

/// «Fazer backup agora» em tela cheia: destino → progresso → sucesso.
class BackupExportarScreen extends StatefulWidget {
  const BackupExportarScreen({
    super.key,
    required this.uid,
    this.destinoInicial,
    this.iniciarJa = false,
    this.exportarParaTeste,
    this.salvarParaTeste,
  });

  final String uid;
  final DestinoExportacao? destinoInicial;

  /// Começa direto (veio do aviso do backup automático).
  final bool iniciarJa;

  @visibleForTesting
  final ExportarBackupFn? exportarParaTeste;
  @visibleForTesting
  final SalvarBackupFn? salvarParaTeste;

  @override
  State<BackupExportarScreen> createState() => _BackupExportarScreenState();
}

class _BackupExportarScreenState extends State<BackupExportarScreen> {
  _Etapa _etapa = _Etapa.destino;
  late DestinoExportacao _destino;
  BackupCancelamento? _cancelamento;
  final ValueNotifier<BackupProgresso?> _progresso = ValueNotifier(null);

  String? _json;
  String? _nome;
  String? _onde;
  Map<String, int> _contagens = const {};
  List<String> _puladas = const [];
  String? _erro;

  @override
  void initState() {
    super.initState();
    _destino = widget.destinoInicial ?? DestinoExportacao.pasta;
    if (!backupDriveDisponivel && _destino != DestinoExportacao.pasta) {
      _destino = DestinoExportacao.pasta;
    }
    if (widget.iniciarJa) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _iniciar();
      });
    }
  }

  @override
  void dispose() {
    _cancelamento?.cancelar();
    _progresso.dispose();
    super.dispose();
  }

  Future<void> _iniciar() async {
    final cancel = BackupCancelamento();
    setState(() {
      _etapa = _Etapa.progresso;
      _cancelamento = cancel;
      _erro = null;
    });
    _progresso.value = null;
    try {
      final exportar = widget.exportarParaTeste ??
          (onP, c) => UserBackupService()
              .exportUserData(widget.uid, onProgresso: onP, cancelamento: c);
      final data = await exportar((p) => _progresso.value = p, cancel);
      cancel.checar();
      final json = await codificarBackupJson(data);
      cancel.checar();
      final nome = nomeArquivoBackup(DateTime.now());
      final onde = await _salvar(_destino, nome, json);
      if (!mounted) return;
      if (onde == null) {
        // Usuário fechou o «Salvar em…» / compartilhamento.
        setState(() => _etapa = _Etapa.destino);
        _snack('Backup não salvo: o local não foi escolhido.');
        return;
      }
      final counts = <String, int>{};
      final rawCounts = data['counts'];
      if (rawCounts is Map) {
        for (final e in rawCounts.entries) {
          final n = e.value;
          if (n is num && n > 0) counts['${e.key}'] = n.toInt();
        }
      }
      final puladas = <String>[];
      final sk = data['skipped'];
      if (sk is List) {
        for (final s in sk) {
          if (s is Map) puladas.add('${s['colecao']}');
        }
      }
      setState(() {
        _json = json;
        _nome = nome;
        _onde = onde;
        _contagens = counts;
        _puladas = puladas;
        _etapa = _Etapa.sucesso;
      });
      if (widget.exportarParaTeste == null) {
        await BackupAutomaticoService.registrarBackupFeito(widget.uid,
            onde: onde, itens: _totalItens);
      }
    } on BackupCanceladoException {
      if (!mounted) return;
      setState(() => _etapa = _Etapa.destino);
      _snack('Backup cancelado.');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _etapa = _Etapa.erro;
        _erro = erroAmigavel(e);
      });
    }
  }

  Future<String?> _salvar(
      DestinoExportacao destino, String nome, String json) async {
    if (widget.salvarParaTeste != null) {
      return widget.salvarParaTeste!(destino, nome, json);
    }
    switch (destino) {
      case DestinoExportacao.pasta:
        if (kIsWeb) {
          return salvarBackupNaPasta(nome, json);
        }
        final ok = await salvarBackupEscolhendoLocal(nome, json);
        return ok ? 'Pasta escolhida no aparelho' : null;
      case DestinoExportacao.drive:
        final ok = await enviarBackupCompartilhando(nome, json);
        return ok ? 'Google Drive (pelo compartilhamento)' : null;
      case DestinoExportacao.compartilhar:
        final ok = await enviarBackupCompartilhando(nome, json);
        return ok ? 'Compartilhado' : null;
    }
  }

  int get _totalItens => _contagens.values.fold(0, (s, n) => s + n);

  void _snack(String t) {
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(trv(t))));
  }

  void _cancelar() {
    _cancelamento?.cancelar();
  }

  @override
  Widget build(BuildContext context) {
    final emProgresso = _etapa == _Etapa.progresso;
    return PopScope(
      canPop: !emProgresso,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && emProgresso) _cancelar();
      },
      child: Scaffold(
        key: const ValueKey('backup_exportar_tela'),
        body: Column(
          children: [
            BackupTopo(
              chaveRetornar: const ValueKey('backup_exportar_retornar'),
              titulo: trv(_etapa == _Etapa.sucesso
                  ? tr('Backup pronto!')
                  : tr('Fazer backup agora')),
              subtitulo: trv(_etapa == _Etapa.sucesso
                  ? tr('Uma cópia dos seus dados está guardada com você.')
                  : tr('Uma cópia de todos os seus dados num arquivo .json.')),
              icone: _etapa == _Etapa.sucesso
                  ? Icons.verified_rounded
                  : Icons.cloud_upload_rounded,
              gradiente:
                  _etapa == _Etapa.sucesso ? kGradBackupVerde : kGradBackupAzul,
              onRetornar: () {
                if (emProgresso) _cancelar();
                Navigator.of(context).maybePop();
              },
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
                child: switch (_etapa) {
                  _Etapa.destino => _destinoView(context),
                  _Etapa.progresso => ValueListenableBuilder<BackupProgresso?>(
                      valueListenable: _progresso,
                      builder: (_, p, __) => BackupProgressoPainel(
                        progresso: p,
                        titulo: tr('Copiando seus dados'),
                        onCancelar: _cancelar,
                      ),
                    ),
                  _Etapa.sucesso => _sucessoView(context),
                  _Etapa.erro => _erroView(context),
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _destinoView(BuildContext context) {
    final opcoes = <(DestinoExportacao, IconData, List<Color>, String, String)>[
      (
        DestinoExportacao.pasta,
        Icons.folder_rounded,
        kGradBackupLaranja,
        kIsWeb ? 'Baixar no computador' : 'Pasta do aparelho',
        kIsWeb
            ? 'O arquivo vai para a pasta de downloads do navegador.'
            : 'Você escolhe a pasta (Downloads, Documentos, cartão…).',
      ),
      if (backupDriveDisponivel)
        (
          DestinoExportacao.drive,
          Icons.add_to_drive_rounded,
          kGradBackupDrive,
          'Google Drive',
          'Abre o compartilhamento: toque em «Drive» e em «Salvar».',
        ),
      if (backupDriveDisponivel)
        (
          DestinoExportacao.compartilhar,
          Icons.share_rounded,
          kGradBackupRoxo,
          'Compartilhar',
          'Mandar para o e-mail, WhatsApp ou outro app.',
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const BackupSecao('Onde salvar'),
        for (final o in opcoes)
          BackupOpcaoCard(
            key: ValueKey('backup_destino_${o.$1.name}'),
            icone: o.$2,
            gradiente: o.$3,
            titulo: trv(o.$4),
            subtitulo: trv(o.$5),
            selecionado: _destino == o.$1,
            onTap: () => setState(() => _destino = o.$1),
          ),
        if (kIsWeb) ...[
          BackupAviso(
            texto: trv('Para guardar no Google Drive pelo computador: baixe o '
                'arquivo e arraste para drive.google.com.'),
            icone: Icons.add_to_drive_rounded,
            cor: Color(0xFF1A73E8),
          ),
          const SizedBox(height: 12),
        ],
        BackupAviso(
          texto: trv('Entram escalas, agenda, financeiro, metas, investimentos, '
              'progresso dos cursos e configurações. Fotos e PDFs continuam '
              'guardados no servidor (no arquivo vai só o registro deles).'),
          icone: Icons.inventory_2_rounded,
          cor: Color(0xFF059669),
        ),
        const SizedBox(height: 20),
        BackupBotao(
          key: const ValueKey('backup_exportar_iniciar'),
          rotulo: tr('Fazer backup agora'),
          icone: Icons.cloud_upload_rounded,
          onPressed: _iniciar,
        ),
      ],
    );
  }

  Widget _sucessoView(BuildContext context) {
    final tamanho = _json == null ? 0 : utf8.encode(_json!).length;
    final itens = _contagens.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: kGradBackupVerde),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Row(
            children: [
              const Icon(Icons.check_circle_rounded,
                  color: Colors.white, size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tr('{0} itens salvos', [_totalItens]),
                        key: const ValueKey('backup_sucesso_total'),
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 19,
                            fontWeight: FontWeight.w900)),
                    const SizedBox(height: 2),
                    Text(tr('Arquivo de {0}', [formatarTamanho(tamanho)]),
                        style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.92),
                            fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        BackupCaixa(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _info(context, Icons.place_rounded, 'Onde salvou', _onde ?? '—'),
              const SizedBox(height: 10),
              _info(context, Icons.description_rounded, 'Arquivo', _nome ?? '—'),
            ],
          ),
        ),
        const SizedBox(height: 14),
        const BackupSecao('O que tem no backup'),
        BackupCaixa(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Column(
            children: [
              if (itens.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(tr('Nenhum dado encontrado na conta.'),
                      style: TextStyle(color: context.appTextMuted)),
                ),
              for (final e in itens)
                BackupLinhaColecao(chave: e.key, quantidade: e.value),
            ],
          ),
        ),
        if (_puladas.isNotEmpty) ...[
          const SizedBox(height: 14),
          BackupAviso(
            texto: trv('Não deu para ler (ficaram de fora): '
                '${_puladas.map(rotuloColecao).join(', ')}. '
                'O resto foi salvo normalmente.'),
            icone: Icons.warning_amber_rounded,
            cor: const Color(0xFFD97706),
          ),
        ],
        const SizedBox(height: 20),
        if (_json != null && backupDriveDisponivel) ...[
          BackupBotao(
            key: const ValueKey('backup_sucesso_compartilhar'),
            rotulo: tr('Compartilhar / Drive'),
            icone: Icons.share_rounded,
            gradiente: kGradBackupDrive,
            onPressed: () => enviarBackupCompartilhando(_nome!, _json!),
          ),
          const SizedBox(height: 12),
        ],
        BackupBotaoContorno(
          key: const ValueKey('backup_sucesso_retornar'),
          rotulo: tr('Retornar'),
          icone: Icons.arrow_back_rounded,
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ],
    );
  }

  Widget _info(BuildContext context, IconData i, String rotulo, String valor) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(i, size: 20, color: context.appTextMuted),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(trv(rotulo),
                  style: TextStyle(fontSize: 12, color: context.appTextMuted)),
              Text(trv(valor),
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w700)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _erroView(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BackupAviso(
          texto: trv('Não foi possível fazer o backup: ${_erro ?? ''}'),
          icone: Icons.error_rounded,
          cor: const Color(0xFFDC2626),
        ),
        const SizedBox(height: 20),
        BackupBotao(
          rotulo: tr('Tentar de novo'),
          icone: Icons.refresh_rounded,
          onPressed: _iniciar,
        ),
        const SizedBox(height: 12),
        BackupBotaoContorno(
          rotulo: tr('Retornar'),
          icone: Icons.arrow_back_rounded,
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ],
    );
  }
}
