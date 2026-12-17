import 'package:flutter/material.dart';

import '../theme/theme_context.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// O que o usuário escolheu antes de gerar o PDF financeiro.
///
/// [modo]: `'analitico'` (todos os lançamentos, dia a dia, com subtotal) ou
/// `'sintetico'` (totais por categoria e por mês, sem a lista).
/// [soTipo]: `''` (receitas e despesas), `'receita'` ou `'despesa'`.
typedef PdfFinanceiroFormato = ({String modo, String soTipo});

/// Folha «Gerar PDF»: analítico ou sintético + receitas/despesas/ambos.
/// Usada no Financeiro, nos cards de Receitas/Despesas, no Relatórios e na
/// parte financeira do painel inicial (pedido de 14/11/2026).
Future<PdfFinanceiroFormato?> escolherFormatoPdfFinanceiro(
  BuildContext context, {
  String soTipoInicial = '',
  bool permitirEscolherTipo = true,
}) {
  return showModalBottomSheet<PdfFinanceiroFormato>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: context.appSurface,
    builder: (_) => _FormatoSheet(soTipoInicial: soTipoInicial, permitirEscolherTipo: permitirEscolherTipo),
  );
}

class _FormatoSheet extends StatefulWidget {
  const _FormatoSheet({required this.soTipoInicial, required this.permitirEscolherTipo});

  final String soTipoInicial;
  final bool permitirEscolherTipo;

  @override
  State<_FormatoSheet> createState() => _FormatoSheetState();
}

class _FormatoSheetState extends State<_FormatoSheet> {
  String _modo = 'analitico';
  late String _soTipo = widget.soTipoInicial;

  Widget _opcao({
    required String valor,
    required String titulo,
    required String texto,
    required IconData icone,
    required List<Color> cores,
  }) {
    final ativo = _modo == valor;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _modo = valor),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            gradient: ativo ? LinearGradient(colors: cores, begin: Alignment.topLeft, end: Alignment.bottomRight) : null,
            color: ativo ? null : cores.first.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: cores.first.withValues(alpha: ativo ? 0 : 0.35), width: 1.4),
            boxShadow: ativo
                ? [BoxShadow(color: cores.first.withValues(alpha: 0.35), blurRadius: 14, offset: const Offset(0, 6))]
                : null,
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(icone, color: ativo ? Colors.white : cores.first, size: 26),
              const Spacer(),
              Icon(ativo ? Icons.check_circle_rounded : Icons.circle_outlined,
                  color: ativo ? Colors.white : cores.first.withValues(alpha: 0.6), size: 20),
            ]),
            const SizedBox(height: 10),
            Text(trv(titulo),
                style: TextStyle(
                    fontSize: 16, fontWeight: FontWeight.w900, color: ativo ? Colors.white : context.appTextPrimary)),
            const SizedBox(height: 4),
            Text(trv(texto),
                style: TextStyle(
                    fontSize: 12, height: 1.3, color: ativo ? Colors.white70 : context.appTextSecondary)),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.paddingOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          // «Retornar» no topo, igual à prévia do PDF (pedido de 14/11/2026).
          OutlinedButton.icon(
            key: const ValueKey('pdf_formato_retornar'),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              minimumSize: const Size(0, 38),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.arrow_back_rounded, size: 18),
            label: Text(tr('Retornar'), style: TextStyle(fontWeight: FontWeight.w900)),
          ),
          const SizedBox(width: 12),
          const Icon(Icons.picture_as_pdf_rounded, color: Color(0xFFDC2626)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(tr('Gerar PDF'),
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: context.appTextPrimary)),
          ),
        ]),
        const SizedBox(height: 4),
        Text(tr('Escolha o formato do relatório.'),
            style: TextStyle(fontSize: 12.5, color: context.appTextSecondary)),
        const SizedBox(height: 14),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _opcao(
            valor: 'analitico',
            titulo: tr('Analítico'),
            texto: 'Todos os lançamentos, dia a dia, com subtotal e totais.',
            icone: Icons.view_list_rounded,
            cores: const [Color(0xFF4F46E5), Color(0xFF7C3AED)],
          ),
          const SizedBox(width: 10),
          _opcao(
            valor: 'sintetico',
            titulo: tr('Sintético'),
            texto: 'Resumo: totais por categoria e mês a mês, sem a lista.',
            icone: Icons.donut_large_rounded,
            cores: const [Color(0xFF0EA5E9), Color(0xFF0D9488)],
          ),
        ]),
        if (widget.permitirEscolherTipo) ...[
          const SizedBox(height: 16),
          Text(tr('O que entra'),
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: context.appTextPrimary)),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            segments: [
              ButtonSegment(value: '', label: Text(tr('Tudo')), icon: Icon(Icons.swap_vert_rounded)),
              ButtonSegment(value: 'receita', label: Text(tr('Receitas')), icon: Icon(Icons.south_west_rounded)),
              ButtonSegment(value: 'despesa', label: Text(tr('Despesas')), icon: Icon(Icons.north_east_rounded)),
            ],
            selected: {_soTipo},
            showSelectedIcon: false,
            onSelectionChanged: (s) => setState(() => _soTipo = s.first),
          ),
        ],
        const SizedBox(height: 18),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFFDC2626),
            minimumSize: const Size.fromHeight(52),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          ),
          onPressed: () => Navigator.pop(context, (modo: _modo, soTipo: _soTipo)),
          icon: const Icon(Icons.picture_as_pdf_rounded),
          label: Text(
            trv('Gerar PDF ${_modo == 'sintetico' ? 'sintético' : 'analítico'}'),
            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15),
          ),
        ),
      ]),
    );
  }
}
