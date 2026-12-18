import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../services/user_backup_format.dart';
import '../services/user_backup_service.dart';
import '../services/user_restore_service.dart';
import '../theme/theme_context.dart';
import '../widgets/backup_ui.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';
import 'package:controle_total_premium/l10n/erro_amigavel.dart';

typedef RestaurarBackupFn = Future<ResumoRestauro> Function(
  BackupLido backup,
  Set<String> chaves,
  bool incluirPerfil,
  ModoRestauro modo,
  void Function(BackupProgresso p) onProgresso,
  BackupCancelamento cancelamento,
);

enum _Passo { buscar, previa, progresso, concluido }

/// Restaurar dados de um arquivo de backup, em tela cheia:
/// 1 buscar arquivo → 2 prévia → 3 progresso (lotes, cancelável) → 4 resumo.
class RestoreDataScreen extends StatefulWidget {
  const RestoreDataScreen({
    super.key,
    required this.uid,
    this.backupParaTeste,
    this.nomeArquivoParaTeste,
    this.restaurarParaTeste,
  });

  /// Id do doc do usuário já resolvido (`firestoreUserDocIdForAppShell`).
  final String uid;

  @visibleForTesting
  final BackupLido? backupParaTeste;
  @visibleForTesting
  final String? nomeArquivoParaTeste;
  @visibleForTesting
  final RestaurarBackupFn? restaurarParaTeste;

  @override
  State<RestoreDataScreen> createState() => _RestoreDataScreenState();
}

class _RestoreDataScreenState extends State<RestoreDataScreen> {
  _Passo _passo = _Passo.buscar;
  BackupLido? _backup;
  String? _nomeArquivo;
  String? _erro;
  bool _lendo = false;

  Set<String> _selecionadas = {};
  bool _incluirPerfil = true;
  ModoRestauro _modo = ModoRestauro.soFaltantes;

  BackupCancelamento? _cancelamento;
  final ValueNotifier<BackupProgresso?> _progresso = ValueNotifier(null);
  ResumoRestauro? _resumo;

  @override
  void initState() {
    super.initState();
    final b = widget.backupParaTeste;
    if (b != null) _abrirPrevia(b, widget.nomeArquivoParaTeste ?? 'backup.json');
  }

  @override
  void dispose() {
    _cancelamento?.cancelar();
    _progresso.dispose();
    super.dispose();
  }

  void _abrirPrevia(BackupLido b, String nome) {
    _backup = b;
    _nomeArquivo = nome;
    _selecionadas = {for (final c in b.restauraveis) c.chave};
    _incluirPerfil = perfilParaRestaurar(b) != null;
    _passo = _Passo.previa;
  }

