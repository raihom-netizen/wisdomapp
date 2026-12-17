// Retirada (resgate) moderna: 3 modos (Percentual / Tudo / Valor), data,
// conta de destino, observação, prévia colorida ao vivo («fica na aplicação»)
// e resumo final antes de gravar.
//
// A conta da prévia é só saldo − retirada. A gravação continua a MESMA
// (`InvestimentosRepo.resgatar` com `simularResgate`) — rendimento, IR e IOF
// seguem as regras de sempre.

import 'package:flutter/material.dart' hide showModalBottomSheet;
import 'package:controle_total_premium/widgets/sheet_com_voltar.dart';

import '../../constants/currency_formats.dart';
import '../../models/finance_account.dart';
import '../../theme/app_colors.dart';
import '../../theme/theme_context.dart';
import 'investimentos_calculo.dart';
import 'investimentos_ui_comum.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

enum ModoRetirada { percentual, tudo, valor }

const List<double> kPercentuaisRetirada = [10, 25, 50, 75, 100];

const Color kCorRetirada = Color(0xFFF97316);
const Color kCorFica = Color(0xFF16A34A);

/// Folga acima do saldo estimado: o banco às vezes paga alguns centavos a
/// mais. Até R$ 1,00 a mais é aceito e a diferença vira rendimento (mesma
/// regra do diálogo antigo: `simularResgate` → `excedente` → rendimento).
const double kFolgaRetirada = 1.00;

double _r2(double v) => (v * 100).round() / 100;

/// Prévia da retirada (só saldo − retirada).
class PreviaRetirada {
  const PreviaRetirada({required this.saldo, required this.retirada});
  final double saldo, retirada;

  bool get _acima => retirada > saldo + 0.004;

  /// Passou da folga: trava.
  bool get excede => retirada > saldo + kFolgaRetirada + 0.004;
  double get excesso => excede ? _r2(retirada - saldo) : 0;

  /// Dentro da folga: a diferença entra como rendimento extra do banco.
  double get extraBanco => _acima && !excede ? _r2(retirada - saldo) : 0;
  double get fica => _acima ? 0 : _r2(saldo - retirada);
  bool get zera => !excede && retirada > 0 && fica.abs() < 0.005;
  bool get valida => retirada > 0 && !excede;

  /// Fração retirada (0..1) para a barra.
  double get proporcao => saldo <= 0 ? (retirada > 0 ? 1 : 0) : (retirada / saldo).clamp(0.0, 1.0);
}

/// Valor da retirada conforme o modo. `saldo` = líquido estimado de hoje.
PreviaRetirada calcularPreviaRetirada({
  required double saldo,
  required ModoRetirada modo,
  double percentual = 0,
  double valor = 0,
}) {
  final s = _r2(saldo < 0 ? 0 : saldo);
  final double ret;
  switch (modo) {
    case ModoRetirada.tudo:
      ret = s;
    case ModoRetirada.percentual:
      final p = percentual < 0 ? 0.0 : percentual;
      ret = (p - 100).abs() < 0.0001 ? s : _r2(s * p / 100);
    case ModoRetirada.valor:
      ret = _r2(valor < 0 ? 0 : valor);
  }
  return PreviaRetirada(saldo: s, retirada: ret);
}

String _fmtPct(double v) {
  final s = v.toStringAsFixed(2).replaceAll('.', ',');
  if (s.endsWith(',00')) return s.substring(0, s.length - 3);
  if (s.endsWith('0')) return s.substring(0, s.length - 1);
  return s;
}

/// Abre a folha de retirada. `inv` é a aplicação como está (na edição, já
/// SEM o resgate que está sendo editado). Devolve o escolhido ou `null`.
Future<MovimentoEscolhido?> abrirRetirada(
  BuildContext context, {
  required String uid,
  required Investimento inv,
  IndicesBcb? idx,
  MovimentoInvestimento? inicial,
  String? contaIdInicial,
}) async {
  final contas = await contasParaInvestir(uid);
  if (!context.mounted) return null;
  return showModalBottomSheet<MovimentoEscolhido>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    constraints: const BoxConstraints(maxWidth: 620),
    builder: (_) => FolhaRetirada(inv: inv, idx: idx, contas: contas, inicial: inicial, contaIdInicial: contaIdInicial),
  );
}

class FolhaRetirada extends StatefulWidget {
  const FolhaRetirada({
    super.key,
    required this.inv,
    required this.contas,
    this.idx,
    this.inicial,
    this.contaIdInicial,
    this.hoje,
  });

  final Investimento inv;
  final IndicesBcb? idx;
  final List<FinanceAccount> contas;
  final MovimentoInvestimento? inicial;
  final String? contaIdInicial;

  /// Data inicial (testes); padrão = hoje em Brasília.
  final String? hoje;

