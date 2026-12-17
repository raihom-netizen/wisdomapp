import 'package:flutter/material.dart';

import '../constants/currency_formats.dart';
import '../constants/date_time_formats.dart';
import '../utils/parcelas_calculo.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// Prévia das parcelas: quanto e quando, antes de gravar.
/// ============================================================================
/// Pedido do dono (24/10/2026): ao parcelar, já mostrar os valores e os
/// vencimentos, e poder pôr acréscimo por parcela ou geral, em valor ou em
/// percentual.
///
/// A prévia existe porque parcelamento é onde a conta engana: «300 em 3x com
/// 10%» pode ser 110 por parcela ou 103,33 — depende de o acréscimo ser do
/// total ou de cada uma. Ver a lista pronta antes de gravar resolve a dúvida
/// sem ninguém precisar refazer a conta de cabeça.
class ParcelasPrevia extends StatelessWidget {
  const ParcelasPrevia({
    super.key,
    required this.plano,
    this.acrescimoCtrl,
    this.tipo = TipoAcrescimo.valor,
    this.base = BaseAcrescimo.total,
    this.onTipo,
    this.onBase,
    this.onTocarParcela,
    this.inicio = 1,
  });

  final PlanoParcelas plano;

  /// Primeira parcela que será criada (1 = o plano inteiro).
  final int inicio;

  /// Campo do acréscimo. Nulo = prévia só de leitura.
  final TextEditingController? acrescimoCtrl;
  final TipoAcrescimo tipo;
  final BaseAcrescimo base;
  final ValueChanged<TipoAcrescimo>? onTipo;
  final ValueChanged<BaseAcrescimo>? onBase;

  /// Tocar numa parcela — para a tela deixar ajustar a data, por exemplo.
  final void Function(Parcela)? onTocarParcela;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const roxo = Color(0xFF7C3AED);
    final exibidas = plano.aPartirDe(inicio);
    final soma = plano.somaDe(inicio);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        color: roxo.withValues(alpha: 0.05),
        border: Border.all(color: roxo.withValues(alpha: 0.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.view_week_rounded, color: roxo, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  trv('${exibidas.length} parcela'
                  '${exibidas.length == 1 ? '' : 's'}'
                  '${inicio > 1 ? ' (de ${plano.parcelas.length})' : ''}'),
                  style: const TextStyle(
                      fontWeight: FontWeight.w900, fontSize: 15, color: roxo),
                ),
              ),
              Text(
                CurrencyFormats.formatBRL(soma),
                style: const TextStyle(
                    fontWeight: FontWeight.w900, fontSize: 16, color: roxo),
              ),
            ],
          ),
          if (plano.temAcrescimo) ...[
            const SizedBox(height: 2),
            Align(
              alignment: Alignment.centerRight,
              child: Text(
                trv('${CurrencyFormats.formatBRL(plano.valorBase)} '
                '+ ${CurrencyFormats.formatBRL(plano.acrescimoTotal)} de acréscimo'
                '${inicio > 1 ? ' no plano todo' : ''}'),
                style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurfaceVariant),
              ),
            ),
          ],
          if (acrescimoCtrl != null) ...[
            const SizedBox(height: 12),
            _controlesAcrescimo(context, roxo),
          ],
          const SizedBox(height: 10),
          Divider(height: 1, color: roxo.withValues(alpha: 0.18)),
          const SizedBox(height: 6),
          // Lista preguiçosa só quando é longa: 24 parcelas montadas de uma
          // vez dentro de um formulário já pesado travam a rolagem.
          ...exibidas.take(36).map((p) => _linha(context, p, roxo)),
          if (exibidas.length > 36)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                tr('… e mais {0} parcelas', [exibidas.length - 36]),
                style: TextStyle(
                    fontSize: 11.5, color: scheme.onSurfaceVariant),
              ),
            ),
        ],
      ),
    );
  }

  Widget _controlesAcrescimo(BuildContext context, Color cor) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: acrescimoCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: tr('Acréscimo'),
                  prefixIcon: Icon(
                      tipo == TipoAcrescimo.percentual
                          ? Icons.percent_rounded
                          : Icons.attach_money_rounded,
                      size: 18,
                      color: cor),
                  isDense: true,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10)),
                ),
              ),
            ),
            const SizedBox(width: 8),
            SegmentedButton<TipoAcrescimo>(
              style: SegmentedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              segments: const [
                ButtonSegment(value: TipoAcrescimo.valor, label: Text('R\$')),
                ButtonSegment(
                    value: TipoAcrescimo.percentual, label: Text('%')),
              ],
              selected: {tipo},
              showSelectedIcon: false,
              onSelectionChanged: onTipo == null
                  ? null
                  : (s) => onTipo!(s.first),
            ),
          ],
        ),
        const SizedBox(height: 8),
        SegmentedButton<BaseAcrescimo>(
          style: SegmentedButton.styleFrom(
            visualDensity: VisualDensity.compact,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          segments: [
            ButtonSegment(
                value: BaseAcrescimo.total, label: Text(tr('No total'))),
            ButtonSegment(
                value: BaseAcrescimo.porParcela, label: Text(tr('Por parcela'))),
          ],
          selected: {base},
          showSelectedIcon: false,
          onSelectionChanged:
              onBase == null ? null : (s) => onBase!(s.first),
        ),
      ],
    );
  }

  Widget _linha(BuildContext context, Parcela p, Color cor) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTocarParcela == null ? null : () => onTocarParcela!(p),
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 2),
        child: Row(
          children: [
            Container(
              width: 42,
              padding: const EdgeInsets.symmetric(vertical: 2),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: cor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                trv(p.rotulo),
                style: TextStyle(
                    fontSize: 11, fontWeight: FontWeight.w800, color: cor),
              ),
            ),
            const SizedBox(width: 10),
            Icon(Icons.event_rounded, size: 14, color: scheme.onSurfaceVariant),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                DateTimeFormats.formatDate(p.vencimento),
                style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurfaceVariant),
              ),
            ),
            Text(
              CurrencyFormats.formatBRL(p.valor),
              style: const TextStyle(
                  fontSize: 13.5, fontWeight: FontWeight.w800),
            ),
          ],
        ),
      ),
    );
  }
}
