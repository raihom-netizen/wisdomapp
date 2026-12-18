import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' as fa;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../constants/currency_formats.dart';
import '../models/financial_goal.dart';
import '../models/user_profile.dart';
import '../services/compartilhar_item_service.dart';
import '../services/goal_deposit_service.dart';
import '../theme/app_colors.dart';
import '../theme/theme_context.dart';
import '../utils/fifty_two_weeks_plan.dart';
import '../utils/firestore_user_doc_id.dart';
import '../utils/goal_objective_visuals.dart';
import '../utils/home_shell_layout.dart';
import '../utils/keyboard_form_scaffold.dart';
import '../utils/premium_upgrade.dart';
import '../widgets/create_financial_goal_dialog.dart';
import '../widgets/goal_52_weeks_objective_card.dart';
import '../widgets/goal_contributions_sheet.dart';
import '../widgets/goal_ui_moderno.dart';
import '../widgets/keyed_stream_builder.dart';
import '../widgets/previa_lista_tela_cheia.dart';
import '../widgets/arrasta_e_volta.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';
import 'package:controle_total_premium/l10n/erro_amigavel.dart';

/// Categorias de metas (estrutura base Premium).
final List<GoalCategory> kGoalCategories = GoalCategory.values.toList();

/// Sugestões rápidas de metas para o usuário escolher ou inspirar.
const List<Map<String, String>> kMetaSugestoes = [
  {'title': 'Comprar um carro', 'emoji': '🚗', 'cat': 'veiculo'},
  {
    'title': 'Pagar contas / quitar dívidas',
    'emoji': '📋',
    'cat': 'personalizada'
  },
  {
    'title': 'Reserva de emergência',
    'emoji': '🛡️',
    'cat': 'reserva_emergencia'
  },
  {'title': 'Viagem', 'emoji': '✈️', 'cat': 'viagem'},
  {'title': 'Reforma da casa', 'emoji': '🏠', 'cat': 'casa'},
  {'title': 'Curso ou especialização', 'emoji': '📚', 'cat': 'estudo'},
  {'title': 'Investimento', 'emoji': '📈', 'cat': 'investimento'},
  {'title': 'Outro', 'emoji': '🎯', 'cat': 'personalizada'},
];

/// Módulo Objetivos (padrão Controle Total, cores WISDOMAPP): resumo em
/// azul-marinho/dourado com números clicáveis (abrem a lista em prévia tela
/// cheia), cards coloridos por tipo com progresso e ações, formulários em
/// tela cheia com «Retornar» e botão verde «subir ao topo».
class MetaFinanceiraScreen extends StatefulWidget {
  final String uid;
  final UserProfile profile;
  final void Function(int index)? onNavigateTo;

  const MetaFinanceiraScreen(
      {super.key, required this.uid, required this.profile, this.onNavigateTo});

  @override
  State<MetaFinanceiraScreen> createState() => _MetaFinanceiraScreenState();
}

enum _GoalListSort { prazo, titulo, valorAlvoDesc }

class _MetaFinanceiraScreenState extends State<MetaFinanceiraScreen> {
  /// Entra na chave da escuta das metas: «Atualizar» depois de erro reabre a
  /// consulta (antes o botão só redesenhava a mesma escuta já encerrada).
  int _metasTentativa = 0;
  StreamSubscription<fa.User?>? _authStateSub;

  _GoalListSort _goalListSort = _GoalListSort.prazo;

  final ScrollController _scroll = ScrollController();
  bool _mostrarTopo = false;

  /// Total guardado por meta — vem da escuta de depósitos de cada card (sem
  /// consulta extra).
  final Map<String, double> _guardado = {};

  static const _fConcluidas = 'Concluídas';
  static const _fAndamento = 'Em andamento';
  static const _fComDeposito = 'Com depósito';
  static const _f52 = '52 semanas';

  /// Blindagem: usa UID efetivo (titular quando sub-login).
  String get _userDocId => firestoreUserDocIdStrictFromSession();

