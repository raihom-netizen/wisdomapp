import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../constants/currency_formats.dart';
import '../models/finance_account.dart';
import '../theme/theme_context.dart';
import '../utils/finance_account_balance_utils.dart';
import '../utils/firestore_user_doc_id.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// Botão «Fatura atual · R$ X» no card do cartão (ou da conta + cartão).
///
/// O valor é o MESMO que o painel da fatura mostra ao abrir: a mesma consulta
/// (despesas pendentes da conta) e a mesma soma
/// ([FinanceAccountBalanceUtils.faturaAbertaForCard]). Número diferente entre
/// o botão e a tela que ele abre faria a pessoa desconfiar dos dois.
///
/// É stream: pagar, editar ou importar uma compra atualiza o botão sozinho.
class FinanceFaturaAtualBotao extends StatelessWidget {
  const FinanceFaturaAtualBotao({
    super.key,
    required this.uid,
    required this.conta,
    required this.onTap,
  });

  final String uid;
  final FinanceAccount conta;
  final VoidCallback onTap;

  Query<Map<String, dynamic>> get _pendentes => FirebaseFirestore.instance
      .collection('users')
      .doc(firestoreUserDocIdForAppShell(uid))
      .collection('transactions')
      .where('financeAccountId', isEqualTo: conta.id)
      .where('type', isEqualTo: 'expense')
      .where('status', isEqualTo: 'pending')
      .orderBy('date', descending: false)
      .limit(500);

  String _proximoFechamento() {
    final dia = conta.statementClosingDay;
    if (dia == null) return '';
    final d = FinanceAccount.computeNextStatementClosing(dia);
    if (d == null) return '';
    return 'fecha ${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final ctx = context;
    return _PendentesDaContaBuilder(
      chave: '${firestoreUserDocIdForAppShell(uid)}|${conta.id}',
      abrir: () => _pendentes.snapshots(),
      builder: (context, snap) {
        final docs = snap.data?.docs ?? const [];
        final total = FinanceAccountBalanceUtils.faturaAbertaForCard(docs, conta.id);
        // Conta pelo MESMO critério da soma — senão «3 compras» ao lado de
        // um total que só somou duas.
        final compras = docs
            .where((d) =>
                FinanceAccountBalanceUtils.countsForFaturaCartao(d.data()) &&
                ((d.data()['amount'] as num?)?.toDouble().abs() ?? 0) > 0)
            .length;
        final fech = _proximoFechamento();
        return Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: onTap,
            child: Ink(
              padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFFDB2777), Color(0xFF9333EA)],
                ),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFFDB2777).withValues(alpha: ctx.isDarkMode ? 0.2 : 0.28),
                    blurRadius: 14,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Row(children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: const Icon(Icons.credit_card_rounded, color: Colors.white, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(
                      tr('Fatura atual'),
                      style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                    const SizedBox(height: 2),
                    snap.hasData
                        ? FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              CurrencyFormats.formatBRL(total),
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                                fontSize: 22,
                                letterSpacing: -0.4,
                              ),
                            ),
                          )
                        : const SizedBox(
                            height: 26,
                            width: 26,
                            child: Padding(
                              padding: EdgeInsets.all(4),
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            ),
                          ),
                    Text(
                      trv([
                        '$compras ${compras == 1 ? 'compra' : 'compras'} em aberto',
                        if (fech.isNotEmpty) fech,
                      ].join(' · ')),
                      style: TextStyle(color: Colors.white.withValues(alpha: 0.9), fontSize: 11.5),
                    ),
                  ]),
                ),
                const Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.chevron_right_rounded, color: Colors.white),
                  Text('ver', style: TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w700)),
                ]),
              ]),
            ),
          ),
        );
      },
    );
  }
}

/// Assina a consulta UMA vez por conta. Antes o `.snapshots()` era criado no
/// build: cada rebuild da folha de conta (inclusive cada tecla na busca)
/// fechava e reabria uma escuta de até 500 pendentes — padrão que na Web dá
/// «Target ID already exists».
class _PendentesDaContaBuilder extends StatefulWidget {
  const _PendentesDaContaBuilder({
    required this.chave,
    required this.abrir,
    required this.builder,
  });

  final String chave;
  final Stream<QuerySnapshot<Map<String, dynamic>>> Function() abrir;
  final AsyncWidgetBuilder<QuerySnapshot<Map<String, dynamic>>> builder;

  @override
  State<_PendentesDaContaBuilder> createState() =>
      _PendentesDaContaBuilderState();
}

class _PendentesDaContaBuilderState extends State<_PendentesDaContaBuilder> {
  late Stream<QuerySnapshot<Map<String, dynamic>>> _stream = widget.abrir();

  @override
  void didUpdateWidget(covariant _PendentesDaContaBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.chave != widget.chave) _stream = widget.abrir();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _stream,
      builder: widget.builder,
    );
  }
}
