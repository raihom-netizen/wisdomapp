// «Nova aplicação» prática: texto rápido no topo (mesmo entendimento do bot),
// modelos prontos (3 toques), importar de print/PDF e o formulário completo.

import 'package:flutter/material.dart' hide showModalBottomSheet;
import 'package:controle_total_premium/widgets/sheet_com_voltar.dart';

import '../../models/finance_account.dart';
import '../../theme/app_colors.dart';
import '../../theme/theme_context.dart';
import '../../widgets/finance_bank_brand_thumb.dart';
import 'investimento_form_page.dart';
import 'investimentos_calculo.dart';
import 'investimentos_graficos.dart';
import 'investimentos_importar_page.dart';
import 'investimentos_origem.dart';
import 'investimentos_periodos.dart';
import 'investimentos_rapido.dart';
import 'investimentos_repo.dart';
import 'investimentos_texto.dart';
import 'investimentos_ui_comum.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';
import 'package:controle_total_premium/l10n/erro_amigavel.dart';

class InvestimentoNovaPage extends StatefulWidget {
  const InvestimentoNovaPage({
    super.key,
    required this.uid,
    required this.uidDoc,
    this.lista = const [],
    this.idx,
    this.textoInicial,
  });
  final String uid, uidDoc;

  /// Carteira atual (para «somar na aplicação que já existe» e resgates).
  final List<Investimento> lista;
  final IndicesBcb? idx;

  /// Só para prints/testes: já abre com a prévia deste texto.
  final String? textoInicial;

  @override
  State<InvestimentoNovaPage> createState() => _InvestimentoNovaPageState();
}

class _InvestimentoNovaPageState extends State<InvestimentoNovaPage> {
  late final _texto = TextEditingController(text: widget.textoInicial ?? '');
  LancamentoRapido? _previa;
  bool _naoEntendi = false;
  bool _somarNaExistente = true;
  bool _salvando = false;
  List<FinanceAccount> _contas = const [];
  String _contaId = '';

  @override
  void initState() {
    super.initState();
    if ((widget.textoInicial ?? '').isNotEmpty) _entender();
    contasParaInvestir(widget.uid).then((l) {
      if (!mounted) return;
      setState(() {
        _contas = l;
        _contaId = _contaPadrao()?.id ?? '';
      });
    });
  }

  @override
  void dispose() {
    _texto.dispose();
    super.dispose();
  }

  List<Investimento> get _manuais => widget.lista.where((i) => i.ativo && !i.automatico && !i.vinculada).toList();

  bool _mesmoBanco(Investimento i, String banco) {
    if (banco.isEmpty) return true;
    final a = presetDoBancoPorNome(i.banco.isNotEmpty ? i.banco : i.contaNome);
    final b = presetDoBancoPorNome(banco);
    if (a != null && b != null) return a.id == b.id;
    return normalizarBanco(i.banco) == normalizarBanco(banco);
  }

  /// Mesmas regras do bot: tipo/banco citados; taxa diferente = outra aplicação.
  List<Investimento> _candidatas(LancamentoRapido p) => _manuais
      .where((i) => (p.tipo.isEmpty || i.tipo == p.tipo) && _mesmoBanco(i, p.banco))
      .where((i) => p.resgate || i.indexador != 'manual' || p.tipo.isNotEmpty)
      .toList();

  Investimento? _existente(LancamentoRapido p) {
    if (p.resgate || (p.tipo.isEmpty && p.banco.isEmpty)) return null;
    final t = p.taxa;
    return _candidatas(p)
        .where((i) => t == null || (i.indexador == t.indexador && (i.taxa - t.taxa).abs() < 0.001))
        .firstOrNull;
  }

  FinanceAccount? _contaPadrao() {
    final p = _previa;
    if (p != null) {
      final ex = _existente(p);
      if (ex != null && _contas.any((c) => c.id == ex.contaId)) return _contas.firstWhere((c) => c.id == ex.contaId);
      final pb = presetDoBancoPorNome(p.banco);
      if (pb != null) {
        final c = _contas.where((c) => c.preset?.id == pb.id).firstOrNull;
        if (c != null) return c;
      }
    }
    return _contas.isEmpty ? null : _contas.first;
  }

