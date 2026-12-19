import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../models/user_profile.dart';
import '../services/compromisso_reminder_service.dart';
import '../services/recorrentes_auto_service.dart';
import '../theme/theme_context.dart';
import '../utils/premium_upgrade.dart';
import '../widgets/acoes_card.dart';
import '../widgets/icone_atalho_3d.dart';
import '../widgets/modern_module_ui.dart';
import '../widgets/navy_back_app_bar.dart';
import '../widgets/rotulo_botao_uma_linha.dart';
import 'compromisso_form_page.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// 🔁 Compromissos recorrentes — prévia moderna em tela cheia com
/// «← Retornar» (dono, 07/12/2026, modelo do Controle Total): lista com
/// ＋ pôr na agenda, ✏️ editar e 🗑️ excluir. Compromisso que aparece
/// [RecorrentesAutoService.minimoVezes]+ vezes na Agenda vira recorrente
/// sozinho (marcado «✨ criado sozinho»).
class CompromissosRecorrentesPage extends StatefulWidget {
  const CompromissosRecorrentesPage({
    super.key,
    required this.userDocId,
    required this.profile,
  });

  final String userDocId;
  final UserProfile profile;

  @override
  State<CompromissosRecorrentesPage> createState() =>
      _CompromissosRecorrentesPageState();
}

