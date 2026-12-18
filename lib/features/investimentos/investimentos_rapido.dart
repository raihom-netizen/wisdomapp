// Lançamento MANUAL prático: modelos prontos (3 toques: modelo → valor →
// salvar), folha rápida de aplicação, aplicar/resgatar direto do card e
// aporte mensal programado. Tudo grava pelo InvestimentosRepo (mesmo formato
// do bot) — nenhuma regra de cálculo mora aqui.

import 'package:flutter/material.dart' hide showModalBottomSheet;
import 'package:controle_total_premium/widgets/sheet_com_voltar.dart';

import '../../constants/currency_formats.dart';
import '../../constants/finance_bank_presets.dart';
import '../../models/finance_account.dart';
import '../../theme/app_colors.dart';
import '../../theme/theme_context.dart';
import '../../widgets/finance_bank_brand_thumb.dart';
import 'investimentos_calculo.dart';
import 'investimentos_origem.dart';
import 'investimentos_periodos.dart';
import 'investimentos_repo.dart';
import 'investimentos_retirada.dart';
import 'investimentos_ui_comum.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';
import 'package:controle_total_premium/l10n/erro_amigavel.dart';

/// Modelo pronto: preenche tipo, indexador, taxa (e o banco, quando é dele).
class ModeloAplicacao {
  const ModeloAplicacao({
    required this.id,
    required this.titulo,
    required this.subtitulo,
    required this.tipo,
    required this.indexador,
    this.taxa = 0,
    this.bancoPreset = '',
    this.liquidez = false,
    this.taxaEditavel = false,
  });
  final String id, titulo, subtitulo, tipo, indexador, bancoPreset;
  final double taxa;
  final bool liquidez;

  /// IPCA+/prefixado: a taxa muda a cada compra — a folha pede.
  final bool taxaEditavel;

  FinanceBankPreset? get preset => bancoPreset.isEmpty ? null : financeBankPresetById(bancoPreset);
  Color get cor => preset?.color1 ?? kCorPorTipo[tipo] ?? AppColors.primary;
}

const List<ModeloAplicacao> kModelosAplicacao = [
  ModeloAplicacao(
      id: 'cx_nubank',
      titulo: 'Caixinha Nubank',
      subtitulo: '100% do CDI',
      tipo: 'caixinha',
      indexador: 'cdi',
      taxa: 100,
      bancoPreset: 'nubank',
      liquidez: true),
  ModeloAplicacao(
      id: 'cx_inter',
      titulo: 'Porquinho Inter',
      subtitulo: '100% do CDI',
      tipo: 'caixinha',
      indexador: 'cdi',
      taxa: 100,
      bancoPreset: 'inter',
      liquidez: true),
  ModeloAplicacao(
      id: 'cx_picpay',
      titulo: 'Cofrinho PicPay',
      subtitulo: '100% do CDI',
      tipo: 'caixinha',
      indexador: 'cdi',
      taxa: 100,
      bancoPreset: 'picpay',
      liquidez: true),
  ModeloAplicacao(
      id: 'cx_mp',
      titulo: 'Reserva Mercado Pago',
      subtitulo: '100% do CDI',
      tipo: 'caixinha',
      indexador: 'cdi',
      taxa: 100,
      bancoPreset: 'mercadopago',
      liquidez: true),
  ModeloAplicacao(
      id: 'cdb100',
      titulo: 'CDB 100% CDI',
      subtitulo: 'liquidez diária',
      tipo: 'cdb',
      indexador: 'cdi',
      taxa: 100,
      liquidez: true,
      taxaEditavel: true),
  ModeloAplicacao(
      id: 'cdb110',
      titulo: 'CDB 110% CDI',
      subtitulo: 'no vencimento',
      tipo: 'cdb',
      indexador: 'cdi',
      taxa: 110,
      taxaEditavel: true),
  ModeloAplicacao(
      id: 'lci',
      titulo: 'LCI',
      subtitulo: '90% do CDI · isenta de IR',
      tipo: 'lci',
      indexador: 'cdi',
      taxa: 90,
      taxaEditavel: true),
  ModeloAplicacao(
      id: 'lca',
      titulo: 'LCA',
      subtitulo: '90% do CDI · isenta de IR',
      tipo: 'lca',
      indexador: 'cdi',
      taxa: 90,
      taxaEditavel: true),
  ModeloAplicacao(
      id: 'tes_selic',
      titulo: 'Tesouro Selic',
      subtitulo: 'Selic · liquidez diária',
      tipo: 'tesouro_selic',
      indexador: 'selic',
      liquidez: true),
  ModeloAplicacao(
      id: 'tes_ipca',
      titulo: 'Tesouro IPCA+',
      subtitulo: 'IPCA + taxa',
      tipo: 'tesouro_ipca',
      indexador: 'ipca',
      taxa: 6,
      taxaEditavel: true),
  ModeloAplicacao(
      id: 'tes_pre',
      titulo: 'Tesouro Prefixado',
      subtitulo: 'taxa ao ano',
      tipo: 'tesouro_prefixado',
      indexador: 'pre',
      taxa: 12,
      taxaEditavel: true),
  ModeloAplicacao(
      id: 'poup',
      titulo: 'Poupança',
      subtitulo: 'regra oficial',
      tipo: 'poupanca',
      indexador: 'poupanca',
      liquidez: true),
  ModeloAplicacao(id: 'acoes', titulo: 'Ações', subtitulo: 'valor informado', tipo: 'acoes', indexador: 'manual'),
  ModeloAplicacao(id: 'fii', titulo: 'FIIs', subtitulo: 'valor informado', tipo: 'fii', indexador: 'manual'),
  ModeloAplicacao(
      id: 'prev', titulo: 'Previdência', subtitulo: 'PGBL / VGBL', tipo: 'previdencia', indexador: 'manual'),
];