  void _entender() {
    final p = lerLancamentoRapido(_texto.text);
    setState(() {
      _previa = p;
      _naoEntendi = p == null && _texto.text.trim().isNotEmpty;
      _somarNaExistente = true;
      _contaId = _contaPadrao()?.id ?? _contaId;
    });
  }

  Future<void> _confirmar() async {
    final p = _previa;
    if (p == null) return;
    final repo = InvestimentosRepo.instance;
    final conta = _contas.where((c) => c.id == _contaId).firstOrNull;
    final messenger = ScaffoldMessenger.of(context);
    if (p.resgate) {
      final c = _candidatas(p);
      if (c.isEmpty) {
        messenger.showSnackBar(SnackBar(content: Text(tr('Não achei essa aplicação na carteira.'))));
        return;
      }
      final alvo = c.length == 1 ? c.first : await _escolher(c);
      if (alvo == null || !mounted) return;
      await registrarMovimentoRapido(context,
          uid: widget.uid, uidDoc: widget.uidDoc, inv: alvo, resgate: true, idx: widget.idx, valorInicial: p.valor);
      return;
    }
    setState(() => _salvando = true);
    try {
      final ex = _existente(p);
      if (ex != null && _somarNaExistente) {
        await repo.aplicar(widget.uidDoc, ex, valor: p.valor, data: p.data, conta: conta);
        messenger.showSnackBar(SnackBar(content: Text(tr('{0} somados em «{1}».', [brl(p.valor), ex.nomeExibicao]))));
      } else {
        final r = p.rendimento;
        final tipo = p.tipoFinal;
        final manual = r.indexador == 'manual';
        final inv = Investimento(
          nome: [infoTipo(tipo).rotulo.split(' / ').first, if (p.banco.isNotEmpty) p.banco].join(' · '),
          tipo: tipo,
          indexadorGravado: r.indexador,
          taxa: manual || r.indexador == 'poupanca' ? 0 : r.taxa,
          banco: p.banco,
          contaId: conta?.id ?? '',
          contaNome: conta?.displayName ?? '',
          liquidezDiaria: tipo == 'caixinha' || tipo == 'poupanca' || tipo == 'tesouro_selic',
          valorAtual: manual ? p.valor : 0,
          valorAtualEm: manual ? hojeBrasilia() : '',
        );
        await repo.salvarCadastro(widget.uidDoc, inv, valorInicial: p.valor, dataInicial: p.data, conta: conta);
        messenger.showSnackBar(SnackBar(content: Text(tr('Aplicação «{0}» registrada.', [inv.nomeExibicao]))));
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _salvando = false);
      messenger.showSnackBar(SnackBar(content: Text(trv('Não foi possível salvar: ${erroAmigavel(e)}'))));
    }
  }

  Future<Investimento?> _escolher(List<Investimento> c) => showModalBottomSheet<Investimento>(
        context: context,
        showDragHandle: true,
        builder: (ctx) => SafeArea(
          child: ListView(shrinkWrap: true, children: [
            Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(tr('Resgatar de qual aplicação?'), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            ),
            for (final i in c)
              ListTile(
                leading: Icon(iconeDoTipo(i.tipo), color: kCorPorTipo[i.tipo]),
                title: Text(trv(i.nomeExibicao)),
                subtitle: Text(trv(rotuloTaxa(i))),
                onTap: () => Navigator.pop(ctx, i),
              ),
          ]),
        ),
      );

  Future<void> _ajustar() async {
    final p = _previa;
    if (p == null) return;
    final r = p.rendimento;
    final ok = await abrirAplicacaoRapida(context,
        uid: widget.uid,
        uidDoc: widget.uidDoc,
        modelo: modeloDoTipo(p.tipoFinal, indexador: r.indexador, taxa: r.taxa),
        valor: p.valor,
        data: p.data,
        banco: p.banco);
    if (ok && mounted) Navigator.of(context).pop(true);
  }

