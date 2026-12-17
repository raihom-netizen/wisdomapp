import 'package:flutter/material.dart';

import '../services/user_backup_format.dart';
import '../services/user_backup_service.dart';
import '../theme/theme_context.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// Peças visuais das telas de backup (exportar, automático, restaurar).

const List<Color> kGradBackupAzul = [Color(0xFF2563EB), Color(0xFF06B6D4)];
const List<Color> kGradBackupVerde = [Color(0xFF059669), Color(0xFF34D399)];
const List<Color> kGradBackupRoxo = [Color(0xFF7C3AED), Color(0xFFC084FC)];
const List<Color> kGradBackupLaranja = [Color(0xFFEA580C), Color(0xFFFBBF24)];
const List<Color> kGradBackupDrive = [Color(0xFF1A73E8), Color(0xFF34A853)];
const List<Color> kGradBackupRosa = [Color(0xFFDB2777), Color(0xFFF472B6)];

/// Ícone e cores de cada tipo de dado.
class EstiloColecao {
  const EstiloColecao(this.icone, this.gradiente);
  final IconData icone;
  final List<Color> gradiente;
}

EstiloColecao estiloColecao(String chave) {
  const ind = [Color(0xFF4F46E5), Color(0xFF818CF8)];
  const roxo = [Color(0xFF7C3AED), Color(0xFFA78BFA)];
  const verde = [Color(0xFF059669), Color(0xFF34D399)];
  const azul = [Color(0xFF2563EB), Color(0xFF60A5FA)];
  const laranja = [Color(0xFFEA580C), Color(0xFFFB923C)];
  const cinza = [Color(0xFF475569), Color(0xFF94A3B8)];
  const rosa = [Color(0xFFDB2777), Color(0xFFF472B6)];
  const ambar = [Color(0xFFD97706), Color(0xFFFBBF24)];
  const ciano = [Color(0xFF0891B2), Color(0xFF22D3EE)];
  const vermelho = [Color(0xFFDC2626), Color(0xFFF87171)];
  const marrom = [Color(0xFF92400E), Color(0xFFD97706)];
  if (chave == 'settings' || chave == 'prefs') {
    return const EstiloColecao(Icons.tune_rounded, cinza);
  }
  if (chave == 'locations') {
    return const EstiloColecao(Icons.place_rounded, ciano);
  }
  if (chave == 'scales' || chave == 'escala_padroes') {
    return const EstiloColecao(Icons.calendar_month_rounded, ind);
  }
  if (chave == 'reminders') {
    return const EstiloColecao(Icons.event_note_rounded, roxo);
  }
  if (chave == 'ocorrencias') {
    return const EstiloColecao(Icons.assignment_turned_in_rounded, laranja);
  }
  if (chave == 'finance_accounts') {
    return const EstiloColecao(Icons.account_balance_rounded, verde);
  }
  if (chave == 'transactions' || chave.startsWith('fixed_')) {
    return const EstiloColecao(Icons.receipt_long_rounded, verde);
  }
  if (chave.startsWith('goals')) return const EstiloColecao(Icons.flag_rounded, rosa);
  if (chave == 'investimentos') {
    return const EstiloColecao(Icons.trending_up_rounded, verde);
  }
  if (chave == 'finance_parceiros') {
    return const EstiloColecao(Icons.handshake_rounded, azul);
  }
  if (chave == 'course_progress') {
    return const EstiloColecao(Icons.school_rounded, ind);
  }
  if (chave == 'budgets' || chave == 'quotes') {
    return const EstiloColecao(Icons.request_quote_rounded, ambar);
  }
  if (chave == 'payments') {
    return const EstiloColecao(Icons.payments_rounded, vermelho);
  }
  if (chave == 'category_types') {
    return const EstiloColecao(Icons.category_rounded, marrom);
  }
  return const EstiloColecao(Icons.folder_rounded, cinza);
}

String rotuloColecao(String chave) => colecaoPorChave(chave)?.rotulo ?? chave;

String formatarTamanho(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1).replaceAll('.', ',')} MB';
}

/// Ícone quadrado em degradê.
class BackupIcone extends StatelessWidget {
  const BackupIcone(this.icone, this.gradiente, {super.key, this.tamanho = 46});
  final IconData icone;
  final List<Color> gradiente;
  final double tamanho;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: tamanho,
      height: tamanho,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: gradiente,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(tamanho * 0.3),
        boxShadow: [
          BoxShadow(
            color: gradiente.last.withValues(alpha: 0.35),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Icon(icone, color: Colors.white, size: tamanho * 0.52),
    );
  }
}

