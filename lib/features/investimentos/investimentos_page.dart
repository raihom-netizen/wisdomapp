// Carteira de Investimentos — painel no padrão do Financeiro:
//  - topo com patrimônio bruto/líquido e rendeu hoje/mês/acumulado;
//  - seletor Dia · Semana · Mês · Ano (muda gráficos e rendimento do período);
//  - fileira de cards de BANCO (mesmo desenho dos cards de conta do
//    Financeiro); tocar num banco filtra a página inteira;
//  - gráficos: evolução do patrimônio, rendimento por período (barras),
//    distribuição por banco/tipo e carteira × CDI × poupança;
//  - aplicações agrupadas por banco (cabeçalho + subtotal), lista lazy.
//
// Desempenho (lição de 04/10): nada de cálculo no build. Os totais são
// memorizados por lista/índices/dia; as séries por período são calculadas
// FORA da thread de tela (isolate no Android/iOS; em fatias na Web) e
// guardadas por período — trocar de banco só soma o que já está pronto.

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' hide showModalBottomSheet;
import 'package:controle_total_premium/widgets/sheet_com_voltar.dart';

import '../../constants/finance_account_visuals.dart';
import '../../models/finance_account.dart';
import '../../models/user_profile.dart';
import '../../screens/bank_connection_screen.dart';
import '../../theme/app_colors.dart';
import '../../theme/theme_context.dart';
import '../../utils/firestore_user_doc_id.dart';
import '../../utils/premium_upgrade.dart';
import '../../widgets/finance_bank_brand_thumb.dart';
import 'investimento_detalhe_page.dart';
import 'investimento_nova_page.dart';
import 'investimentos_calculo.dart';
import 'investimentos_graficos.dart';
import 'investimentos_origem.dart';
import 'investimentos_periodos.dart';
import 'investimentos_rapido.dart';
import 'investimentos_repo.dart';
import 'investimentos_ui_comum.dart';
import 'package:controle_total_premium/utils/firestore_offline_ext.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// Totais da carteira (usado pelo painel e pelo card do Financeiro).
class TotaisCarteira {
  double bruto = 0, liquido = 0, investido = 0, mes = 0, dia = 0, acumulado = 0;
  final Map<String, double> porTipo = {};
  final Map<String, double> porBanco = {};
  final Map<String, ResumoInvestimento> porId = {};

  static TotaisCarteira de(List<Investimento> lista, IndicesBcb idx, String hoje) {
    final t = TotaisCarteira();
    for (final i in lista) {
      // Manual vinculada a uma automática fica fora (a do banco a representa).
      if (!i.contaNaCarteira) continue;
      final r = resumo(i, idx, hoje);
      t.porId[i.id] = r;
      final p = r.posicao;
      if (p.bruto <= 0.004 && p.investido <= 0.004) continue;
      t.bruto += p.bruto;
      // Automática (Open Finance): o líquido é o que o banco informou.
      t.liquido += liquidoParaSomar(i, p);
      t.investido += p.investido;
      t.mes += r.rendMes ?? 0;
      t.dia += r.rendDia ?? 0;
      t.acumulado += r.rendAcumulado;
      t.porTipo[i.tipo] = (t.porTipo[i.tipo] ?? 0) + p.bruto;
      final banco = i.banco.trim().isEmpty ? 'Sem banco' : i.banco.trim();
      t.porBanco[banco] = (t.porBanco[banco] ?? 0) + p.bruto;
    }
    return t;
  }

  /// Soma só das aplicações de [ids] a partir do que já foi calculado
  /// (filtro por banco: não recalcula nada).
  TotaisCarteira so(Iterable<Investimento> itens) {
    final t = TotaisCarteira();
    for (final i in itens) {
      final r = porId[i.id];
      if (r == null) continue;
      t.porId[i.id] = r;
      final p = r.posicao;
      if (p.bruto <= 0.004 && p.investido <= 0.004) continue;
      t.bruto += p.bruto;
      // Automática (Open Finance): o líquido é o que o banco informou.
      t.liquido += liquidoParaSomar(i, p);
      t.investido += p.investido;
      t.mes += r.rendMes ?? 0;
      t.dia += r.rendDia ?? 0;
      t.acumulado += r.rendAcumulado;
      t.porTipo[i.tipo] = (t.porTipo[i.tipo] ?? 0) + p.bruto;
    }
    return t;
  }
}

/// Séries de todas as aplicações num período (roda num isolate).
Map<String, SerieInvestimento> _seriesDaCarteira(
        ({List<Investimento> lista, IndicesBcb idx, List<FaixaPeriodo> faixas}) r) =>
    {for (final i in r.lista) i.id: serieDoInvestimento(i, r.idx, r.faixas)};

/// O que a página mostra, memorizado por lista/índices/dia/contas.
class _Base {
  _Base(this.lista, this.totais, this.grupos, this.porBanco);
  final List<Investimento> lista;
  final TotaisCarteira totais;
  final List<GrupoBanco> grupos;
  final Map<String, TotaisCarteira> porBanco;
}

class _SeriesPeriodo {
  _SeriesPeriodo(this.faixas, this.porId);
  final List<FaixaPeriodo> faixas;
  final Map<String, SerieInvestimento> porId;
  final Map<String, SerieCarteira> _somas = {};

  /// Soma do banco (`null` = carteira inteira), memorizada.
  SerieCarteira de(GrupoBanco? g, List<Investimento> todas) => _somas.putIfAbsent(g?.chave ?? '*',
      () => somarSeries(faixas, (g?.itens ?? todas).map((i) => porId[i.id]).whereType<SerieInvestimento>()));
}

class InvestimentosPage extends StatefulWidget {
  const InvestimentosPage(
      {super.key, required this.uid, required this.profile, this.embutido = false, this.previa, this.previaFinancePro});
  final String uid;
  final UserProfile profile;

  /// `true` = módulo dentro do painel (shell), que já tem a barra azul
  /// principal: sem AppBar própria (regra do dono — sem título repetido); o
  /// botão «Configurar» vai para o canto do cartão «Patrimônio investido».
  /// `false` = aberta por Navigator (atalho do Financeiro/Início): barra com
  /// «Retornar».
  final bool embutido;

  /// Só para prints/testes de tela: dados fixos no lugar do Firestore.
  @visibleForTesting
  final ({List<Investimento> lista, IndicesBcb indices})? previa;

  /// Só para prints/testes: `true` = Finance Pro com investimentos automáticos
  /// liberados (sem chamar o servidor); `false` = Premium (só manual).
  @visibleForTesting
  final bool? previaFinancePro;

  @override
  State<InvestimentosPage> createState() => _InvestimentosPageState();
}

class _InvestimentosPageState extends State<InvestimentosPage> {
  InvestimentosRepo get _repo => InvestimentosRepo.instance;
  late final String _uidDoc = firestoreUserDocIdForAppShell(widget.uid);