class _CompromissosRecorrentesPageState
    extends State<CompromissosRecorrentesPage> {
  static const Color _roxo = Color(0xFF7C3AED);
  static const Color _roxoEscuro = Color(0xFF6D28D9);

  late final Stream<QuerySnapshot<Map<String, dynamic>>> _stream =
      CompromissoRecorrente.col(widget.userDocId).snapshots();

  final TextEditingController _buscaCtrl = TextEditingController();
  String _busca = '';
  bool _autoVerificado = false;
  Map<String, int> _vezesNoMes = const {};

  @override
  void dispose() {
    _buscaCtrl.dispose();
    super.dispose();
  }

  /// Uma vez por abertura: cria os recorrentes que faltam (4+ iguais).
  void _verificarAuto(List<CompromissoRecorrente> atuais) {
    if (_autoVerificado || widget.userDocId.isEmpty) return;
    _autoVerificado = true;
    unawaited(() async {
      try {
        final (criados, noMes) = await RecorrentesAutoService.verificarECriar(
          userDocId: widget.userDocId,
          atuais: atuais,
        );
        if (!mounted) return;
        setState(() => _vezesNoMes = noMes);
        if (criados.isNotEmpty) {
          final nomes = criados.map((c) => c.nome).take(3).join(', ');
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(trv(criados.length == 1
                ? tr('✨ «{0}» se repetiu {1} vezes e virou compromisso recorrente.', [nomes, criados.first.vezes])
                : tr('✨ {0} compromissos repetidos viraram recorrentes: {1}.', [criados.length, nomes]))),
          ));
        }
      } catch (_) {}
    }());
  }

  static Color _cor(String hex) {
    final h = hex.replaceAll('#', '').replaceFirst(RegExp('^0x'), '');
    final v = int.tryParse(h.length == 6 ? 'FF$h' : h, radix: 16);
    return Color(v ?? 0xFF7C3AED);
  }

  static String _emoji(String nome) {
    final t = RecorrentesAutoService.normalizar(nome);
    if (RegExp(r'academia|treino|muscula|pilates|corrida').hasMatch(t)) {
      return '🏋️';
    }
    if (RegExp(r'dentist|odonto').hasMatch(t)) return '🦷';
    if (RegExp(r'culto|igreja|missa|celula').hasMatch(t)) return '⛪';
    if (RegExp(r'medic|consulta|exame|vacina|terapia|fisio').hasMatch(t)) {
      return '🩺';
    }
    if (RegExp(r'aula|escola|curso|faculdade').hasMatch(t)) return '📚';
    if (RegExp(r'reuniao|trabalho').hasMatch(t)) return '💼';
    return '📌';
  }

  Future<void> _porNaAgenda(CompromissoRecorrente r) async {
    if (!widget.profile.hasActiveLicense) {
      mostrarAvisoSeLicencaInativa(context, widget.profile);
      return;
    }
    final result = await Navigator.of(context).push<CompromissoFormResult?>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => CompromissoFormPage(
          profile: widget.profile,
          hasActiveLicense: widget.profile.hasActiveLicense,
          initialDate: DateTime.now(),
          modeloRecorrente: r,
        ),
      ),
    );
    if (result == null || !mounted) return;
    try {
      final res = await CompromissoReminderService.create(
        userDocId: widget.userDocId,
        result: result,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(trv(res.created > 1
            ? tr('✅ {0} compromissos «{1}» na agenda.', [res.created, r.nome])
            : tr('✅ «{0}» na agenda.', [r.nome]))),
      ));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(trv('Erro ao gravar: ${e.toString().split('\n').first}')),
      ));
    }
  }

  Future<void> _editar([CompromissoRecorrente? r]) async {
    final salvo = await Navigator.of(context).push<CompromissoRecorrente?>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => _RecorrenteFormPage(inicial: r),
      ),
    );
    if (salvo == null || !mounted) return;
    try {
      final col = CompromissoRecorrente.col(widget.userDocId);
      final ref = r?.id == null ? col.doc() : col.doc(r!.id);
      await ref.set(
        {
          ...salvo.toMap(),
          if (r == null) 'criadoEm': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(trv(r == null
            ? tr('✅ Compromisso recorrente criado.')
            : tr('✅ Compromisso recorrente alterado.'))),
      ));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(trv('Erro ao salvar: ${e.toString().split('\n').first}')),
      ));
    }
  }

  Future<void> _excluir(CompromissoRecorrente r) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Excluir compromisso recorrente?')),
        content: Text(
          trv('«${r.nome}» sai da lista de recorrentes. Os compromissos já '
          'colocados na agenda continuam lá.'
          '${r.autoCriado ? '\n\nEle foi criado sozinho e não volta a ser criado.' : ''}'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('Cancelar')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AcaoCardCores.excluir),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('Excluir')),
          ),
        ],
      ),
    );
    if (ok != true || r.id == null) return;
    try {
      // Excluiu: não recria (vale para o nome atual e o de origem).
      await RecorrentesAutoService.dispensar(
          widget.userDocId, RecorrentesAutoService.normalizar(r.nome));
      if (r.autoTitulo.isNotEmpty) {
        await RecorrentesAutoService.dispensar(widget.userDocId, r.autoTitulo);
      }
      await CompromissoRecorrente.col(widget.userDocId).doc(r.id).delete();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('🗑️ «{0}» excluído dos recorrentes.', [r.nome]))),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(trv('Erro ao excluir: ${e.toString().split('\n').first}')),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: ModernModuleUI.scaffoldBgOf(context),
      appBar: AppBar(
        backgroundColor: kAppNavyBar,
        foregroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        automaticallyImplyLeading: false,
        leadingWidth: 118,
        leading: ModernModuleUI.appBarRetornarLeading(
          context,
          color: Colors.white,
        ),
        titleSpacing: 4,
        title: const RotuloBotaoUmaLinha(
          '🔁 Compromissos recorrentes',
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w900,
            fontSize: 17,
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const ValueKey('fab_novo_recorrente'),
        backgroundColor: _roxo,
        foregroundColor: Colors.white,
        onPressed: () => _editar(),
        icon: const Icon(Icons.add_rounded),
        label: const RotuloBotaoUmaLinha(
          'Novo recorrente',
          style: TextStyle(fontWeight: FontWeight.w900),
        ),
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _stream,
        builder: (context, snap) {
          if (snap.hasError) {
            return _mensagem(
              '⚠️',
              'Não foi possível carregar os recorrentes.',
              'Confira a conexão e tente de novo.',
            );
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final todos = snap.data!.docs
              .map((d) => CompromissoRecorrente.fromMap(d.id, d.data()))
              .toList()
            ..sort((a, b) => a.nome.toLowerCase().compareTo(b.nome.toLowerCase()));
          _verificarAuto(todos);
          final q = RecorrentesAutoService.normalizar(_busca);
          final lista = q.isEmpty
              ? todos
              : todos
                  .where((r) =>
                      RecorrentesAutoService.normalizar(r.nome).contains(q))
                  .toList();
          return ListView(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 110),
            children: [
              _cabecalho(todos.length),
              const SizedBox(height: 12),
              if (todos.length > 3) ...[
                TextField(
                  controller: _buscaCtrl,
                  onChanged: (v) => setState(() => _busca = v),
                  decoration: InputDecoration(
                    hintText: tr('Buscar recorrente…'),
                    prefixIcon: const Icon(Icons.search_rounded),
                    filled: true,
                    fillColor: ModernModuleUI.cardBg(context),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (todos.isEmpty)
                _mensagem(
                  '🔁',
                  'Nenhum compromisso recorrente ainda',
                  'Toque em «Novo recorrente» ou repita um compromisso '
                      '${RecorrentesAutoService.minimoVezes} vezes na agenda '
                      'que ele aparece aqui sozinho.',
                )
              else if (lista.isEmpty)
                _mensagem('🔎', 'Nada encontrado', 'Tente outra palavra.')
              else
                for (final r in lista) ...[
                  _cartao(r),
                  const SizedBox(height: 10),
                ],
            ],
          );
        },
      ),
    );
  }

  Widget _cabecalho(int total) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF8B5CF6), _roxoEscuro],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [
          BoxShadow(color: Color(0x556D28D9), blurRadius: 14, offset: Offset(0, 5)),
        ],
      ),
      child: Row(
        children: [
          const IconeAtalho3D(emoji: '🔁', cor: Color(0xFFA78BFA), tamanho: 46),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  trv(total == 1 ? tr('1 compromisso recorrente') : tr('{0} compromissos recorrentes', [total])),
                  maxLines: 2,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  tr('Toque em ＋ Agenda para marcar o dia. Repetiu '
                  '{0} vezes? Vira recorrente sozinho.', [RecorrentesAutoService.minimoVezes]),
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.9),
                    fontSize: 12.5,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _cartao(CompromissoRecorrente r) {
    final cor = _cor(r.colorHex);
    final noMes = _vezesNoMes[RecorrentesAutoService.normalizar(r.nome)] ?? 0;
    return Container(
      key: ValueKey('recorrente_${r.id}'),
      decoration: BoxDecoration(
        color: ModernModuleUI.cardBg(context),
        borderRadius: BorderRadius.circular(18),
        border: Border(left: BorderSide(color: cor, width: 5)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: context.isDarkMode ? 0.35 : 0.06),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(12, 12, 10, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconeAtalho3D(emoji: _emoji(r.nome), cor: cor, tamanho: 42),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      trv(r.nome),
                      maxLines: 2,
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 15.5,
                        color: ModernModuleUI.onSurface(context),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      trv('🕒 ${r.inicio} – ${r.fim}'),
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                        color: ModernModuleUI.onSurfaceMuted(context),
                      ),
                    ),
                    if (r.notas.trim().isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        trv(r.notas.trim()),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: ModernModuleUI.onSurfaceMuted(context),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          if (r.autoCriado || noMes > 0) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (r.autoCriado)
                  _selo('✨ Criado sozinho${r.vezes > 0 ? ' · ${r.vezes}×' : ''}',
                      const Color(0xFFD97706)),
                if (noMes > 0)
                  _selo('📅 $noMes no mês', const Color(0xFF0284C7)),
              ],
            ),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _botaoPorNaAgenda(r),
              AcaoCard.editar(onPressed: () => _editar(r)),
              AcaoCard.excluir(onPressed: () => _excluir(r)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _botaoPorNaAgenda(CompromissoRecorrente r) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF22C55E), Color(0xFF15803D)],
        ),
        borderRadius: BorderRadius.circular(14),
        boxShadow: const [
          BoxShadow(color: Color(0x4415803D), blurRadius: 8, offset: Offset(0, 3)),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: ValueKey('por_na_agenda_${r.id}'),
          borderRadius: BorderRadius.circular(14),
          onTap: () => _porNaAgenda(r),
          child: const Padding(
            padding: EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.event_available_rounded, color: Colors.white, size: 18),
                SizedBox(width: 6),
                RotuloBotaoUmaLinha(
                  'Pôr na agenda',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 13.5,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _selo(String texto, Color cor) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: cor.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: cor.withValues(alpha: 0.35)),
      ),
      child: Text(
        trv(texto),
        style: TextStyle(color: cor, fontWeight: FontWeight.w800, fontSize: 11.5),
      ),
    );
  }

  Widget _mensagem(String emoji, String titulo, String texto) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 16),
      child: Column(
        children: [
          Text(trv(emoji), style: const TextStyle(fontSize: 44)),
          const SizedBox(height: 10),
          Text(
            trv(titulo),
            textAlign: TextAlign.center,
            maxLines: 2,
            style: TextStyle(
              fontWeight: FontWeight.w900,
              fontSize: 16,
              color: ModernModuleUI.onSurface(context),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            trv(texto),
            textAlign: TextAlign.center,
            style: TextStyle(color: ModernModuleUI.onSurfaceMuted(context)),
          ),
        ],
      ),
    );
  }
}