/// Topo das telas cheias: degradê, botão «Retornar» e título.
class BackupTopo extends StatelessWidget {
  const BackupTopo({
    super.key,
    required this.titulo,
    required this.subtitulo,
    required this.icone,
    this.gradiente = kGradBackupAzul,
    this.onRetornar,
    this.chaveRetornar,
  });

  final String titulo;
  final String subtitulo;
  final IconData icone;
  final List<Color> gradiente;
  final VoidCallback? onRetornar;
  final Key? chaveRetornar;

  @override
  Widget build(BuildContext context) {
    final topo = MediaQuery.paddingOf(context).top;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: gradiente,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(26)),
      ),
      padding: EdgeInsets.fromLTRB(16, topo + 10, 16, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextButton.icon(
            key: chaveRetornar,
            onPressed: onRetornar ?? () => Navigator.of(context).maybePop(),
            style: TextButton.styleFrom(
              foregroundColor: Colors.white,
              backgroundColor: Colors.white.withValues(alpha: 0.18),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14)),
            ),
            icon: const Icon(Icons.arrow_back_rounded, size: 20),
            label: Text(tr('Retornar'),
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.22),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.35)),
                ),
                child: Icon(icone, color: Colors.white, size: 26),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(trv(titulo),
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 21,
                            fontWeight: FontWeight.w900,
                            height: 1.15)),
                    const SizedBox(height: 4),
                    Text(trv(subtitulo),
                        style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.92),
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            height: 1.3)),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Card de opção (destino, frequência, modo): ícone em degradê, título forte,
/// subtítulo e marca de selecionado.
class BackupOpcaoCard extends StatelessWidget {
  const BackupOpcaoCard({
    super.key,
    required this.icone,
    required this.gradiente,
    required this.titulo,
    required this.subtitulo,
    this.selecionado = false,
    this.mostrarSelecao = true,
    this.onTap,
    this.rodape,
  });

  final IconData icone;
  final List<Color> gradiente;
  final String titulo;
  final String subtitulo;
  final bool selecionado;
  final bool mostrarSelecao;
  final VoidCallback? onTap;
  final Widget? rodape;

  @override
  Widget build(BuildContext context) {
    final cor = gradiente.first;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: selecionado
            ? cor.withValues(alpha: context.isDarkMode ? 0.22 : 0.08)
            : context.appSurface,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: selecionado
                    ? cor
                    : context.appTextMuted.withValues(alpha: 0.25),
                width: selecionado ? 2 : 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    BackupIcone(icone, gradiente),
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
                        ],
                      ),
                    ),
                    if (mostrarSelecao) ...[
                      const SizedBox(width: 8),
                      Icon(
                        selecionado
                            ? Icons.check_circle_rounded
                            : Icons.radio_button_unchecked_rounded,
                        color: selecionado ? cor : context.appTextMuted,
                        size: 24,
                      ),
                    ],
                  ],
                ),
                if (rodape != null) ...[
                  const SizedBox(height: 10),
                  rodape!,
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Botão grande em degradê.
class BackupBotao extends StatelessWidget {
  const BackupBotao({
    super.key,
    required this.rotulo,
    required this.icone,
    required this.onPressed,
    this.gradiente = kGradBackupAzul,
  });

  final String rotulo;
  final IconData icone;
  final VoidCallback? onPressed;
  final List<Color> gradiente;

  @override
  Widget build(BuildContext context) {
    final ativo = onPressed != null;
    return Opacity(
      opacity: ativo ? 1 : 0.5,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(16),
          child: Ink(
            height: 54,
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: gradiente),
              borderRadius: BorderRadius.circular(16),
              boxShadow: ativo
                  ? [
                      BoxShadow(
                        color: gradiente.last.withValues(alpha: 0.35),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ]
                  : null,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icone, color: Colors.white, size: 22),
                  const SizedBox(width: 8),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(trv(rotulo),
                          maxLines: 1,
                          style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w900,
                              fontSize: 15)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Botão secundário (contorno) do mesmo tamanho.
class BackupBotaoContorno extends StatelessWidget {
  const BackupBotaoContorno({
    super.key,
    required this.rotulo,
    required this.icone,
    required this.onPressed,
  });

  final String rotulo;
  final IconData icone;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 54,
      child: OutlinedButton.icon(
        onPressed: onPressed,
        icon: Icon(icone, size: 20),
        label: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(trv(rotulo),
              maxLines: 1,
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
        ),
        style: OutlinedButton.styleFrom(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
      ),
    );
  }
}

/// Título de seção dentro das telas.
class BackupSecao extends StatelessWidget {
  const BackupSecao(this.texto, {super.key});
  final String texto;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 8, 2, 10),
      child: Text(trv(texto.toUpperCase()),
          style: TextStyle(
              fontSize: 12,
              letterSpacing: 0.8,
              fontWeight: FontWeight.w900,
              color: context.appTextMuted)),
    );
  }
}

