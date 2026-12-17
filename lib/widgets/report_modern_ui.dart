import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/theme_context.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// Peças visuais do módulo Relatórios — modelo do Controle Total
/// (`report_modern_ui.dart`), com as cores da marca WISDOMAPP (azul-marinho e
/// dourado) nos cards neutros. Só desenho — nenhum número é calculado aqui.

/// Paletas dos KPIs (do pé ao topo do degradê).
abstract final class ReportKpiCores {
  static const receitas = [Color(0xFF15803D), Color(0xFF22C55E)];
  static const despesas = [Color(0xFFB91C1C), Color(0xFFEF4444)];
  static const saldoPositivo = [Color(0xFF0F766E), Color(0xFF14B8A6)];
  static const saldoNegativo = [Color(0xFF9A3412), Color(0xFFF97316)];
  static const pendentes = [Color(0xFFB45309), Color(0xFFF59E0B)];
  static const categorias = [Color(0xFF6D28D9), Color(0xFFA855F7)];

  /// Marca WISDOMAPP: azul-marinho → azul.
  static const abertura = [AppColors.deepBlue, Color(0xFF1E3A8A)];

  /// Marca WISDOMAPP: azul-marinho → dourado.
  static const acumulado = [AppColors.deepBlue, Color(0xFFB8892B)];
  static const agenda = [Color(0xFF1D4ED8), Color(0xFF3B82F6)];
  static const ciano = [Color(0xFF0E7490), Color(0xFF06B6D4)];
  static const cinza = [Color(0xFF334155), Color(0xFF64748B)];
}

/// KPI moderno: degradê, ícone, rótulo e valor grande (cabe em 360 px).
/// Com [onTap] vira botão (chevron à direita) que abre a prévia da lista.
class ReportKpiCard extends StatelessWidget {
  const ReportKpiCard({
    super.key,
    required this.icone,
    required this.rotulo,
    required this.valor,
    required this.cores,
    this.detalhe,
    this.onTap,
  });

  final VoidCallback? onTap;
  final IconData icone;
  final String rotulo;
  final String valor;
  final List<Color> cores;

  /// Linha pequena embaixo do valor (ex.: «8 lançamentos»).
  final String? detalhe;

  @override
  Widget build(BuildContext context) {
    final escuro = context.isDarkMode;
    final raio = BorderRadius.circular(16);
    final conteudo = Padding(
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(children: [
            Container(
              padding: const EdgeInsets.all(5),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(9),
              ),
              child: Icon(icone, size: 16, color: Colors.white),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                trv(rotulo),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: Colors.white.withValues(alpha: 0.92),
                ),
              ),
            ),
            if (onTap != null)
              Icon(Icons.chevron_right_rounded,
                  size: 18, color: Colors.white.withValues(alpha: 0.9)),
          ]),
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              trv(valor),
              maxLines: 1,
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w900,
                color: Colors.white,
                letterSpacing: -0.2,
              ),
            ),
          ),
          if (detalhe != null && detalhe!.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              trv(detalhe!),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: Colors.white.withValues(alpha: 0.82),
              ),
            ),
          ],
        ],
      ),
    );
    return Semantics(
      label: trv('$rotulo: $valor'),
      button: onTap != null,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [cores.first, cores.last],
          ),
          borderRadius: raio,
          boxShadow: [
            BoxShadow(
              color: cores.first.withValues(alpha: escuro ? 0.35 : 0.28),
              blurRadius: 12,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: raio,
          child: onTap == null
              ? conteudo
              : InkWell(borderRadius: raio, onTap: onTap, child: conteudo),
        ),
      ),
    );
  }
}

/// Grade de KPIs: 2 colunas no celular, 3 no tablet, até 4 por linha na tela
/// larga (a sobra ímpar no celular ocupa a linha toda).
class ReportKpiGrid extends StatelessWidget {
  const ReportKpiGrid({super.key, required this.cards});

  final List<Widget> cards;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final w = c.maxWidth;
      final n = cards.length;
      var cols = w >= 900 ? 4 : (w >= 560 ? 3 : 2);
      if (cols > n) cols = n;
      if (cols < 1) cols = 1;
      const gap = 10.0;
      final largura = (w - gap * (cols - 1)) / cols;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (var i = 0; i < n; i++)
            SizedBox(
              width: (cols == 2 && n.isOdd && i == n - 1) ? w : largura,
              child: cards[i],
            ),
        ],
      );
    });
  }
}

/// Dois painéis lado a lado na tela larga; empilhados no celular.
class ReportDuasColunas extends StatelessWidget {
  const ReportDuasColunas({
    super.key,
    required this.esquerda,
    required this.direita,
    this.quebra = 900,
    this.espaco = 14,
  });

  final Widget esquerda;
  final Widget direita;
  final double quebra;
  final double espaco;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth < quebra) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [esquerda, SizedBox(height: espaco), direita],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: esquerda),
          SizedBox(width: espaco),
          Expanded(child: direita),
        ],
      );
    });
  }
}

/// Grade moderna e paginada (1 coluna no celular, 2 no tablet, 3 na tela
/// larga), com «Carregar mais» em lotes.
class ReportGradeCards<T> extends StatefulWidget {
  const ReportGradeCards({
    super.key,
    required this.itens,
    required this.item,
    this.lote = 60,
    this.grupo,
    this.cabecalho,
  });