/// Modelo «genérico» de um tipo (texto rápido / importação).
ModeloAplicacao modeloDoTipo(String tipo, {String indexador = '', double? taxa}) {
  final info = infoTipo(tipo);
  final ix = indexador.isNotEmpty ? indexador : info.indexador;
  return ModeloAplicacao(
    id: 'tipo_$tipo',
    titulo: info.rotulo,
    subtitulo: '',
    tipo: tipo,
    indexador: ix,
    taxa: taxa ?? (ix == 'cdi' ? 100 : 0),
    liquidez: tipo == 'caixinha' || tipo == 'poupanca' || tipo == 'tesouro_selic',
    taxaEditavel: ix == 'cdi' || ix == 'ipca' || ix == 'pre',
  );
}

/// Bancos das contas do Financeiro (atalhos com logo).
List<FinanceBankPreset> bancosDasContas(List<FinanceAccount> contas) {
  final vistos = <String>{};
  final out = <FinanceBankPreset>[];
  for (final c in contas) {
    final p = c.preset;
    if (p == null || p.id.startsWith('outro_') || p.id == 'cofre_pessoal') continue;
    if (vistos.add(p.id)) out.add(p);
  }
  return out;
}

String _fmtTaxa(double v) => v.toString().replaceAll('.', ',').replaceAll(RegExp(r',0$'), '');

/// Folha «Nova aplicação» já preenchida pelo modelo. Devolve `true` ao salvar.
Future<bool> abrirAplicacaoRapida(
  BuildContext context, {
  required String uid,
  required String uidDoc,
  required ModeloAplicacao modelo,
  double? valor,
  String? data,
  String? banco,
}) async {
  final contas = await contasParaInvestir(uid);
  if (!context.mounted) return false;
  final r = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (ctx) => _FolhaAplicacao(
      uid: uid,
      uidDoc: uidDoc,
      modelo: modelo,
      contas: contas,
      valorInicial: valor,
      dataInicial: data,
      bancoInicial: banco,
    ),
  );
  return r == true;
}

class _FolhaAplicacao extends StatefulWidget {
  const _FolhaAplicacao({
    required this.uid,
    required this.uidDoc,
    required this.modelo,
    required this.contas,
    this.valorInicial,
    this.dataInicial,
    this.bancoInicial,
  });
  final String uid, uidDoc;
  final ModeloAplicacao modelo;
  final List<FinanceAccount> contas;
  final double? valorInicial;
  final String? dataInicial, bancoInicial;

  @override
  State<_FolhaAplicacao> createState() => _FolhaAplicacaoState();
}

class _FolhaAplicacaoState extends State<_FolhaAplicacao> {
  late final _valor = TextEditingController(
      text: (widget.valorInicial ?? 0) > 0 ? CurrencyFormats.formatBRLInput(widget.valorInicial!) : '');
  late final _taxa = TextEditingController(text: _fmtTaxa(widget.modelo.taxa));
  late String _data = widget.dataInicial ?? hojeBrasilia();
  late String _banco =
      widget.bancoInicial?.trim().isNotEmpty == true ? widget.bancoInicial!.trim() : (widget.modelo.preset?.name ?? '');
  String _contaId = '';
  bool _repetir = false;
  bool _salvando = false;