  // Assinado UMA vez (Firestore Web — nunca `.snapshots()` dentro do build).
  late final Stream<List<Investimento>> _stream =
      widget.previa != null ? Stream.value(widget.previa!.lista) : _repo.stream(_uidDoc);
  late final Future<({double mediaMensal, double sugestao})> _reserva = widget.previa != null
      ? Future.value((mediaMensal: 4200.0, sugestao: 25200.0))
      : _repo.sugestaoReservaEmergencia(_uidDoc).catchError((_) => (mediaMensal: 0.0, sugestao: 0.0));
  IndicesBcb? _idx;
  Map<String, FinanceAccount> _contas = const {};
  int _contasVer = 0;

  PeriodoCarteira _periodo = PeriodoCarteira.mes;
  String? _bancoSel;

  // Memo da base.
  List<Investimento>? _memoFonte;
  IndicesBcb? _memoIdx;
  String _memoHoje = '';
  int _memoContas = -1;
  _Base? _base;

  // Séries por período (calculadas fora do build).
  final Map<PeriodoCarteira, _SeriesPeriodo> _series = {};
  final Set<PeriodoCarteira> _calculando = {};
  int _geracao = 0;

  // Animação de entrada só na 1ª montagem e só nos primeiros itens.
  bool _animou = false;

  // Finance Pro × Premium (lido UMA vez ao abrir; o servidor decide).
  bool? _automaticoLiberado; // null = ainda não sabe
  bool _financePro = false;
  List<Map<String, dynamic>> _conexoes = const [];

  // WisdomApp: sem Open Finance (Polp) nem Finance Pro — a carteira é manual.
  Future<void> _carregarFinancePro() async {
    if (!mounted) return;
    setState(() {
      _financePro = true; // esconde o convite do Finance Pro
      _automaticoLiberado = false;
      _conexoes = const [];
    });
  }

  @override
  void initState() {
    super.initState();
    final previa = widget.previa;
    if (widget.previaFinancePro != null) {
      _financePro = widget.previaFinancePro!;
      _automaticoLiberado = widget.previaFinancePro!;
      _conexoes = widget.previaFinancePro!
          ? const [
              {
                'id': 'c1',
                'institutionName': 'Banco Inter',
                'status': 'AUTHORISED',
                'produtos': ['ACCOUNT', 'INVESTMENTS']
              },
              {
                'id': 'c2',
                'institutionName': 'Nubank',
                'status': 'AUTHORISED',
                'produtos': ['ACCOUNT', 'CREDIT_CARD_ACCOUNT']
              },
            ]
          : const [];
    } else if (previa == null) {
      unawaited(_carregarFinancePro());
    }
    if (previa != null) {
      _idx = previa.indices;
      return;
    }
    _repo.indices().then((i) {
      if (mounted) setState(() => _idx = i);
    });
    contasParaInvestir(widget.uid).then((l) {
      if (!mounted || l.isEmpty) return;
      setState(() {
        _contas = {for (final c in l) c.id: c};
        _contasVer++;
      });
    });
  }

  bool get _podeEditar => widget.profile.hasActiveLicense;

  Future<void> _nova() async {
    if (!_podeEditar) {
      mostrarAvisoSeLicencaInativa(context, widget.profile);
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute<bool>(
        builder: (_) => InvestimentoNovaPage(
              uid: widget.uid,
              uidDoc: _uidDoc,
              lista: _memoFonte ?? const [],
              idx: _idx,
            )));
  }

  // ── Open Finance (automático) ─────────────────────────────────────────────

  void _abrirConexao({String? banco, bool atualizar = false}) {
    Navigator.of(context)
        .push(MaterialPageRoute<void>(
      builder: (_) => BankConnectionScreen(
        uid: _uidDoc,
        accountEmail: FirebaseAuth.instance.currentUser?.email,
      ),
    ))
        .then((_) {
      if (mounted && widget.previaFinancePro == null) unawaited(_carregarFinancePro());
    });
  }

  static bool _temInvest(Map<String, dynamic> c) =>
      ((c['produtos'] as List?) ?? const []).map((e) => e.toString().toUpperCase()).any((p) => const [
            'INVESTMENTS',
            'BANK_FIXED_INCOME',
            'CREDIT_FIXED_INCOME',
            'VARIABLE_INCOME',
            'TREASURE_TITLE',
            'FUND'
          ].contains(p));

  static bool _ativa(Map<String, dynamic> c) {
    final s = (c['status'] ?? '').toString().toUpperCase();
    return s == 'AUTHORISED' || s == 'AUTHORIZED' || s == 'ACTIVE';
  }

