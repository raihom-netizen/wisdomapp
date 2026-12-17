import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../constants/currency_formats.dart';
import '../services/finance_dividir_lancamento_service.dart';
import '../utils/firestore_user_doc_id.dart';
import '../utils/vendas_parcelamento.dart';
import '../widgets/botoes_baixa_rapida.dart';
import '../widgets/rotulo_botao_uma_linha.dart';
import '../widgets/vendas_parcelamento_painel.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// ➗ «Dividir em parcelas» de um lançamento já feito (dono, 09/12/2026).
/// Origem: Controle Total (b581b87b), sem o caminho da venda.
Future<bool> abrirDividirLancamento(
  BuildContext context, {
  required String uid,
  required String docId,
  required Map<String, dynamic> dados,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  if (!FinanceDividirLancamentoService.aceita(dados)) {
    messenger.showSnackBar(SnackBar(
      content: Text(tr('Só dá para dividir lançamento pendente, sem recorrência e que não seja transferência.')),
    ));
    return false;
  }
  final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => FinanceDividirLancamentoPage(uid: uid, docId: docId, dados: dados),
  ));
  return ok == true;
}

class FinanceDividirLancamentoPage extends StatefulWidget {
  const FinanceDividirLancamentoPage({super.key, required this.uid, required this.docId, required this.dados});
  final String uid;
  final String docId;
  final Map<String, dynamic> dados;

  @override
  State<FinanceDividirLancamentoPage> createState() => _FinanceDividirLancamentoPageState();
}

class _FinanceDividirLancamentoPageState extends State<FinanceDividirLancamentoPage> {
  late final double _valor = (widget.dados['amount'] as num?)?.toDouble() ?? 0;
  late final bool _receita = widget.dados['type'] == 'income';
  late VendasParcelamentoConfig _cfg = VendasParcelamentoConfig(
    parcelas: 2,
    primeira: (widget.dados['date'] as Timestamp?)?.toDate() ?? DateTime.now(),
    formaParcelas: 'pix',
  );
  bool _gravando = false;

  Future<void> _dividir() async {
    final r = vendasCalcularParcelamento(_valor, _cfg);
    if (!r.ok || r.plano.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(trv(r.ok ? 'Escolha 2 parcelas ou mais.' : r.erro))));
      return;
    }
    setState(() => _gravando = true);
    try {
      await FinanceDividirLancamentoService.dividir(
        txRef: FirebaseFirestore.instance
            .collection('users')
            .doc(firestoreUserDocIdForAppShell(widget.uid))
            .collection('transactions')
            .doc(widget.docId),
        uid: widget.uid,
        plano: [for (final p in r.plano) (valor: p.valor, vencimento: p.data)],
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text(trv('➗ Dividido em ${r.plano.length}x — todas pendentes em ${_receita ? 'Contas a receber' : 'Contas a pagar'}.')),
      ));
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _gravando = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(trv(e is StateError ? e.message : tr('Não consegui dividir agora. Tente de novo.'))),
        backgroundColor: const Color(0xFFDC2626),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final desc = (widget.dados['description'] ?? '').toString().trim();
    final cat = (widget.dados['category'] ?? '').toString().trim();
    final r = vendasCalcularParcelamento(_valor, _cfg);
    final n = r.ok ? r.plano.length : 0;
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FB),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0A2540),
        foregroundColor: Colors.white,
        leadingWidth: 130,
        leading: TextButton.icon(
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
          label: Text(tr('Retornar'), style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
        ),
        title: const RotuloBotaoUmaLinha('➗ Dividir em parcelas', style: TextStyle(fontWeight: FontWeight.w900)),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(3),
          child: ColoredBox(color: Color(0xFFE5B544), child: SizedBox(height: 3, width: double.infinity)),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Row(children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _gravando ? null : () => Navigator.pop(context),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFDC2626),
                  side: const BorderSide(color: Color(0xFFDC2626)),
                  minimumSize: const Size.fromHeight(46),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                child: const RotuloBotaoUmaLinha('Cancelar', style: TextStyle(fontWeight: FontWeight.w900)),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: Opacity(
                opacity: _gravando || n < 2 ? 0.5 : 1,
                child: IgnorePointer(
                  ignoring: _gravando || n < 2,
                  child: BotaoBaixaModerno(
                    key: const ValueKey('dividir.confirmar'),
                    rotulo: n < 2 ? tr('Escolha 2x ou mais') : tr('Dividir em {0}x', [n]),
                    icone: Icons.call_split_rounded,
                    cores: const [Color(0xFF16A34A), Color(0xFF15803D)],
                    onTap: _dividir,
                  ),
                ),
              ),
            ),
          ]),
        ),
      ),
      body: ListView(padding: const EdgeInsets.all(14), children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: _receita ? const [Color(0xFF15803D), Color(0xFF22C55E)] : const [Color(0xFFB91C1C), Color(0xFFEF4444)],
            ),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Row(children: [
            Icon(_receita ? Icons.south_west_rounded : Icons.north_east_rounded, color: Colors.white, size: 30),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(trv(desc.isNotEmpty ? desc : (cat.isNotEmpty ? cat : (_receita ? 'Receita' : 'Despesa'))),
                    maxLines: 2, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16)),
                Text(trv('${_receita ? 'A receber' : 'A pagar'} · ${CurrencyFormats.formatBRL(_valor)}'),
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
              ]),
            ),
          ]),
        ),
        const SizedBox(height: 8),
        Text(tr('Este lançamento vira a parcela 1; as outras entram pendentes, com o mesmo cliente/fornecedor e banco.'),
            style: TextStyle(fontSize: 12.5, color: Color(0xFF475569))),
        const SizedBox(height: 8),
        Material(
          color: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: const BorderSide(color: Color(0x557C3AED)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: VendasParcelamentoPainel(
              key: const ValueKey('dividir.painel'),
              base: _valor,
              config: _cfg,
              onChanged: (c) => setState(() => _cfg = c),
            ),
          ),
        ),
      ]),
    );
  }
}
