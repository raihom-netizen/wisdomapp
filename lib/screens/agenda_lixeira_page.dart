import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../services/agenda_lixeira_service.dart';
import '../services/compartilhar_item_service.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';
import 'package:controle_total_premium/l10n/erro_amigavel.dart';

/// Lixeira da Agenda — tela moderna em tela cheia (padrão Controle Total).
/// Compromissos excluídos ficam 30 dias: restaurar (volta com o mesmo id) ou
/// excluir de vez. Seleção múltipla com toque longo.
class AgendaLixeiraPage extends StatefulWidget {
  const AgendaLixeiraPage({super.key, required this.userDocId});

  final String userDocId;

  static Future<void> abrir(BuildContext context, String userDocId) =>
      Navigator.of(context).push<void>(MaterialPageRoute<void>(
        builder: (_) => AgendaLixeiraPage(userDocId: userDocId),
      ));

  @override
  State<AgendaLixeiraPage> createState() => _AgendaLixeiraPageState();
}

class _AgendaLixeiraPageState extends State<AgendaLixeiraPage> {
  static const _cor = Color(0xFF334155);
  static const _filtros = ['Todos', 'Compromissos', 'Audiências'];

  late final Stream<List<AgendaLixeiraItem>> _stream;
  String _busca = '';
  String _filtro = 'Todos';
  final Set<String> _sel = {};
  bool _ocupado = false;

  @override
  void initState() {
    super.initState();
    _stream = AgendaLixeiraService.itens(widget.userDocId);
    unawaited(AgendaLixeiraService.limparExpirados(widget.userDocId));
  }

  List<AgendaLixeiraItem> _filtrar(List<AgendaLixeiraItem> l) {
    final q = _busca.trim().toLowerCase();
    return l.where((e) {
      if (_filtro == 'Compromissos' && e.ehAudiencia) return false;
      if (_filtro == 'Audiências' && !e.ehAudiencia) return false;
      if (q.isNotEmpty &&
          !'${e.titulo} ${e.dados['notes'] ?? ''}'.toLowerCase().contains(q)) {
        return false;
      }
      return true;
    }).toList();
  }