  @override
  State<FolhaRetirada> createState() => _FolhaRetiradaState();
}

class _FolhaRetiradaState extends State<FolhaRetirada> {
  late ModoRetirada _modo = widget.inicial != null ? ModoRetirada.valor : ModoRetirada.percentual;
  double? _pctChip;
  final _pctCtrl = TextEditingController();
  late final _valorCtrl = TextEditingController(
      text: widget.inicial != null ? CurrencyFormats.formatBRLInput(widget.inicial!.valor) : '');
  late final _obsCtrl = TextEditingController(text: widget.inicial?.obs ?? '');
  late String _data = widget.inicial?.data ?? widget.hoje ?? hojeBrasilia();
  late String _contaId = () {
    final ids = widget.contas.map((c) => c.id).toSet();
    final pedido = widget.contaIdInicial;
    if (pedido != null) return ids.contains(pedido) ? pedido : '';
    if (ids.contains(widget.inv.contaId)) return widget.inv.contaId;
    return widget.contas.isEmpty ? '' : widget.contas.first.id;
  }();

  // Memos: a posição só é refeita quando a data muda; a simulação de IR só
  // quando data/valor mudam — nunca a cada rebuild.
  String _saldoData = '';
  double _saldo = 0;
  String _simChave = '';
  ResultadoResgate? _sim;

  double get _saldoDoDia {
    if (_saldoData != _data) {
      _saldoData = _data;
      _saldo = posicao(widget.inv, widget.idx, _data).liquido;
    }
    return _saldo;
  }

  ResultadoResgate? _simulacao(PreviaRetirada p) {
    if (!p.valida || widget.inv.manual) return null;
    final chave = '$_data|${p.retirada}';
    if (chave != _simChave) {
      _simChave = chave;
      _sim = simularResgate(widget.inv, widget.idx, _data, p.retirada);
    }
    return _sim;
  }

  @override
  void dispose() {
    _pctCtrl.dispose();
    _valorCtrl.dispose();
    _obsCtrl.dispose();
    super.dispose();
  }

  PreviaRetirada get _previa => calcularPreviaRetirada(
        saldo: _saldoDoDia,
        modo: _modo,
        percentual: _pctChip ?? lerNumero(_pctCtrl.text),
        valor: CurrencyFormats.parseBRLInput(_valorCtrl.text) ?? 0,
      );

  String get _nomeConta {
    if (_contaId.isEmpty) return 'Sem conta (só a carteira)';
    return widget.contas.where((c) => c.id == _contaId).firstOrNull?.displayName ?? '—';
  }

