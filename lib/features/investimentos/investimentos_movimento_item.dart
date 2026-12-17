// Lista de lançamentos (movimentos) de uma aplicação: item com botões
// VISÍVEIS «Editar» e «Excluir» e as regras puras de editar/excluir (o que
// vem do banco não mexe; o valor informado da manual acompanha a troca).
//
// Nada aqui calcula rendimento/IR: só troca o movimento na lista e desfaz o
// efeito que `InvestimentosRepo.aplicar/resgatar` já fazem no `valorAtual`.

import 'package:flutter/material.dart';

import '../../widgets/acoes_card.dart';
import '../../theme/theme_context.dart';
import 'investimentos_calculo.dart';
import 'investimentos_origem.dart';
import 'investimentos_ui_comum.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

const String kMotivoMovimentoDoBanco = 'Veio do banco, atualiza sozinho.';

/// `null` = pode editar/excluir; senão o motivo para mostrar.
String? motivoBloqueioMovimento(Investimento inv, MovimentoInvestimento m) {
  if (inv.automatico || m.origem == 'openfinance') return kMotivoMovimentoDoBanco;
  return null;
}

double _r2(double v) => (v * 100).round() / 100;

/// `valorAtual` da aplicação de valor informado depois de tirar o movimento
/// (o inverso do que aplicar/resgatar gravaram).
double valorAtualSemMovimento(Investimento inv, MovimentoInvestimento m) {
  final base = m.resgate ? inv.valorAtual + m.valor : inv.valorAtual - m.valor;
  return _r2(base < 0 ? 0 : base);
}

/// `valorAtual` depois de trocar `antigo` por um movimento novo
/// (`resgate` / `valor`) — mesma regra de aplicar/resgatar.
double valorAtualAposTrocar(Investimento inv, MovimentoInvestimento antigo, {required bool resgate, required double valor}) {
  // Sem travar no zero no meio do caminho (só no fim).
  final base = antigo.resgate ? inv.valorAtual + antigo.valor : inv.valorAtual - antigo.valor;
  final v = resgate ? base - valor : base + valor;
  return _r2(v < 0 ? 0 : v);
}

bool _mesmo(MovimentoInvestimento a, MovimentoInvestimento b) => a.id == b.id && a.data == b.data;

/// Lista sem o movimento.
List<MovimentoInvestimento> movimentosSem(Investimento inv, MovimentoInvestimento m) =>
    inv.movimentos.where((x) => !_mesmo(x, m)).toList();

/// Lista com `antigo` trocado por `novo` (mesma posição).
List<MovimentoInvestimento> movimentosTrocando(
        Investimento inv, MovimentoInvestimento antigo, MovimentoInvestimento novo) =>
    [for (final x in inv.movimentos) _mesmo(x, antigo) ? novo : x];

/// A aplicação como fica sem o movimento (para prévia e edição).
Investimento investimentoSem(Investimento inv, MovimentoInvestimento m) => inv.copyWith(
      movimentos: movimentosSem(inv, m),
      valorAtual: inv.manual ? valorAtualSemMovimento(inv, m) : inv.valorAtual,
    );

/// Um lançamento da aplicação: ícone, tipo, valor, data e — embaixo, sem
/// disputar a linha com o título — os botões «Editar» e «Excluir» (ou o
/// motivo de não poder mexer).
class MovimentoLinhaCard extends StatelessWidget {
  const MovimentoLinhaCard({
    super.key,
    required this.titulo,
    required this.valor,
    required this.data,
    required this.icone,
    required this.cor,
    this.detalhe = '',
    this.onEditar,
    this.onExcluir,
    this.bloqueadoMotivo,
  });

  final String titulo, data, detalhe;
  final double valor;
  final IconData icone;
  final Color cor;
  final VoidCallback? onEditar, onExcluir;
  final String? bloqueadoMotivo;

  @override
  Widget build(BuildContext context) {
    final bloqueado = bloqueadoMotivo != null;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 6),
      decoration: BoxDecoration(
        color: context.appAccentSurface(cor, lightAlpha: 0.05, darkAlpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cor.withValues(alpha: context.isDarkMode ? 0.35 : 0.22)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(color: cor.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(12)),
            child: Icon(icone, color: cor, size: 20),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(trv(titulo),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: context.appTextPrimary)),
              Text(trv([dataBr(data), if (detalhe.isNotEmpty) detalhe].join(' · ')),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: context.appTextMuted)),
            ]),
          ),
          const SizedBox(width: 8),
          Text(trv(brl(valor)), style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14.5, color: cor)),
        ]),
        const SizedBox(height: 4),
        if (!bloqueado && onEditar == null && onExcluir == null)
          const SizedBox(height: 4)
        else if (bloqueado)
          Padding(
            padding: const EdgeInsets.fromLTRB(0, 2, 4, 4),
            child: Row(children: [
              Icon(Icons.lock_outline_rounded, size: 15, color: context.appTextMuted),
              const SizedBox(width: 6),
              Expanded(
                child: Text(trv(bloqueadoMotivo!),
                    style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: context.appTextMuted)),
              ),
            ]),
          )
        else
          Wrap(alignment: WrapAlignment.end, spacing: 4, children: [
            AcaoCard.editar(onPressed: onEditar),
            AcaoCard.excluir(onPressed: onExcluir),
          ]),
      ]),
    );
  }
}
