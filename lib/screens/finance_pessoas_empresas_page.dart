import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../constants/currency_formats.dart';
import '../constants/date_time_formats.dart';
import '../services/finance_parceiros_service.dart';
import '../services/relatorio_service.dart';
import '../theme/theme_context.dart';
import '../utils/finance_fora_dos_totais.dart';
import '../utils/finance_transactions_realtime.dart';
import '../utils/firestore_user_doc_id.dart';
import '../utils/pdf_financeiro_super_extrato.dart';
import '../widgets/categorias_rosca_moderna.dart';
import '../widgets/finance_parceiro_picker.dart';
import '../widgets/pdf_financeiro_formato_sheet.dart';
import 'report_preview_screen.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';
import 'package:controle_total_premium/l10n/erro_amigavel.dart';

const String kSemParceiro = 'Sem pessoa/empresa';

/// Uma linha do ranking: quanto saiu/entrou por pessoa ou empresa.
class TotalParceiro {
  TotalParceiro(this.chave, this.nome, this.tipo);
  final String chave;
  final String nome;

  /// `pessoa`, `empresa` ou vazio (sem pessoa/empresa).
  final String tipo;
  double total = 0;
  final docs = <QueryDocumentSnapshot<Map<String, dynamic>>>[];
}

/// Agrupa por pessoa/empresa (receita ou despesa), maior primeiro. Pagamento
/// de fatura e transferência ficam de fora, como nos totais do Financeiro.
List<TotalParceiro> totaisPorParceiro(
  Iterable<QueryDocumentSnapshot<Map<String, dynamic>>> docs, {
  required bool receita,
  String filtroTipo = '',
  bool incluirSem = true,
}) {
  final mapa = <String, TotalParceiro>{};
  for (final doc in docs) {
    final d = doc.data();
    if ('${d['type']}' != (receita ? 'income' : 'expense')) continue;
    if (financeForaDosTotais(d)) continue;
    final p = FinanceParceirosService.doLancamento(d);
    if (p == null && !incluirSem) continue;
    if (filtroTipo.isNotEmpty && (p == null || p.tipo != filtroTipo)) continue;
    final chave = p == null ? '' : (p.id.isNotEmpty ? p.id : 'n:${p.nome.toLowerCase()}');
    final t = mapa.putIfAbsent(chave, () => TotalParceiro(chave, p?.nome ?? kSemParceiro, p?.tipo ?? ''));
    t.total += ((d['amount'] as num?)?.toDouble() ?? 0).abs();
    t.docs.add(doc);
  }
  return mapa.values.toList()..sort((a, b) => b.total.compareTo(a.total));
}

/// Fatias para o gráfico moderno (Ícones · Pizza · Barras), com o ícone de
/// pessoa ou empresa.
List<CategoriaFatia> fatiasDeParceiros(List<TotalParceiro> itens) => [
      for (final t in itens)
        if (t.total > 0)
          CategoriaFatia(
            nome: t.nome,
            valor: t.total,
            qtd: t.docs.length,
            categoriaReal: t.chave,
            semCategoria: t.tipo.isEmpty,
            icone: t.tipo.isEmpty ? Icons.help_outline_rounded : iconeParceiro(t.tipo),
          ),
    ];

/// Gráfico moderno de pessoas/empresas: o mesmo das categorias (Ícones,
/// Pizza e Barras), pedido do dono 14/11/2026.
class GraficoParceiros extends StatelessWidget {
  const GraficoParceiros({super.key, required this.itens, required this.receita, this.onAbrir});
  final List<TotalParceiro> itens;
  final bool receita;
  final void Function(TotalParceiro)? onAbrir;

  @override
  Widget build(BuildContext context) {
    final porChave = {for (final t in itens) t.chave: t};
    return CategoriasRoscaModerna(
      fatias: fatiasDeParceiros(itens),
      titulo: receita ? tr('Receitas · quem pagou') : tr('Despesas · para quem'),
      textoVazio: 'Nenhum lançamento com pessoa/empresa no período. Escolha '
          '«Para quem» ou «Quem pagou» ao lançar.',
      onAbrir: onAbrir == null
          ? null
          : (f) {
              final t = porChave[f.categoriaReal];
              if (t != null) onAbrir!(t);
            },
    );
  }
}

/// Barras modernas do ranking (usadas no painel de gráficos e na página).
class RankingParceirosBarras extends StatelessWidget {
  const RankingParceirosBarras({
    super.key,
    required this.itens,
    required this.receita,
    this.limite,
    this.onTap,
  });

