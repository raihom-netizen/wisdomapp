import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/compartilhar_item_service.dart';
import 'arrasta_e_volta.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// Um item da lista em prévia de tela cheia.
class PreviaListaItem {
  const PreviaListaItem({
    required this.titulo,
    this.subtitulo = '',
    this.detalhe = '',
    this.valor = '',
    this.icone = Icons.event_note_rounded,
    this.emoji,
    this.cor = kCompartilharNavy,
    this.filtros = const {},
    this.textoCompartilhar = '',
    this.onAbrir,
    this.onDetalhes,
    this.onEditar,
    this.onExcluir,
  });

  final String titulo;
  final String subtitulo;

  /// Linha extra (anotações), cortada em 2 linhas.
  final String detalhe;

  /// Valor em destaque à direita (ex.: R$ 120,00).
  final String valor;
  final IconData icone;

  /// Emoji no lugar do ícone (símbolo do compromisso).
  final String? emoji;
  final Color cor;

  /// Rótulos dos chips de filtro a que este item pertence.
  final Set<String> filtros;

  /// Texto da prévia de compartilhar (vazio = sem botão compartilhar).
  final String textoCompartilhar;

  /// Toque no card (editar/abrir). A prévia fecha antes de chamar.
  final VoidCallback? onAbrir;

  /// «Detalhes» — abre por cima da prévia (não fecha).
  final VoidCallback? onDetalhes;

  /// «Editar» — abre por cima da prévia (não fecha). `true` = salvou: a
  /// prévia recarrega a lista (ver [PreviaListaTelaCheia.recarregar]).
  final Future<bool> Function()? onEditar;

  /// «Excluir» (quem chama confirma). `true` = excluiu: o item sai da prévia.
  final Future<bool> Function()? onExcluir;

  String get _busca =>
      '$titulo $subtitulo $detalhe $valor ${filtros.join(' ')}'.toLowerCase();
}

/// Lista em TELA CHEIA (padrão Controle Total): cabeçalho colorido com
/// «Retornar», busca, filtros em chips, cards coloridos com ações por item,
/// «Compartilhar tudo» e o botão verde «subir ao topo».
///
/// É o destino de todo card de número/resumo: tocar no contador abre a lista
/// que ele conta.
class PreviaListaTelaCheia extends StatefulWidget {
  const PreviaListaTelaCheia({
    super.key,
    required this.titulo,
    required this.itens,
    this.subtitulo,
    this.icone = Icons.list_alt_rounded,
    this.cor = kCompartilharNavy,
    this.filtros = const [],
    this.filtroInicial,
    this.vazio = 'Nada por aqui.',
    this.cabecalhoCompartilhar,
    this.recarregar,
    this.onPdf,
  });

  final String titulo;
  final String? subtitulo;
  final IconData icone;
  final Color cor;
  final List<PreviaListaItem> itens;

  /// Chips (além de «Todos»), na ordem em que aparecem.
  final List<String> filtros;
  final String? filtroInicial;
  final String vazio;

  /// Cabeçalho do «Compartilhar tudo» (null = usa o título).
  final String? cabecalhoCompartilhar;

  /// Relê os itens depois de editar/excluir (null = só tira o excluído).
  final Future<List<PreviaListaItem>> Function()? recarregar;

  /// Botão PDF no topo e na prévia do «Compartilhar tudo».
  final Future<void> Function()? onPdf;

  static Future<void> abrir(
    BuildContext context, {
    required String titulo,
    required List<PreviaListaItem> itens,
    String? subtitulo,
    IconData icone = Icons.list_alt_rounded,
    Color cor = kCompartilharNavy,
    List<String> filtros = const [],
    String? filtroInicial,
    String vazio = 'Nada por aqui.',
    String? cabecalhoCompartilhar,
    Future<List<PreviaListaItem>> Function()? recarregar,
    Future<void> Function()? onPdf,
  }) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => PreviaListaTelaCheia(
          titulo: titulo,
          itens: itens,
          subtitulo: subtitulo,
          icone: icone,
          cor: cor,
          filtros: filtros,
          filtroInicial: filtroInicial,
          vazio: vazio,
          cabecalhoCompartilhar: cabecalhoCompartilhar,
          recarregar: recarregar,
          onPdf: onPdf,
        ),
      ),
    );
  }

  @override
  State<PreviaListaTelaCheia> createState() => _PreviaListaTelaCheiaState();
}

class _PreviaListaTelaCheiaState extends State<PreviaListaTelaCheia> {
  static const _todos = 'Todos';
  final _scroll = ScrollController();
  String _busca = '';
  late String _filtro;
  bool _mostrarTopo = false;
  late List<PreviaListaItem> _itens = widget.itens;
  bool _recarregando = false;