  Future<void> _confirmar() async {
    final p = _previa;
    if (!p.valida) return;
    final obs = _obsCtrl.text.trim();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(trv(widget.inicial != null ? tr('Salvar a retirada?') : tr('Confirmar a retirada?'))),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(trv(widget.inv.nomeExibicao), style: const TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            LinhaResumoRetirada('Data', dataBr(_data)),
            LinhaResumoRetirada('Entra na conta', _nomeConta),
            LinhaResumoRetirada('Saldo antes', brl(p.saldo)),
            LinhaResumoRetirada('Retirada', brl(p.retirada), cor: kCorRetirada),
            LinhaResumoRetirada('Fica na aplicação', brl(p.fica), cor: kCorFica),
            if (p.extraBanco > 0)
              LinhaResumoRetirada('Rendimento extra do banco', '+${brl(p.extraBanco)}', cor: kCorFica),
            if (obs.isNotEmpty) LinhaResumoRetirada('Observação', obs),
            if (p.zera)
              Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(tr('A aplicação fica zerada.'), style: TextStyle(fontWeight: FontWeight.w700)),
              ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Voltar'))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: kCorRetirada, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('Confirmar retirada')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final conta = widget.contas.where((c) => c.id == _contaId).firstOrNull;
    Navigator.of(context).pop(MovimentoEscolhido(p.retirada, _data, conta, tudo: _modo == ModoRetirada.tudo, obs: obs));
  }

  @override
  Widget build(BuildContext context) {
    final p = _previa;
    final sim = _simulacao(p);
    // Botões FIXOS no rodapé da folha (antes «Confirmar retirada» ficava fora
    // da tela até rolar); só o conteúdo acima rola.
    final botoes = Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
      child: Row(children: [
        Expanded(
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            onPressed: () => Navigator.of(context).pop(),
            child: Text(tr('Cancelar')),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          flex: 2,
          child: FilledButton.icon(
            key: const ValueKey('confirmar_retirada'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(50),
              backgroundColor: kCorRetirada,
              foregroundColor: Colors.white,
            ),
            onPressed: p.valida ? _confirmar : null,
            icon: const Icon(Icons.check_rounded),
            label: FittedBox(fit: BoxFit.scaleDown, child: Text(tr('Confirmar retirada'))),
          ),
        ),
      ]),
    );
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
       Flexible(
        child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _cabecalho(context),
          const SizedBox(height: 14),
          SegmentedButton<ModoRetirada>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(value: ModoRetirada.percentual, label: Text(tr('Percentual'))),
              ButtonSegment(value: ModoRetirada.tudo, label: Text(tr('Tudo'))),
              ButtonSegment(value: ModoRetirada.valor, label: Text(tr('Valor'))),
            ],
            selected: {_modo},
            onSelectionChanged: (s) => setState(() => _modo = s.first),
          ),
          const SizedBox(height: 14),
          _entradaDoModo(context, p),
          const SizedBox(height: 14),
          PreviaRetiradaCard(previa: p),
          if (sim != null) ...[
            const SizedBox(height: 10),
            _detalheImposto(context, sim),
          ],
          const SizedBox(height: 14),
          Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            ActionChip(
              avatar: const Icon(Icons.event_rounded, size: 18),
              label: Text(trv(_data == hojeBrasilia() ? 'Hoje' : dataBr(_data))),
              onPressed: () async {
                final r = await escolherData(context, _data);
                if (r != null) setState(() => _data = r);
              },
            ),
          ]),
          if (widget.contas.isNotEmpty) ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _contaId,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: tr('Entra na conta'),
                helperText: tr('Volta para o saldo da conta — não conta como receita.'),
              ),
              items: [
                for (final c in widget.contas)
                  DropdownMenuItem(value: c.id, child: Text(trv(c.displayName), overflow: TextOverflow.ellipsis)),
                DropdownMenuItem(value: '', child: Text(tr('Sem conta (só a carteira)'))),
              ],
              onChanged: (v) => setState(() => _contaId = v ?? ''),
            ),
          ],
          const SizedBox(height: 12),
          TextField(
            controller: _obsCtrl,
            maxLines: 2,
            minLines: 1,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(labelText: tr('Observação (opcional)')),
          ),
        ]),
        ),
       ),
        const Divider(height: 1),
        SafeArea(top: false, child: botoes),
      ]),
    );
  }

  Widget _cabecalho(BuildContext context) {
    return Row(children: [
      Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [kCorRetirada, Color(0xFFEF4444)]),
          borderRadius: BorderRadius.circular(14),
        ),
        child: const Icon(Icons.south_west_rounded, color: Colors.white),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(trv(widget.inicial != null ? tr('Editar retirada') : tr('Retirada (resgate)')),
              style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17, color: context.appDeepTitle)),
          Text(trv(widget.inv.nomeExibicao),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: context.appTextSecondary)),
        ]),
      ),
    ]);
  }

  Widget _entradaDoModo(BuildContext context, PreviaRetirada p) {
    switch (_modo) {
      case ModoRetirada.percentual:
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final v in kPercentuaisRetirada)
              ChoiceChip(
                label: Text(trv('${_fmtPct(v)}%')),
                selected: _pctChip == v,
                selectedColor: kCorRetirada.withValues(alpha: 0.22),
                onSelected: (_) => setState(() {
                  _pctChip = v;
                  _pctCtrl.text = _fmtPct(v);
                }),
              ),
          ]),
          const SizedBox(height: 10),
          TextField(
            key: const ValueKey('pct_livre'),
            controller: _pctCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: tr('Outro percentual'), suffixText: '%'),
            onChanged: (_) => setState(() => _pctChip = null),
          ),
        ]);
      case ModoRetirada.tudo:
        return Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: context.appAccentSurface(kCorRetirada, lightAlpha: 0.08, darkAlpha: 0.18),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(children: [
            const Icon(Icons.all_inclusive_rounded, color: kCorRetirada),
            const SizedBox(width: 10),
            Expanded(
              child: Text(tr('Retira o valor total da aplicação: {0}.', [brl(p.saldo)]),
                  style: TextStyle(fontWeight: FontWeight.w700, color: context.appTextPrimary)),
            ),
          ]),
        );
      case ModoRetirada.valor:
        return TextField(
          key: const ValueKey('valor_retirada'),
          controller: _valorCtrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: CurrencyFormats.brlInputFormatters,
          style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900),
          decoration: InputDecoration(
            labelText: tr('Valor que caiu na conta (líquido)'),
            prefixText: 'R\$ ',
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
            focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: kCorRetirada, width: 2)),
          ),
          onChanged: (_) => setState(() {}),
        );
    }
  }

  Widget _detalheImposto(BuildContext context, ResultadoResgate sim) => Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: context.appBorderSubtle),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          LinhaValor('Devolução do aplicado', brl(sim.principal)),
          LinhaValor('Rendimento líquido', brl(sim.rendimentoLiquido), cor: AppColors.financeReceita),
          if (sim.ir > 0.004) LinhaValor('IR retido', brl(sim.ir)),
          if (sim.iof > 0.004) LinhaValor('IOF retido', brl(sim.iof)),
          const AvisoEstimativa(),
        ]),
      );
}