  late final List<FinanceBankPreset> _atalhos = () {
    final l = bancosDasContas(widget.contas);
    final p = widget.modelo.preset ?? presetDoBancoPorNome(_banco);
    if (p != null && !l.any((x) => x.id == p.id)) l.insert(0, p);
    return l;
  }();

  @override
  void initState() {
    super.initState();
    _contaId = _contaDoBanco(_banco)?.id ?? (widget.contas.isEmpty ? '' : widget.contas.first.id);
  }

  @override
  void dispose() {
    _valor.dispose();
    _taxa.dispose();
    super.dispose();
  }

  FinanceAccount? _contaDoBanco(String banco) {
    final p = presetDoBancoPorNome(banco);
    if (p == null) return null;
    return widget.contas.where((c) => c.preset?.id == p.id).firstOrNull;
  }

  Future<void> _salvar() async {
    final valor = CurrencyFormats.parseBRLInput(_valor.text) ?? 0;
    if (valor <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Informe o valor aplicado.'))));
      return;
    }
    final m = widget.modelo;
    final conta = widget.contas.where((c) => c.id == _contaId).firstOrNull;
    final manual = m.indexador == 'manual';
    final taxa = manual || m.indexador == 'poupanca' ? 0.0 : (m.taxaEditavel ? lerNumero(_taxa.text) : m.taxa);
    final nomeBanco = _banco.trim();
    final inv = Investimento(
      nome: [infoTipo(m.tipo).rotulo.split(' / ').first, if (nomeBanco.isNotEmpty) nomeBanco].join(' · '),
      tipo: m.tipo,
      indexadorGravado: m.indexador,
      taxa: taxa,
      banco: nomeBanco,
      contaId: conta?.id ?? '',
      contaNome: conta?.displayName ?? '',
      liquidezDiaria: m.liquidez,
      valorAtual: manual ? valor : 0,
      valorAtualEm: manual ? hojeBrasilia() : '',
    );
    setState(() => _salvando = true);
    try {
      final repo = InvestimentosRepo.instance;
      final id = await repo.salvarCadastro(widget.uidDoc, inv, valorInicial: valor, dataInicial: _data, conta: conta);
      if (_repetir) {
        await repo.definirAporteMensal(widget.uidDoc, inv.copyWith(id: id),
            valor: valor, dia: (parseIso(_data)?.day ?? 1).clamp(1, 28), contaId: conta?.id ?? '');
        await repo.marcarAporteMensal(widget.uidDoc, inv.copyWith(id: id), _data.substring(0, 7));
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _salvando = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(trv('Não foi possível salvar: ${erroAmigavel(e)}'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.modelo;
    final cor = m.cor;
    final presetSel = presetDoBancoPorNome(_banco);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            _IconeModelo(modelo: m, tamanho: 44),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(trv(m.titulo),
                    style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17, color: context.appDeepTitle)),
                if (m.subtitulo.isNotEmpty)
                  Text(trv(m.subtitulo), style: TextStyle(fontSize: 12.5, color: context.appTextSecondary)),
              ]),
            ),
          ]),
          const SizedBox(height: 16),
          TextField(
            controller: _valor,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: CurrencyFormats.brlInputFormatters,
            style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900),
            decoration: InputDecoration(
              labelText: tr('Quanto você aplicou?'),
              prefixText: 'R\$ ',
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
              focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: cor, width: 2)),
            ),
            onSubmitted: (_) => _salvar(),
          ),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            ActionChip(
              avatar: const Icon(Icons.event_rounded, size: 18),
              label: Text(trv(_data == hojeBrasilia() ? 'Hoje' : dataBr(_data))),
              onPressed: () async {
                final r = await escolherData(context, _data);
                if (r != null) setState(() => _data = r);
              },
            ),
            if (m.taxaEditavel)
              SizedBox(
                width: 150,
                child: CampoTaxa(
                  controller: _taxa,
                  rotulo: m.indexador == 'cdi'
                      ? '% do CDI'
                      : m.indexador == 'ipca'
                          ? tr('IPCA +')
                          : tr('Taxa a.a.'),
                ),
              ),
          ]),
          const SizedBox(height: 14),
          Text(tr('Banco'), style: TextStyle(fontWeight: FontWeight.w800, color: context.appTextSecondary)),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final p in _atalhos)
              ChoiceChip(
                avatar: FinanceBankBrandThumb(preset: p, size: 18, onBrandGradient: false),
                label: Text(trv(p.name)),
                selected: presetSel?.id == p.id,
                onSelected: (_) => setState(() {
                  _banco = p.name;
                  final c = _contaDoBanco(p.name);
                  if (c != null) _contaId = c.id;
                }),
              ),
            ActionChip(
              avatar: const Icon(Icons.edit_rounded, size: 16),
              label: Text(trv(presetSel == null && _banco.isNotEmpty ? _banco : 'Outro')),
              onPressed: () async {
                final ctrl = TextEditingController(text: presetSel == null ? _banco : '');
                final r = await showDialog<String>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: Text(tr('Banco / corretora')),
                    content: TextField(
                        controller: ctrl,
                        autofocus: true,
                        decoration: InputDecoration(hintText: tr('XP, BTG, Rico…'))),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Cancelar'))),
                      FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: const Text('OK')),
                    ],
                  ),
                );
                ctrl.dispose();
                if (r != null) setState(() => _banco = r);
              },
            ),
          ]),
          if (widget.contas.isNotEmpty) ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: widget.contas.any((c) => c.id == _contaId) ? _contaId : '',
              isExpanded: true,
              decoration: InputDecoration(
                labelText: tr('Sai da conta'),
                helperText: tr('Sai do saldo da conta — não conta como despesa.'),
              ),
              items: [
                for (final c in widget.contas)
                  DropdownMenuItem(value: c.id, child: Text(trv(c.displayName), overflow: TextOverflow.ellipsis)),
                DropdownMenuItem(value: '', child: Text(tr('Sem conta (só a carteira)'))),
              ],
              onChanged: (v) => setState(() => _contaId = v ?? ''),
            ),
          ],
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _repetir,
            onChanged: (v) => setState(() => _repetir = v),
            title: Text(tr('Repetir aporte todo mês')),
            subtitle: Text(tr('Lembrete no dia {0} — você confirma com um toque.', [(parseIso(_data)?.day ?? 1).clamp(1, 28)]),
                style: TextStyle(fontSize: 12, color: context.appTextMuted)),
          ),
          const SizedBox(height: 6),
          FilledButton.icon(
            style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52), backgroundColor: cor, foregroundColor: Colors.white),
            onPressed: _salvando ? null : _salvar,
            icon: _salvando
                ? const SizedBox(
                    width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.check_rounded),
            label: Text(tr('Salvar aplicação')),
          ),
        ]),
      ),
    );
  }
}