  /// Card da origem: Finance Pro → conexão/automático; Premium → convite discreto.
  Widget? _cardAutomatico(_Base base) {
    final liberado = _automaticoLiberado;
    if (liberado == null) return null;
    if (!liberado) {
      if (_financePro) return null; // Finance Pro sem a flag: nada a oferecer ainda.
      return Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () =>
              () {}(),
          child: Ink(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: context.appPanelDecoration(radius: 16),
            child: Row(children: [
              Icon(Icons.auto_awesome_rounded, color: context.appTextMuted, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text.rich(
                    TextSpan(children: [
                      TextSpan(
                          text: 'Quer automático? ',
                          style: TextStyle(fontWeight: FontWeight.w800, color: context.appTextPrimary)),
                      TextSpan(
                          text: 'Conheça o Finance Pro: seus investimentos chegam do banco sozinhos.',
                          style: TextStyle(color: context.appTextSecondary)),
                    ]),
                    style: const TextStyle(fontSize: 12.5)),
              ),
              Icon(Icons.chevron_right_rounded, color: context.appTextMuted),
            ]),
          ),
        ),
      );
    }
    final ativas = _conexoes.where(_ativa).toList();
    final com = ativas.where(_temInvest).toList();
    final sem = ativas.where((c) => !_temInvest(c)).toList();
    final autos = base.lista.where((i) => i.automatico).toList();
    DateTime? ultima;
    for (final i in autos) {
      final d = i.atualizadoBancoEm;
      if (d != null && (ultima == null || d.isAfter(ultima))) ultima = d;
    }
    const cor = Color(0xFF0EA5E9);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: context.appPanelDecoration(radius: 18, borderAccent: cor),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Icon(Icons.sync_rounded, color: cor),
          const SizedBox(width: 8),
          Expanded(
            child: Text(tr('Automático pelo Open Finance'),
                style: TextStyle(fontWeight: FontWeight.w900, color: context.appDeepTitle)),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: cor.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(tr('Finance Pro'), style: TextStyle(color: cor, fontWeight: FontWeight.w800, fontSize: 11)),
          ),
        ]),
        const SizedBox(height: 6),
        Text(
          trv(ativas.isEmpty
              ? 'Conecte seu banco e suas aplicações (CDB, LCI/LCA, Tesouro, fundos e ações) chegam sozinhas, com o valor do banco.'
              : com.isEmpty
                  ? 'Seus bancos estão conectados sem a permissão de investimentos. Atualize a autorização para trazer as aplicações.'
                  : '${autos.length} ${autos.length == 1 ? 'aplicação' : 'aplicações'} de ${com.length} '
                      '${com.length == 1 ? 'banco' : 'bancos'} · ${rotuloAtualizadoBanco(ultima)}'),
          style: TextStyle(fontSize: 12.5, color: context.appTextSecondary),
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (ativas.isEmpty)
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: cor),
              onPressed: () => _abrirConexao(),
              icon: const Icon(Icons.link_rounded, size: 18),
              label: Text(tr('Conectar banco')),
            ),
          for (final c in sem.take(3))
            OutlinedButton.icon(
              onPressed: () => _abrirConexao(banco: (c['institutionName'] ?? '').toString(), atualizar: true),
              icon: const Icon(Icons.verified_user_rounded, size: 18),
              label: Text(trv('Atualizar autorização · ${(c['institutionName'] ?? 'banco').toString()}'),
                  overflow: TextOverflow.ellipsis),
            ),
        ]),
      ]),
    );
  }

  /// Aportes mensais programados que venceram no mês e ainda não foram feitos.
  Widget? _cardAportesDoMes(_Base base, String hoje) {
    final pend = base.lista.where((i) => aporteMensalPendente(i, hoje)).toList();
    if (pend.isEmpty) return null;
    return InvPainel(
      icone: Icons.event_repeat_rounded,
      cor: AppColors.accent,
      titulo: tr('Aporte do mês'),
      subtitulo: tr('Programado por você — confirme quando fizer.'),
      child: Column(children: [
        for (final i in pend.take(6))
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(children: [
              Icon(iconeDoTipo(i.tipo), color: kCorPorTipo[i.tipo], size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(trv(i.nomeExibicao),
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text(trv(brl(i.aporteMensal!.valor)),
                      style: const TextStyle(fontWeight: FontWeight.w900, color: AppColors.accent)),
                ]),
              ),
              TextButton(
                onPressed: () => InvestimentosRepo.instance.marcarAporteMensal(_uidDoc, i, hoje.substring(0, 7)),
                child: Text(tr('Pular')),
              ),
              FilledButton(
                onPressed: () => registrarMovimentoRapido(context,
                    uid: widget.uid,
                    uidDoc: _uidDoc,
                    inv: i,
                    resgate: false,
                    idx: _idx,
                    valorInicial: i.aporteMensal!.valor,
                    mesDoAporteMensal: hoje.substring(0, 7)),
                child: Text(tr('Aplicar')),
              ),
            ]),
          ),
      ]),
    );
  }

  void _abrir(Investimento i) {
    Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => InvestimentoDetalhePage(uid: widget.uid, uidDoc: _uidDoc, investimentoId: i.id)));
  }

  Future<void> _config() async {
    var v = await _repo.rendimentoComoReceita(_uidDoc);
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: v,
                title: Text(tr('Rendimento vira receita ao resgatar')),
                subtitle: Text(tr('Ligado: no resgate, o que rendeu entra como receita em «Rendimentos». '
                    'Desligado: o resgate inteiro é só movimentação (fora das receitas).')),
                onChanged: (n) async {
                  setS(() => v = n);
                  await _repo.definirRendimentoComoReceita(_uidDoc, n);
                },
              ),
              const SizedBox(height: 6),
              Text(
                tr('Aplicar e resgatar nunca contam como despesa/receita: o dinheiro sai do saldo da conta e '
                'aparece como patrimônio investido.'),
                style: TextStyle(fontSize: 12.5, color: ctx.appTextMuted),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  // ── Memo e cálculo fora do build ──────────────────────────────────────────

  _Base _baseDe(List<Investimento> fonte, IndicesBcb idx, String hoje) {
    final memo = _base;
    if (memo != null &&
        identical(fonte, _memoFonte) &&
        identical(idx, _memoIdx) &&
        hoje == _memoHoje &&
        _memoContas == _contasVer) {
      return memo;
    }
    final lista = fonte.where((i) => i.contaNaCarteira).toList();
    final t = TotaisCarteira.de(lista, idx, hoje);
    final grupos = agruparPorBanco(lista,
        presetDaConta: (id) => _contas[id]?.preset, brutoDe: (i) => t.porId[i.id]?.posicao.bruto ?? 0);
    final b = _Base(lista, t, grupos, {for (final g in grupos) g.chave: t.so(g.itens)});
    // Lista/índices/dia mudaram: as séries antigas não valem mais.
    if (!identical(fonte, _memoFonte) || !identical(idx, _memoIdx) || hoje != _memoHoje) {
      _series.clear();
      _calculando.clear();
      _geracao++;
    }
    _memoFonte = fonte;
    _memoIdx = idx;
    _memoHoje = hoje;
    _memoContas = _contasVer;
    _base = b;
    return b;
  }

  void _pedirSeries(PeriodoCarteira p, _Base base, IndicesBcb idx, String hoje) {
    if (_series.containsKey(p) || _calculando.contains(p)) return;
    _calculando.add(p);
    final ger = _geracao;
    final lista = base.lista;
    final faixas = faixasDoPeriodo(p, hoje, idx, desde: primeiraMovimentacao(lista));
    Future<Map<String, SerieInvestimento>> tarefa;
    if (kIsWeb || widget.previa != null) {
      // Web não tem isolate: uma aplicação por vez, devolvendo a vez para a tela.
      tarefa = () async {
        final out = <String, SerieInvestimento>{};
        for (final i in lista) {
          await Future<void>.delayed(Duration.zero);
          if (!mounted || ger != _geracao) return out;
          out[i.id] = serieDoInvestimento(i, idx, faixas);
        }
        return out;
      }();
    } else {
      tarefa = compute(_seriesDaCarteira, (lista: lista, idx: idx, faixas: faixas));
    }
    tarefa.then((porId) {
      if (!mounted || ger != _geracao) return;
      setState(() {
        _calculando.remove(p);
        _series[p] = _SeriesPeriodo(faixas, porId);
      });
    }).catchError((Object _) {
      if (mounted && ger == _geracao) setState(() => _calculando.remove(p));
    });
  }

  // ── Visual do banco ───────────────────────────────────────────────────────

  ({List<Color> gradiente, IconData icone}) _visualBanco(GrupoBanco g) {
    final p = g.banco.preset;
    if (g.chave == kChaveSemBanco) {
      return (gradiente: const [Color(0xFF475569), Color(0xFF334155)], icone: Icons.account_balance_rounded);
    }
    if (p != null) {
      // A conta do Financeiro desse banco (pode ter cor personalizada).
      for (final i in g.itens) {
        final c = _contas[i.contaId];
        if (c != null && c.preset?.id == p.id) {
          final v = financeAccountVisualFor(c);
          return (gradiente: v.gradient, icone: p.icon);
        }
      }
      return (gradiente: [p.color1, p.color2], icone: p.icon);
    }
    final cor = kCoresBancos[g.chave.hashCode.abs() % kCoresBancos.length];
    return (gradiente: [cor, Color.lerp(cor, Colors.black, 0.35)!], icone: Icons.account_balance_rounded);
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final embutido = widget.embutido;
    return Scaffold(
      appBar: embutido
          ? null
          : AppBar(
              leadingWidth: 128,
              leading: Padding(
                padding: const EdgeInsets.only(left: 8),
                child: TextButton.icon(
                  onPressed: () => Navigator.of(context).maybePop(),
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.white,
                    backgroundColor: Colors.white.withValues(alpha: 0.16),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  icon: const Icon(Icons.arrow_back_rounded, size: 18),
                  label: Text(tr('Retornar'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                ),
              ),
              title: Text(tr('Investimentos'), maxLines: 1, overflow: TextOverflow.ellipsis),
              actions: [IconButton(tooltip: tr('Configurar'), icon: const Icon(Icons.tune_rounded), onPressed: _config)],
            ),
      // Embutido no painel: o canto direito é do botão verde «subir ao topo»
      // (e logo acima dele fica o Raio ⚡) — o «Nova aplicação» vai ao centro.
      floatingActionButtonLocation:
          embutido ? FloatingActionButtonLocation.centerFloat : FloatingActionButtonLocation.endFloat,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _nova,
        icon: const Icon(Icons.add_rounded),
        label: Text(tr('Nova aplicação')),
      ),
      body: SafeArea(
        top: !embutido,
        child: StreamBuilder<List<Investimento>>(
          stream: _stream,
          builder: (context, snap) {
            if (snap.hasError) {
              return Center(
                  child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(tr('Não foi possível carregar a carteira. Saia e entre de novo se persistir.'),
                    textAlign: TextAlign.center),
              ));
            }
            final idx = _idx;
            if (!snap.hasData || idx == null) return const Center(child: CircularProgressIndicator());
            final hoje = hojeBrasilia();
            final base = _baseDe(snap.data!, idx, hoje);
            if (_bancoSel != null && !base.grupos.any((g) => g.chave == _bancoSel)) _bancoSel = null;
            if (base.lista.isNotEmpty && !_series.containsKey(_periodo)) {
              final p = _periodo;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) _pedirSeries(p, base, idx, hoje);
              });
            }
            if (!_animou) {
              WidgetsBinding.instance.addPostFrameCallback((_) => _animou = true);
            }
            return LayoutBuilder(builder: (context, c) => _corpo(context, base, idx, hoje, c.maxWidth));
          },
        ),
      ),
    );
  }

  GrupoBanco? _grupoSel(_Base base) =>
      _bancoSel == null ? null : base.grupos.where((g) => g.chave == _bancoSel).firstOrNull;

  Widget _corpo(BuildContext context, _Base base, IndicesBcb idx, String hoje, double largura) {
    final g = _grupoSel(base);
    final t = g == null ? base.totais : (base.porBanco[g.chave] ?? TotaisCarteira());
    final sp = _series[_periodo];
    final serie = sp?.de(g, base.lista);
    final linhas = _linhasDaLista(base, g);
    final cardAuto = g == null ? _cardAutomatico(base) : null;
    final cardAportes = g == null ? _cardAportesDoMes(base, hoje) : null;

    final topo = <Widget>[
      _cabecalho(t, idx, g, serie),
      if (cardAuto != null) ...[const SizedBox(height: 12), cardAuto],
      if (cardAportes != null) ...[const SizedBox(height: 12), cardAportes],
      const SizedBox(height: 12),
      InvSeletorPeriodo<PeriodoCarteira>(
        opcoes: PeriodoCarteira.values,
        rotulo: (p) => p.rotulo,
        valor: _periodo,
        onMudar: (p) => setState(() => _periodo = p),
      ),
      if (base.lista.isNotEmpty) ...[
        const SizedBox(height: 14),
        _fileiraBancos(base, sp),
      ],
      if (g == null) ...[
        const SizedBox(height: 4),
        _cardReserva(base),
      ],
      if (base.lista.isEmpty) _vazio(),
    ];
    final graficos = base.lista.isEmpty ? const <Widget>[] : _graficos(base, g, t, sp, serie);

    if (largura >= 1100 && graficos.isNotEmpty) {
      // Tela larga (web/desktop/tablet deitado): aproveita a largura toda.
      // Esquerda = patrimônio + período + bancos + aplicações; direita =
      // gráficos em grade (2 colunas quando cabe). Antes a lista ficava
      // sozinha à direita e, com poucas aplicações, sobrava um vazio enorme.
      const maxTotal = 1800.0;
      final lateral = largura > maxTotal ? (largura - maxTotal) / 2 : 0.0;
      final util = largura - lateral * 2 - 20 - 20 - 16;
      final larguraDir = util * 6 / 11;
      final colunasDir = larguraDir >= 700 ? 2 : 1;
      return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          flex: 5,
          child: CustomScrollView(slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(20 + lateral, 16, 8, 0),
              sliver: SliverList(delegate: SliverChildListDelegate(topo)),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(20 + lateral, 16, 8, 120),
              sliver: _sliverLista(linhas, base, sp, g),
            ),
          ]),
        ),
        Expanded(
          flex: 6,
          child: ListView(
            padding: EdgeInsets.fromLTRB(8, 16, 20 + lateral, 120),
            children: [_grade(graficos, colunasDir)],
          ),
        ),
      ]);
    }
    final colunas = largura >= 720 ? 2 : 1;
    // Sem gráficos (carteira vazia) em tela larga: coluna única até 1400 px,
    // centrada, mas a rolagem continua na largura toda.
    final lado = largura > 1432 ? (largura - 1400) / 2 : 16.0;
    return CustomScrollView(slivers: [
      SliverPadding(
        padding: EdgeInsets.fromLTRB(lado, 12, lado, 0),
        sliver: SliverList(
          delegate: SliverChildListDelegate([
            ...topo,
            if (graficos.isNotEmpty) ...[const SizedBox(height: 14), _grade(graficos, colunas)],
          ]),
        ),
      ),
      SliverPadding(
        padding: EdgeInsets.fromLTRB(lado, 16, lado, 120),
        sliver: _sliverLista(linhas, base, sp, g),
      ),
    ]);
  }

  /// Gráficos em 1 ou 2 colunas (sem altura intrínseca: os gráficos usam
  /// LayoutBuilder).
  Widget _grade(List<Widget> itens, int colunas) {
    if (colunas <= 1 || itens.length <= 1) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (var k = 0; k < itens.length; k++) ...[if (k > 0) const SizedBox(height: 12), itens[k]],
      ]);
    }
    final filas = <Widget>[];
    for (var k = 0; k < itens.length; k += 2) {
      if (filas.isNotEmpty) filas.add(const SizedBox(height: 12));
      filas.add(Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: itens[k]),
        const SizedBox(width: 12),
        Expanded(child: k + 1 < itens.length ? itens[k + 1] : const SizedBox.shrink()),
      ]));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: filas);
  }

  // ── Topo ──────────────────────────────────────────────────────────────────

  Widget _cabecalho(TotaisCarteira t, IndicesBcb idx, GrupoBanco? g, SerieCarteira? serie) {
    final grad = g == null ? AppColors.logoGradient : _visualBanco(g).gradiente;
    final rendPeriodo = serie?.temDados == true ? serie!.rendAtual : null;
    final cdiPeriodo = serie?.temDados == true ? serie!.rendCdi.last : null;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(
          colors: grad.length > 1 ? grad : [grad.first, Color.lerp(grad.first, Colors.black, 0.3)!],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: [
          BoxShadow(color: grad.first.withValues(alpha: 0.30), blurRadius: 16, offset: const Offset(0, 6)),
        ],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          if (g != null) ...[
            Container(
              width: 30,
              height: 30,
              decoration:
                  BoxDecoration(color: Colors.white.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(9)),
              alignment: Alignment.center,
              child: FinanceBankBrandThumb(
                  preset: g.banco.preset, size: 24, onBrandGradient: true, fallbackIcon: _visualBanco(g).icone),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Text(trv(g == null ? tr('Patrimônio investido') : tr('Investido em {0}', [g.banco.nome])),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w700)),
          ),
          // Embutido no painel não há AppBar própria: «Configurar» fica aqui.
          if (widget.embutido) ...[
            Tooltip(
              message: tr('Configurar'),
              child: InkWell(
                onTap: _config,
                borderRadius: BorderRadius.circular(999),
                child: Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.18),
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white.withValues(alpha: 0.3)),
                  ),
                  child: const Icon(Icons.tune_rounded, color: Colors.white, size: 18),
                ),
              ),
            ),
            if (g != null) const SizedBox(width: 6),
          ],
          if (g != null)
            InkWell(
              onTap: () => setState(() => _bancoSel = null),
              borderRadius: BorderRadius.circular(999),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.close_rounded, color: Colors.white, size: 14),
                  SizedBox(width: 4),
                  Text(tr('Todos'), style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12)),
                ]),
              ),
            ),
        ]),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(trv(brl(t.bruto)),
              style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w900)),
        ),
        Text(tr('Líquido se resgatar hoje: {0}', [brl(t.liquido)]),
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
        const SizedBox(height: 12),
        LayoutBuilder(builder: (context, c) {
          final kpis = [
            ('Aplicado', brl(t.investido)),
            ('Último dia útil', brl(t.dia)),
            ('Rendeu no mês', brl(t.mes)),
            ('Acumulado', brl(t.acumulado)),
          ];
          final porLinha = c.maxWidth >= 560 ? 4 : 2;
          final w = (c.maxWidth - (porLinha - 1) * 8) / porLinha;
          return Wrap(spacing: 8, runSpacing: 8, children: [
            for (final k in kpis) SizedBox(width: w, child: _kpi(k.$1, k.$2)),
          ]);
        }),
        const SizedBox(height: 10),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
          ),
          child: Row(children: [
            const Icon(Icons.insights_rounded, color: Colors.white, size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                trv(rendPeriodo == null
                    ? '${_periodo.rendeuNo}: calculando…'
                    : '${rendeuNaFaixa(_periodo, serie!.faixas.last)}: ${brl(rendPeriodo)}'
                        '${cdiPeriodo == null ? '' : ' · no CDI 100%: ${brl(cdiPeriodo)}'}'),
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12.5),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 8),
        Text(trv('$kAvisoEstimativa${idx.ultimaAtualizacao.isEmpty ? '' : ' Taxas até ${dataBr(idx.ultimaAtualizacao)}.'}'),
            style: const TextStyle(color: Colors.white70, fontSize: 11.5)),
      ]),
    );
  }

  Widget _kpi(String r, String v) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(trv(r),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white70, fontSize: 11.5)),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(trv(v), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 14)),
          ),
        ]),
      );

  Widget _fileiraBancos(_Base base, _SeriesPeriodo? sp) {
    final grupos = base.grupos;
    String rendeu(SerieCarteira? s, TotaisCarteira t) {
      if (s != null && s.temDados && s.faixas.isNotEmpty) {
        return '${rendeuNaFaixa(_periodo, s.faixas.last).replaceFirst('Rendeu', 'rendeu')} ${brl(s.rendAtual)}';
      }
      return 'rendeu no mês ${brl(t.mes)}';
    }

    final todasSerie = sp?.de(null, base.lista);
    return SizedBox(
      height: 152,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.only(bottom: 8),
        itemCount: grupos.length + 1,
        itemBuilder: (context, k) {
          if (k == 0) {
            return InvBancoCard(
              titulo: tr('Todos os bancos'),
              valor: brl(base.totais.bruto),
              info: rendeu(todasSerie, base.totais),
              etiqueta: '${grupos.length} ${grupos.length == 1 ? 'banco' : 'bancos'}',
              gradiente: const [AppColors.primary, AppColors.deepBlue],
              icone: Icons.dashboard_rounded,
              selecionado: _bancoSel == null,
              sparkline: todasSerie?.temDados == true ? todasSerie!.bruto : const [],
              onTap: () => setState(() => _bancoSel = null),
            );
          }
          final g = grupos[k - 1];
          final t = base.porBanco[g.chave] ?? TotaisCarteira();
          final s = sp?.de(g, base.lista);
          final vis = _visualBanco(g);
          final n = g.itens.length;
          return InvBancoCard(
            titulo: trv(g.banco.nome),
            valor: brl(t.bruto),
            info: rendeu(s, t),
            etiqueta: '$n ${n == 1 ? 'aplicação' : 'aplicações'}',
            gradiente: vis.gradiente,
            icone: vis.icone,
            preset: g.banco.preset,
            selecionado: _bancoSel == g.chave,
            sparkline: s?.temDados == true ? s!.bruto : const [],
            onTap: () => setState(() => _bancoSel = _bancoSel == g.chave ? null : g.chave),
          );
        },
      ),
    );
  }

  Widget _vazio() => Container(
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.all(20),
        decoration: context.appPanelDecoration(radius: 18),
        child: Column(children: [
          Icon(Icons.savings_rounded, size: 48, color: AppColors.primary.withValues(alpha: 0.5)),
          const SizedBox(height: 8),
          Text(tr('Nenhuma aplicação ainda'), style: TextStyle(fontWeight: FontWeight.w800, color: context.appDeepTitle)),
          const SizedBox(height: 6),
          Text(
            tr('CDB, LCI/LCA, Tesouro, poupança, caixinhas, previdência, fundos, ações e FIIs. '
            'O rendimento é calculado com as taxas oficiais do Banco Central.'),
            textAlign: TextAlign.center,
            style: TextStyle(color: context.appTextSecondary),
          ),
        ]),
      );

  Widget _cardReserva(_Base base) {
    return FutureBuilder<({double mediaMensal, double sugestao})>(
      future: _reserva,
      builder: (context, s) {
        final r = s.data;
        if (r == null || r.sugestao <= 0) return const SizedBox.shrink();
        // Mesma posição de hoje que o resumo já calculou (sem refazer a conta).
        final liquidez = base.lista
            .where((i) => i.liquidezDiaria)
            .fold(0.0, (a, i) => a + (base.totais.porId[i.id]?.posicao.liquido ?? 0));
        final pct = (liquidez / r.sugestao).clamp(0.0, 1.0);
        return Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: context.appPanelDecoration(radius: 18, borderAccent: AppColors.accent),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Icon(Icons.health_and_safety_rounded, color: AppColors.accent),
                const SizedBox(width: 8),
                Expanded(
                    child: Text(tr('Reserva de emergência'),
                        style: TextStyle(fontWeight: FontWeight.w800, color: context.appDeepTitle))),
                Text(trv('${(pct * 100).round()}%'),
                    style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.accent)),
              ]),
              const SizedBox(height: 6),
              Text(
                tr('Sugestão: {0} (6 × a média de despesas dos últimos 3 meses, {1}/mês). '
                'Com liquidez diária você tem {2}.', [brl(r.sugestao), brl(r.mediaMensal), brl(liquidez)]),
                style: TextStyle(fontSize: 12.5, color: context.appTextSecondary),
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(value: pct, minHeight: 8, color: AppColors.accent),
              ),
            ]),
          ),
        );
      },
    );
  }

  // ── Gráficos ──────────────────────────────────────────────────────────────

  List<Widget> _graficos(_Base base, GrupoBanco? g, TotaisCarteira t, _SeriesPeriodo? sp, SerieCarteira? serie) {
    final out = <Widget>[];
    final sufixo = g == null ? '' : ' · ${g.banco.nome}';
    if (serie == null) {
      out.add(InvPainel(
        icone: Icons.show_chart_rounded,
        cor: AppColors.primary,
        titulo: tr('Calculando {0}…', [_periodo.descricao]),
        subtitulo: tr('Rendimento com as taxas oficiais, aplicação por aplicação.'),
        child: const SizedBox(height: 120, child: Center(child: CircularProgressIndicator())),
      ));
    } else if (serie.temDados) {
      final rotulos = [for (final f in serie.faixas) f.rotulo];
      // (a) Evolução do patrimônio.
      out.add(InvPainel(
        icone: Icons.show_chart_rounded,
        cor: AppColors.primary,
        titulo: tr('Evolução do patrimônio{0}', [sufixo]),
        subtitulo: tr('Valor bruto no fim de cada {0} × o que está aplicado.', [_unidade()]),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(spacing: 8, runSpacing: 6, children: [
            InvLegenda(cor: AppColors.primary, rotulo: tr('Patrimônio'), valor: brl(serie.bruto.last)),
            InvLegenda(
                cor: const Color(0xFF94A3B8), rotulo: tr('Aplicado'), valor: brl(serie.investido.last), tracejado: true),
          ]),
          const SizedBox(height: 12),
          InvLinhaChart(rotulos: rotulos, series: [
            InvSerieLinha('Patrimônio', AppColors.primary, serie.bruto, area: true),
            InvSerieLinha('Aplicado', const Color(0xFF94A3B8), serie.investido, tracejada: true),
          ]),
        ]),
      ));
      // (b) Rendimento por período (barras).
      out.add(InvPainel(
        icone: Icons.bar_chart_rounded,
        cor: const Color(0xFF1D4ED8),
        titulo: tr('Rendimento {0}{1}', [_periodo.descricao, sufixo]),
        subtitulo: tr('Quanto rendeu em cada {0} × as mesmas aplicações no CDI 100%.', [_unidade()]),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(spacing: 8, runSpacing: 6, children: [
            InvLegenda(cor: const Color(0xFF3B82F6), rotulo: tr('Sua carteira'), valor: brl(serie.rendTotal)),
            InvLegenda(
                cor: const Color(0xFF14B8A6),
                rotulo: tr('No CDI 100%'),
                valor: brl(serie.rendCdi.fold<double>(0, (a, b) => a + b))),
          ]),
          const SizedBox(height: 12),
          InvBarrasRendimento(serie: [
            for (var k = 0; k < serie.faixas.length; k++)
              (
                chave: serie.faixas[k].chave,
                rotulo: serie.faixas[k].rotulo,
                a: serie.rend[k] < 0 ? 0.0 : serie.rend[k],
                b: serie.rendCdi[k] < 0 ? 0.0 : serie.rendCdi[k],
              ),
          ]),
        ]),
      ));
    }

    // (c) Distribuição por banco / por tipo (por aplicação dentro de um banco).
    final tipos = t.porTipo.entries.toList();
    final porTipo = InvPainel(
      icone: Icons.donut_large_rounded,
      cor: const Color(0xFF8B5CF6),
      titulo: tr('Por tipo{0}', [sufixo]),
      subtitulo: tr('Patrimônio de hoje por tipo de aplicação.'),
      child: InvDistribuicao(
        titulo: tr('Investido'),
        itens: [
          for (final e in tipos)
            (
              nome: infoTipo(e.key).rotulo,
              valor: e.value,
              qtd: (g?.itens ?? base.lista).where((i) => i.tipo == e.key).length,
            ),
        ],
      ),
    );
    if (g == null) {
      out.add(InvPainel(
        icone: Icons.account_balance_rounded,
        cor: AppColors.accent,
        titulo: tr('Por banco'),
        subtitulo: tr('Patrimônio de hoje em cada banco. Toque num banco para filtrar.'),
        child: InvDistribuicao(
          titulo: tr('Investido'),
          itens: [
            for (final gr in base.grupos)
              (nome: gr.banco.nome, valor: base.porBanco[gr.chave]?.bruto ?? 0, qtd: gr.itens.length),
          ],
          onAbrir: (nome) {
            final gr = base.grupos.where((x) => x.banco.nome == nome).firstOrNull;
            if (gr != null) setState(() => _bancoSel = gr.chave);
          },
        ),
      ));
      out.add(porTipo);
    } else {
      out.add(porTipo);
      out.add(InvPainel(
        icone: Icons.list_alt_rounded,
        cor: AppColors.accent,
        titulo: tr('Por aplicação · {0}', [g.banco.nome]),
        subtitulo: tr('Patrimônio de hoje em cada aplicação do banco.'),
        child: InvDistribuicao(
          titulo: tr('Investido'),
          itens: [
            for (final i in g.itens) (nome: i.nomeExibicao, valor: t.porId[i.id]?.posicao.bruto ?? 0, qtd: 1),
          ],
          onAbrir: (nome) {
            final i = g.itens.where((x) => x.nomeExibicao == nome).firstOrNull;
            if (i != null) _abrir(i);
          },
        ),
      ));
    }

    // (d) Carteira × CDI × poupança.
    if (serie != null && serie.temDados) {
      final rotulos = [for (final f in serie.faixas) f.rotulo];
      final dif = serie.bruto.last - serie.cdi.last;
      out.add(InvPainel(
        icone: Icons.compare_arrows_rounded,
        cor: AppColors.amber,
        titulo: tr('Carteira × CDI × poupança{0}', [sufixo]),
        subtitulo: tr('Mesmas aplicações e resgates simulados no CDI 100% e na poupança (valores brutos).'),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(spacing: 8, runSpacing: 6, children: [
            InvLegenda(cor: AppColors.primary, rotulo: tr('Sua carteira'), valor: brl(serie.bruto.last)),
            InvLegenda(cor: AppColors.accent, rotulo: tr('CDI 100%'), valor: brl(serie.cdi.last), tracejado: true),
            InvLegenda(cor: AppColors.amber, rotulo: tr('Poupança'), valor: brl(serie.poupanca.last), tracejado: true),
          ]),
          const SizedBox(height: 12),
          InvLinhaChart(rotulos: rotulos, series: [
            InvSerieLinha('Sua carteira', AppColors.primary, serie.bruto, area: true),
            InvSerieLinha('CDI 100%', AppColors.accent, serie.cdi, tracejada: true),
            InvSerieLinha('Poupança', AppColors.amber, serie.poupanca, tracejada: true),
          ]),
          const SizedBox(height: 8),
          Text(
            trv(dif.abs() < 0.005
                ? 'Hoje a carteira está igual ao CDI 100%.'
                : 'Hoje a carteira está ${brl(dif.abs())} ${dif > 0 ? 'acima' : 'abaixo'} do CDI 100%.'),
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: corDoValor(context, dif)),
          ),
          const SizedBox(height: 4),
          Text(tr('Ações/FIIs/fundos com valor informado à mão ficam de fora dos gráficos de evolução.'),
              style: TextStyle(fontSize: 11.5, color: context.appTextMuted)),
        ]),
      ));
    }
    return out;
  }

  String _unidade() => const ['dia útil', 'semana', 'mês', 'ano'][_periodo.index];

  // ── Lista agrupada por banco ──────────────────────────────────────────────

  List<Object> _linhasDaLista(_Base base, GrupoBanco? g) {
    final out = <Object>[];
    final grupos = g == null ? base.grupos : [g];
    final temAuto = grupos.any((gr) => gr.itens.any((i) => i.automatico));
    if (!temAuto) {
      for (final gr in grupos) {
        out.add(gr);
        out.addAll(gr.itens);
      }
      return out;
    }
    // Com Open Finance: «Automático» e «Manual» separados (o total, os bancos
    // e os gráficos continuam somando tudo).
    for (final auto in const [true, false]) {
      final subs = <_SubGrupo>[];
      for (final gr in grupos) {
        final itens = gr.itens.where((i) => i.automatico == auto).toList();
        if (itens.isNotEmpty) subs.add(_SubGrupo(gr, itens));
      }
      if (subs.isEmpty) continue;
      var total = 0.0;
      var qtd = 0;
      for (final s in subs) {
        for (final i in s.itens) {
          total += base.totais.porId[i.id]?.posicao.bruto ?? 0;
          qtd++;
        }
      }
      out.add(_Secao(auto, qtd, total));
      for (final s in subs) {
        out.add(s);
        out.addAll(s.itens);
      }
    }
    return out;
  }

  Widget _cabecalhoSecao(_Secao s) {
    final cor = s.automatico ? const Color(0xFF0EA5E9) : AppColors.primary;
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 2),
      child: Row(children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: cor.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(s.automatico ? Icons.sync_rounded : Icons.edit_rounded, size: 15, color: cor),
            const SizedBox(width: 6),
            Text(trv(s.automatico ? tr('Automático') : tr('Manual')),
                style: TextStyle(color: cor, fontWeight: FontWeight.w900, fontSize: 12.5)),
          ]),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(trv('${s.automatico ? 'Open Finance · ' : ''}${s.qtd} ${s.qtd == 1 ? 'aplicação' : 'aplicações'}'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: context.appTextMuted)),
        ),
        Text(trv(brl(s.total)), style: TextStyle(fontWeight: FontWeight.w900, color: context.appTextPrimary)),
      ]),
    );
  }

  Widget _sliverLista(List<Object> linhas, _Base base, _SeriesPeriodo? sp, GrupoBanco? g) {
    if (linhas.isEmpty) return const SliverToBoxAdapter(child: SizedBox.shrink());
    return SliverList.builder(
      itemCount: linhas.length + 1,
      itemBuilder: (context, k) {
        if (k == 0) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(trv(g == null ? tr('Aplicações por banco') : tr('Aplicações · {0}', [g.banco.nome])),
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16, color: context.appDeepTitle)),
          );
        }
        final o = linhas[k - 1];
        final w = switch (o) {
          _Secao s => _cabecalhoSecao(s),
          _SubGrupo s => _cabecalhoBanco(s.g, base, sp, itens: s.itens),
          GrupoBanco gr => _cabecalhoBanco(gr, base, sp),
          _ => _cardAplicacao(o as Investimento, base, sp),
        };
        if (_animou || k > 8) return w;
        return TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: Duration(milliseconds: 220 + 35 * k),
          curve: Curves.easeOutCubic,
          builder: (context, v, child) => Opacity(
            opacity: v,
            child: Transform.translate(offset: Offset(0, (1 - v) * 12), child: child),
          ),
          child: w,
        );
      },
    );
  }

  Widget _cabecalhoBanco(GrupoBanco g, _Base base, _SeriesPeriodo? sp, {List<Investimento>? itens}) {
    final t = base.porBanco[g.chave] ?? TotaisCarteira();
    final vis = _visualBanco(g);
    // Dentro de uma seção (Automático/Manual): subtotal só dos itens dela.
    final lista = itens ?? g.itens;
    final subtotal =
        itens == null ? t.bruto : itens.fold(0.0, (a, i) => a + (base.totais.porId[i.id]?.posicao.bruto ?? 0));
    final s = itens == null ? sp?.de(g, base.lista) : null;
    final rend = s != null && s.temDados ? s.rendAtual : null;
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => setState(() => _bancoSel = _bancoSel == g.chave ? null : g.chave),
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 8, 12, 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            gradient: LinearGradient(colors: [
              context.appAccentSurface(vis.gradiente.first, lightAlpha: 0.14, darkAlpha: 0.30),
              context.appAccentSurface(vis.gradiente.first, lightAlpha: 0.03, darkAlpha: 0.10),
            ]),
            border: Border.all(color: vis.gradiente.first.withValues(alpha: 0.35)),
          ),
          child: Row(children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                    colors: vis.gradiente.length > 1 ? vis.gradiente : [vis.gradiente.first, vis.gradiente.first]),
                borderRadius: BorderRadius.circular(10),
              ),
              alignment: Alignment.center,
              child: FinanceBankBrandThumb(
                  preset: g.banco.preset, size: 26, onBrandGradient: true, fallbackIcon: vis.icone),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(trv(g.banco.nome),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontWeight: FontWeight.w900, color: context.appTextPrimary)),
                Text(
                  trv('${lista.length} ${lista.length == 1 ? 'aplicação' : 'aplicações'}'
                  '${rend == null ? '' : ' · ${rendeuNaFaixa(_periodo, s!.faixas.last).toLowerCase()} ${brl(rend)}'}'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: context.appTextSecondary),
                ),
              ]),
            ),
            const SizedBox(width: 8),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(tr('Subtotal'), style: TextStyle(fontSize: 10.5, color: context.appTextMuted)),
              Text(trv(brl(subtotal)), style: TextStyle(fontWeight: FontWeight.w900, color: context.appTextPrimary)),
            ]),
          ]),
        ),
      ),
    );
  }

  Widget _cardAplicacao(Investimento i, _Base base, _SeriesPeriodo? sp) {
    final r = base.totais.porId[i.id];
    final cor = kCorPorTipo[i.tipo] ?? AppColors.primary;
    final p = r?.posicao;
    final si = sp?.porId[i.id];
    final rendPeriodo = si != null && si.calculada && si.rend.isNotEmpty ? si.rend.last : null;
    final rotuloPeriodo = const ['dia', 'semana', 'mês', 'ano'][_periodo.index];
    final valorPeriodo = rendPeriodo ?? r?.rendMes;
    final card = Padding(
      padding: EdgeInsets.only(bottom: !i.automatico && _podeEditar || i.sugestaoVinculo != null ? 0 : 10),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _abrir(i),
          child: Ink(
            padding: const EdgeInsets.all(14),
            decoration: context.appPanelDecoration(radius: 16, borderAccent: cor),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [cor.withValues(alpha: 0.22), cor.withValues(alpha: 0.10)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(iconeDoTipo(i.tipo), color: cor),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(trv(i.nomeExibicao),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontWeight: FontWeight.w800, color: context.appDeepTitle)),
                    Text(
                      trv([
                        i.rotuloTaxaExibicao,
                        if (i.vencimento.isNotEmpty) 'vence ${dataBr(i.vencimento)}',
                        if (i.liquidezDiaria) 'liquidez diária',
                      ].join(' · ')),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: context.appTextMuted),
                    ),
                  ]),
                ),
                const SizedBox(width: 8),
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text(trv(brl(p?.bruto ?? 0)),
                      style: TextStyle(fontWeight: FontWeight.w800, color: context.appTextPrimary)),
                  if (i.automatico && i.valorLiquidoBanco != null)
                    Text(tr('líquido {0}', [brl(i.valorLiquidoBanco)]),
                        style: TextStyle(fontSize: 12, color: context.appTextMuted))
                  else if (valorPeriodo != null)
                    Text(trv('${rendPeriodo != null ? rotuloPeriodo : 'mês'} ${brl(valorPeriodo)}'),
                        style: TextStyle(fontSize: 12, color: corDoValor(context, valorPeriodo))),
                ]),
              ]),
              // Selo da origem na largura toda (no celular não cabe ao lado do valor).
              if (i.automatico) ...[
                const SizedBox(height: 8),
                _seloAutomatico(i),
              ],
            ]),
          ),
        ),
      ),
    );
    final sug = i.automatico ? i.sugestaoVinculo : null;
    final podeMovimentar = !i.automatico && _podeEditar;
    if (sug == null && !podeMovimentar) return card;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      card,
      if (podeMovimentar)
        Padding(
          padding: const EdgeInsets.only(top: 6, left: 4, right: 4),
          child: Row(children: [
            _botaoRapido(
                Icons.add_rounded,
                'Aplicar',
                AppColors.primary,
                () => registrarMovimentoRapido(context,
                    uid: widget.uid, uidDoc: _uidDoc, inv: i, resgate: false, idx: _idx)),
            const SizedBox(width: 8),
            if ((p?.investido ?? 0) > 0)
              _botaoRapido(
                  Icons.remove_rounded,
                  'Resgatar',
                  AppColors.financeReceita,
                  () => registrarMovimentoRapido(context,
                      uid: widget.uid, uidDoc: _uidDoc, inv: i, resgate: true, idx: _idx)),
            const SizedBox(width: 8),
            Expanded(
              child: i.aporteMensal == null
                  ? const SizedBox.shrink()
                  : Text(tr('todo dia {0}: {1}', [i.aporteMensal!.dia, brl(i.aporteMensal!.valor)]),
                      textAlign: TextAlign.right,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, color: context.appTextMuted)),
            ),
          ]),
        ),
      if (sug != null) _cardSugestaoVinculo(i, sug),
      const SizedBox(height: 10),
    ]);
  }

  Widget _botaoRapido(IconData icone, String rotulo, Color cor, VoidCallback onTap) => SizedBox(
        height: 32,
        child: OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: cor,
            side: BorderSide(color: cor.withValues(alpha: 0.5)),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
          ),
          onPressed: onTap,
          icon: Icon(icone, size: 16),
          label: Text(trv(rotulo), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
        ),
      );

  Widget _seloAutomatico(Investimento i) {
    const cor = Color(0xFF0EA5E9);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: cor.withValues(alpha: 0.13), borderRadius: BorderRadius.circular(999)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.sync_rounded, size: 12, color: cor),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            trv(i.saldoPendente
                ? tr('Automático · aguardando o banco')
                : tr('Automático · {0}', [rotuloAtualizadoBanco(i.atualizadoBancoEm)])),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: cor, fontWeight: FontWeight.w800, fontSize: 11),
          ),
        ),
      ]),
    );
  }

  Widget _cardSugestaoVinculo(Investimento auto, ({String id, String nome}) sug) => Container(
        margin: const EdgeInsets.only(top: 6),
        padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
        decoration: BoxDecoration(
          color: context.appAccentSurface(AppColors.amber, lightAlpha: 0.10, darkAlpha: 0.20),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.amber.withValues(alpha: 0.45)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Icon(Icons.link_rounded, color: AppColors.amber, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(tr('Parece ser a sua «{0}» (manual). Vincular para não contar duas vezes?', [sug.nome]),
                  style: TextStyle(fontSize: 12.5, color: context.appTextPrimary)),
            ),
          ]),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            TextButton(
              onPressed: () => InvestimentosRepo.instance.recusarVinculo(_uidDoc, auto, sug.id),
              child: Text(tr('Não é')),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppColors.amber, foregroundColor: Colors.black),
              onPressed: () async {
                await InvestimentosRepo.instance.vincular(_uidDoc, auto, sug.id);
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                      content:
                          Text(tr('Vinculada. «{0}» continua guardada, mas o valor que conta é o do banco.', [sug.nome]))));
                }
              },
              child: Text(tr('Vincular')),
            ),
          ]),
        ]),
      );
}

/// Cabeçalho de seção da lista (Automático × Manual).
class _Secao {
  const _Secao(this.automatico, this.qtd, this.total);
  final bool automatico;
  final int qtd;
  final double total;
}

/// Banco dentro de uma seção (só os itens daquela origem).
class _SubGrupo {
  const _SubGrupo(this.g, this.itens);
  final GrupoBanco g;
  final List<Investimento> itens;
}
