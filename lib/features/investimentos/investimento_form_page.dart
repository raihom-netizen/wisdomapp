// Cadastro / edição de uma aplicação da carteira.

import 'package:flutter/material.dart';

import '../../constants/currency_formats.dart';
import '../../constants/finance_bank_presets.dart';
import '../../models/finance_account.dart';
import '../../theme/app_colors.dart';
import '../../theme/theme_context.dart';
import '../../widgets/finance_bank_brand_thumb.dart';
import 'investimentos_calculo.dart';
import 'investimentos_graficos.dart';
import 'investimentos_periodos.dart';
import 'investimentos_repo.dart';
import 'investimentos_ui_comum.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';
import 'package:controle_total_premium/l10n/erro_amigavel.dart';

class InvestimentoFormPage extends StatefulWidget {
  const InvestimentoFormPage({super.key, required this.uid, required this.uidDoc, this.inicial});

  /// uid do shell (contas) e id do doc do usuário (titular quando sub-login).
  final String uid, uidDoc;
  final Investimento? inicial;

  @override
  State<InvestimentoFormPage> createState() => _InvestimentoFormPageState();
}

class _InvestimentoFormPageState extends State<InvestimentoFormPage> {
  late String _tipo = widget.inicial?.tipo ?? 'cdb';
  late String _indexador = widget.inicial?.indexador ?? 'cdi';
  late final _nome = TextEditingController(text: widget.inicial?.nome ?? '');
  late final _banco = TextEditingController(text: widget.inicial?.banco ?? '');
  late final _taxa = TextEditingController(
      text: widget.inicial == null ? '100' : widget.inicial!.taxa.toString().replaceAll('.', ',').replaceAll(RegExp(r',0$'), ''));
  final _valor = TextEditingController();
  late final _valorAtual = TextEditingController(
      text: (widget.inicial?.valorAtual ?? 0) > 0 ? CurrencyFormats.formatBRLInput(widget.inicial!.valorAtual) : '');
  late String _vencimento = widget.inicial?.vencimento ?? '';
  String _dataInicial = hojeBrasilia();
  late bool _liquidez = widget.inicial?.liquidezDiaria ?? false;
  late bool _avisos = widget.inicial?.avisos ?? true;
  late String _metaId = widget.inicial?.metaId ?? '';
  String _contaId = '';
  List<FinanceAccount> _contas = const [];
  Map<String, String> _metas = const {};
  bool _salvando = false;