/// Ícone do modelo: logo do banco (quando é dele) ou o ícone do tipo.
class _IconeModelo extends StatelessWidget {
  const _IconeModelo({required this.modelo, this.tamanho = 40});
  final ModeloAplicacao modelo;
  final double tamanho;

  @override
  Widget build(BuildContext context) {
    final p = modelo.preset;
    final cor = modelo.cor;
    return Container(
      width: tamanho,
      height: tamanho,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: p != null ? [p.color1, p.color2] : [cor.withValues(alpha: 0.24), cor.withValues(alpha: 0.10)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(tamanho * 0.3),
      ),
      alignment: Alignment.center,
      child: p != null
          ? FinanceBankBrandThumb(
              preset: p, size: tamanho * 0.62, onBrandGradient: true, fallbackIcon: iconeDoTipo(modelo.tipo))
          : Icon(iconeDoTipo(modelo.tipo), color: cor, size: tamanho * 0.52),
    );
  }
}

/// Grade de modelos prontos (lazy, sem animação).
class GradeModelos extends StatelessWidget {
  const GradeModelos({super.key, required this.onEscolher});
  final ValueChanged<ModeloAplicacao> onEscolher;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final colunas = c.maxWidth >= 900
          ? 5
          : c.maxWidth >= 600
              ? 4
              : c.maxWidth >= 360
                  ? 3
                  : 2;
      return GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: kModelosAplicacao.length,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: colunas,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          mainAxisExtent: 112,
        ),
        itemBuilder: (context, k) {
          final m = kModelosAplicacao[k];
          return Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => onEscolher(m),
              child: Ink(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  gradient: LinearGradient(
                    colors: [
                      context.appAccentSurface(m.cor, lightAlpha: 0.12, darkAlpha: 0.28),
                      context.appAccentSurface(m.cor, lightAlpha: 0.03, darkAlpha: 0.10),
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  border: Border.all(color: m.cor.withValues(alpha: 0.35)),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  _IconeModelo(modelo: m, tamanho: 34),
                  const Spacer(),
                  Text(trv(m.titulo),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontWeight: FontWeight.w800, fontSize: 12.5, height: 1.15, color: context.appTextPrimary)),
                  Text(trv(m.subtitulo),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 10.5, color: context.appTextMuted)),
                ]),
              ),
            ),
          );
        },
      );
    });
  }
}