  void _msg(String t, {bool erro = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(trv(t)),
      behavior: SnackBarBehavior.floating,
      backgroundColor: erro ? const Color(0xFFB91C1C) : null,
    ));
  }

  Future<void> _restaurar(List<AgendaLixeiraItem> itens) async {
    if (itens.isEmpty || _ocupado) return;
    setState(() => _ocupado = true);
    var ok = 0;
    final problemas = <String>[];
    for (final it in itens) {
      final r = await AgendaLixeiraService.restaurar(widget.userDocId, it);
      if (r == null) {
        ok++;
      } else {
        problemas.add(r);
      }
    }
    if (!mounted) return;
    setState(() {
      _ocupado = false;
      _sel.clear();
    });
    final partes = [
      if (ok > 0) ok == 1 ? '1 compromisso restaurado' : '$ok compromissos restaurados',
      ...problemas.take(2),
      if (problemas.length > 2) '+${problemas.length - 2} com problema',
    ];
    _msg(partes.isEmpty ? 'Nada mudou.' : partes.join(' · '), erro: ok == 0 && problemas.isNotEmpty);
  }

  Future<void> _excluirDeVez(List<AgendaLixeiraItem> itens) async {
    if (itens.isEmpty || _ocupado) return;
    final n = itens.length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.delete_forever_rounded, color: Color(0xFFB91C1C), size: 34),
        title: Text(trv(n == 1 ? tr('Excluir de vez?') : tr('Excluir {0} itens de vez?', [n]))),
        content: Text(tr('Esta ação não pode ser desfeita: o compromisso não poderá mais ser restaurado.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Cancelar'))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFB91C1C)),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('Excluir de vez')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _ocupado = true);
    try {
      final apagados = await AgendaLixeiraService.excluirDeVez(widget.userDocId, itens);
      _msg(apagados == 1 ? '1 item apagado de vez.' : '$apagados itens apagados de vez.');
    } catch (e) {
      _msg('Erro ao excluir: ${erroAmigavel(e)}', erro: true);
    }
    if (mounted) {
      setState(() {
        _ocupado = false;
        _sel.clear();
      });
    }
  }

  Color _corItem(AgendaLixeiraItem e) {
    final h = e.colorHex.replaceAll('#', '').trim();
    if (h.length == 6) {
      final v = int.tryParse('FF$h', radix: 16);
      if (v != null) return Color(v);
    }
    return e.ehAudiencia ? const Color(0xFF1E40AF) : const Color(0xFF0F766E);
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final topo = MediaQuery.paddingOf(context).top;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: dark ? const Color(0xFF0B1220) : const Color(0xFFEFF2F7),
        body: StreamBuilder<List<AgendaLixeiraItem>>(
          stream: _stream,
          builder: (context, snap) {
            final todos = snap.data ?? const <AgendaLixeiraItem>[];
            final itens = _filtrar(todos);
            final selecionados = todos.where((e) => _sel.contains(e.id)).toList();
            return Column(
              children: [
                Expanded(
                  child: ListView(
                    padding: EdgeInsets.zero,
                    children: [
                      PreviaCabecalho(
                        titulo: tr('Lixeira da Agenda'),
                        subtitulo: tr('Compromissos excluídos ficam aqui por 30 dias — '
                            'restaure ou exclua de vez.'),
                        icone: Icons.delete_outline_rounded,
                        cor: _cor,
                        topo: topo,
                      ),
                      Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 900),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _resumo(todos, dark),
                                const SizedBox(height: 12),
                                TextField(
                                  onChanged: (v) => setState(() => _busca = v),
                                  decoration: InputDecoration(
                                    hintText: tr('Buscar na lixeira…'),
                                    prefixIcon: const Icon(Icons.search_rounded),
                                    isDense: true,
                                    filled: true,
                                    fillColor: dark ? const Color(0xFF111827) : Colors.white,
                                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                                  ),
                                ),
                                const SizedBox(height: 10),
                                SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: Row(children: [
                                    for (final f in _filtros)
                                      Padding(
                                        padding: const EdgeInsets.only(right: 8),
                                        child: ChoiceChip(
                                          label: Text(trv(f),
                                              style: TextStyle(
                                                  fontWeight: FontWeight.w800,
                                                  color: _filtro == f ? Colors.white : null)),
                                          selected: _filtro == f,
                                          showCheckmark: false,
                                          selectedColor: _cor,
                                          onSelected: (_) => setState(() => _filtro = f),
                                        ),
                                      ),
                                  ]),
                                ),
                                const SizedBox(height: 10),
                                if (_ocupado) const LinearProgressIndicator(minHeight: 2),
                                if (snap.connectionState == ConnectionState.waiting && todos.isEmpty)
                                  const Padding(
                                    padding: EdgeInsets.all(40),
                                    child: Center(child: CircularProgressIndicator()),
                                  )
                                else if (snap.hasError)
                                  _vazio('Não consegui abrir a lixeira agora. Tente de novo em instantes.', dark)
                                else if (itens.isEmpty)
                                  _vazio(
                                      todos.isEmpty
                                          ? 'A lixeira está vazia. O que você excluir da Agenda aparece aqui por 30 dias.'
                                          : 'Nada encontrado com esse filtro.',
                                      dark)
                                else ...[
                                  if (_sel.isEmpty)
                                    Padding(
                                      padding: const EdgeInsets.only(bottom: 8),
                                      child: Text(
                                        tr('Dica: pressione e segure um item para selecionar vários.'),
                                        style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w700,
                                            color: dark ? Colors.white60 : const Color(0xFF64748B)),
                                      ),
                                    ),
                                  for (final e in itens) _card(e, dark),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                _barraAcoes(todos, itens, selecionados, dark),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _resumo(List<AgendaLixeiraItem> todos, bool dark) {
    final aud = todos.where((e) => e.ehAudiencia).length;
    Widget box(String n, String r, Color c, String filtro) => Expanded(
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => setState(() => _filtro = filtro),
              child: Ink(
                padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: [c, Color.lerp(c, Colors.white, 0.2)!]),
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: [BoxShadow(color: c.withValues(alpha: 0.3), blurRadius: 8, offset: const Offset(0, 3))],
                ),
                child: Column(children: [
                  Text(trv(n), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 20)),
                  Text(trv(r),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 11.5)),
                ]),
              ),
            ),
          ),
        );
    return Row(children: [
      box('${todos.length}', 'Na lixeira', _cor, 'Todos'),
      const SizedBox(width: 8),
      box('${todos.length - aud}', 'Compromissos', const Color(0xFF0F766E), 'Compromissos'),
      const SizedBox(width: 8),
      box('$aud', 'Audiências', const Color(0xFF1E40AF), 'Audiências'),
    ]);
  }

  Widget _vazio(String t, bool dark) => Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: dark ? const Color(0xFF111827) : Colors.white,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(children: [
          const Icon(Icons.delete_outline_rounded, size: 44, color: Color(0xFF94A3B8)),
          const SizedBox(height: 8),
          Text(trv(t), textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700)),
        ]),
      );

  Widget _card(AgendaLixeiraItem e, bool dark) {
    final c = _corItem(e);
    final sel = _sel.contains(e.id);
    final fmt = dataNoIdioma("EEE, dd/MM/yyyy");
    final hora = (e.dados['time'] ?? '').toString().trim();
    final excl = e.excluidoEm == null ? '' : DateFormat('dd/MM HH:mm', 'pt_BR').format(e.excluidoEm!);
    void alternar() => setState(() => sel ? _sel.remove(e.id) : _sel.add(e.id));
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onLongPress: alternar,
          onTap: _sel.isNotEmpty ? alternar : null,
          child: Ink(
            padding: const EdgeInsets.fromLTRB(12, 12, 10, 10),
            decoration: BoxDecoration(
              color: dark ? const Color(0xFF111827) : Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: sel ? c : c.withValues(alpha: 0.28), width: sel ? 2 : 1),
              boxShadow: [BoxShadow(color: c.withValues(alpha: 0.12), blurRadius: 10, offset: const Offset(0, 4))],
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: [c, c.withValues(alpha: 0.7)]),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                      sel
                          ? Icons.check_rounded
                          : (e.ehAudiencia ? Icons.gavel_rounded : Icons.event_busy_rounded),
                      color: Colors.white,
                      size: 20),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(trv(e.titulo),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 15,
                            color: dark ? Colors.white : const Color(0xFF0F172A))),
                    if (e.data != null)
                      Text(trv('${fmt.format(e.data!)}${hora.isEmpty ? '' : ' · $hora'}'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: c)),
                    Text(
                      trv([
                        if (excl.isNotEmpty) 'Excluído em $excl',
                        e.diasRestantes == 1 ? 'some em 1 dia' : 'some em ${e.diasRestantes} dias',
                      ].join(' · ')),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: dark ? Colors.white60 : const Color(0xFF64748B)),
                    ),
                  ]),
                ),
              ]),
              if (_sel.isEmpty) ...[
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _ocupado ? null : () => _restaurar([e]),
                      icon: const Icon(Icons.restore_rounded, size: 18),
                      label: FittedBox(fit: BoxFit.scaleDown, child: Text(tr('Restaurar'))),
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF16A34A),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _ocupado ? null : () => _excluirDeVez([e]),
                      icon: const Icon(Icons.delete_forever_rounded, size: 18),
                      label: FittedBox(fit: BoxFit.scaleDown, child: Text(tr('Excluir de vez'))),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFB91C1C),
                        side: const BorderSide(color: Color(0xFFB91C1C)),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ),
                ]),
              ],
            ]),
          ),
        ),
      ),
    );
  }

  Widget _barraAcoes(List<AgendaLixeiraItem> todos, List<AgendaLixeiraItem> visiveis,
      List<AgendaLixeiraItem> selecionados, bool dark) {
    if (todos.isEmpty) return const SizedBox.shrink();
    final emSelecao = selecionados.isNotEmpty;
    final alvo = emSelecao ? selecionados : visiveis;
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
        decoration: BoxDecoration(
          color: dark ? const Color(0xFF111827) : Colors.white,
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.08), blurRadius: 12, offset: const Offset(0, -2))],
        ),
        child: Row(children: [
          if (emSelecao)
            PreviaBotaoCor(
              rotulo: tr('Cancelar ({0})', [selecionados.length]),
              icone: Icons.close_rounded,
              cores: const [Color(0xFF475569), Color(0xFF64748B)],
              onTap: () => setState(_sel.clear),
            )
          else
            PreviaBotaoCor(
              rotulo: tr('Selecionar todos'),
              icone: Icons.checklist_rounded,
              cores: const [Color(0xFF6D28D9), Color(0xFF8B5CF6)],
              onTap: () => setState(() => _sel.addAll(visiveis.map((e) => e.id))),
            ),
          PreviaBotaoCor(
            rotulo: emSelecao ? tr('Restaurar') : tr('Restaurar tudo'),
            icone: Icons.restore_rounded,
            cores: const [Color(0xFF15803D), Color(0xFF22C55E)],
            onTap: () => _restaurar(alvo),
          ),
          PreviaBotaoCor(
            rotulo: emSelecao ? tr('Excluir de vez') : tr('Esvaziar'),
            icone: Icons.delete_forever_rounded,
            cores: const [Color(0xFF991B1B), Color(0xFFEF4444)],
            onTap: () => _excluirDeVez(alvo),
          ),
        ]),
      ),
    );
  }
}