/// Linha do resumo final: rótulo e valor quebram linha sem estourar (360 px).
class LinhaResumoRetirada extends StatelessWidget {
  const LinhaResumoRetirada(this.rotulo, this.valor, {super.key, this.cor});
  final String rotulo, valor;
  final Color? cor;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            flex: 5,
            child: Text(trv(rotulo), style: TextStyle(color: context.appTextSecondary, fontSize: 13.5)),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 6,
            child: Text(trv(valor),
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontWeight: cor != null ? FontWeight.w900 : FontWeight.w600,
                  fontSize: cor != null ? 15 : 13.5,
                  color: cor ?? context.appTextPrimary,
                )),
          ),
        ]),
      );
}

/// Prévia colorida: saldo atual → retirada → fica na aplicação, com barra.
class PreviaRetiradaCard extends StatelessWidget {
  const PreviaRetiradaCard({super.key, required this.previa});
  final PreviaRetirada previa;

  @override
  Widget build(BuildContext context) {
    final p = previa;
    final dark = context.isDarkMode;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: LinearGradient(
          colors: [
            context.appAccentSurface(AppColors.primary, lightAlpha: 0.08, darkAlpha: 0.22),
            context.appAccentSurface(kCorFica, lightAlpha: 0.08, darkAlpha: 0.20),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        border: Border.all(color: AppColors.primary.withValues(alpha: dark ? 0.35 : 0.18)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _linha(context, Icons.account_balance_wallet_rounded, 'Saldo atual', brl(p.saldo), AppColors.primary),
        _linha(context, Icons.remove_circle_rounded, 'Retirada', '− ${brl(p.retirada)}', kCorRetirada),
        const Divider(height: 14),
        Row(children: [
          const Icon(Icons.savings_rounded, color: kCorFica, size: 22),
          const SizedBox(width: 8),
          Expanded(
            child: Text(tr('Fica na aplicação'),
                style: TextStyle(fontWeight: FontWeight.w800, color: context.appTextPrimary)),
          ),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                trv(brl(p.excede ? 0 : p.fica)),
                key: const ValueKey('fica_valor'),
                style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 22, color: kCorFica),
              ),
            ),
          ),
        ]),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: SizedBox(
            height: 12,
            child: LayoutBuilder(builder: (context, c) {
              final w = c.maxWidth * p.proporcao;
              return Stack(children: [
                Positioned.fill(child: ColoredBox(color: kCorFica.withValues(alpha: dark ? 0.75 : 0.85))),
                Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  width: w,
                  child: ColoredBox(color: p.excede ? AppColors.error : kCorRetirada),
                ),
              ]);
            }),
          ),
        ),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(
            child: Text(tr('Retirada {0}%', [_fmtPct(p.proporcao * 100)]),
                style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: kCorRetirada)),
          ),
          Text(tr('Fica {0}%', [_fmtPct((1 - p.proporcao) * 100)]),
              style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: kCorFica)),
        ]),
        if (p.excede) ...[
          const SizedBox(height: 10),
          _aviso(context, Icons.block_rounded, AppColors.error,
              'Passa do saldo em ${brl(p.excesso)}. Diminua o valor — só cabe até ${brl(kFolgaRetirada)} a mais.'),
        ] else ...[
          if (p.extraBanco > 0) ...[
            const SizedBox(height: 10),
            _aviso(context, Icons.add_circle_rounded, kCorFica,
                '+${brl(p.extraBanco)} de rendimento extra do banco'),
          ],
          if (p.zera) ...[
            const SizedBox(height: 10),
            _aviso(context, Icons.info_rounded, const Color(0xFFF59E0B), 'A aplicação fica zerada.'),
          ],
        ],
      ]),
    );
  }

  Widget _linha(BuildContext context, IconData i, String r, String v, Color cor) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Icon(i, color: cor, size: 20),
          const SizedBox(width: 8),
          Expanded(child: Text(trv(r), style: TextStyle(color: context.appTextSecondary, fontWeight: FontWeight.w600))),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(trv(v), style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15.5, color: cor)),
            ),
          ),
        ]),
      );

  Widget _aviso(BuildContext context, IconData i, Color cor, String t) => Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: context.appAccentSurface(cor, lightAlpha: 0.12, darkAlpha: 0.25),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: cor.withValues(alpha: 0.5)),
        ),
        child: Row(children: [
          Icon(i, color: cor, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(trv(t), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5, color: context.appTextPrimary)),
          ),
        ]),
      );
}