/// Aplicar mais (diálogo de sempre) / resgatar (folha de retirada com
/// Percentual/Tudo/Valor e prévia). Usado pelo card da lista e pelo detalhe.
Future<void> registrarMovimentoRapido(
  BuildContext context, {
  required String uid,
  required String uidDoc,
  required Investimento inv,
  required bool resgate,
  IndicesBcb? idx,
  double? valorInicial,
  String? mesDoAporteMensal,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  void msg(String t) => messenger.showSnackBar(SnackBar(content: Text(trv(t))));
  if (inv.automatico) {
    msg('Esta aplicação vem do banco (Open Finance): aplicações e resgates chegam sozinhos.');
    return;
  }
  final r = resgate
      ? await abrirRetirada(context, uid: uid, inv: inv, idx: idx)
      : await dialogoMovimento(context, uid: uid, inv: inv, resgate: false, idx: idx, valorInicial: valorInicial);
  if (r == null) return;
  final repo = InvestimentosRepo.instance;
  try {
    if (resgate) {
      final split = simularResgate(inv, idx, r.data, r.valor);
      final g = await repo.resgatar(uidDoc, inv, valor: r.valor, data: r.data, conta: r.conta, split: split, obs: r.obs);
      msg(g.rendimento > 0
          ? 'Resgate registrado. Rendimento de ${brl(g.rendimento)} lançado como receita.'
          : 'Resgate registrado.');
    } else {
      await repo.aplicar(uidDoc, inv,
          valor: r.valor, data: r.data, conta: r.conta, mesDoAporteMensal: mesDoAporteMensal, obs: r.obs);
      msg('Aplicação registrada.');
    }
  } catch (e) {
    msg('Não foi possível gravar: ${erroAmigavel(e)}');
  }
}

/// Configura (ou desliga) o aporte mensal de uma aplicação manual.
Future<void> configurarAporteMensal(BuildContext context, {required String uidDoc, required Investimento inv}) async {
  final atual = inv.aporteMensal;
  final ctrl = TextEditingController(text: atual == null ? '' : CurrencyFormats.formatBRLInput(atual.valor));
  var dia = atual?.dia ?? (int.tryParse(hojeBrasilia().substring(8, 10)) ?? 1).clamp(1, 28);
  final r = await showDialog<({double valor, int dia})>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => AlertDialog(
        title: Text(tr('Aporte mensal')),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(trv(inv.nomeExibicao), style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          TextField(
            controller: ctrl,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: CurrencyFormats.brlInputFormatters,
            decoration: InputDecoration(labelText: tr('Valor todo mês'), prefixText: 'R\$ '),
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<int>(
            initialValue: dia,
            decoration: InputDecoration(labelText: tr('Dia do mês')),
            items: [for (var d = 1; d <= 28; d++) DropdownMenuItem(value: d, child: Text(tr('Dia {0}', [d])))],
            onChanged: (v) => setS(() => dia = v ?? dia),
          ),
          const SizedBox(height: 8),
          Text(
            tr('No dia, a carteira mostra «Aporte do mês» para você confirmar com um toque (e o aviso chega no '
            'celular/Telegram). Nada é aplicado sem você confirmar.'),
            style: TextStyle(fontSize: 12, color: ctx.appTextMuted),
          ),
        ]),
        actions: [
          if (atual != null)
            TextButton(onPressed: () => Navigator.pop(ctx, (valor: 0.0, dia: dia)), child: Text(tr('Desligar'))),
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Cancelar'))),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, (valor: CurrencyFormats.parseBRLInput(ctrl.text) ?? 0, dia: dia)),
            child: Text(tr('Salvar')),
          ),
        ],
      ),
    ),
  );
  ctrl.dispose();
  if (r == null) return;
  await InvestimentosRepo.instance
      .definirAporteMensal(uidDoc, inv, valor: r.valor, dia: r.dia, contaId: atual?.contaId ?? inv.contaId);
}