/// Aviso colorido (informação / atenção).
class BackupAviso extends StatelessWidget {
  const BackupAviso({
    super.key,
    required this.texto,
    this.icone = Icons.info_rounded,
    this.cor = const Color(0xFF2563EB),
  });

  final String texto;
  final IconData icone;
  final Color cor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cor.withValues(alpha: context.isDarkMode ? 0.18 : 0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: cor.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icone, color: cor, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Text(trv(texto),
                style: TextStyle(
                    fontSize: 13, height: 1.45, color: context.appTextSecondary)),
          ),
        ],
      ),
    );
  }
}

/// Progresso por coleção com barra e «Cancelar».
class BackupProgressoPainel extends StatelessWidget {
  const BackupProgressoPainel({
    super.key,
    required this.progresso,
    required this.titulo,
    required this.onCancelar,
    this.gradiente = kGradBackupAzul,
    this.verboItens = 'lidos',
  });

  final BackupProgresso? progresso;
  final String titulo;
  final VoidCallback? onCancelar;
  final List<Color> gradiente;
  final String verboItens;

  @override
  Widget build(BuildContext context) {
    final p = progresso;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        Center(
          child: SizedBox(
            width: 96,
            height: 96,
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox(
                  width: 96,
                  height: 96,
                  child: CircularProgressIndicator(
                    value: p?.fracao,
                    strokeWidth: 8,
                    color: gradiente.first,
                    backgroundColor: gradiente.first.withValues(alpha: 0.15),
                  ),
                ),
                Text(trv(p == null ? '…' : '${(p.fracao * 100).round()}%'),
                    style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                        color: gradiente.first)),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        Text(trv(titulo),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
        const SizedBox(height: 8),
        Text(
          trv(p == null ? tr('Preparando…') : tr('{0} · {1} de {2}', [p.rotulo, p.etapa, p.total])),
          key: const ValueKey('backup_progresso_texto'),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14, color: context.appTextSecondary),
        ),
        const SizedBox(height: 14),
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: LinearProgressIndicator(
            value: p?.fracao,
            minHeight: 10,
            color: gradiente.first,
            backgroundColor: gradiente.first.withValues(alpha: 0.15),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          trv(p == null ? '' : '${p.itens} itens $verboItens até agora'),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12.5, color: context.appTextMuted),
        ),
        const SizedBox(height: 16),
        const BackupAviso(
          texto: 'Pode usar o app enquanto isso: o trabalho é feito em partes, '
              'sem travar a tela.',
          icone: Icons.bolt_rounded,
          cor: Color(0xFF0891B2),
        ),
        const SizedBox(height: 20),
        BackupBotaoContorno(
          key: const ValueKey('backup_cancelar'),
          rotulo: tr('Cancelar'),
          icone: Icons.close_rounded,
          onPressed: onCancelar,
        ),
      ],
    );
  }
}

/// Linha «tipo de dado · quantidade» com ícone colorido.
class BackupLinhaColecao extends StatelessWidget {
  const BackupLinhaColecao({
    super.key,
    required this.chave,
    required this.quantidade,
    this.detalhe,
  });

  final String chave;
  final int quantidade;
  final String? detalhe;

  @override
  Widget build(BuildContext context) {
    final e = estiloColecao(chave);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          BackupIcone(e.icone, e.gradiente, tamanho: 36),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(trv(rotuloColecao(chave)),
                    style: const TextStyle(
                        fontSize: 14, fontWeight: FontWeight.w700)),
                if (detalhe != null)
                  Text(trv(detalhe!),
                      style: TextStyle(
                          fontSize: 12, color: context.appTextMuted)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(trv('$quantidade'),
              style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                  color: e.gradiente.first)),
        ],
      ),
    );
  }
}

/// Card de superfície simples com borda suave.
class BackupCaixa extends StatelessWidget {
  const BackupCaixa({super.key, required this.child, this.padding});
  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding ?? const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.appSurface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: context.appTextMuted.withValues(alpha: 0.2)),
      ),
      child: child,
    );
  }
}