/// Novo / editar compromisso recorrente — tela cheia com «← Retornar».
class _RecorrenteFormPage extends StatefulWidget {
  const _RecorrenteFormPage({this.inicial});

  final CompromissoRecorrente? inicial;

  @override
  State<_RecorrenteFormPage> createState() => _RecorrenteFormPageState();
}

class _RecorrenteFormPageState extends State<_RecorrenteFormPage> {
  static const List<String> _cores = [
    '#7C3AED',
    '#0D9488',
    '#059669',
    '#0284C7',
    '#2563EB',
    '#D97706',
    '#EA580C',
    '#E11D48',
    '#DB2777',
    '#475569',
  ];

  late final TextEditingController _nome =
      TextEditingController(text: widget.inicial?.nome ?? '');
  late final TextEditingController _notas =
      TextEditingController(text: widget.inicial?.notas ?? '');
  late String _inicio = widget.inicial?.inicio ?? '08:00';
  late String _fim = widget.inicial?.fim ?? '09:00';
  late String _cor = (widget.inicial?.colorHex ?? '#7C3AED').toUpperCase();

  @override
  void dispose() {
    _nome.dispose();
    _notas.dispose();
    super.dispose();
  }

  TimeOfDay _tod(String s) {
    final p = s.split(':');
    return TimeOfDay(
      hour: int.tryParse(p.first) ?? 8,
      minute: p.length > 1 ? int.tryParse(p[1]) ?? 0 : 0,
    );
  }