  @override
  void initState() {
    super.initState();
    _authStateSub = fa.FirebaseAuth.instance.authStateChanges().listen((_) {
      if (mounted) setState(() {});
    });
    _scroll.addListener(() {
      final v = _scroll.hasClients && _scroll.offset > 420;
      if (v != _mostrarTopo) setState(() => _mostrarTopo = v);
    });
  }

  @override
  void dispose() {
    _authStateSub?.cancel();
    _authStateSub = null;
    _scroll.dispose();
    super.dispose();
  }

  void _onSaldo(String goalId, double valor) {
    if (!mounted) return;
    final antes = _guardado[goalId];
    if (antes != null && (antes - valor).abs() < 0.005) return;
    setState(() => _guardado[goalId] = valor);
  }

  Future<void> _criarMeta(BuildContext context) async {
    await showCreateFinancialGoalDialog(
      context,
      profile: widget.profile,
      uid: widget.uid,
    );
  }

  Future<void> _editarMeta(BuildContext context,
      QueryDocumentSnapshot<Map<String, dynamic>> goalDoc) async {
    if (!widget.profile.hasActiveLicense) {
      mostrarAvisoSeLicencaInativa(context, widget.profile);
      return;
    }
    await showFinancialGoalFormPage(
      context,
      profile: widget.profile,
      uid: widget.uid,
      goalDoc: goalDoc,
    );
  }