  Future<void> _modelo(ModeloAplicacao m) async {
    final ok = await abrirAplicacaoRapida(context, uid: widget.uid, uidDoc: widget.uidDoc, modelo: m);
    if (ok && mounted) Navigator.of(context).pop(true);
  }

  // ── UI ────────────────────────────────────────────────────────────────────

  Widget _campoTexto() => InvPainel(
        icone: Icons.bolt_rounded,
        cor: AppColors.primary,
        titulo: tr('Lançamento rápido por texto'),
        subtitulo: tr('Escreva como no Telegram — a gente entende e mostra antes de salvar.'),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(
            controller: _texto,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _entender(),
            onChanged: (_) {
              if (_previa != null || _naoEntendi) {
                setState(() {
                  _previa = null;
                  _naoEntendi = false;
                });
              }
            },
            decoration: InputDecoration(
              hintText: tr('5000 CDB 110% CDI Inter'),
              prefixIcon: const Icon(Icons.edit_note_rounded),
              suffixIcon: IconButton(
                tooltip: tr('Entender'),
                icon: const Icon(Icons.arrow_forward_rounded),
                onPressed: _entender,
              ),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
            ),
          ),
          const SizedBox(height: 8),
          // Exemplos numa fileira que rola de lado (não empilham no celular).
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final ex in const [
                '300 caixinha Nubank',
                '5 mil LCI 95% CDI Itaú',
                '1000 tesouro selic ontem',
                'resgatei 500 da caixinha'
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ActionChip(
                    visualDensity: VisualDensity.compact,
                    label: Text(trv(ex), style: const TextStyle(fontSize: 12)),
                    onPressed: () {
                      _texto.text = ex;
                      _entender();
                    },
                  ),
                ),
            ]),
          ),
          if (_naoEntendi)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(tr('Não achei o valor. Ex.: «300 caixinha Nubank» ou «2 mil CDB 110% CDI».'),
                  style: TextStyle(color: Colors.orange.shade800, fontSize: 12.5)),
            ),
          if (_previa != null) ...[const SizedBox(height: 12), _cardPrevia(_previa!)],
        ]),
      );

  Widget _cardPrevia(LancamentoRapido p) {
    final tipo = p.tipoFinal;
    final cor = kCorPorTipo[tipo] ?? AppColors.primary;
    final ex = _existente(p);
    final preset = presetDoBancoPorNome(p.banco);
    final r = p.rendimento;
    final taxaTxt = rotuloTaxa(Investimento(tipo: tipo, indexadorGravado: r.indexador, taxa: r.taxa));
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        color: context.appAccentSurface(cor, lightAlpha: 0.08, darkAlpha: 0.22),
        border: Border.all(color: cor.withValues(alpha: 0.45)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(p.resgate ? Icons.south_west_rounded : Icons.north_east_rounded, color: cor),
          const SizedBox(width: 8),
          Expanded(
            child: Text(trv(p.resgate ? tr('Resgate') : tr('Aplicação')),
                style: TextStyle(fontWeight: FontWeight.w900, color: context.appDeepTitle)),
          ),
          Text(trv(p.tudo ? 'tudo' : brl(p.valor)),
              style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18, color: context.appTextPrimary)),
        ]),
        const Divider(height: 18),
        LinhaValor('Tipo', p.tipo.isEmpty ? '${infoTipo(tipo).rotulo} (padrão)' : infoTipo(tipo).rotulo),
        if (!p.resgate) LinhaValor('Rende', p.taxaPadrao ? '$taxaTxt (padrão)' : taxaTxt),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [
            Expanded(child: Text(tr('Banco'), style: TextStyle(color: context.appTextSecondary, fontSize: 13.5))),
            if (preset != null) ...[
              FinanceBankBrandThumb(preset: preset, size: 18, onBrandGradient: false),
              const SizedBox(width: 6),
            ],
            Text(trv(p.banco.isEmpty ? '—' : p.banco), style: const TextStyle(fontWeight: FontWeight.w600)),
          ]),
        ),
        LinhaValor('Data', dataBr(p.data)),
        if (!p.resgate && ex != null) ...[
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            ChoiceChip(
              selected: _somarNaExistente,
              onSelected: (_) => setState(() => _somarNaExistente = true),
              label: Text(tr('Somar em «{0}»', [ex.nomeExibicao])),
            ),
            ChoiceChip(
              selected: !_somarNaExistente,
              onSelected: (_) => setState(() => _somarNaExistente = false),
              label: Text(tr('Criar nova')),
            ),
          ]),
        ],
        if (!p.resgate && _contas.isNotEmpty) ...[
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            initialValue: _contas.any((c) => c.id == _contaId) ? _contaId : '',
            isExpanded: true,
            decoration: InputDecoration(labelText: tr('Sai da conta'), isDense: true),
            items: [
              for (final c in _contas)
                DropdownMenuItem(value: c.id, child: Text(trv(c.displayName), overflow: TextOverflow.ellipsis)),
              DropdownMenuItem(value: '', child: Text(tr('Sem conta (só a carteira)'))),
            ],
            onChanged: (v) => setState(() => _contaId = v ?? ''),
          ),
        ],
        const SizedBox(height: 12),
        Row(children: [
          if (!p.resgate)
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 46)),
              onPressed: _salvando ? null : _ajustar,
              icon: const Icon(Icons.tune_rounded, size: 18),
              label: Text(tr('Ajustar')),
            ),
          if (!p.resgate) const SizedBox(width: 8),
          Expanded(
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                  backgroundColor: cor, foregroundColor: Colors.white, minimumSize: const Size.fromHeight(46)),
              onPressed: _salvando ? null : _confirmar,
              icon: _salvando
                  ? const SizedBox(
                      width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.check_rounded),
              label: Text(trv(p.resgate ? tr('Continuar') : tr('Confirmar'))),
            ),
          ),
        ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final modelos = InvPainel(
      icone: Icons.grid_view_rounded,
      cor: const Color(0xFF8B5CF6),
      titulo: tr('Modelos prontos'),
      subtitulo: tr('Toque no modelo, digite o valor e salve.'),
      child: GradeModelos(onEscolher: _modelo),
    );
    final outros = Wrap(spacing: 8, runSpacing: 8, children: [
      OutlinedButton.icon(
        icon: const Icon(Icons.document_scanner_rounded, size: 18),
        label: Text(tr('Importar de print/PDF')),
        onPressed: () async {
          final ok = await Navigator.of(context).push<bool>(
              MaterialPageRoute(builder: (_) => InvestimentosImportarPage(uid: widget.uid, uidDoc: widget.uidDoc)));
          if (ok == true && mounted) Navigator.of(this.context).pop(true);
        },
      ),
      OutlinedButton.icon(
        icon: const Icon(Icons.list_alt_rounded, size: 18),
        label: Text(tr('Formulário completo')),
        onPressed: () async {
          final ok = await Navigator.of(context).push<bool>(
              MaterialPageRoute(builder: (_) => InvestimentoFormPage(uid: widget.uid, uidDoc: widget.uidDoc)));
          if (ok == true && mounted) Navigator.of(this.context).pop(true);
        },
      ),
    ]);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Nova aplicação'))),
      body: SafeArea(
        child: LayoutBuilder(builder: (context, c) {
          final largo = c.maxWidth >= 900;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1100),
                  child: largo
                      ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Expanded(
                              flex: 2,
                              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                                _campoTexto(),
                                const SizedBox(height: 12),
                                outros,
                              ])),
                          const SizedBox(width: 12),
                          Expanded(flex: 3, child: modelos),
                        ])
                      : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          _campoTexto(),
                          const SizedBox(height: 12),
                          modelos,
                          const SizedBox(height: 12),
                          outros,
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
