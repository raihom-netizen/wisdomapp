import 'package:flutter/material.dart' hide showDatePicker;
import 'package:flutter/services.dart';

import '../constants/currency_formats.dart';
import '../theme/theme_context.dart';
import '../utils/vendas_parcelamento.dart';
import 'brl_amount_text_field.dart';
import '../utils/date_picker_a11y.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

// Origem: Controle Total `screens/vendas/vendas_parcelamento_painel.dart`
// (b581b87b). Percentual: só dígitos e vírgula (no CT, `kMascaraDecimal`).
final List<TextInputFormatter> kMascaraDecimal = [
  FilteringTextInputFormatter.allow(RegExp(r'[0-9,]')),
];

/// Cores das parcelas na prévia (ciclo).
const _coresParcela = [
  Color(0xFF7C3AED),
  Color(0xFF2563EB),
  Color(0xFF0891B2),
  Color(0xFF16A34A),
  Color(0xFFEA580C),
  Color(0xFFDB2777),
];

String _brl(double v) => CurrencyFormats.formatBRL(v);
String _data(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
double _num(String t) => CurrencyFormats.parseBRLInput(t) ?? (double.tryParse(t.replaceAll(',', '.')) ?? 0);

/// PARCELAMENTO moderno (fiado / a prazo e cartão de crédito): nº de
/// parcelas, prazo e intervalo, entrada, acréscimo/desconto e a prévia ao
/// vivo em cards coloridos, com edição de uma parcela.
///
/// [cartao]: crédito na maquininha — sem entrada nem prazo (a operadora
/// cobra o cliente todo mês); o app registra À VISTA no Financeiro e as
/// parcelas só aparecem no recibo.
class VendasParcelamentoPainel extends StatefulWidget {
  const VendasParcelamentoPainel({
    super.key,
    required this.base,
    required this.config,
    required this.onChanged,
    this.cartao = false,
    this.cor = const Color(0xFF7C3AED),
    this.escolherData,
    this.simples = false,
  });

  /// Parte de um PAGAMENTO MISTO: sem «Entrada» e sem «Desconto» (o valor
  /// da parte já é o que falta).
  final bool simples;

  /// Total dos itens (antes do desconto desta tela).
  final double base;
  final VendasParcelamentoConfig config;
  final ValueChanged<VendasParcelamentoConfig> onChanged;
  final bool cartao;
  final Color cor;

  /// Calendário do app (null = o do Material).
  final Future<DateTime?> Function(BuildContext context, DateTime inicial, String titulo)? escolherData;

  @override
  State<VendasParcelamentoPainel> createState() => _VendasParcelamentoPainelState();
}

class _VendasParcelamentoPainelState extends State<VendasParcelamentoPainel> {
  late final _outro = TextEditingController(text: _ehRapido(widget.config.parcelas) ? '' : '${widget.config.parcelas}');
  late final _cadaDias = TextEditingController(
      text: const [0, 7, 15].contains(widget.config.intervaloDias) ? '' : '${widget.config.intervaloDias}');
  late final _entrada = TextEditingController(text: widget.config.entrada > 0 ? _fmt(widget.config.entrada) : '');
  late final _acrescimo = TextEditingController(text: widget.config.acrescimo > 0 ? _fmt(widget.config.acrescimo) : '');
  late final _desconto = TextEditingController(text: widget.config.desconto > 0 ? _fmt(widget.config.desconto) : '');

  static const _rapidos = [1, 2, 3, 4, 5, 6, 10, 12];
  static bool _ehRapido(int n) => _rapidos.contains(n);
  static String _fmt(double v) => v.toStringAsFixed(2).replaceAll('.', ',');

  VendasParcelamentoConfig get c => widget.config;

  @override
  void dispose() {
    for (final t in [_outro, _cadaDias, _entrada, _acrescimo, _desconto]) {
      t.dispose();
    }
    super.dispose();
  }

  /// Mudou algo que muda a divisão: as edições individuais saem.
  void _mudar(VendasParcelamentoConfig n, {bool manterEdicoes = false}) =>
      widget.onChanged(manterEdicoes ? n : n.copyWith(valoresEditados: const {}, datasEditadas: const {}));

  Future<DateTime?> _escolher(DateTime inicial, String titulo) async {
    final f = widget.escolherData;
    if (f != null) return f(context, inicial, titulo);
    return showDatePicker(
      context: context,
      initialDate: inicial,
      firstDate: DateTime(inicial.year - 1),
      lastDate: DateTime(inicial.year + 5),
      helpText: titulo,
    );
  }

  Widget _titulo(String t, IconData i, Color cor) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 8),
        child: Row(children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(color: cor.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(10)),
            child: Icon(i, size: 18, color: cor),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(trv(t), style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14.5, color: context.appTextPrimary)),
          ),
        ]),
      );

  Widget _chip(String rotulo, bool marcado, Color cor, VoidCallback onTap, {Key? key}) => ChoiceChip(
        key: key,
        label: Text(trv(rotulo)),
        selected: marcado,
        showCheckmark: false,
        selectedColor: cor,
        backgroundColor: cor.withValues(alpha: 0.08),
        side: BorderSide(color: cor.withValues(alpha: marcado ? 1 : 0.3)),
        labelStyle: TextStyle(fontWeight: FontWeight.w900, fontSize: 14.5, color: marcado ? Colors.white : context.appTextPrimary),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        onSelected: (_) => onTap(),
      );

  @override
  Widget build(BuildContext context) {
    final cor = widget.cor;
    final r = vendasCalcularParcelamento(widget.base, c);
    final n = c.n;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // 1) Nº de parcelas.
      _titulo('Em quantas vezes?', Icons.splitscreen_rounded, cor),
      Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        for (final k in _rapidos)
          _chip('$k×', n == k && _outro.text.isEmpty, cor, () {
            _outro.clear();
            _mudar(c.copyWith(parcelas: k));
          }, key: ValueKey('parcelas.$k')),
        SizedBox(
          width: 104,
          child: TextField(
            key: const ValueKey('parcelas.outro'),
            controller: _outro,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.next,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(2)],
            decoration: InputDecoration(
              isDense: true,
              labelText: tr('Outro'),
              suffixText: '×',
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onChanged: (v) {
              final k = int.tryParse(v) ?? 0;
              if (k >= 1) _mudar(c.copyWith(parcelas: k.clamp(1, VendasParcelamentoConfig.maxParcelas)));
            },
          ),
        ),
      ]),
      if ((int.tryParse(_outro.text) ?? 0) > VendasParcelamentoConfig.maxParcelas)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(tr('Máximo de {0} parcelas.', [VendasParcelamentoConfig.maxParcelas]),
              style: const TextStyle(color: Color(0xFFDC2626), fontWeight: FontWeight.w700, fontSize: 12)),
        ),

      if (!widget.cartao) ...[
        // 2) Prazo.
        _titulo('Prazo', Icons.event_repeat_rounded, const Color(0xFF0891B2)),
        OutlinedButton.icon(
          key: const ValueKey('parcelas.primeira'),
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48), alignment: Alignment.centerLeft),
          onPressed: () async {
            final semData = c.dataEntrada == null && c.entrada > 0;
            final d = await _escolher(c.primeira, semData ? 'Data da entrada' : '1º vencimento');
            if (d != null) _mudar(c.copyWith(primeira: DateTime(d.year, d.month, d.day, c.primeira.hour, c.primeira.minute)));
          },
          icon: const Icon(Icons.event_rounded),
          label: Text(trv('${c.dataEntrada == null && c.entrada > 0 ? 'Entrada em' : '1º vencimento'}: ${_data(c.primeira)}'),
              style: const TextStyle(fontWeight: FontWeight.w800)),
        ),
        if (n > 1) ...[
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            for (final op in const [VendasIntervalo.mensal, VendasIntervalo.quinzenal, VendasIntervalo.semanal])
              _chip(VendasIntervalo.rotulo(op), c.intervaloDias == op && _cadaDias.text.isEmpty, const Color(0xFF0891B2), () {
                _cadaDias.clear();
                _mudar(c.copyWith(intervaloDias: op));
              }, key: ValueKey('intervalo.$op')),
            SizedBox(
              width: 150,
              child: TextField(
                key: const ValueKey('intervalo.dias'),
                controller: _cadaDias,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.next,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(3)],
                decoration: InputDecoration(
                  isDense: true,
                  labelText: tr('A cada N dias'),
                  suffixText: 'dias',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onChanged: (v) {
                  final k = int.tryParse(v) ?? 0;
                  if (k >= 1) _mudar(c.copyWith(intervaloDias: k.clamp(1, 365)));
                },
              ),
            ),
          ]),
        ],

        // 3) Entrada.
        if (!widget.simples) ...[
        _titulo('Entrada (opcional)', Icons.savings_rounded, const Color(0xFF16A34A)),
        Row(children: [
          Expanded(
            child: TextField(
              key: const ValueKey('parcelas.entrada'),
              controller: _entrada,
              inputFormatters: c.entradaPct ? kMascaraDecimal : CurrencyFormats.brlInputFormatters,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                isDense: true,
                labelText: trv(c.entradaPct ? tr('Entrada (%)') : tr('Entrada (R\$)')),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onChanged: (v) => _mudar(c.copyWith(entrada: _num(v))),
            ),
          ),
          const SizedBox(width: 8),
          _chip('R\$', !c.entradaPct, const Color(0xFF16A34A), () => _mudar(c.copyWith(entradaPct: false))),
          const SizedBox(width: 6),
          _chip('%', c.entradaPct, const Color(0xFF16A34A), () => _mudar(c.copyWith(entradaPct: true))),
        ]),
        if (c.entrada > 0) ...[
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final f in const [('pix', 'Pix'), ('dinheiro', 'Dinheiro'), ('cartao_debito', 'Débito'), ('cartao_credito', 'Crédito')])
              _chip('Entrada no ${f.$2}', c.formaEntrada == f.$1, const Color(0xFF16A34A),
                  () => _mudar(c.copyWith(formaEntrada: f.$1), manterEdicoes: true)),
          ]),
        ],
        ],
      ],

      // 4) Acréscimo / desconto.
      if (n > 1) ...[
        _titulo(widget.cartao ? 'Acréscimo do cartão / maquininha (opcional)' : 'Acréscimo (opcional)',
            Icons.trending_up_rounded, const Color(0xFFEA580C)),
        TextField(
          key: const ValueKey('parcelas.acrescimo'),
          controller: _acrescimo,
          inputFormatters: c.acrescimoModo.emPct ? kMascaraDecimal : CurrencyFormats.brlInputFormatters,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          textInputAction: TextInputAction.next,
          decoration: InputDecoration(
            isDense: true,
            labelText: trv(c.acrescimoModo.emPct ? tr('Acréscimo (%)') : tr('Acréscimo (R\$)')),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
          onChanged: (v) => _mudar(c.copyWith(acrescimo: _num(v))),
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final m in VendasAcrescimoModo.values)
            _chip(m.rotulo, c.acrescimoModo == m, const Color(0xFFEA580C), () => _mudar(c.copyWith(acrescimoModo: m)),
                key: ValueKey('acrescimo.${m.name}')),
        ]),
        const SizedBox(height: 4),
        Text(
          trv(switch (c.acrescimoModo) {
            VendasAcrescimoModo.pctMes =>
              'Juros simples: total = valor parcelado × (1 + taxa × nº de parcelas). Ex.: 2% ao mês em 3× = +6%.',
            VendasAcrescimoModo.pctTotal => 'Uma vez só sobre o valor parcelado, dividido entre as parcelas.',
            VendasAcrescimoModo.rsTotal => 'Valor fixo somado ao total e dividido entre as parcelas.',
            VendasAcrescimoModo.rsMes => 'Valor somado em CADA parcela.',
          }),
          style: TextStyle(fontSize: 12, color: context.appTextSecondary),
        ),
      ],
      if (!widget.simples) ...[
      _titulo('Desconto (opcional)', Icons.local_offer_rounded, const Color(0xFFDB2777)),
      Row(children: [
        Expanded(
          child: TextField(
            key: const ValueKey('parcelas.desconto'),
            controller: _desconto,
            inputFormatters: c.descontoPct ? kMascaraDecimal : CurrencyFormats.brlInputFormatters,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textInputAction: TextInputAction.done,
            decoration: InputDecoration(
              isDense: true,
              labelText: trv(c.descontoPct ? tr('Desconto (%)') : tr('Desconto (R\$)')),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onChanged: (v) => _mudar(c.copyWith(desconto: _num(v))),
          ),
        ),
        const SizedBox(width: 8),
        _chip('R\$', !c.descontoPct, const Color(0xFFDB2777), () => _mudar(c.copyWith(descontoPct: false))),
        const SizedBox(width: 6),
        _chip('%', c.descontoPct, const Color(0xFFDB2777), () => _mudar(c.copyWith(descontoPct: true))),
      ]),
      ],

      // 5) Prévia.
      const SizedBox(height: 14),
      _resumo(r),
      if (!r.ok)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(trv(r.erro),
              key: const ValueKey('parcelas.erro'),
              style: const TextStyle(color: Color(0xFFDC2626), fontWeight: FontWeight.w800)),
        ),
      if (widget.cartao)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            trv(('💳 No Financeiro o cartão entra À VISTA (como hoje): a maquininha repassa. '
            'As parcelas abaixo são as do cliente na fatura e saem no recibo.')),
            style: TextStyle(fontSize: 12.5, height: 1.3, color: context.appTextSecondary, fontWeight: FontWeight.w600),
          ),
        ),
      const SizedBox(height: 8),
      for (var i = 0; i < r.plano.length; i++) _cardParcela(r.plano[i], i, r),
      if (c.valoresEditados.isNotEmpty || c.datasEditadas.isNotEmpty)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const ValueKey('parcelas.restaurar'),
            onPressed: () => _mudar(c),
            icon: const Icon(Icons.restart_alt_rounded),
            label: Text(tr('Voltar à divisão automática')),
          ),
        ),
      if (r.arredondou)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            tr('ℹ️ Os centavos que não dividem certo ficam na última parcela — a soma fecha exatamente o total.'),
            style: TextStyle(fontSize: 12, color: context.appTextSecondary),
          ),
        ),
    ]);
  }

  Widget _resumo(VendasParcelamentoResultado r) {
    final escuro = context.isDarkMode;
    Widget linha(String a, String b, {bool forte = false, Color? cor}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(children: [
            Expanded(child: Text(trv(a), style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w700))),
            Text(trv(b),
                style: TextStyle(
                    color: cor ?? Colors.white, fontWeight: forte ? FontWeight.w900 : FontWeight.w800, fontSize: forte ? 20 : 14)),
          ]),
        );
    return Container(
      key: const ValueKey('parcelas.resumo'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: escuro
              ? const [Color(0xFF312E81), Color(0xFF4C1D95)]
              : [widget.cor, Color.lerp(widget.cor, const Color(0xFF1E1B4B), 0.35)!],
        ),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(children: [
        linha('Total dos itens', _brl(r.base)),
        if (r.descontoValor > 0) linha('Desconto', '− ${_brl(r.descontoValor)}', cor: const Color(0xFFFBCFE8)),
        if (r.entradaValor > 0) linha('Entrada (agora)', _brl(r.entradaValor)),
        if (r.acrescimoValor > 0) linha('Acréscimo', '+ ${_brl(r.acrescimoValor)}', cor: const Color(0xFFFED7AA)),
        const Divider(color: Colors.white24, height: 14),
        linha(
          r.plano.where((p) => p.rotulo != 'Sinal').length > 1
              ? '${r.plano.where((p) => p.rotulo != 'Sinal').length}× · total final'
              : 'Total final',
          _brl(r.ok ? r.totalFinal : r.totalSemAcrescimo),
          forte: true,
        ),
      ]),
    );
  }

  Widget _cardParcela(VendaParcela p, int i, VendasParcelamentoResultado r) {
    final cor = p.rotulo == 'Sinal' ? const Color(0xFF16A34A) : _coresParcela[i % _coresParcela.length];
    final editada = c.valoresEditados.containsKey(p.numero) || c.datasEditadas.containsKey(p.numero);
    final podeEditar = !widget.cartao && p.rotulo != 'Sinal' && r.ok;
    final escuro = context.isDarkMode;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        key: ValueKey('parcela.${p.numero}'),
        color: cor.withValues(alpha: escuro ? 0.18 : 0.08),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: cor.withValues(alpha: 0.45), width: editada ? 2 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: podeEditar ? () => _editar(p) : null,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 12, 10),
            child: Row(children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: cor, borderRadius: BorderRadius.circular(12)),
                child: p.rotulo == 'Sinal'
                    ? const Icon(Icons.savings_rounded, color: Colors.white, size: 20)
                    : Text(trv('${p.rotulo == 'Sinal' ? '' : (r.plano.first.rotulo == 'Sinal' ? p.numero - 1 : p.numero)}'),
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(trv(p.rotulo == 'Sinal' ? 'Entrada' : p.rotulo),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontWeight: FontWeight.w900, color: context.appTextPrimary)),
                  Text(
                    trv(p.rotulo == 'Sinal'
                        ? 'Paga agora · ${_data(p.data)}'
                        : (widget.cartao ? 'Fatura de ${_data(p.data)}' : 'Vence ${_data(p.data)}')),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, color: context.appTextSecondary, fontWeight: FontWeight.w600),
                  ),
                  if (editada)
                    Text(tr('✏️ editada'), style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Color(0xFFEA580C))),
                ]),
              ),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(trv(_brl(p.valor)), style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16, color: context.appTextPrimary)),
                if (p.juros > 0)
                  Text(trv('+ ${_brl(p.juros)}'), style: const TextStyle(fontSize: 11.5, color: Color(0xFFEA580C), fontWeight: FontWeight.w700)),
              ]),
              if (podeEditar) ...[
                const SizedBox(width: 4),
                Icon(Icons.edit_rounded, size: 18, color: cor),
              ],
            ]),
          ),
        ),
      ),
    );
  }

  Future<void> _editar(VendaParcela p) async {
    final valor = TextEditingController(text: _fmt(p.valor));
    var data = p.data;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          title: Text(tr('Editar {0}', [p.rotulo])),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            BrlAmountTextField(
              key: const ValueKey('parcela.editar.valor'),
              controller: valor,
              labelText: tr('Valor da parcela'),
              textInputAction: TextInputAction.done,
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () async {
                final d = await _escolher(data, 'Vencimento');
                if (d != null) set(() => data = DateTime(d.year, d.month, d.day, data.hour, data.minute));
              },
              icon: const Icon(Icons.event_rounded),
              label: Text(tr('Vence {0}', [_data(data)])),
            ),
            const SizedBox(height: 8),
            Text(tr('As outras parcelas se ajustam para o total continuar o mesmo.'),
                style: TextStyle(fontSize: 12, color: ctx.appTextSecondary)),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Cancelar'))),
            FilledButton(
              key: const ValueKey('parcela.editar.ok'),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr('Aplicar')),
            ),
          ],
        ),
      ),
    );
    final v = CurrencyFormats.parseBRLInput(valor.text) ?? 0;
    // (sem dispose aqui: a animação de saída do diálogo ainda usa o campo)
    if (ok != true || !mounted) return;
    final valores = {...c.valoresEditados};
    final datas = {...c.datasEditadas};
    if (v > 0 && (v - p.valor).abs() >= 0.005) valores[p.numero] = v;
    if (data != p.data) datas[p.numero] = data;
    _mudar(c.copyWith(valoresEditados: valores, datasEditadas: datas), manterEdicoes: true);
  }
}