  final List<T> itens;
  final Widget Function(T item) item;
  final int lote;

  /// Chave do grupo (ex.: o dia). Quando muda, entra [cabecalho] na largura
  /// toda antes dos cards do grupo (a lista já vem ordenada).
  final String Function(T item)? grupo;
  final Widget Function(String grupo, List<T> itensDoGrupo)? cabecalho;

  @override
  State<ReportGradeCards<T>> createState() => _ReportGradeCardsState<T>();
}

class _ReportGradeCardsState<T> extends State<ReportGradeCards<T>> {
  late int _limite = widget.lote;

  @override
  void didUpdateWidget(covariant ReportGradeCards<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.itens, widget.itens)) _limite = widget.lote;
  }

  @override
  Widget build(BuildContext context) {
    final total = widget.itens.length;
    final mostrados = total < _limite ? total : _limite;
    final resto = total - mostrados;
    return LayoutBuilder(builder: (context, c) {
      final w = c.maxWidth;
      final cols = w >= 1000 ? 3 : (w >= 620 ? 2 : 1);
      const gap = 12.0;
      final largura = (w - gap * (cols - 1)) / cols;
      final grupo = widget.grupo;
      final cab = widget.cabecalho;
      final filhos = <Widget>[];
      String? atual;
      for (var i = 0; i < mostrados; i++) {
        final it = widget.itens[i];
        if (grupo != null && cab != null) {
          final g = grupo(it);
          if (g != atual) {
            atual = g;
            final doGrupo =
                widget.itens.where((x) => grupo(x) == g).toList();
            filhos.add(SizedBox(width: w, child: cab(g, doGrupo)));
          }
        }
        filhos.add(SizedBox(
          width: largura,
          child: RepaintBoundary(child: widget.item(it)),
        ));
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(spacing: gap, runSpacing: gap, children: filhos),
          if (resto > 0)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Center(
                child: TextButton.icon(
                  onPressed: () => setState(() => _limite += widget.lote),
                  icon: const Icon(Icons.expand_more_rounded, size: 20),
                  label: Text(tr('Carregar mais ({0} restantes)', [resto])),
                ),
              ),
            ),
        ],
      );
    });
  }
}

/// Pílula de situação (Pago, Pendente, Próximo…).
class ReportStatusPilula extends StatelessWidget {
  const ReportStatusPilula(this.texto, this.cor, {super.key});

  final String texto;
  final Color cor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: cor.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: cor.withValues(alpha: 0.35)),
      ),
      child: Text(
        trv(texto),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
            fontSize: 10.5, fontWeight: FontWeight.w900, color: cor),
      ),
    );
  }
}

/// Card de item do relatório (lançamento ou compromisso): ícone colorido,
/// título, linha de detalhe, valor/horário em destaque, pílula de situação e
/// a fileira de ações (ícones coloridos — editar, excluir…) embaixo.
class ReportItemCard extends StatelessWidget {
  const ReportItemCard({
    super.key,
    required this.titulo,
    required this.cor,
    required this.acoes,
    this.icone = Icons.receipt_long_rounded,
    this.emoji,
    this.subtitulo = '',
    this.detalhe = '',
    this.valor = '',
    this.status,
    this.corStatus,
    this.onTap,
  });

  final String titulo;
  final String subtitulo;
  final String detalhe;
  final String valor;
  final IconData icone;
  final String? emoji;
  final Color cor;
  final String? status;
  final Color? corStatus;
  final List<Widget> acoes;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final escuro = context.isDarkMode;
    final superficie = escuro ? const Color(0xFF111827) : Colors.white;
    final raio = BorderRadius.circular(18);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: raio,
        onTap: onTap,
        child: Ink(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [superficie, cor.withValues(alpha: escuro ? 0.14 : 0.06)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: raio,
            border: Border.all(color: cor.withValues(alpha: 0.28)),
            boxShadow: [
              BoxShadow(
                color: cor.withValues(alpha: escuro ? 0.18 : 0.10),
                blurRadius: 12,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          padding: const EdgeInsets.fromLTRB(12, 12, 10, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                          colors: [cor, cor.withValues(alpha: 0.72)]),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: emoji != null
                        ? Text(trv(emoji!), style: const TextStyle(fontSize: 19))
                        : Icon(icone, color: Colors.white, size: 20),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          trv(titulo),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 14.5,
                            color: context.appTextPrimary,
                          ),
                        ),
                        if (subtitulo.isNotEmpty)
                          Text(
                            trv(subtitulo),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: cor,
                            ),
                          ),
                        if (detalhe.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              trv(detalhe),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                height: 1.3,
                                color: context.appTextSecondary,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (valor.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 118),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: Text(
                          trv(valor),
                          maxLines: 1,
                          style: TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 14.5,
                            color: cor,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  if (status != null && status!.isNotEmpty)
                    Flexible(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: ReportStatusPilula(status!, corStatus ?? cor),
                      ),
                    )
                  else
                    const Spacer(),
                  const SizedBox(width: 6),
                  Wrap(spacing: 4, runSpacing: 4, children: acoes),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
