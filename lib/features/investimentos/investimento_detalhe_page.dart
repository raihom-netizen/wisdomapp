// Detalhe de uma aplicação: posição (bruto, IR, IOF, líquido se resgatar
// hoje), lotes, marcos de imposto, movimentos e ações.

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../constants/currency_formats.dart';
import '../../theme/app_colors.dart';
import '../../theme/theme_context.dart';
import 'investimento_form_page.dart';
import '../../widgets/finance_bank_brand_thumb.dart';
import 'investimentos_calculo.dart';
import 'investimentos_graficos.dart';
import 'investimentos_movimento_item.dart';
import 'investimentos_origem.dart';
import 'investimentos_periodos.dart';
import 'investimentos_rapido.dart';
import 'investimentos_repo.dart';
import 'investimentos_retirada.dart';
import 'investimentos_ui_comum.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';
import 'package:controle_total_premium/l10n/erro_amigavel.dart';

class InvestimentoDetalhePage extends StatefulWidget {
  const InvestimentoDetalhePage({super.key, required this.uid, required this.uidDoc, required this.investimentoId});
  final String uid, uidDoc, investimentoId;

  @override
  State<InvestimentoDetalhePage> createState() => _InvestimentoDetalhePageState();
}

class _InvestimentoDetalhePageState extends State<InvestimentoDetalhePage> {
  final _repo = InvestimentosRepo.instance;

  // Assinado UMA vez (nunca `.snapshots()` dentro do build — Firestore Web).
  late final Stream<DocumentSnapshot<Map<String, dynamic>>> _doc =
      _repo.col(widget.uidDoc).doc(widget.investimentoId).snapshots();
  IndicesBcb? _idx;

  @override
  void initState() {
    super.initState();
    _repo.indices().then((i) {
      if (mounted) setState(() => _idx = i);
    });
  }

  Future<void> _movimento(Investimento inv, {required bool resgate}) =>
      registrarMovimentoRapido(context, uid: widget.uid, uidDoc: widget.uidDoc, inv: inv, resgate: resgate, idx: _idx);