  /// Depois de editar/excluir: relê a lista (ou só tira o item excluído).
  Future<void> _aposMudanca(PreviaListaItem e, {required bool excluiu}) async {
    void tirar() {
      if (excluiu && mounted) {
        setState(
            () => _itens = _itens.where((x) => !identical(x, e)).toList());
      }
    }

    final f = widget.recarregar;
    if (f == null) {
      tirar();
      return;
    }
    if (mounted) setState(() => _recarregando = true);
    try {
      final novos = await f();
      if (mounted) setState(() => _itens = novos);
    } catch (_) {
      tirar();
    } finally {
      if (mounted) setState(() => _recarregando = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _filtro = widget.filtroInicial != null &&
            widget.filtros.contains(widget.filtroInicial)
        ? widget.filtroInicial!
        : _todos;
    _scroll.addListener(() {
      final v = _scroll.hasClients && _scroll.offset > 420;
      if (v != _mostrarTopo) setState(() => _mostrarTopo = v);
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  List<PreviaListaItem> get _visiveis {
    final q = _busca.trim().toLowerCase();
    return _itens.where((e) {
      if (_filtro != _todos && !e.filtros.contains(_filtro)) return false;
      if (q.isNotEmpty && !e._busca.contains(q)) return false;
      return true;
    }).toList();
  }

  int _contar(String f) => f == _todos
      ? _itens.length
      : _itens.where((e) => e.filtros.contains(f)).length;

  void _compartilharTudo(List<PreviaListaItem> itens) {
    final textos = itens
        .map((e) => e.textoCompartilhar)
        .where((t) => t.trim().isNotEmpty)
        .toList();
    if (textos.isEmpty) return;
    final cab = widget.cabecalhoCompartilhar ?? '📋 *${widget.titulo}*';
    unawaited(CompartilharItem.abrirPrevia(
      context,
      titulo: trv(widget.titulo),
      texto: CompartilharItem.deVarios(cab, textos),
      cor: widget.cor,
      icone: widget.icone,
      onPdf: widget.onPdf,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final topo = MediaQuery.paddingOf(context).top;
    final fundo = dark ? const Color(0xFF0B1220) : const Color(0xFFEFF2F7);
    final itens = _visiveis;
    final podeCompartilhar =
        itens.any((e) => e.textoCompartilhar.trim().isNotEmpty);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: fundo,
        floatingActionButton: _mostrarTopo
            ? ArrastaEVolta(
                child: FloatingActionButton.small(
                  heroTag: 'previa_lista_topo',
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
        body: ListView(
          controller: _scroll,
          padding: EdgeInsets.zero,
          children: [
            PreviaCabecalho(
              titulo: trv(widget.titulo),
              subtitulo: trvN(widget.subtitulo),
              icone: widget.icone,
              cor: widget.cor,
              topo: topo,
              trailing: (podeCompartilhar || widget.onPdf != null)
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (widget.onPdf != null)
                          IconButton(
                            tooltip: 'PDF',
                            onPressed: () => unawaited(widget.onPdf!()),
                            style: IconButton.styleFrom(
                              backgroundColor:
                                  Colors.white.withValues(alpha: 0.14),
                              foregroundColor: Colors.white,
                            ),
                            icon: const Icon(Icons.picture_as_pdf_rounded),
                          ),
                        if (podeCompartilhar)
                          IconButton(
                            tooltip: tr('Compartilhar a lista'),
                            onPressed: () => _compartilharTudo(itens),
                            style: IconButton.styleFrom(
                              backgroundColor:
                                  Colors.white.withValues(alpha: 0.14),
                              foregroundColor: Colors.white,
                            ),
                            icon: const Icon(Icons.ios_share_rounded),
                          ),
                      ],
                    )
                  : null,
            ),
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1200),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 90),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _campoBusca(dark),
                      if (widget.filtros.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        _chips(dark),
                      ],
                      const SizedBox(height: 12),
                      if (_recarregando)
                        const Padding(
                          padding: EdgeInsets.only(bottom: 8),
                          child: LinearProgressIndicator(minHeight: 3),
                        ),
                      Text(
                        trv('${itens.length} ${itens.length == 1 ? 'item' : 'itens'}'),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: dark
                              ? const Color(0xFF9CA3AF)
                              : const Color(0xFF475569),
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (itens.isEmpty)
                        _vazio(dark)
                      else
                        _grade(itens, dark),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _campoBusca(bool dark) {
    final cor = widget.cor;
    return TextField(
      onChanged: (v) => setState(() => _busca = v),
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: tr('Buscar…'),
        prefixIcon: Icon(Icons.search_rounded, color: dark ? null : cor),
        filled: true,
        fillColor: dark ? const Color(0xFF111827) : Colors.white,
        isDense: true,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: cor.withValues(alpha: 0.2)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: cor.withValues(alpha: 0.2)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: cor, width: 1.6),
        ),
      ),
    );
  }

  Widget _chips(bool dark) {
    final todos = [_todos, ...widget.filtros];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final f in todos)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text(trv('$f · ${_contar(f)}'),
                    style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: _filtro == f ? Colors.white : null)),
                selected: _filtro == f,
                showCheckmark: false,
                selectedColor: widget.cor,
                backgroundColor: dark ? const Color(0xFF111827) : Colors.white,
                side: BorderSide(color: widget.cor.withValues(alpha: 0.35)),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20)),
                onSelected: (_) => setState(() => _filtro = f),
              ),
            ),
        ],
      ),
    );
  }

  /// Grade moderna: 1 coluna no celular, 2 no tablet, 3 na tela larga.
  Widget _grade(List<PreviaListaItem> itens, bool dark) {
    return LayoutBuilder(builder: (context, c) {
      final w = c.maxWidth;
      final cols = w >= 1000 ? 3 : (w >= 640 ? 2 : 1);
      if (cols == 1) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [for (final e in itens) _card(e, dark)],
        );
      }
      const gap = 10.0;
      final largura = (w - gap * (cols - 1)) / cols;
      return Wrap(
        spacing: gap,
        children: [
          for (final e in itens)
            SizedBox(width: largura, child: _card(e, dark)),
        ],
      );
    });
  }

  Widget _vazio(bool dark) => Container(
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
          color: dark ? const Color(0xFF111827) : Colors.white,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          children: [
            Icon(Icons.inbox_rounded,
                size: 40, color: widget.cor.withValues(alpha: 0.6)),
            const SizedBox(height: 8),
            Text(
              trv(_busca.isEmpty ? widget.vazio : 'Nada encontrado para «$_busca».'),
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ],
        ),
      );

  Widget _card(PreviaListaItem e, bool dark) {
    final cor = e.cor;
    final superficie = dark ? const Color(0xFF111827) : Colors.white;
    final titulo = dark ? Colors.white : const Color(0xFF0F172A);
    final sec = dark ? const Color(0xFF9CA3AF) : const Color(0xFF475569);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: e.onAbrir == null
              ? null
              : () {
                  Navigator.of(context).maybePop();
                  e.onAbrir!();
                },
          child: Ink(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [superficie, cor.withValues(alpha: dark ? 0.14 : 0.07)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: cor.withValues(alpha: 0.3)),
              boxShadow: [
                BoxShadow(
                  color: cor.withValues(alpha: 0.12),
                  blurRadius: 12,
                  offset: const Offset(0, 5),
                ),
              ],
            ),
            padding: const EdgeInsets.fromLTRB(12, 12, 8, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                            colors: [cor, cor.withValues(alpha: 0.75)]),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: e.emoji != null
                          ? Text(trv(e.emoji!), style: const TextStyle(fontSize: 19))
                          : Icon(e.icone, color: Colors.white, size: 20),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            trv(e.titulo),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: 15,
                                color: titulo),
                          ),
                          if (e.subtitulo.isNotEmpty)
                            Text(
                              trv(e.subtitulo),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w800,
                                  color: cor),
                            ),
                          if (e.detalhe.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 3),
                              child: Text(
                                trv(e.detalhe),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 12,
                                    height: 1.3,
                                    fontWeight: FontWeight.w600,
                                    color: sec),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (e.valor.isNotEmpty) ...[
                      const SizedBox(width: 6),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 120),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerRight,
                          child: Text(
                            trv(e.valor),
                            maxLines: 1,
                            style: TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: 14.5,
                                color: cor),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (e.onAbrir != null ||
                    e.onDetalhes != null ||
                    e.onEditar != null ||
                    e.onExcluir != null ||
                    e.textoCompartilhar.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      if (e.onAbrir != null)
                        _acao(Icons.edit_rounded, 'Abrir',
                            const Color(0xFF0EA5E9), () {
                          Navigator.of(context).maybePop();
                          e.onAbrir!();
                        }),
                      if (e.onDetalhes != null)
                        _acao(Icons.visibility_rounded, 'Detalhes',
                            const Color(0xFF8B5CF6), e.onDetalhes!),
                      if (e.onEditar != null)
                        _acao(Icons.edit_rounded, 'Editar',
                            const Color(0xFF2563EB), () async {
                          final ok = await e.onEditar!();
                          if (ok) await _aposMudanca(e, excluiu: false);
                        }),
                      if (e.onExcluir != null)
                        _acao(Icons.delete_outline_rounded, 'Excluir',
                            const Color(0xFFDC2626), () async {
                          final ok = await e.onExcluir!();
                          if (ok) await _aposMudanca(e, excluiu: true);
                        }),
                      if (e.textoCompartilhar.isNotEmpty)
                        _acao(Icons.share_rounded, 'Compartilhar',
                            kCompartilharVerde, () {
                          unawaited(CompartilharItem.abrirPrevia(
                            context,
                            titulo: trv(e.titulo),
                            texto: trv(e.textoCompartilhar),
                            cor: e.cor,
                            icone: e.icone,
                          ));
                        }),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _acao(IconData ic, String rotulo, Color c, VoidCallback f) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.only(right: 6),
        child: Material(
          color: c.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: f,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(ic, size: 16, color: c),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      trv(rotulo),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w900,
                          color: c),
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
}