  String _fmt(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  Future<void> _escolherHora(bool inicio) async {
    final t = await showTimePicker(
      context: context,
      initialTime: _tod(inicio ? _inicio : _fim),
    );
    if (t == null) return;
    setState(() {
      if (inicio) {
        _inicio = _fmt(t);
        _fim = RecorrentesAutoService.maisUmaHora(_inicio);
      } else {
        _fim = _fmt(t);
      }
    });
  }

  void _salvar() {
    final nome = _nome.text.trim();
    if (nome.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Informe o nome do compromisso.'))),
      );
      return;
    }
    final base = widget.inicial ??
        CompromissoRecorrente(
          nome: nome,
          inicio: _inicio,
          fim: _fim,
          colorHex: _cor,
        );
    Navigator.of(context).pop(base.copyWith(
      nome: nome,
      inicio: _inicio,
      fim: _fim,
      colorHex: _cor,
      notas: _notas.text,
    ));
  }

  static Color _c(String hex) =>
      Color(int.parse('FF${hex.replaceAll('#', '')}', radix: 16));

  @override
  Widget build(BuildContext context) {
    final editando = widget.inicial != null;
    return Scaffold(
      backgroundColor: ModernModuleUI.scaffoldBgOf(context),
      appBar: AppBar(
        backgroundColor: kAppNavyBar,
        foregroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        automaticallyImplyLeading: false,
        leadingWidth: 118,
        leading: ModernModuleUI.appBarRetornarLeading(
          context,
          color: Colors.white,
        ),
        titleSpacing: 4,
        title: RotuloBotaoUmaLinha(
          editando ? '✏️ Editar recorrente' : '🔁 Novo recorrente',
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w900,
            fontSize: 17,
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          TextField(
            key: const ValueKey('recorrente_nome'),
            controller: _nome,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: tr('Nome do compromisso'),
              hintText: tr('Ex.: Academia, Dentista, Culto'),
              prefixIcon: Icon(Icons.edit_note_rounded),
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(child: _campoHora('Início', _inicio, () => _escolherHora(true))),
              const SizedBox(width: 10),
              Expanded(child: _campoHora('Fim', _fim, () => _escolherHora(false))),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            tr('Cor na agenda'),
            style: TextStyle(
              fontWeight: FontWeight.w800,
              color: ModernModuleUI.onSurface(context),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final h in _cores)
                InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () => setState(() => _cor = h),
                  child: Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: _c(h),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: _cor == h ? Colors.white : Colors.transparent,
                        width: 3,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: _c(h).withValues(alpha: _cor == h ? 0.7 : 0.3),
                          blurRadius: _cor == h ? 10 : 4,
                        ),
                      ],
                    ),
                    child: _cor == h
                        ? const Icon(Icons.check_rounded, color: Colors.white, size: 20)
                        : null,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _notas,
            maxLines: 3,
            decoration: InputDecoration(
              labelText: tr('Observações (opcional)'),
              prefixIcon: Icon(Icons.notes_rounded),
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 22),
          FilledButton.icon(
            key: const ValueKey('recorrente_salvar'),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF7C3AED),
              minimumSize: const Size.fromHeight(52),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            ),
            onPressed: _salvar,
            icon: const Icon(Icons.check_circle_rounded),
            label: const RotuloBotaoUmaLinha(
              'Salvar recorrente',
              style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
            ),
          ),
        ],
      ),
    );
  }

  Widget _campoHora(String rotulo, String valor, VoidCallback onTap) {
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: onTap,
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: trv(rotulo),
          prefixIcon: const Icon(Icons.schedule_rounded),
          border: const OutlineInputBorder(),
        ),
        child: Text(
          trv(valor),
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
        ),
      ),
    );
  }
}