  /// Automática: só apelido, meta e avisos (os valores vêm do banco).
  Future<void> _editarAutomatica(Investimento inv) async {
    final nome = TextEditingController(text: inv.nome);
    var metaId = inv.metaId;
    var avisos = inv.avisos;
    final metas = await _repo.metasAtivas(widget.uidDoc).catchError((_) => <String, String>{});
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text(tr('Apelido e meta')),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextField(controller: nome, decoration: InputDecoration(labelText: tr('Apelido'), hintText: trv(inv.nomeBanco))),
            if (metas.isNotEmpty) ...[
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: metas.containsKey(metaId) ? metaId : '',
                isExpanded: true,
                decoration: InputDecoration(labelText: tr('Conta para a meta')),
                items: [
                  DropdownMenuItem(value: '', child: Text(tr('Nenhuma meta'))),
                  for (final e in metas.entries)
                    DropdownMenuItem(value: e.key, child: Text(trv(e.value), overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (v) => setS(() => metaId = v ?? ''),
              ),
            ],
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: avisos,
              title: Text(tr('Avisos')),
              onChanged: (v) => setS(() => avisos = v),
            ),
            Text(tr('Valores, taxa e vencimento vêm do banco e se atualizam sozinhos.'),
                style: TextStyle(fontSize: 12)),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Cancelar'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Salvar'))),
          ],
        ),
      ),
    );
    final apelido = nome.text.trim();
    nome.dispose();
    if (ok != true) return;
    await _repo.salvarApelido(widget.uidDoc, inv,
        nome: apelido.isEmpty ? inv.nomeBanco : apelido, metaId: metaId, avisos: avisos);
  }

  Future<void> _ocultar(Investimento inv) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Tirar da carteira?')),
        content: Text(tr('«{0}» deixa de aparecer e de somar. A sincronização com o banco respeita '
            'e não traz de volta. Nada é apagado.', [inv.nomeExibicao])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Cancelar'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Tirar'))),
        ],
      ),
    );
    if (ok != true) return;
    await _repo.ocultarAutomatica(widget.uidDoc, inv, ocultar: true);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _valorManual(Investimento inv) async {
    final ctrl = TextEditingController(text: inv.valorAtual > 0 ? CurrencyFormats.formatBRLInput(inv.valorAtual) : '');
    final v = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Valor atual')),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: CurrencyFormats.brlInputFormatters,
          decoration: InputDecoration(prefixText: 'R\$ ', helperText: tr('O valor que aparece hoje no banco/corretora.')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Cancelar'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, CurrencyFormats.parseBRLInput(ctrl.text)), child: Text(tr('Salvar'))),
        ],
      ),
    );
    ctrl.dispose();
    if (v == null) return;
    await _repo.atualizarValorManual(widget.uidDoc, inv, v);
  }

  Future<void> _excluir(Investimento inv) async {
    var apagar = true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text(tr('Excluir aplicação?')),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(tr('«{0}» sai da carteira.', [inv.nomeExibicao])),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: apagar,
              onChanged: (v) => setS(() => apagar = v ?? true),
              title: Text(tr('Apagar também os lançamentos de aplicação/resgate do Financeiro')),
              subtitle: Text(tr('O saldo da conta volta a ser o de antes.')),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Cancelar'))),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppColors.error),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr('Excluir')),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    await _repo.excluir(widget.uidDoc, inv, apagarLancamentos: apagar);
    if (mounted) Navigator.of(context).pop();
  }

  // Quantos lançamentos aparecem (o resto entra no «Mostrar mais»).
  int _movsVisiveis = 15;

  void _avisar(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(trv(t))));

  Future<void> _excluirMovimento(Investimento inv, MovimentoInvestimento m) async {
    final motivo = motivoBloqueioMovimento(inv, m);
    if (motivo != null) return _avisar(motivo);
    final hoje = hojeBrasilia();
    final antes = posicao(inv, _idx, hoje).liquido;
    final depois = posicao(investimentoSem(inv, m), _idx, hoje).liquido;
    final cor = m.resgate ? kCorRetirada : AppColors.primary;
    final nTx = m.transacoes.where((t) => t.trim().isNotEmpty).length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(trv(m.resgate ? tr('Excluir retirada?') : tr('Excluir aplicação?'))),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            MovimentoLinhaCard(
              titulo: trv(m.resgate ? tr('Retirada (resgate)') : tr('Aplicação')),
              valor: m.valor,
              data: m.data,
              detalhe: trv(m.obs),
              icone: m.resgate ? Icons.south_west_rounded : Icons.north_east_rounded,
              cor: cor,
            ),
            const SizedBox(height: 4),
            LinhaValor('Saldo da aplicação hoje', brl(antes)),
            LinhaValor('Fica depois de excluir', brl(depois), cor: corDoValor(ctx, depois - antes), negrito: true),
            const SizedBox(height: 8),
            Text(
              trv(nTx == 0
                  ? 'Este lançamento não tem nada ligado no Financeiro.'
                  : nTx == 1
                      ? tr('O lançamento ligado no Financeiro também sai — o saldo da conta volta ao de antes.')
                      : tr('Os {0} lançamentos ligados no Financeiro também saem — o saldo da conta volta ao de antes.', [nTx])),
              style: TextStyle(fontSize: 12.5, color: ctx.appTextSecondary),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Cancelar'))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.error, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('Excluir')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _repo.excluirMovimento(widget.uidDoc, inv, m);
      if (mounted) _avisar(m.resgate ? 'Retirada excluída.' : 'Aplicação excluída.');
    } catch (e) {
      if (mounted) _avisar('Não foi possível excluir: ${erroAmigavel(e)}');
    }
  }

  /// Editar: abre o formulário preenchido (retirada → folha nova; aplicação →
  /// diálogo de sempre) e grava numa vez só pelo repo (Financeiro junto).
  Future<void> _editarMovimento(Investimento inv, MovimentoInvestimento m) async {
    final motivo = motivoBloqueioMovimento(inv, m);
    if (motivo != null) return _avisar(motivo);
    final contaId = await _repo.contaDoMovimento(widget.uidDoc, m);
    if (!mounted) return;
    final sem = investimentoSem(inv, m);
    final r = m.resgate
        ? await abrirRetirada(context, uid: widget.uid, inv: sem, idx: _idx, inicial: m, contaIdInicial: contaId)
        : await dialogoMovimento(context,
            uid: widget.uid,
            inv: inv,
            resgate: false,
            idx: _idx,
            valorInicial: m.valor,
            dataInicial: m.data,
            contaIdInicial: contaId,
            titulo: tr('Editar aplicação'));
    if (r == null) return;
    try {
      await _repo.editarMovimento(widget.uidDoc, inv, m,
          valor: r.valor,
          data: r.data,
          conta: r.conta,
          split: m.resgate ? simularResgate(sem, _idx, r.data, r.valor) : null,
          obs: m.resgate ? r.obs : m.obs);
      if (mounted) _avisar(m.resgate ? 'Retirada atualizada.' : 'Aplicação atualizada.');
    } catch (e) {
      if (mounted) _avisar('Não foi possível salvar: ${erroAmigavel(e)}');
    }
  }

  // Memo do cálculo (anda dia a dia): só refaz com doc novo, índices novos ou
  // outro dia — nunca a cada rebuild.
  DocumentSnapshot<Map<String, dynamic>>? _memoDoc;
  IndicesBcb? _memoIdx;
  String _memoHoje = '';
  _DetalheCalc? _memo;

  _DetalheCalc _calcular(DocumentSnapshot<Map<String, dynamic>> d, IndicesBcb idx, String hoje) {
    final m = _memo;
    if (m != null && identical(d, _memoDoc) && identical(idx, _memoIdx) && hoje == _memoHoje) return m;
    final inv = Investimento.fromMap(d.id, d.data() ?? {});
    final novo = _DetalheCalc(
      inv,
      resumo(inv, idx, hoje),
      inv.manual ? const <PontoEvolucao>[] : evolucaoMensal(inv, idx, hoje),
      movimentosOrdenados(inv).reversed.toList(),
    );
    _memoDoc = d;
    _memoIdx = idx;
    _memoHoje = hoje;
    _memo = novo;
    return novo;
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _doc,
      builder: (context, snap) {
        if (snap.hasError) {
          return Scaffold(appBar: AppBar(), body: Center(child: Text(tr('Não foi possível abrir a aplicação.'))));
        }
        final d = snap.data;
        final idx = _idx;
        if (d == null || idx == null) {
          return Scaffold(appBar: AppBar(), body: const Center(child: CircularProgressIndicator()));
        }
        if (!d.exists) {
          return Scaffold(appBar: AppBar(), body: Center(child: Text(tr('Aplicação excluída.'))));
        }
        final c = _calcular(d, idx, hojeBrasilia());
        final inv = c.inv;
        final r = c.r;
        final p = r.posicao;
        final cor = kCorPorTipo[inv.tipo] ?? AppColors.primary;

        final hero = _hero(inv, r, cor);
        final auto = inv.automatico;
        final acoes = auto
            ? _acoesAutomatica(inv)
            : Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.icon(
            onPressed: () => _movimento(inv, resgate: false),
            icon: const Icon(Icons.add_rounded),
            label: Text(tr('Aplicar mais')),
          ),
          FilledButton.tonalIcon(
            onPressed: p.investido > 0 ? () => _movimento(inv, resgate: true) : null,
            icon: const Icon(Icons.south_west_rounded),
            label: Text(tr('Resgatar')),
          ),
          if (inv.manual)
            OutlinedButton.icon(
              onPressed: () => _valorManual(inv),
              icon: const Icon(Icons.edit_note_rounded),
              label: Text(tr('Atualizar valor')),
            ),
          OutlinedButton.icon(
            onPressed: () => configurarAporteMensal(context, uidDoc: widget.uidDoc, inv: inv),
            icon: const Icon(Icons.event_repeat_rounded),
            label: Text(trv(inv.aporteMensal == null
                ? tr('Repetir aporte mensal')
                : tr('Aporte mensal: {0} · dia {1}', [brl(inv.aporteMensal!.valor), inv.aporteMensal!.dia]))),
          ),
        ]);
        final posicaoPainel = auto ? _posicaoBanco(inv, cor) : InvPainel(
          icone: Icons.account_balance_wallet_rounded,
          cor: cor,
          titulo: tr('Posição de hoje'),
          subtitulo: tr('Quanto vale e quanto sobra se resgatar hoje.'),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            LinhaValor('Aplicado (ainda investido)', brl(p.investido)),
            LinhaValor('Rendimento bruto', brl(p.rendimento), cor: corDoValor(context, p.rendimento)),
            if (!infoTipo(inv.tipo).semImposto) ...[
              LinhaValor('IOF se resgatar hoje', brl(p.iof)),
              LinhaValor(inv.isentoIR ? 'IR (isento)' : 'IR se resgatar hoje', brl(p.ir)),
            ] else
              const LinhaValor('Impostos', 'não estimados'),
            LinhaValor('Líquido se resgatar hoje', brl(p.liquido), negrito: true),
            const Divider(height: 24),
            LinhaValor('Rendeu no último dia útil', r.rendDia == null ? '—' : brl(r.rendDia),
                cor: corDoValor(context, r.rendDia)),
            LinhaValor('Rendeu no mês', r.rendMes == null ? '—' : brl(r.rendMes), cor: corDoValor(context, r.rendMes)),
            LinhaValor('Rendimento acumulado', brl(r.rendAcumulado), cor: corDoValor(context, r.rendAcumulado)),
            if (inv.vencimento.isNotEmpty) LinhaValor('Vencimento', dataBr(inv.vencimento)),
            if (inv.manual && inv.valorAtualEm.isNotEmpty) LinhaValor('Valor informado em', dataBr(inv.valorAtualEm)),
            AvisoEstimativa(ultimaTaxa: idx.ultimaAtualizacao),
          ]),
        );
        final evolucao = c.ev.length > 1 && c.ev.last.bruto > 0
            ? InvPainel(
                icone: Icons.show_chart_rounded,
                cor: AppColors.primary,
                titulo: tr('Evolução mês a mês'),
                subtitulo: tr('Valor bruto no fim de cada mês × o que está aplicado.'),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Wrap(spacing: 8, runSpacing: 6, children: [
                    InvLegenda(cor: AppColors.primary, rotulo: tr('Bruto'), valor: brl(c.ev.last.bruto)),
                    InvLegenda(
                        cor: const Color(0xFF94A3B8), rotulo: tr('Aplicado'), valor: brl(c.ev.last.investido), tracejado: true),
                  ]),
                  const SizedBox(height: 12),
                  InvLinhaChart(
                    rotulos: [for (final e in c.ev) '${e.mes.substring(5, 7)}/${e.mes.substring(2, 4)}'],
                    series: [
                      InvSerieLinha('Bruto', AppColors.primary, [for (final e in c.ev) e.bruto], area: true),
                      InvSerieLinha('Aplicado', const Color(0xFF94A3B8), [for (final e in c.ev) e.investido],
                          tracejada: true),
                    ],
                  ),
                ]),
              )
            : null;
        final marcos = r.marcos.isEmpty
            ? null
            : InvPainel(
                icone: Icons.event_note_rounded,
                cor: AppColors.accent,
                titulo: tr('Próximos marcos de imposto'),
                child: Column(children: [
                  for (final m in r.marcos.take(6))
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(m.tipo == 'iof_zero' ? Icons.money_off_rounded : Icons.trending_down_rounded,
                          color: AppColors.accent),
                      title: Text(trv(m.tipo == 'iof_zero'
                          ? 'IOF zera em ${dataBr(m.data)}'
                          : 'IR cai para ${m.aliquota!.toStringAsFixed(1).replaceAll('.', ',')}% em ${dataBr(m.data)}')),
                    ),
                ]),
              );
        final lotes = p.lotes.length > 1
            ? InvPainel(
                icone: Icons.layers_rounded,
                cor: const Color(0xFF8B5CF6),
                titulo: tr('Lotes (o resgate sai do mais antigo)'),
                child: Column(children: [
                  for (final l in p.lotes)
                    LinhaValor(
                        '${dataBr(l.data)} · ${l.dias} dias · IR ${irAliquota(l.dias).toStringAsFixed(1).replaceAll('.', ',')}%',
                        brl(l.bruto)),
                ]),
              )
            : null;
        final movimentos = auto ? _movimentosBanco(inv) : _movimentosManual(inv, c.movs);

        List<Widget> espaco(List<Widget?> ws) => [
              for (final w in ws.whereType<Widget>()) ...[w, const SizedBox(height: 12)],
            ];

        return Scaffold(
          appBar: AppBar(
            title: Text(trv(inv.nomeExibicao), overflow: TextOverflow.ellipsis),
            actions: [
              IconButton(
                tooltip: trv(auto ? tr('Apelido e meta') : tr('Editar')),
                icon: const Icon(Icons.edit_rounded),
                onPressed: auto
                    ? () => _editarAutomatica(inv)
                    : () => Navigator.of(context).push(MaterialPageRoute<void>(
                        builder: (_) => InvestimentoFormPage(uid: widget.uid, uidDoc: widget.uidDoc, inicial: inv))),
              ),
              if (auto)
                IconButton(
                    tooltip: tr('Tirar da carteira'),
                    icon: const Icon(Icons.visibility_off_rounded),
                    onPressed: () => _ocultar(inv))
              else
                IconButton(
                    tooltip: tr('Excluir'),
                    icon: const Icon(Icons.delete_outline_rounded, color: AppColors.error),
                    onPressed: () => _excluir(inv)),
            ],
          ),
          body: SafeArea(
            child: LayoutBuilder(builder: (context, cons) {
              if (cons.maxWidth >= 900) {
                return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(20, 16, 10, 32),
                      children: espaco([hero, acoes, posicaoPainel, marcos]),
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(10, 16, 20, 32),
                      children: espaco([evolucao, lotes, movimentos]),
                    ),
                  ),
                ]);
              }
              return ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                children: espaco([hero, acoes, posicaoPainel, evolucao, marcos, lotes, movimentos]),
              );
            }),
          ),
        );
      },
    );
  }

  /// Topo no padrão do Financeiro: degradê do banco (ou do tipo), valor bruto
  /// em destaque e o líquido.
  Widget _hero(Investimento inv, ResumoInvestimento r, Color corTipo) {
    final preset = presetDoBancoPorNome(inv.banco.trim().isNotEmpty ? inv.banco : inv.contaNome);
    final grad = preset != null
        ? [preset.color1, preset.color2]
        : [Color.lerp(corTipo, Colors.black, 0.15)!, Color.lerp(corTipo, const Color(0xFF0B1F4B), 0.55)!];
    final p = r.posicao;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(colors: grad, begin: Alignment.topLeft, end: Alignment.bottomRight),
        boxShadow: [BoxShadow(color: grad.first.withValues(alpha: 0.30), blurRadius: 16, offset: const Offset(0, 6))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            width: 34,
            height: 34,
            decoration:
                BoxDecoration(color: Colors.white.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(10)),
            alignment: Alignment.center,
            child: preset != null
                ? FinanceBankBrandThumb(preset: preset, size: 26, onBrandGradient: true, fallbackIcon: iconeDoTipo(inv.tipo))
                : Icon(iconeDoTipo(inv.tipo), color: Colors.white, size: 20),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              trv([infoTipo(inv.tipo).rotulo, inv.rotuloTaxaExibicao, if (inv.banco.isNotEmpty) inv.banco].join(' · ')),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
            ),
          ),
        ]),
        const SizedBox(height: 14),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(trv(brl(p.bruto)), style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w900)),
        ),
        Text(trv(inv.automatico ? tr('valor bruto no banco · {0}', [rotuloAtualizadoBanco(inv.atualizadoBancoEm)]) : tr('valor bruto hoje')),
            style: const TextStyle(color: Colors.white70, fontSize: 12)),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          _pilula('Líquido', brl(liquidoParaSomar(inv, p))),
          _pilula('Rendeu no mês', r.rendMes == null ? '—' : brl(r.rendMes)),
          _pilula('Acumulado', brl(r.rendAcumulado)),
        ]),
      ]),
    );
  }

  // ── Automática (Open Finance) ─────────────────────────────────────────────

  Widget _acoesAutomatica(Investimento inv) {
    final sug = inv.sugestaoVinculo;
    const cor = Color(0xFF0EA5E9);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: cor.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: cor.withValues(alpha: 0.35)),
        ),
        child: Row(children: [
          const Icon(Icons.sync_rounded, color: cor),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              tr('Automático pelo Open Finance · {0}. '
              'Aplicações, resgates e o valor chegam do banco sozinhos.', [rotuloAtualizadoBanco(inv.atualizadoBancoEm)]),
              style: const TextStyle(fontSize: 12.5),
            ),
          ),
        ]),
      ),
      if (inv.vinculoManualId.isNotEmpty) ...[
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () => _repo.desvincular(widget.uidDoc, inv, inv.vinculoManualId),
          icon: const Icon(Icons.link_off_rounded),
          label: Text(tr('Desvincular da aplicação manual')),
        ),
      ],
      if (sug != null) ...[
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Text(tr('Parece ser «{0}» (manual).', [sug.nome])),
          FilledButton.tonal(
            onPressed: () => _repo.vincular(widget.uidDoc, inv, sug.id),
            child: Text(tr('Vincular')),
          ),
          TextButton(onPressed: () => _repo.recusarVinculo(widget.uidDoc, inv, sug.id), child: Text(tr('Não é'))),
        ]),
      ],
    ]);
  }

  Widget _posicaoBanco(Investimento inv, Color cor) => InvPainel(
        icone: Icons.account_balance_rounded,
        cor: cor,
        titulo: tr('Posição no banco'),
        subtitulo: tr('Valores informados pelo banco (Open Finance).'),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          LinhaValor('Valor bruto', brl(inv.valorBrutoBanco)),
          if (inv.irBanco != null) LinhaValor('IR', brl(inv.irBanco)),
          if (inv.iofBanco != null) LinhaValor('IOF', brl(inv.iofBanco)),
          LinhaValor('Líquido', brl(inv.valorLiquidoBanco ?? inv.valorBrutoBanco), negrito: true),
          const Divider(height: 24),
          if (inv.rotuloTaxaBanco.isNotEmpty) LinhaValor('Rentabilidade', inv.rotuloTaxaBanco),
          if (inv.vencimento.isNotEmpty) LinhaValor('Vencimento', dataBr(inv.vencimento)),
          if ((inv.extras['emissor'] ?? '').toString().isNotEmpty) LinhaValor('Emissor', inv.extras['emissor'].toString()),
          LinhaValor('Atualizado', rotuloAtualizadoBanco(inv.atualizadoBancoEm)),
        ]),
      );

  /// Lançamentos da aplicação manual: cada um com «Editar» e «Excluir»
  /// visíveis; lista curta com «Mostrar mais» (nada de montar centenas).
  Widget _movimentosManual(Investimento inv, List<MovimentoInvestimento> movs) {
    final n = movs.length;
    final visiveis = n <= _movsVisiveis ? movs : movs.sublist(0, _movsVisiveis);
    return InvPainel(
      icone: Icons.swap_vert_rounded,
      cor: AppColors.primary,
      titulo: tr('Lançamentos'),
      subtitulo: trv(n == 0 ? 'Nenhum lançamento ainda.' : '$n ${n == 1 ? 'lançamento' : 'lançamentos'} · toque em Editar ou Excluir'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final m in visiveis)
          MovimentoLinhaCard(
            key: ValueKey('mov_${m.id}_${m.data}'),
            titulo: trv(m.resgate ? tr('Retirada (resgate)') : tr('Aplicação')),
            valor: m.valor,
            data: m.data,
            detalhe: trv([
              if (m.obs.isNotEmpty) m.obs,
              if (m.transacoes.isEmpty) 'sem lançamento no Financeiro',
            ].join(' · ')),
            icone: m.resgate ? Icons.south_west_rounded : Icons.north_east_rounded,
            cor: m.resgate ? kCorRetirada : AppColors.primary,
            bloqueadoMotivo: motivoBloqueioMovimento(inv, m),
            onEditar: () => unawaited(_editarMovimento(inv, m)),
            onExcluir: () => unawaited(_excluirMovimento(inv, m)),
          ),
        if (n > visiveis.length)
          TextButton.icon(
            onPressed: () => setState(() => _movsVisiveis += 30),
            icon: const Icon(Icons.expand_more_rounded),
            label: Text(tr('Mostrar mais ({0})', [n - visiveis.length])),
          ),
      ]),
    );
  }

  Widget _movimentosBanco(Investimento inv) {
    final movs = inv.movimentosBanco;
    const rotulos = {'aporte': 'Aplicação', 'resgate': 'Resgate', 'rendimento': 'Rendimento', 'outro': 'Movimento'};
    return InvPainel(
      icone: Icons.swap_vert_rounded,
      cor: AppColors.primary,
      titulo: tr('Movimentações no banco'),
      subtitulo: trv(movs.isEmpty
          ? tr('O banco ainda não enviou movimentações.')
          : tr('{0} mais recentes · vêm do banco e se atualizam sozinhas', [movs.length])),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final m in movs.take(30))
          MovimentoLinhaCard(
            titulo: trv(rotulos[m['tipo']] ?? 'Movimento'),
            valor: ((m['valor'] as num?) ?? 0).toDouble(),
            data: (m['data'] ?? '').toString(),
            icone: m['tipo'] == 'resgate'
                ? Icons.south_west_rounded
                : m['tipo'] == 'rendimento'
                    ? Icons.payments_rounded
                    : Icons.north_east_rounded,
            cor: m['tipo'] == 'aporte'
                ? AppColors.primary
                : m['tipo'] == 'resgate'
                    ? kCorRetirada
                    : AppColors.financeReceita,
            bloqueadoMotivo: kMotivoMovimentoDoBanco,
          ),
      ]),
    );
  }

  Widget _pilula(String r, String v) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(trv(r), style: const TextStyle(color: Colors.white70, fontSize: 11)),
          Text(trv(v), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 13.5)),
        ]),
      );
}

class _DetalheCalc {
  _DetalheCalc(this.inv, this.r, this.ev, this.movs);
  final Investimento inv;
  final ResumoInvestimento r;
  final List<PontoEvolucao> ev;
  final List<MovimentoInvestimento> movs;
}