  Future<void> _excluirMeta(BuildContext context,
      QueryDocumentSnapshot<Map<String, dynamic>> goalDoc) async {
    if (!widget.profile.hasActiveLicense) {
      mostrarAvisoSeLicencaInativa(context, widget.profile);
      return;
    }
    // Pergunta se apaga também os depósitos (subcoleção) e os lançamentos do
    // Financeiro ligados à meta (goalId). Padrão: manter (comportamento antigo).
    ({int contributions, int transactions}) links =
        (contributions: 0, transactions: 0);
    try {
      links = await GoalDepositService.countGoalLinks(
        uid: widget.uid,
        goalRef: goalDoc.reference,
      );
    } catch (_) {}
    if (!context.mounted) return;
    var delContribs = false;
    var delTxs = false;
    final titulo = (goalDoc.data()['title'] ?? 'Meta').toString();
    final confirm = await confirmarExclusaoGoal(
      context,
      titulo: tr('Excluir meta'),
      mensagem: trv('Excluir «$titulo»? Esta ação não pode ser desfeita.'),
      rotuloExcluir: 'Excluir meta',
      extras: (ctx, setDlg) => [
        if (links.contributions > 0)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: delContribs,
            activeColor: AppColors.error,
            onChanged: (v) => setDlg(() => delContribs = v ?? false),
            title: Text(
              tr('Excluir também os {0} depósito(s) '
              'registrados na meta', [links.contributions]),
              style: const TextStyle(fontSize: 13.5),
            ),
          ),
        if (links.transactions > 0)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: delTxs,
            activeColor: AppColors.error,
            onChanged: (v) => setDlg(() => delTxs = v ?? false),
            title: Text(
              tr('Excluir também os {0} lançamento(s) '
              'do Financeiro ligados a esta meta', [links.transactions]),
              style: const TextStyle(fontSize: 13.5),
            ),
            subtitle: Text(
              tr('O saldo das contas volta a ficar como se a reserva não '
              'tivesse sido feita.'),
              style: TextStyle(fontSize: 12),
            ),
          ),
        if (links.contributions > 0 || links.transactions > 0)
          Text(
            tr('Desmarcado = continua guardado como está hoje.'),
            style: TextStyle(
              fontSize: 12,
              color: ctx.isDarkMode
                  ? ctx.appTextSecondary
                  : Colors.grey.shade700,
            ),
          ),
      ],
    );
    if (!confirm) return;
    try {
      await GoalDepositService.deleteGoal(
        uid: widget.uid,
        goalRef: goalDoc.reference,
        deleteContributions: delContribs,
        deleteTransactions: delTxs,
      );
      _guardado.remove(goalDoc.id);
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(tr('Meta excluída.'))));
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content:
                Text(trv('Erro ao excluir: ${erroAmigavel(e)}'))));
      }
    }
  }

  // ---------------------------------------------------------------- dados

  static String _tipoDaMeta(Map<String, dynamic> data) {
    final t = (data['title'] ?? '').toString().toLowerCase();
    if (t.contains('reforma')) return 'Reforma';
    if (t.contains('faculdade')) return 'Faculdade';
    if (t.contains('escola')) return 'Escola';
    switch (GoalCategory.fromId(data['category'] as String?).id) {
      case 'casa':
        return 'Casa';
      case 'viagem':
        return 'Viagem';
      case 'veiculo':
        return 'Carro';
      case 'estudo':
        return 'Escola';
      case 'reserva_emergencia':
        return 'Reserva';
      case 'investimento':
        return 'Investimento';
      default:
        return 'Personalizado';
    }
  }

  double _guardadoDe(String id) => _guardado[id] ?? 0;

  bool _concluida(QueryDocumentSnapshot<Map<String, dynamic>> d) {
    final alvo = (d.data()['targetAmount'] as num?)?.toDouble() ?? 0;
    return alvo > 0 && _guardadoDe(d.id) >= alvo - 0.004;
  }

  void _abrirPrevia(
    BuildContext context,
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs, {
    String? filtro,
    String titulo = 'Minhas metas',
    Color cor = kGoalNavy,
    IconData icone = Icons.savings_rounded,
  }) {
    final tipos = <String>{};
    final itens = <PreviaListaItem>[];
    for (final d in docs) {
      final data = d.data();
      final title = (data['title'] ?? 'Objetivo').toString();
      final alvo = (data['targetAmount'] as num?)?.toDouble() ?? 0;
      final guardado = _guardadoDe(d.id);
      final faltam = (alvo - guardado).clamp(0.0, double.infinity);
      final pct = alvo > 0 ? (guardado / alvo * 100).clamp(0, 100).round() : 0;
      final visual = goalVisualForData(data);
      final is52 = FiftyTwoWeeksPlan.is52WeeksGoal(data);
      final prazo = (data['dueDate'] as Timestamp?)?.toDate();
      final tipo = _tipoDaMeta(data);
      tipos.add(tipo);
      final pagas = FiftyTwoWeeksPlan.paidWeeksFromData(data).length;
      itens.add(PreviaListaItem(
        titulo: title,
        emoji: visual.emoji,
        icone: visual.icon,
        cor: visual.color,
        subtitulo:
            tr('{0} de {1} · {2}%', [CurrencyFormats.formatBRL(guardado), CurrencyFormats.formatBRL(alvo), pct]),
        detalhe: [
          tipo,
          if (is52) 'Projeto 52 semanas · $pagas de 52 semanas',
          if (!is52)
            prazo == null
                ? 'Sem prazo'
                : 'Prazo ${DateFormat('dd/MM/yyyy').format(prazo)}',
        ].join(' · '),
        valor: faltam <= 0.004
            ? 'Concluída'
            : 'Faltam ${CurrencyFormats.formatBRL(faltam)}',
        filtros: {
          tipo,
          _concluida(d) ? _fConcluidas : _fAndamento,
          if (guardado > 0.004) _fComDeposito,
          if (is52) _f52,
        },
        textoCompartilhar: CompartilharItem.deMeta(
          nome: title,
          alvo: alvo,
          guardado: guardado,
          prazo: is52 ? null : prazo,
          observacao: is52 ? 'Desafio 52 semanas · $pagas de 52 semanas pagas' : '',
        ),
        onAbrir: () => _editarMeta(context, d),
        onDetalhes: () => showGoalContributionsSheet(
          context: context,
          goalDoc: d,
          goalTitle: title,
          uid: widget.uid,
          profile: widget.profile,
        ),
      ));
    }
    unawaited(PreviaListaTelaCheia.abrir(
      context,
      titulo: titulo,
      subtitulo: tr('Toque em uma meta para editar · Detalhes abre os lançamentos'),
      icone: icone,
      cor: cor,
      itens: itens,
      filtros: [_fAndamento, _fConcluidas, _fComDeposito, _f52, ...tipos],
      filtroInicial: filtro,
      vazio: 'Nenhuma meta nesta lista.',
      cabecalhoCompartilhar: '🎯 *Minhas metas financeiras*',
    ));
  }

  // ---------------------------------------------------------------- tela

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final padding = MediaQuery.paddingOf(context);
    final isNarrow = width < 720;
    final embeddedInShell = widget.onNavigateTo != null;

    return Scaffold(
      resizeToAvoidBottomInset: scaffoldKeyboardResizeToAvoidBottomInset(
        embeddedInHomeShell: embeddedInShell,
      ),
      backgroundColor: Colors.transparent,
      floatingActionButton: _mostrarTopo
          ? ArrastaEVolta(
              child: FloatingActionButton.small(
                heroTag: 'metas_topo',
                backgroundColor: kCompartilharVerde,
                foregroundColor: Colors.white,
                tooltip: tr('Subir ao topo'),
                onPressed: () => _scroll.animateTo(0,
                    duration: const Duration(milliseconds: 320),
                    curve: Curves.easeOut),
                child: const Icon(Icons.keyboard_arrow_up_rounded),
              ),
            )
          : null,
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: context.isDarkMode
                ? context.appBodyGradient
                : const [
                    Color(0xFFF5F8FC),
                    Color(0xFFEEF3FA),
                    Color(0xFFE8F0F8),
                  ],
            stops: context.isDarkMode
                ? const [0.0, 0.5, 1.0]
                : const [0.0, 0.55, 1.0],
          ),
        ),
        child: SafeArea(
          top: false,
          bottom: homeShellSafeAreaBottom(embeddedInHomeShell: embeddedInShell),
          left: true,
          right: true,
          child: RepaintBoundary(
            child: CustomScrollView(
              controller: _scroll,
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      (isNarrow ? 16 : 24) + padding.left,
                      isNarrow ? 10 : 8,
                      (isNarrow ? 16 : 24) + padding.right,
                      homeShellScrollBottomPadding(
                        context,
                        embeddedInHomeShell: embeddedInShell,
                        tail: 20,
                      ),
                    ),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 900),
                        child: _buildConteudo(context),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildConteudo(BuildContext context) {
    final id = _userDocId;
    if (id.isEmpty) {
      return Padding(
        padding: EdgeInsets.all(40),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(strokeWidth: 2),
              SizedBox(height: 16),
              Text(tr('A sincronizar sessão…'), textAlign: TextAlign.center),
            ],
          ),
        ),
      );
    }
    // Escuta guardada no estado (KeyedStreamBuilder): setState da tela (ordem,
    // auth, totais) não reabre a consulta.
    return KeyedStreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      key: ValueKey<String>('meta-goals-$id'),
      streamKey: 'users/$id/goals|active|$_metasTentativa',
      create: () => FirebaseFirestore.instance
          .collection('users')
          .doc(id)
          .collection('goals')
          .where('status', isEqualTo: 'active')
          .snapshots(),
      builder: (context, snap) {
        if (snap.hasError) {
          return Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.error_outline_rounded,
                    size: 48, color: Colors.orange.shade700),
                const SizedBox(height: 16),
                Text(tr('Erro ao carregar metas. Tente novamente.'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        color: context.isDarkMode
                            ? context.appTextSecondary
                            : Colors.grey.shade700)),
                const SizedBox(height: 16),
                FilledButton.icon(
                    onPressed: () => setState(() => _metasTentativa++),
                    icon: const Icon(Icons.refresh_rounded),
                    label: Text(tr('Tentar de novo'))),
              ],
            ),
          );
        }
        if (snap.connectionState == ConnectionState.waiting && !snap.hasData) {
          return const Padding(
              padding: EdgeInsets.all(40),
              child: Center(child: CircularProgressIndicator()));
        }
        var docs = snap.data?.docs ?? [];
        if (docs.isEmpty) return _buildEmptyGoals();
        docs = docs.toList()
          ..sort((a, b) {
            final da = a.data();
            final db = b.data();
            switch (_goalListSort) {
              case _GoalListSort.prazo:
                final ta = da['dueDate'] as Timestamp?;
                final tb = db['dueDate'] as Timestamp?;
                if (ta == null && tb == null) return 0;
                if (ta == null) return 1;
                if (tb == null) return -1;
                return ta.compareTo(tb);
              case _GoalListSort.titulo:
                return (da['title'] ?? '')
                    .toString()
                    .toLowerCase()
                    .compareTo((db['title'] ?? '').toString().toLowerCase());
              case _GoalListSort.valorAlvoDesc:
                return ((db['targetAmount'] ?? 0) as num)
                    .compareTo((da['targetAmount'] ?? 0) as num);
            }
          });
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildPainelResumo(context, docs),
            const SizedBox(height: 14),
            _buildBarraAcoes(context, docs),
            const SizedBox(height: 14),
            for (var i = 0; i < docs.length; i++)
              // Entrada leve (sobe + aparece), escalonada por card.
              TweenAnimationBuilder<double>(
                key: ValueKey('goal-anim-${docs[i].id}'),
                tween: Tween(begin: 0, end: 1),
                duration: Duration(milliseconds: 320 + 80 * i.clamp(0, 5)),
                curve: Curves.easeOutCubic,
                builder: (context, t, child) => Opacity(
                  opacity: t,
                  child: Transform.translate(
                    offset: Offset(0, 18 * (1 - t)),
                    child: child,
                  ),
                ),
                child: Goal52WeeksObjectiveCard(
                  goalDoc: docs[i],
                  uid: widget.uid,
                  profile: widget.profile,
                  margin: const EdgeInsets.only(bottom: 20),
                  onEditGoal: () => _editarMeta(context, docs[i]),
                  onDeleteGoal: () => _excluirMeta(context, docs[i]),
                  onSaldoCalculado: _onSaldo,
                ),
              ),
          ],
        );
      },
    );
  }

  /// Faixa azul-marinho/dourado com os números do módulo — cada número abre
  /// a lista que ele conta em prévia tela cheia.
  Widget _buildPainelResumo(
    BuildContext context,
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) {
    var alvoTotal = 0.0;
    var guardadoTotal = 0.0;
    var concluidas = 0;
    for (final d in docs) {
      final alvo = (d.data()['targetAmount'] as num?)?.toDouble() ?? 0;
      alvoTotal += alvo;
      guardadoTotal += _guardadoDe(d.id);
      if (_concluida(d)) concluidas++;
    }
    final faltam = (alvoTotal - guardadoTotal).clamp(0.0, double.infinity);
    final progresso =
        alvoTotal > 0 ? (guardadoTotal / alvoTotal).clamp(0.0, 1.0) : 0.0;
    final andamento = docs.length - concluidas;

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: const LinearGradient(
          colors: [kGoalNavyDeep, kGoalNavy, Color(0xFF1E3A8A)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        border: Border.all(color: kGoalDourado.withValues(alpha: 0.55)),
        boxShadow: [
          BoxShadow(
            color: kGoalNavy.withValues(alpha: 0.32),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: kGoalDourado.withValues(alpha: 0.22),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.insights_rounded,
                    color: kGoalDourado, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  tr('Progresso geral · {0}%', [(progresso * 100).round()]),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 15,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: progresso),
              duration: const Duration(milliseconds: 700),
              curve: Curves.easeOutCubic,
              builder: (context, v, _) => LinearProgressIndicator(
                value: v,
                minHeight: 10,
                backgroundColor: Colors.white.withValues(alpha: 0.16),
                valueColor: const AlwaysStoppedAnimation(kGoalDourado),
              ),
            ),
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, c) {
              final cols = c.maxWidth >= 560 ? 4 : 2;
              const gap = 10.0;
              final w = (c.maxWidth - gap * (cols - 1)) / cols;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  SizedBox(
                    width: w,
                    child: _kpi(
                      icone: Icons.flag_rounded,
                      rotulo: tr('Metas ativas'),
                      valor: '${docs.length}',
                      cor: const Color(0xFF60A5FA),
                      onTap: () => _abrirPrevia(context, docs,
                          titulo: tr('Metas ativas')),
                    ),
                  ),
                  SizedBox(
                    width: w,
                    child: _kpi(
                      icone: Icons.savings_rounded,
                      rotulo: tr('Guardado'),
                      valor: CurrencyFormats.formatBRL(guardadoTotal),
                      cor: const Color(0xFF34D399),
                      onTap: () => _abrirPrevia(context, docs,
                          filtro: _fComDeposito,
                          titulo: tr('Metas com depósito'),
                          cor: const Color(0xFF059669)),
                    ),
                  ),
                  SizedBox(
                    width: w,
                    child: _kpi(
                      icone: Icons.trending_up_rounded,
                      rotulo: trv(andamento == 1 ? tr('Falta · 1 meta') : tr('Faltam · {0} metas', [andamento])),
                      valor: CurrencyFormats.formatBRL(faltam),
                      cor: const Color(0xFFFB923C),
                      onTap: () => _abrirPrevia(context, docs,
                          filtro: _fAndamento,
                          titulo: tr('Metas em andamento'),
                          cor: const Color(0xFFEA580C)),
                    ),
                  ),
                  SizedBox(
                    width: w,
                    child: _kpi(
                      icone: Icons.emoji_events_rounded,
                      rotulo: tr('Concluídas'),
                      valor: '$concluidas',
                      cor: kGoalDourado,
                      onTap: () => _abrirPrevia(context, docs,
                          filtro: _fConcluidas,
                          titulo: tr('Metas concluídas'),
                          cor: const Color(0xFFB7791F),
                          icone: Icons.emoji_events_rounded),
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _kpi({
    required IconData icone,
    required String rotulo,
    required String valor,
    required Color cor,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.white.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 10, 8, 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: cor.withValues(alpha: 0.45)),
          ),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: cor.withValues(alpha: 0.22),
                  shape: BoxShape.circle,
                ),
                child: Icon(icone, color: cor, size: 18),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        trv(valor),
                        maxLines: 1,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 16,
                        ),
                      ),
                    ),
                    Text(
                      trv(rotulo),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.82),
                        fontWeight: FontWeight.w700,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded,
                  size: 18, color: Colors.white.withValues(alpha: 0.7)),
            ],
          ),
        ),
      ),
    );
  }

  /// «Novo objetivo» + «Ver lista» + ordenação.
  Widget _buildBarraAcoes(
    BuildContext context,
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) {
    final muted =
        context.isDarkMode ? context.appTextSecondary : Colors.grey.shade700;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              flex: 3,
              child: _buildNovaMetaButton(label: tr('Novo objetivo')),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: OutlinedButton.icon(
                onPressed: () => _abrirPrevia(context, docs),
                icon: const Icon(Icons.manage_search_rounded, size: 20),
                label: Text(tr('Ver lista'),
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                style: OutlinedButton.styleFrom(
                  foregroundColor:
                      context.isDarkMode ? Colors.white : kGoalNavy,
                  minimumSize: const Size.fromHeight(52),
                  side: BorderSide(
                      color: kGoalDourado.withValues(alpha: 0.8), width: 1.4),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18)),
                  textStyle: const TextStyle(
                      fontWeight: FontWeight.w800, fontSize: 14),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              Icon(Icons.sort_rounded, size: 18, color: muted),
              const SizedBox(width: 6),
              Text(
                tr('Ordenar:'),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: muted,
                ),
              ),
              const SizedBox(width: 8),
              _buildSortChip(
                label: tr('Prazo'),
                selected: _goalListSort == _GoalListSort.prazo,
                onTap: () =>
                    setState(() => _goalListSort = _GoalListSort.prazo),
                active: _sortPrazo,
              ),
              const SizedBox(width: 8),
              _buildSortChip(
                label: tr('Título A-Z'),
                selected: _goalListSort == _GoalListSort.titulo,
                onTap: () =>
                    setState(() => _goalListSort = _GoalListSort.titulo),
                active: _sortTitulo,
              ),
              const SizedBox(width: 8),
              _buildSortChip(
                label: tr('Valor alvo'),
                selected: _goalListSort == _GoalListSort.valorAlvoDesc,
                onTap: () => setState(
                    () => _goalListSort = _GoalListSort.valorAlvoDesc),
                active: _sortValor,
                onActive: const Color(0xFF3D2A05),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// CTA principal — azul-marinho com borda dourada.
  Widget _buildNovaMetaButton({String label = 'Nova meta'}) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _criarMeta(context),
        borderRadius: BorderRadius.circular(18),
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [kGoalNavy, Color(0xFF2D5BFF)],
            ),
            border: Border.all(color: kGoalDourado.withValues(alpha: 0.8)),
            boxShadow: [
              BoxShadow(
                color: kGoalNavy.withValues(alpha: 0.35),
                blurRadius: 14,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          child: SizedBox(
            height: 52,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: kGoalDourado.withValues(alpha: 0.9),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: const Icon(Icons.add_rounded,
                        color: kGoalNavyDeep, size: 20),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      trv(label),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 15.5,
                        letterSpacing: 0.2,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  static const Color _sortPrazo = Color(0xFF0D9488);
  static const Color _sortTitulo = Color(0xFF2D5BFF);
  static const Color _sortValor = kGoalDourado;

  Widget _buildSortChip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
    required Color active,
    Color onActive = Colors.white,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            color: selected
                ? active
                : (context.isDarkMode ? context.appChipIdleBg : Colors.white),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: selected
                  ? active
                  : (context.isDarkMode
                      ? context.appChipIdleBorder
                      : active.withValues(alpha: 0.45)),
              width: 1.2,
            ),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: active.withValues(alpha: 0.35),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (selected) ...[
                Icon(Icons.check_rounded, size: 17, color: onActive),
                const SizedBox(width: 5),
              ],
              Text(
                trv(label),
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 13,
                  color: selected
                      ? onActive
                      : (context.isDarkMode ? context.appChipIdleLabel : active),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyGoals() {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
          colors: [kGoalNavyDeep, kGoalNavy],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        border: Border.all(color: kGoalDourado.withValues(alpha: 0.55)),
        boxShadow: [
          BoxShadow(
              color: kGoalNavy.withValues(alpha: 0.3),
              blurRadius: 16,
              offset: const Offset(0, 6))
        ],
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: kGoalDourado.withValues(alpha: 0.18),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.flag_rounded, size: 46, color: kGoalDourado),
          ),
          const SizedBox(height: 16),
          Text(
            tr('Nenhum objetivo ainda'),
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: 18, fontWeight: FontWeight.w900, color: Colors.white),
          ),
          const SizedBox(height: 8),
          Text(
            tr('Crie um objetivo com Projeto 52 semanas - o app monta a programação semanal automaticamente.'),
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: 14,
                height: 1.35,
                color: Colors.white.withValues(alpha: 0.85)),
          ),
          const SizedBox(height: 22),
          SizedBox(
            width: double.infinity,
            child: _buildNovaMetaButton(label: tr('Criar meu primeiro objetivo')),
          ),
        ],
      ),
    );
  }
}