  bool get _editando => widget.inicial != null && widget.inicial!.id.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _contaId = widget.inicial?.contaId ?? '';
    contasParaInvestir(widget.uid).then((l) {
      if (!mounted) return;
      setState(() {
        _contas = l;
        if (_contaId.isEmpty && l.isNotEmpty && !_editando) _contaId = l.first.id;
      });
    });
    InvestimentosRepo.instance.metasAtivas(widget.uidDoc).then((m) {
      if (mounted) setState(() => _metas = m);
    }).catchError((_) {});
  }

  @override
  void dispose() {
    _nome.dispose();
    _banco.dispose();
    _taxa.dispose();
    _valor.dispose();
    _valorAtual.dispose();
    super.dispose();
  }

  void _trocarTipo(String t) {
    setState(() {
      _tipo = t;
      _indexador = infoTipo(t).indexador;
      if (_indexador == 'cdi' && lerNumero(_taxa.text) == 0) _taxa.text = '100';
      if (t == 'caixinha' || t == 'poupanca' || t == 'tesouro_selic') _liquidez = true;
    });
  }

  String get _rotuloTaxa {
    switch (_indexador) {
      case 'cdi':
        return '% do CDI (ex.: 110)';
      case 'selic':
        return 'Selic + (taxa a.a., ex.: 0,05)';
      case 'pre':
        return 'Taxa prefixada ao ano';
      case 'ipca':
        return 'IPCA + (taxa real ao ano)';
      default:
        return 'Taxa';
    }
  }

  Future<void> _salvar() async {
    final valorInicial = CurrencyFormats.parseBRLInput(_valor.text) ?? 0;
    final conta = _contas.where((c) => c.id == _contaId).firstOrNull;
    final inv = (widget.inicial ?? const Investimento()).copyWith(
      nome: _nome.text.trim().isEmpty
          ? [infoTipo(_tipo).rotulo, if (_banco.text.trim().isNotEmpty) _banco.text.trim()].join(' · ')
          : _nome.text.trim(),
      tipo: _tipo,
      indexador: _indexador,
      taxa: _indexador == 'poupanca' || _indexador == 'manual' ? 0 : lerNumero(_taxa.text),
      banco: _banco.text.trim(),
      contaId: conta?.id ?? '',
      contaNome: conta?.displayName ?? '',
      vencimento: _vencimento,
      liquidezDiaria: _liquidez,
      avisos: _avisos,
      metaId: _metaId,
      valorAtual: _indexador == 'manual' ? (CurrencyFormats.parseBRLInput(_valorAtual.text) ?? 0) : 0,
      valorAtualEm: _indexador == 'manual' ? hojeBrasilia() : '',
    );
    if (!_editando && valorInicial <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Informe o valor aplicado.'))));
      return;
    }
    setState(() => _salvando = true);
    try {
      await InvestimentosRepo.instance.salvarCadastro(
        widget.uidDoc,
        inv,
        valorInicial: _editando ? 0 : valorInicial,
        dataInicial: _dataInicial,
        conta: _editando ? null : conta,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _salvando = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(trv('Não foi possível salvar: ${erroAmigavel(e)}'))));
    }
  }

  /// Bancos das contas do Financeiro (atalho para preencher o campo).
  List<FinanceBankPreset> get _bancosDasContas {
    final vistos = <String>{};
    final out = <FinanceBankPreset>[];
    for (final c in _contas) {
      final p = c.preset;
      if (p == null || p.id.startsWith('outro_') || p.id == 'cofre_pessoal') continue;
      if (vistos.add(p.id)) out.add(p);
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final manual = _indexador == 'manual';
    final presetBanco = presetDoBancoPorNome(_banco.text);
    final atalhosBanco = _bancosDasContas;
    const gap = SizedBox(height: 10);

    final rendimento = InvPainel(
      icone: iconeDoTipo(_tipo),
      cor: kCorPorTipo[_tipo] ?? AppColors.primary,
      titulo: tr('Tipo e rendimento'),
      subtitulo: tr('Como a aplicação rende — é o que entra no cálculo.'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        DropdownButtonFormField<String>(
          initialValue: _tipo,
          isExpanded: true,
          decoration: InputDecoration(labelText: tr('Tipo')),
          items: [for (final t in kTiposInvestimento) DropdownMenuItem(value: t.id, child: Text(trv(t.rotulo)))],
          onChanged: (v) => v == null ? null : _trocarTipo(v),
        ),
        gap,
        if (!manual && _tipo != 'poupanca')
          DropdownButtonFormField<String>(
            initialValue: _indexador,
            isExpanded: true,
            decoration: InputDecoration(labelText: tr('Como rende')),
            items: [
              DropdownMenuItem(value: 'cdi', child: Text(tr('% do CDI (pós-fixado)'))),
              DropdownMenuItem(value: 'pre', child: Text(tr('Prefixado (% ao ano)'))),
              DropdownMenuItem(value: 'ipca', child: Text(tr('IPCA + taxa'))),
              DropdownMenuItem(value: 'selic', child: Text(tr('Selic'))),
            ],
            onChanged: (v) => setState(() => _indexador = v ?? _indexador),
          ),
        if (!manual && _tipo != 'poupanca') ...[
          gap,
          CampoTaxa(controller: _taxa, rotulo: _rotuloTaxa),
        ],
      ]),
    );

    final bancoValores = InvPainel(
      icone: Icons.account_balance_rounded,
      cor: presetBanco?.color1 ?? AppColors.accent,
      titulo: tr('Banco e valores'),
      subtitulo: tr('A carteira separa as aplicações por banco.'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(
          controller: _banco,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: tr('Banco / corretora'),
            hintText: tr('Nubank, Inter, XP…'),
            prefixIcon: presetBanco == null
                ? const Icon(Icons.account_balance_rounded)
                : Padding(
                    padding: const EdgeInsets.all(10),
                    child: FinanceBankBrandThumb(preset: presetBanco, size: 24, onBrandGradient: false),
                  ),
            helperText: trvN(presetBanco == null ? null : 'Fica junto com «${presetBanco.name}» na carteira.'),
          ),
        ),
        if (atalhosBanco.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final p in atalhosBanco)
              ActionChip(
                avatar: FinanceBankBrandThumb(preset: p, size: 18, onBrandGradient: false),
                label: Text(trv(p.name)),
                onPressed: () => setState(() => _banco.text = p.name),
              ),
          ]),
        ],
        gap,
        TextField(
          controller: _nome,
          decoration: InputDecoration(labelText: tr('Nome (opcional)'), hintText: tr('Ex.: Reserva de emergência')),
        ),
        gap,
        if (!_editando) ...[
          TextField(
            controller: _valor,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: CurrencyFormats.brlInputFormatters,
            decoration: InputDecoration(labelText: tr('Valor aplicado'), prefixText: 'R\$ '),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: const Icon(Icons.event_rounded, size: 18),
            label: Text(tr('Data da aplicação: {0}', [dataBr(_dataInicial)])),
            onPressed: () async {
              final r = await escolherData(context, _dataInicial);
              if (r != null) setState(() => _dataInicial = r);
            },
          ),
          gap,
        ],
        if (manual) ...[
          TextField(
            controller: _valorAtual,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: CurrencyFormats.brlInputFormatters,
            decoration: InputDecoration(
              labelText: tr('Valor atual (opcional)'),
              prefixText: 'R\$ ',
              helperText: tr('Ações, FIIs, fundos e previdência: atualize à mão quando quiser.'),
            ),
          ),
          gap,
        ],
        if (_contas.isNotEmpty)
          DropdownButtonFormField<String>(
            initialValue: _contas.any((c) => c.id == _contaId) ? _contaId : '',
            isExpanded: true,
            decoration: InputDecoration(
              labelText: trv(_editando ? tr('Conta de origem (padrão)') : tr('Sai da conta')),
              helperText: trvN(_editando ? null : 'O dinheiro sai do saldo da conta — não conta como despesa.'),
            ),
            items: [
              for (final c in _contas)
                DropdownMenuItem(value: c.id, child: Text(trv(c.displayName), overflow: TextOverflow.ellipsis)),
              DropdownMenuItem(value: '', child: Text(tr('Sem conta (só a carteira)'))),
            ],
            onChanged: (v) => setState(() => _contaId = v ?? ''),
          ),
      ]),
    );

    final prazos = InvPainel(
      icone: Icons.event_available_rounded,
      cor: const Color(0xFF8B5CF6),
      titulo: tr('Prazo, avisos e meta'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        OutlinedButton.icon(
          icon: const Icon(Icons.event_available_rounded, size: 18),
          label: Text(trv(_vencimento.isEmpty ? tr('Vencimento (opcional)') : tr('Vence em {0}', [dataBr(_vencimento)]))),
          onPressed: () async {
            final r = await escolherData(context, _vencimento.isEmpty ? hojeBrasilia() : _vencimento);
            if (r != null) setState(() => _vencimento = r);
          },
        ),
        if (_vencimento.isNotEmpty)
          TextButton(onPressed: () => setState(() => _vencimento = ''), child: Text(tr('Sem vencimento'))),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _liquidez,
          title: Text(tr('Liquidez diária')),
          onChanged: (v) => setState(() => _liquidez = v),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _avisos,
          title: Text(tr('Avisos')),
          subtitle: Text(tr('Vencimento, IOF zerado, IR menor e «rendeu menos que a poupança»'),
              style: TextStyle(color: context.appTextMuted, fontSize: 12)),
          onChanged: (v) => setState(() => _avisos = v),
        ),
        if (_metas.isNotEmpty) ...[
          const SizedBox(height: 6),
          DropdownButtonFormField<String>(
            initialValue: _metas.containsKey(_metaId) ? _metaId : '',
            isExpanded: true,
            decoration: InputDecoration(
              labelText: tr('Conta para a meta'),
              helperText: tr('O valor líquido da aplicação entra no progresso da meta.'),
            ),
            items: [
              DropdownMenuItem(value: '', child: Text(tr('Nenhuma meta'))),
              for (final e in _metas.entries)
                DropdownMenuItem(value: e.key, child: Text(trv(e.value), overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (v) => setState(() => _metaId = v ?? ''),
          ),
        ],
      ]),
    );

    final salvar = FilledButton.icon(
      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
      onPressed: _salvando ? null : _salvar,
      icon: _salvando
          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
          : const Icon(Icons.check_rounded),
      label: Text(trv(_editando ? tr('Salvar') : tr('Registrar aplicação'))),
    );

    return Scaffold(
      appBar: AppBar(title: Text(trv(_editando ? tr('Editar aplicação') : tr('Nova aplicação')))),
      body: SafeArea(
        child: LayoutBuilder(builder: (context, c) {
          final largo = c.maxWidth >= 900;
          final conteudo = largo
              ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: Column(children: [rendimento, const SizedBox(height: 12), prazos])),
                  const SizedBox(width: 12),
                  Expanded(child: bancoValores),
                ])
              : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  rendimento,
                  const SizedBox(height: 12),
                  bancoValores,
                  const SizedBox(height: 12),
                  prazos,
                ]);
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1100),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    conteudo,
                    const SizedBox(height: 20),
                    salvar,
                  ]),
                ),
              ),
            ],
          );
        }),
      ),
    );
  }
}