  Future<void> _buscarArquivo() async {
    setState(() {
      _erro = null;
      _lendo = true;
    });
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.any,
        allowMultiple: false,
        withData: true,
        dialogTitle: 'Escolha o arquivo de backup',
      );
      if (result == null || result.files.isEmpty) {
        setState(() => _lendo = false);
        return;
      }
      final file = result.files.first;
      final bytes = file.bytes;
      if (bytes == null || bytes.isEmpty) {
        setState(() {
          _lendo = false;
          _erro = kIsWeb
              ? 'Não foi possível ler o arquivo. Tente de novo ou use outro navegador.'
              : 'Arquivo vazio ou sem acesso.';
        });
        return;
      }
      final texto = utf8.decode(bytes, allowMalformed: true);
      final decod = await decodificarBackupJson(texto);
      final b = lerBackup(decod);
      if (!mounted) return;
      if (b == null) {
        setState(() {
          _lendo = false;
          _erro = 'Este arquivo não é um backup do WISDOMAPP. '
              'Escolha o .json exportado pelo app (ex.: wisdomapp-backup-2026-11-29.json '
              'ou, nos backups antigos, controle-total-backup-2025-02-18.json).';
        });
        return;
      }
      setState(() {
        _lendo = false;
        _abrirPrevia(b, file.name);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _lendo = false;
        _erro = 'Erro ao abrir o arquivo: ${erroAmigavel(e)}';
      });
    }
  }

  int get _totalSelecionado {
    final b = _backup;
    if (b == null) return 0;
    return _selecionadas.fold(0, (s, k) => s + b.contagem(k));
  }

  Future<void> _restaurar() async {
    final b = _backup;
    if (b == null) return;
    final cancel = BackupCancelamento();
    setState(() {
      _passo = _Passo.progresso;
      _cancelamento = cancel;
    });
    _progresso.value = null;
    try {
      final fn = widget.restaurarParaTeste ??
          (bk, chaves, perfil, modo, onP, c) => UserRestoreService().restaurar(
                widget.uid,
                bk,
                chaves: chaves,
                incluirPerfil: perfil,
                modo: modo,
                onProgresso: onP,
                cancelamento: c,
              );
      final r = await fn(b, Set.of(_selecionadas), _incluirPerfil, _modo,
          (p) => _progresso.value = p, cancel);
      if (!mounted) return;
      setState(() {
        _resumo = r;
        _passo = _Passo.concluido;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _passo = _Passo.previa;
        _erro = 'Erro ao restaurar: ${erroAmigavel(e)}';
      });
    }
  }

  void _retornar() {
    if (_passo == _Passo.progresso) {
      _cancelamento?.cancelar();
      return;
    }
    if (_passo == _Passo.previa && widget.backupParaTeste == null) {
      setState(() {
        _passo = _Passo.buscar;
        _backup = null;
      });
      return;
    }
    // `pop` (não `maybePop`): o PopScope desta tela chamaria _retornar de novo.
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final concluido = _passo == _Passo.concluido;
    return PopScope(
      canPop: _passo == _Passo.buscar || concluido,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _retornar();
      },
      child: Scaffold(
        key: const ValueKey('restaurar_tela'),
        body: Column(
          children: [
            BackupTopo(
              chaveRetornar: const ValueKey('restaurar_retornar'),
              titulo: trv(switch (_passo) {
                _Passo.buscar => 'Restaurar dados',
                _Passo.previa => 'Prévia do backup',
                _Passo.progresso => 'Restaurando…',
                _Passo.concluido => _resumo?.cancelado == true
                    ? 'Restauração interrompida'
                    : 'Dados recuperados!',
              }),
              subtitulo: trv(switch (_passo) {
                _Passo.buscar => 'Traga de volta os dados de um arquivo de backup.',
                _Passo.previa => 'Confira o que vai voltar antes de restaurar.',
                _Passo.progresso => 'Gravando em lotes, sem travar o app.',
                _Passo.concluido => 'Veja o resumo do que voltou para a sua conta.',
              }),
              icone: concluido
                  ? Icons.celebration_rounded
                  : Icons.settings_backup_restore_rounded,
              gradiente: concluido ? kGradBackupVerde : kGradBackupRoxo,
              onRetornar: _retornar,
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
                child: switch (_passo) {
                  _Passo.buscar => _buscarView(context),
                  _Passo.previa => _previaView(context),
                  _Passo.progresso => ValueListenableBuilder<BackupProgresso?>(
                      valueListenable: _progresso,
                      builder: (_, p, __) => BackupProgressoPainel(
                        progresso: p,
                        titulo: tr('Restaurando seus dados'),
                        gradiente: kGradBackupRoxo,
                        verboItens: 'conferidos',
                        onCancelar: () => _cancelamento?.cancelar(),
                      ),
                    ),
                  _Passo.concluido => _concluidoView(context),
                },
              ),
            ),
            if (_passo == _Passo.previa) _barraPrevia(context),
          ],
        ),
      ),
    );
  }

  // ---- Passo 1 -------------------------------------------------------------

  Widget _buscarView(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(22),
          child: InkWell(
            key: const ValueKey('restaurar_buscar'),
            onTap: _lendo ? null : _buscarArquivo,
            borderRadius: BorderRadius.circular(22),
            child: Ink(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: kGradBackupRoxo,
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(22),
                boxShadow: [
                  BoxShadow(
                    color: kGradBackupRoxo.last.withValues(alpha: 0.4),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Column(
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.22),
                      shape: BoxShape.circle,
                    ),
                    child: _lendo
                        ? const SizedBox(
                            width: 40,
                            height: 40,
                            child: CircularProgressIndicator(
                                color: Colors.white, strokeWidth: 3))
                        : const Icon(Icons.folder_open_rounded,
                            color: Colors.white, size: 40),
                  ),
                  const SizedBox(height: 14),
                  Text(trv(_lendo ? tr('Lendo o arquivo…') : tr('Buscar arquivo de backup')),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 19,
                          fontWeight: FontWeight.w900)),
                  const SizedBox(height: 6),
                  Text(
                    tr('No aparelho, no cartão ou no Google Drive'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.92),
                        fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (_erro != null) ...[
          const SizedBox(height: 16),
          BackupAviso(
              texto: trv(_erro!),
              icone: Icons.error_rounded,
              cor: const Color(0xFFDC2626)),
        ],
        const SizedBox(height: 18),
        const BackupSecao('Onde está o seu backup?'),
        BackupOpcaoCard(
          icone: Icons.download_rounded,
          gradiente: kGradBackupLaranja,
          titulo: tr('Pasta Downloads'),
          subtitulo: tr('Backups feitos pelo app ficam em Download › WisdomApp '
              '(ou na pasta que você escolheu).'),
          mostrarSelecao: false,
        ),
        BackupOpcaoCard(
          icone: Icons.add_to_drive_rounded,
          gradiente: kGradBackupDrive,
          titulo: tr('Google Drive'),
          subtitulo: tr('No seletor de arquivos, toque em ☰ e escolha «Drive».'),
          mostrarSelecao: false,
        ),
        BackupOpcaoCard(
          icone: Icons.description_rounded,
          gradiente: kGradBackupAzul,
          titulo: tr('Nome do arquivo'),
          subtitulo: tr('Começa com «wisdomapp-backup-» (ou «controle-total-backup-», '
              'nos backups antigos) e termina em .json.'),
          mostrarSelecao: false,
        ),
      ],
    );
  }

  // ---- Passo 2 -------------------------------------------------------------

  String get _dataBackup {
    final b = _backup;
    if (b == null || b.exportadoEm.isEmpty) return '—';
    final dt = DateTime.tryParse(b.exportadoEm)?.toLocal();
    if (dt == null) return b.exportadoEm;
    String d(int n) => n.toString().padLeft(2, '0');
    return '${d(dt.day)}/${d(dt.month)}/${dt.year} às ${d(dt.hour)}:${d(dt.minute)}';
  }

  Widget _previaView(BuildContext context) {
    final b = _backup!;
    final outraConta = b.uid != null &&
        b.uid!.isNotEmpty &&
        b.uid != widget.uid;
    final restauraveis = b.restauraveis;
    final fora = b.naoRestauraveis;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BackupCaixa(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const BackupIcone(Icons.event_available_rounded, kGradBackupAzul),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(tr('Backup de {0}', [_dataBackup]),
                            key: const ValueKey('restaurar_data'),
                            style: const TextStyle(
                                fontSize: 15.5, fontWeight: FontWeight.w900)),
                        const SizedBox(height: 2),
                        Text(trv(_nomeArquivo ?? ''),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 12, color: context.appTextMuted)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                trv(outraConta
                    ? tr('Conta: este backup veio de OUTRA conta. Os dados entram na conta que está aberta agora.')
                    : tr('Conta: a mesma que está aberta agora.')),
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: outraConta
                        ? const Color(0xFFD97706)
                        : context.appTextSecondary),
              ),
              if (b.versao < 2)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(tr('Formato antigo — lido normalmente.'),
                      style:
                          TextStyle(fontSize: 12, color: context.appTextMuted)),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        BackupSecao('O que vai voltar ($_totalSelecionado itens)'),
        if (restauraveis.isEmpty)
          const BackupAviso(
            texto: 'Este backup não tem dados que possam ser restaurados.',
            icone: Icons.info_rounded,
          ),
        LayoutBuilder(builder: (context, c) {
          final colunas = c.maxWidth >= 520 ? 3 : 2;
          const gap = 10.0;
          final w = (c.maxWidth - gap * (colunas - 1)) / colunas;
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              for (final col in restauraveis)
                SizedBox(width: w, child: _cardTipo(context, col.chave, b)),
            ],
          );
        }),
        if (perfilParaRestaurar(b) != null) ...[
          const SizedBox(height: 12),
          BackupOpcaoCard(
            key: const ValueKey('restaurar_perfil'),
            icone: Icons.person_rounded,
            gradiente: kGradBackupAzul,
            titulo: tr('Dados do perfil'),
            subtitulo: tr('Nome, telefone e preferências. Plano e licença não '
                'mudam.'),
            selecionado: _incluirPerfil,
            onTap: () => setState(() => _incluirPerfil = !_incluirPerfil),
          ),
        ],
        if (fora.isNotEmpty) ...[
          const SizedBox(height: 4),
          BackupAviso(
            texto: trv('Ficam só no arquivo (não voltam): '
                '${fora.keys.map(rotuloColecao).join(', ')}.'),
            icone: Icons.lock_rounded,
            cor: const Color(0xFF64748B),
          ),
        ],
        const SizedBox(height: 16),
        const BackupSecao('Itens que já existem na conta'),
        BackupOpcaoCard(
          key: const ValueKey('restaurar_modo_faltantes'),
          icone: Icons.merge_rounded,
          gradiente: kGradBackupVerde,
          titulo: tr('Juntar sem mexer no que já existe'),
          subtitulo: tr('Só volta o que está faltando. Recomendado.'),
          selecionado: _modo == ModoRestauro.soFaltantes,
          onTap: () => setState(() => _modo = ModoRestauro.soFaltantes),
        ),
        BackupOpcaoCard(
          key: const ValueKey('restaurar_modo_atualizar'),
          icone: Icons.sync_rounded,
          gradiente: kGradBackupLaranja,
          titulo: tr('Atualizar com o backup'),
          subtitulo: tr('Itens iguais (mesmo registro) recebem os valores do '
              'backup.'),
          selecionado: _modo == ModoRestauro.atualizar,
          onTap: () => setState(() => _modo = ModoRestauro.atualizar),
        ),
        BackupAviso(
          texto: trv('Nada é apagado: o backup se junta ao que já está na conta. '
              'Lançamentos feitos depois do backup continuam como estão.'),
          icone: Icons.shield_rounded,
          cor: Color(0xFF059669),
        ),
        if (_erro != null) ...[
          const SizedBox(height: 12),
          BackupAviso(
              texto: trv(_erro!),
              icone: Icons.error_rounded,
              cor: const Color(0xFFDC2626)),
        ],
      ],
    );
  }

  Widget _cardTipo(BuildContext context, String chave, BackupLido b) {
    final e = estiloColecao(chave);
    final sel = _selecionadas.contains(chave);
    final cor = e.gradiente.first;
    return Material(
      key: ValueKey('restaurar_tipo_$chave'),
      color: sel
          ? cor.withValues(alpha: context.isDarkMode ? 0.22 : 0.08)
          : context.appSurface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => setState(() {
          if (sel) {
            _selecionadas.remove(chave);
          } else {
            _selecionadas.add(chave);
          }
        }),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: sel ? cor : context.appTextMuted.withValues(alpha: 0.25),
              width: sel ? 2 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  BackupIcone(e.icone, e.gradiente, tamanho: 38),
                  const Spacer(),
                  Icon(
                    sel
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
                    color: sel ? cor : context.appTextMuted,
                    size: 22,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(trv('${b.contagem(chave)}'),
                  style: TextStyle(
                      fontSize: 22, fontWeight: FontWeight.w900, color: cor)),
              Text(trv(rotuloColecao(chave)),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w700, height: 1.2)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _barraPrevia(BuildContext context) {
    final n = _totalSelecionado;
    return Container(
      padding: EdgeInsets.fromLTRB(
          16, 12, 16, 12 + MediaQuery.paddingOf(context).bottom),
      decoration: BoxDecoration(
        color: context.appSurface,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 12,
            offset: const Offset(0, -3),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            flex: 2,
            child: BackupBotaoContorno(
              key: const ValueKey('restaurar_cancelar'),
              rotulo: tr('Cancelar'),
              icone: Icons.close_rounded,
              onPressed: _retornar,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 3,
            child: BackupBotao(
              key: const ValueKey('restaurar_confirmar'),
              rotulo: tr('Restaurar {0} itens', [n]),
              icone: Icons.restore_rounded,
              gradiente: kGradBackupRoxo,
              onPressed: n > 0 || _incluirPerfil ? _restaurar : null,
            ),
          ),
        ],
      ),
    );
  }

  // ---- Passo 4 -------------------------------------------------------------

  Widget _concluidoView(BuildContext context) {
    final r = _resumo!;
    final linhas = r.porColecao.entries
        .where((e) => e.value.gravados + e.value.jaExistiam + e.value.falhas > 0)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: r.cancelado ? kGradBackupLaranja : kGradBackupVerde,
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            children: [
              Icon(
                  r.cancelado
                      ? Icons.pause_circle_rounded
                      : Icons.check_circle_rounded,
                  color: Colors.white,
                  size: 44),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tr('{0} itens restaurados', [r.gravados]),
                        key: const ValueKey('restaurar_total'),
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 20,
                            fontWeight: FontWeight.w900)),
                    const SizedBox(height: 2),
                    Text(
                      trv([
                        if (r.jaExistiam > 0) '${r.jaExistiam} já estavam na conta',
                        if (r.falhas > 0) '${r.falhas} não foram aceitos',
                        if (r.cancelado) 'parado por você',
                        if (r.jaExistiam == 0 && r.falhas == 0 && !r.cancelado)
                          'tudo certo',
                      ].join(' · ')),
                      style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.92),
                          fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const BackupSecao('Resumo por tipo'),
        BackupCaixa(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Column(
            children: [
              if (r.perfilRestaurado || r.perfilErro != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      const BackupIcone(Icons.person_rounded, kGradBackupAzul,
                          tamanho: 36),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          trv(r.perfilRestaurado
                              ? tr('Dados do perfil restaurados')
                              : tr('Perfil não aceito ({0})', [r.perfilErro])),
                          style: const TextStyle(
                              fontSize: 14, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                ),
              for (final e in linhas)
                BackupLinhaColecao(
                  chave: e.key,
                  quantidade: e.value.gravados,
                  detalhe: [
                    if (e.value.jaExistiam > 0) '${e.value.jaExistiam} já existiam',
                    if (e.value.falhas > 0) '${e.value.falhas} recusados',
                  ].join(' · ').ifEmpty(null),
                ),
              if (linhas.isEmpty && !r.perfilRestaurado)
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(tr('Nada foi gravado.'),
                      style: TextStyle(color: context.appTextMuted)),
                ),
            ],
          ),
        ),
        if (r.falhas > 0) ...[
          const SizedBox(height: 12),
          BackupAviso(
            texto: trv('Alguns itens não foram aceitos pelo servidor (por exemplo, '
                'licença vencida ou dado de um módulo que a conta não tem). '
                'O resto foi restaurado.'),
            icone: Icons.warning_amber_rounded,
            cor: Color(0xFFD97706),
          ),
        ],
        const SizedBox(height: 20),
        BackupBotao(
          key: const ValueKey('restaurar_fim_retornar'),
          rotulo: tr('Retornar'),
          icone: Icons.arrow_back_rounded,
          gradiente: kGradBackupVerde,
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ],
    );
  }
}

extension on String {
  String? ifEmpty(String? alternativa) => isEmpty ? alternativa : this;
}