  final List<TotalParceiro> itens;
  final bool receita;
  final int? limite;
  final void Function(TotalParceiro)? onTap;

  @override
  Widget build(BuildContext context) {
    if (itens.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(20),
        child: Text(
          tr('Nenhum lançamento com pessoa/empresa no período. Escolha «Para quem» '
          'ou «Quem pagou» ao lançar.'),
          textAlign: TextAlign.center,
          style: TextStyle(color: context.appTextSecondary, height: 1.35),
        ),
      );
    }
    final soma = itens.fold<double>(0, (s, t) => s + t.total);
    final maior = itens.first.total <= 0 ? 1.0 : itens.first.total;
    final mostrar = limite == null ? itens : itens.take(limite!).toList();
    return Column(children: [
      for (final t in mostrar) _linha(context, t, soma, maior),
    ]);
  }

  Widget _linha(BuildContext context, TotalParceiro t, double soma, double maior) {
    final semCad = t.tipo.isEmpty;
    final cor = semCad ? const Color(0xFF94A3B8) : corParceiro(t.tipo);
    final fracao = (t.total / maior).clamp(0.02, 1.0);
    final pct = soma <= 0 ? 0 : (t.total / soma * 100);
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap == null ? null : () => onTap!(t),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            CircleAvatar(
              radius: 13,
              backgroundColor: cor.withValues(alpha: 0.16),
              child: Icon(semCad ? Icons.help_outline_rounded : iconeParceiro(t.tipo), size: 15, color: cor),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(trv(t.nome),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, color: context.appTextPrimary)),
            ),
            Text(trv('${pct.toStringAsFixed(0)}%  '),
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: context.appTextSecondary)),
            Text(CurrencyFormats.formatBRL(t.total),
                style: TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 13.5,
                    color: receita ? const Color(0xFF16A34A) : const Color(0xFFDC2626))),
          ]),
          const SizedBox(height: 5),
          LayoutBuilder(
            builder: (context, c) => Stack(children: [
              Container(
                height: 9,
                decoration: BoxDecoration(
                  color: cor.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              AnimatedContainer(
                duration: const Duration(milliseconds: 380),
                curve: Curves.easeOutCubic,
                height: 9,
                width: c.maxWidth * fracao,
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: [cor, Color.lerp(cor, Colors.white, 0.35)!]),
                  borderRadius: BorderRadius.circular(99),
                  boxShadow: [BoxShadow(color: cor.withValues(alpha: 0.30), blurRadius: 6, offset: const Offset(0, 2))],
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// Página «Pessoas e empresas»: quanto saiu e entrou por pessoa/empresa no
/// período, além das categorias (pedido do dono, 14/11/2026). Filtro
/// Pessoas/Empresas, toque abre os lançamentos dela e PDF analítico/sintético.
class FinancePessoasEmpresasPage extends StatefulWidget {
  const FinancePessoasEmpresasPage({
    super.key,
    required this.uid,
    this.nomeUsuario = '',
    this.inicio,
    this.receita = false,
  });

  final String uid;
  final String nomeUsuario;
  final DateTime? inicio;
  final bool receita;

  static Future<void> abrir(BuildContext context,
      {required String uid, String nomeUsuario = '', DateTime? inicio, bool receita = false}) {
    return Navigator.of(context).push<void>(MaterialPageRoute<void>(
      builder: (_) => FinancePessoasEmpresasPage(
          uid: uid, nomeUsuario: nomeUsuario, inicio: inicio, receita: receita),
    ));
  }

  @override
  State<FinancePessoasEmpresasPage> createState() => _FinancePessoasEmpresasPageState();
}

class _FinancePessoasEmpresasPageState extends State<FinancePessoasEmpresasPage> {
  late DateTime _mes = DateTime((widget.inicio ?? DateTime.now()).year, (widget.inicio ?? DateTime.now()).month);
  late bool _receita = widget.receita;
  String _filtroTipo = '';
  late Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>> _stream = _abrir();

  // Memo: o agrupamento só refaz com lista nova ou filtro novo.
  List<QueryDocumentSnapshot<Map<String, dynamic>>>? _memoDocs;
  Object? _memoChave;
  List<TotalParceiro> _memo = const [];

  DateTime get _de => DateTime(_mes.year, _mes.month, 1);
  DateTime get _ate => DateTime(_mes.year, _mes.month + 1, 0, 23, 59, 59);

  Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>> _abrir() =>
      financeTransactionsPeriodDocs(
          uid: firestoreUserDocIdForAppShell(widget.uid), rangeStart: _de, rangeEnd: _ate);

  void _mudarMes(int delta) => setState(() {
        _mes = DateTime(_mes.year, _mes.month + delta);
        _stream = _abrir();
      });

  List<TotalParceiro> _totais(List<QueryDocumentSnapshot<Map<String, dynamic>>> docs) {
    final chave = (_receita, _filtroTipo);
    if (identical(docs, _memoDocs) && chave == _memoChave) return _memo;
    _memoDocs = docs;
    _memoChave = chave;
    return _memo = totaisPorParceiro(docs, receita: _receita, filtroTipo: _filtroTipo);
  }

  @override
  Widget build(BuildContext context) {
    final rotuloMes = toBeginningOfSentenceCase(dataNoIdioma("MMMM 'de' y").format(_mes));
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Pessoas e empresas'), style: TextStyle(fontWeight: FontWeight.w900)),
        actions: [
          IconButton(
            tooltip: tr('Cadastro'),
            icon: const Icon(Icons.manage_accounts_rounded),
            onPressed: () => _gerenciarCadastro(context),
          ),
        ],
      ),
      body: StreamBuilder<List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
        stream: _stream,
        builder: (context, snap) {
          final docs = snap.data ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[];
          final itens = _totais(docs);
          final total = itens.fold<double>(0, (s, t) => s + t.total);
          return ListView(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 24 + MediaQuery.paddingOf(context).bottom),
            children: [
              // Cabeçalho colorido com o período e o total.
              Container(
                padding: const EdgeInsets.fromLTRB(8, 10, 8, 14),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: _receita
                        ? const [Color(0xFF065F46), Color(0xFF10B981)]
                        : const [Color(0xFF7F1D1D), Color(0xFFDC2626), Color(0xFF9333EA)],
                  ),
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Column(children: [
                  Row(children: [
                    IconButton(
                      onPressed: () => _mudarMes(-1),
                      icon: const Icon(Icons.chevron_left_rounded, color: Colors.white),
                    ),
                    Expanded(
                      child: Text(trv(rotuloMes),
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 17)),
                    ),
                    IconButton(
                      onPressed: () => _mudarMes(1),
                      icon: const Icon(Icons.chevron_right_rounded, color: Colors.white),
                    ),
                  ]),
                  Text(trv(_receita ? tr('Recebido de pessoas e empresas') : tr('Pago a pessoas e empresas')),
                      style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  FittedBox(
                    child: Text(CurrencyFormats.formatBRL(total),
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 28)),
                  ),
                  if (!snap.hasData)
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: LinearProgressIndicator(minHeight: 2, color: Colors.white),
                    ),
                ]),
              ),
              const SizedBox(height: 12),
              SegmentedButton<bool>(
                segments: [
                  ButtonSegment(value: false, label: Text(tr('Despesas')), icon: Icon(Icons.north_east_rounded)),
                  ButtonSegment(value: true, label: Text(tr('Receitas')), icon: Icon(Icons.south_west_rounded)),
                ],
                selected: {_receita},
                showSelectedIcon: false,
                onSelectionChanged: (s) => setState(() => _receita = s.first),
              ),
              const SizedBox(height: 8),
              SegmentedButton<String>(
                segments: [
                  ButtonSegment(value: '', label: Text(tr('Todos'))),
                  ButtonSegment(value: FinanceParceirosService.kPessoa, label: Text(tr('Pessoas'))),
                  ButtonSegment(value: FinanceParceirosService.kEmpresa, label: Text(tr('Empresas'))),
                ],
                selected: {_filtroTipo},
                showSelectedIcon: false,
                onSelectionChanged: (s) => setState(() => _filtroTipo = s.first),
              ),
              const SizedBox(height: 12),
              _botaoPdf(
                'Exportar PDF · analítico ou sintético',
                () => _exportar(context, itens.expand((t) => t.docs).toList(), 'Pessoas e empresas'),
                habilitado: itens.isNotEmpty,
              ),
              const SizedBox(height: 12),
              GraficoParceiros(
                itens: itens,
                receita: _receita,
                onAbrir: (t) => _abrirDetalhe(context, t),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                decoration: context.appPanelDecoration(radius: 18),
                child: RankingParceirosBarras(
                  itens: itens,
                  receita: _receita,
                  onTap: (t) => _abrirDetalhe(context, t),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _botaoPdf(String texto, VoidCallback onTap, {bool habilitado = true}) => Opacity(
        opacity: habilitado ? 1 : 0.5,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: [Color(0xFFDC2626), Color(0xFF9333EA)]),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: habilitado ? onTap : null,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 12),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  const Icon(Icons.picture_as_pdf_rounded, color: Colors.white, size: 20),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(trv(texto),
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 13.5)),
                  ),
                ]),
              ),
            ),
          ),
        ),
      );

  /// PDF: no sintético, o agrupamento é por pessoa/empresa (o nome vai no
  /// campo da categoria); no analítico, a lista dia a dia com a pessoa no título.
  Future<void> _exportar(
      BuildContext context, List<QueryDocumentSnapshot<Map<String, dynamic>>> docs, String rotulo) async {
    final formato = await escolherFormatoPdfFinanceiro(context,
        soTipoInicial: _receita ? 'receita' : 'despesa');
    if (formato == null || !context.mounted) return;
    final nav = Navigator.of(context);
    final msg = ScaffoldMessenger.of(context);
    try {
      var rec = 0.0, desp = 0.0;
      final linhas = <Map<String, dynamic>>[];
      for (final doc in docs) {
        final m = doc.data();
        final receita = '${m['type']}' == 'income';
        final v = ((m['amount'] as num?)?.toDouble() ?? 0).abs();
        if (receita) {
          rec += v;
        } else {
          desp += v;
        }
        final ts = m['date'];
        final dt = ts is Timestamp ? ts.toDate() : null;
        final p = FinanceParceirosService.doLancamento(m);
        final desc = (m['description'] ?? '').toString().trim();
        final cat = (m['category'] ?? '').toString().trim();
        linhas.add({
          'sortMs': dt?.millisecondsSinceEpoch ?? 0,
          'data': dt == null ? '' : DateTimeFormats.dateBR.format(dt),
          'categoria': formato.modo == 'sintetico' ? (p?.nome ?? kSemParceiro) : cat,
          'titulo': [
            if (p != null) p.nome,
            if (desc.isNotEmpty) desc else if (cat.isNotEmpty) cat,
          ].join(' · '),
          'tipo': receita ? 'receita' : 'despesa',
          'valor': v,
          'observacao': (m['observacao'] ?? '').toString().trim(),
        });
      }
      final logo = await RelatorioService.loadPdfLogoBytesOnce();
      final bytes = await gerarPdfFinanceiroSuperExtrato(
        transacoes: linhas,
        nomeUsuario: widget.nomeUsuario,
        conta: rotulo,
        periodo: '${DateTimeFormats.dateBR.format(_de)} a ${DateTimeFormats.dateBR.format(_ate)}',
        saldoAbertura: 0,
        totalReceitas: rec,
        totalDespesas: desp,
        logoPngBytes: logo,
        modo: formato.modo,
        soTipo: formato.soTipo,
        agrupamento: 'pessoa/empresa',
      );
      if (!mounted) return;
      await nav.push<void>(MaterialPageRoute<void>(
        builder: (_) => ReportPreviewScreen(
          bytes: bytes,
          filename: RelatorioService.reportFilenameFromPeriod(
              formato.modo == 'sintetico' ? 'pessoas_empresas_sintetico' : 'pessoas_empresas', _de, _ate, rotulo),
        ),
      ));
    } catch (e) {
      msg.showSnackBar(SnackBar(content: Text(tr('Não consegui gerar o PDF: {0}', [erroAmigavel(e)]))));
    }
  }

  Future<void> _abrirDetalhe(BuildContext context, TotalParceiro t) async {
    final docs = [...t.docs]..sort((a, b) {
        final da = (a.data()['date'] as Timestamp?)?.toDate() ?? DateTime(2000);
        final db = (b.data()['date'] as Timestamp?)?.toDate() ?? DateTime(2000);
        return db.compareTo(da);
      });
    await Navigator.of(context).push<void>(MaterialPageRoute<void>(
      builder: (ctx) => Scaffold(
        appBar: AppBar(title: Text(trv(t.nome), style: const TextStyle(fontWeight: FontWeight.w900))),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            Text(
              trv('${docs.length} ${docs.length == 1 ? 'lançamento' : 'lançamentos'} · ${CurrencyFormats.formatBRL(t.total)}'),
              style: TextStyle(fontWeight: FontWeight.w800, color: ctx.appTextSecondary),
            ),
            const SizedBox(height: 10),
            _botaoPdf('Exportar PDF de ${t.nome}', () => _exportar(ctx, docs, t.nome)),
            const SizedBox(height: 12),
            for (final d in docs)
              Builder(builder: (_) {
                final m = d.data();
                final dt = (m['date'] as Timestamp?)?.toDate();
                final receita = '${m['type']}' == 'income';
                final pend = '${m['status']}' == 'pending';
                return Card(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  child: ListTile(
                    leading: Icon(receita ? Icons.south_west_rounded : Icons.north_east_rounded,
                        color: receita ? const Color(0xFF16A34A) : const Color(0xFFDC2626)),
                    title: Text(
                      trv((m['description'] ?? '').toString().trim().isNotEmpty
                          ? m['description'].toString()
                          : (m['category'] ?? '—').toString()),
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    subtitle: Text([
                      if (dt != null) DateTimeFormats.dateBR.format(dt),
                      (m['category'] ?? '').toString(),
                      if (pend) 'Pendente',
                    ].where((s) => s.isNotEmpty).join(' · ')),
                    trailing: Text(
                      CurrencyFormats.formatBRL(((m['amount'] as num?)?.toDouble() ?? 0).abs()),
                      style: TextStyle(
                          fontWeight: FontWeight.w900,
                          color: receita ? const Color(0xFF16A34A) : const Color(0xFFDC2626)),
                    ),
                  ),
                );
              }),
          ],
        ),
      ),
    ));
  }

  /// Cadastro: incluir, editar e excluir (excluir não mexe nos lançamentos).
  Future<void> _gerenciarCadastro(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: context.appSurface,
      builder: (ctx) => SizedBox(
        height: MediaQuery.sizeOf(ctx).height * 0.8,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              OutlinedButton.icon(
                onPressed: () => Navigator.pop(ctx),
                icon: const Icon(Icons.arrow_back_rounded, size: 18),
                label: Text(tr('Retornar'), style: TextStyle(fontWeight: FontWeight.w900)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(tr('Cadastro'), style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
              ),
            ]),
            const SizedBox(height: 10),
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
              onPressed: () => editarParceiro(ctx, uid: widget.uid),
              icon: const Icon(Icons.person_add_alt_1_rounded),
              label: Text(tr('Incluir pessoa ou empresa'), style: TextStyle(fontWeight: FontWeight.w900)),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: StreamBuilder<List<FinanceParceiro>>(
                stream: FinanceParceirosService.stream(widget.uid),
                initialData: FinanceParceirosService.ultimo(widget.uid),
                builder: (c, s) {
                  final l = s.data ?? const <FinanceParceiro>[];
                  if (l.isEmpty) {
                    return Center(
                      child: Text(tr('Nenhum cadastro ainda.'), style: TextStyle(color: c.appTextSecondary)),
                    );
                  }
                  return ListView.separated(
                    itemCount: l.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 6),
                    itemBuilder: (c, i) {
                      final p = l[i];
                      return ListTile(
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        tileColor: corParceiro(p.tipo).withValues(alpha: 0.07),
                        leading: CircleAvatar(
                          backgroundColor: corParceiro(p.tipo),
                          child: Icon(iconeParceiro(p.tipo), color: Colors.white, size: 20),
                        ),
                        title: Text(trv(p.nome), style: const TextStyle(fontWeight: FontWeight.w800)),
                        subtitle: Text(trv([p.empresa ? 'Empresa' : 'Pessoa', if (p.documento.isNotEmpty) p.documento]
                            .join(' · '))),
                        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                          IconButton(
                            tooltip: tr('Editar'),
                            icon: const Icon(Icons.edit_rounded),
                            onPressed: () => editarParceiro(c, uid: widget.uid, atual: p),
                          ),
                          IconButton(
                            tooltip: tr('Excluir'),
                            icon: const Icon(Icons.delete_rounded, color: Color(0xFFDC2626)),
                            onPressed: () async {
                              final ok = await showDialog<bool>(
                                context: c,
                                builder: (d) => AlertDialog(
                                  title: Text(tr('Excluir «{0}»?', [p.nome])),
                                  content: Text(
                                      tr('Sai só do cadastro. Os lançamentos continuam com o nome gravado.')),
                                  actions: [
                                    TextButton(onPressed: () => Navigator.pop(d, false), child: Text(tr('Retornar'))),
                                    FilledButton(
                                      style: FilledButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
                                      onPressed: () => Navigator.pop(d, true),
                                      child: Text(tr('Excluir')),
                                    ),
                                  ],
                                ),
                              );
                              if (ok == true) await FinanceParceirosService.excluir(widget.uid, p.id);
                            },
                          ),
                        ]),
                      );
                    },
                  );
                },
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
