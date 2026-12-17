import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../services/smart_category_hints_service.dart';
import '../../theme/theme_context.dart';
import '../../utils/firestore_user_doc_id.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// Lançamento que veio do banco/Mercado Pago com a categoria trocada pela
/// pessoa: prévia em tela cheia «Aplicar aos próximos de X?» (e, se quiser,
/// aos anteriores iguais). A regra vai para `settings/config_categorias.learned`
/// — o mesmo formato que o app já usa nas sugestões — e o servidor a aplica
/// nas próximas importações (`functions/mp_extrato_oauth.js`).
Future<void> oferecerRegraCategoria(
  BuildContext context, {
  required String uid,
  required String docId,
  required Map<String, dynamic> current,
  required String novaCategoria,
}) async {
  final chave = (current['merchantKey'] ?? '').toString().trim();
  final desc = (current['description'] ?? '').toString().trim();
  final fragmento = chave.length >= 3 ? chave : desc;
  if (fragmento.length < 3 || novaCategoria.trim().isEmpty) return;
  await Navigator.of(context).push<void>(MaterialPageRoute<void>(
    fullscreenDialog: true,
    builder: (_) => _RegraCategoriaPage(
      uid: uid,
      docId: docId,
      fragmento: fragmento,
      porChave: chave.length >= 3,
      descricao: desc,
      categoria: novaCategoria.trim(),
      tipo: (current['type'] ?? 'expense').toString(),
    ),
  ));
}

class _RegraCategoriaPage extends StatefulWidget {
  const _RegraCategoriaPage({
    required this.uid,
    required this.docId,
    required this.fragmento,
    required this.porChave,
    required this.descricao,
    required this.categoria,
    required this.tipo,
  });

  final String uid;
  final String docId;
  final String fragmento;
  final bool porChave;
  final String descricao;
  final String categoria;
  final String tipo;

  @override
  State<_RegraCategoriaPage> createState() => _RegraCategoriaPageState();
}

class _RegraCategoriaPageState extends State<_RegraCategoriaPage> {
  bool _anteriores = false;
  bool _ocupado = false;
  List<QueryDocumentSnapshot<Map<String, dynamic>>> _iguais = const [];

  CollectionReference<Map<String, dynamic>> get _col => FirebaseFirestore.instance
      .collection('users')
      .doc(firestoreUserDocIdForAppShell(widget.uid))
      .collection('transactions');

  @override
  void initState() {
    super.initState();
    _contarIguais();
  }

  Future<void> _contarIguais() async {
    try {
      final q = await (widget.porChave
              ? _col.where('merchantKey', isEqualTo: widget.fragmento)
              : _col.where('description', isEqualTo: widget.descricao))
          .limit(300)
          .get()
          .timeout(const Duration(seconds: 12));
      final l = q.docs
          .where((d) => d.id != widget.docId)
          .where((d) => '${d.data()['type']}' == widget.tipo)
          .where((d) => '${d.data()['category'] ?? ''}' != widget.categoria)
          .toList();
      if (mounted) setState(() => _iguais = l);
    } catch (_) {}
  }

  Future<void> _aplicar() async {
    setState(() => _ocupado = true);
    final msg = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    try {
      await SmartCategoryHintsService.recordLearnedMapping(
          firestoreUserDocIdForAppShell(widget.uid), widget.fragmento, widget.categoria);
      var n = 0;
      if (_anteriores && _iguais.isNotEmpty) {
        for (var i = 0; i < _iguais.length; i += 400) {
          final b = FirebaseFirestore.instance.batch();
          for (final d in _iguais.skip(i).take(400)) {
            b.update(d.reference, {
              'category': widget.categoria,
              'categoriaOrigem': 'regra',
              'updatedAt': FieldValue.serverTimestamp(),
            });
            n++;
          }
          await b.commit();
        }
      }
      msg.showSnackBar(SnackBar(
        content: Text(trv(n > 0
            ? tr('Regra salva: os próximos de «{0}» já caem em {1}. {2} anterior(es) atualizado(s).', [widget.fragmento, widget.categoria, n])
            : tr('Regra salva: os próximos de «{0}» já caem em {1}.', [widget.fragmento, widget.categoria]))),
      ));
      nav.pop();
    } catch (_) {
      msg.showSnackBar(SnackBar(content: Text(tr('Não consegui salvar a regra agora. Tente de novo.'))));
      if (mounted) setState(() => _ocupado = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const cor = Color(0xFF7C3AED);
    return Scaffold(
      backgroundColor: context.appScaffold,
      body: Column(children: [
        Container(
          decoration: BoxDecoration(gradient: LinearGradient(colors: [Color.lerp(cor, Colors.black, 0.2)!, cor])),
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(6, 6, 12, 12),
              child: Row(children: [
                TextButton.icon(
                  onPressed: () => Navigator.of(context).maybePop(),
                  style: TextButton.styleFrom(foregroundColor: Colors.white),
                  icon: const Icon(Icons.arrow_back_rounded),
                  label: Text(tr('Retornar'), style: TextStyle(fontWeight: FontWeight.w700)),
                ),
                Expanded(
                  child: Text(tr('Categoria aprendida'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 17)),
                ),
              ]),
            ),
          ),
        ),
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 18, 16, 32), children: [
            Text(tr('Aplicar aos próximos de «{0}»?', [widget.fragmento]),
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18, color: context.appDeepTitle)),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: cor.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(14),
                border: const Border(left: BorderSide(color: cor, width: 4)),
              ),
              child: Text(
                tr('Você mudou a categoria para «{0}». Com a regra, os próximos lançamentos que '
                'chegarem do banco/Mercado Pago com «{1}» já entram nessa categoria, sozinhos.', [widget.categoria, widget.fragmento]),
                style: TextStyle(fontSize: 13.5, height: 1.4, color: context.appTextPrimary),
              ),
            ),
            const SizedBox(height: 12),
            if (_iguais.isNotEmpty)
              SwitchListTile(
                value: _anteriores,
                onChanged: _ocupado ? null : (v) => setState(() => _anteriores = v),
                title: Text(tr('Também nos {0} anterior(es) iguais', [_iguais.length]),
                    style: const TextStyle(fontWeight: FontWeight.w800)),
                subtitle: Text(tr('Troca a categoria dos que já estão no Financeiro.')),
              ),
            const SizedBox(height: 16),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: cor,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: _ocupado ? null : _aplicar,
              icon: const Icon(Icons.auto_fix_high_rounded),
              label: Text(tr('Sim, aplicar aos próximos'), style: TextStyle(fontWeight: FontWeight.w900)),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: _ocupado ? null : () => Navigator.of(context).pop(),
              child: Text(tr('Só neste lançamento')),
            ),
          ]),
        ),
      ]),
    );
  }
}
