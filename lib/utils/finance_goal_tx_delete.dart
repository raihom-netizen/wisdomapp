import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../services/fixed_expense_service.dart';
import '../services/fixed_income_service.dart';
import '../services/goal_deposit_service.dart';
import '../utils/firestore_user_doc_id.dart';
import '../widgets/goal_deposit_ui.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// Confirma exclusão de lançamento — aviso Meta / semanas (padrão integrado).
Future<bool> confirmFinanceTransactionDelete({
  required BuildContext context,
  GoalLinkedTransactionInfo? metaInfo,
  int batchCount = 1,
  List<GoalLinkedTransactionInfo>? batchMetaInfos,
  Map<String, dynamic>? txData,
}) async {
  final metas = batchMetaInfos ?? (metaInfo != null ? [metaInfo] : const []);
  final title = batchCount > 1 ? 'Excluir lançamentos?' : 'Excluir lançamento?';
  // Lançamento de receita/despesa FIXA: excluir só ele pula aquele mês e a
  // fixa continua gerando os próximos (igual ao Controle Total, 14/11/2026).
  final fixaReceitaId = (txData?['fixedIncomeId'] ?? '').toString().trim();
  final fixaDespesaId = (txData?['fixedExpenseId'] ?? '').toString().trim();
  final ehFixa = batchCount <= 1 && (fixaReceitaId.isNotEmpty || fixaDespesaId.isNotEmpty);
  final rotuloFixa = fixaReceitaId.isNotEmpty ? 'receita fixa' : 'despesa fixa';
  final baseText = batchCount > 1
      ? '$batchCount lançamento(s) serão excluídos. Esta ação não pode ser desfeita.'
      : ehFixa
          ? 'Este lançamento é de uma $rotuloFixa. «Só este mês» tira apenas ele; '
              'os próximos meses continuam. Para não receber mais, use «Parar a fixa».'
          : 'Esta ação não pode ser desfeita.';

  final escolha = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title:
              Text(trv(title), style: const TextStyle(fontWeight: FontWeight.w900)),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(trv(baseText), style: const TextStyle(height: 1.35)),
                if (metas.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  for (final m in metas) ...[
                    GoalDepositWeeksUnmarkBanner(info: m),
                    const SizedBox(height: 8),
                  ],
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'cancelar'),
              child: Text(tr('Cancelar')),
            ),
            if (ehFixa)
              OutlinedButton(
                onPressed: () => Navigator.pop(ctx, 'fixa'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFDC2626),
                ),
                child: Text(tr('Parar a fixa')),
              ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, 'excluir'),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFEF4444),
              ),
              child: Text(trv(ehFixa ? tr('Só este mês') : tr('Excluir'))),
            ),
          ],
        ),
      );
  if (escolha == 'fixa' && context.mounted) {
    await _pararFixaToda(
      context,
      receita: fixaReceitaId.isNotEmpty,
      fixaId: fixaReceitaId.isNotEmpty ? fixaReceitaId : fixaDespesaId,
      rotulo: rotuloFixa,
    );
    // A fixa (e os pendentes dela, este incluído) já saiu: quem chamou não
    // apaga mais nada.
    return false;
  }
  return escolha == 'excluir';
}

/// Exclui a receita/despesa fixa inteira — o mesmo que a lixeira da tela de
/// fixas: apaga o cadastro e os lançamentos PENDENTES; os já recebidos/pagos
/// ficam no histórico.
Future<void> _pararFixaToda(
  BuildContext context, {
  required bool receita,
  required String fixaId,
  required String rotulo,
}) async {
  final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Text(tr('Parar a {0}?', [rotulo]),
              style: const TextStyle(fontWeight: FontWeight.w900)),
          content: Text(
            tr('Apaga o cadastro e todos os lançamentos ainda em aberto dela (este '
            'mês e os próximos). O que já foi recebido/pago continua no histórico.'),
            style: TextStyle(height: 1.35),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(tr('Voltar'))),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFEF4444)),
              child: Text(tr('Parar a fixa')),
            ),
          ],
        ),
      ) ??
      false;
  if (!ok) return;
  final authUid = FirebaseAuth.instance.currentUser?.uid ?? '';
  final fsUid = firestoreUserDocIdForAppShell(authUid);
  if (fsUid.isEmpty) return;
  final messenger = context.mounted ? ScaffoldMessenger.maybeOf(context) : null;
  try {
    final removidos = receita
        ? await FixedIncomeService().delete(fsUid, fixaId)
        : await FixedExpenseService().delete(fsUid, fixaId);
    messenger?.showSnackBar(SnackBar(
      content: Text(tr('{0}{1} excluída. '
          '{2} lançamento(s) em aberto removido(s).', [rotulo[0].toUpperCase(), rotulo.substring(1), removidos])),
    ));
  } catch (_) {
    messenger?.showSnackBar(SnackBar(
      content: Text(tr('Não consegui excluir a fixa agora. Tente pela tela de fixas.')),
    ));
  }
}

/// Desvincula Meta e apaga documento(s) de transação (sem transferência).
Future<void> deleteFinanceTransactionWithMetaSync({
  required String uid,
  required String docId,
  required Map<String, dynamic> txData,
  required CollectionReference<Map<String, dynamic>> txCol,
}) async {
  await GoalDepositService.unlinkBeforeTransactionDelete(
    uid: uid,
    txId: docId,
    txData: txData,
  );
  await txCol.doc(docId).delete();
  await _markFixedMonthExcludedIfNeeded(uid, txData);
}

/// Quando o usuário exclui uma parcela de despesa/receita fixa, marca o mês
/// correspondente como "excluído manualmente" no documento da fixa. Isso evita
/// que [FixedExpenseService]/[FixedIncomeService] recriem a mesma parcela no
/// próximo ciclo, mas mantém geração dos meses seguintes que ainda não foram
/// removidos.
Future<void> _markFixedMonthExcludedIfNeeded(
  String uid,
  Map<String, dynamic> txData,
) async {
  final feId = (txData['fixedExpenseId'] ?? '').toString().trim();
  final fiId = (txData['fixedIncomeId'] ?? '').toString().trim();
  final fixedId = feId.isNotEmpty ? feId : fiId;
  if (fixedId.isEmpty) return;

  String? monthKey =
      (txData['fixedExpenseMonthKey'] ?? txData['fixedIncomeMonthKey'])
          ?.toString();
  if (monthKey == null || monthKey.isEmpty) {
    final dateTs = txData['date'];
    if (dateTs is Timestamp) {
      final dt = dateTs.toDate();
      monthKey = '${dt.year}-${dt.month.toString().padLeft(2, '0')}';
    }
  }
  if (monthKey == null || monthKey.isEmpty) return;

  final fsUid = firestoreUserDocIdForAppShell(uid);
  if (fsUid.isEmpty) return;

  final collection = feId.isNotEmpty ? 'fixed_expenses' : 'fixed_incomes';
  final ref = FirebaseFirestore.instance
      .collection('users')
      .doc(fsUid)
      .collection(collection)
      .doc(fixedId);

  try {
    await FirebaseFirestore.instance.runTransaction((tx) async {
      final snap = await tx.get(ref);
      if (!snap.exists) return;
      final data = snap.data() ?? {};
      final existing = List<String>.from(data['excludedMonths'] ?? const []);
      if (existing.contains(monthKey)) return;
      existing.add(monthKey!);
      tx.update(ref, {
        'excludedMonths': existing,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  } catch (_) {
    // Falha silenciosa: a exclusão do lançamento já aconteceu; o pior cenário
    // é a parcela voltar a ser recriada (comportamento anterior).
  }
}

/// Apaga par de transferência ou lançamento único (Meta desvinculada antes).
Future<void> deleteFinanceTransactionRecord({
  required String uid,
  required String docId,
  required Map<String, dynamic> txData,
  required CollectionReference<Map<String, dynamic>> txCol,
}) async {
  final pairId = (txData['transferPairId'] ?? '').toString().trim();
  if (pairId.isNotEmpty) {
    final pairSnap = await txCol
        .where('transferPairId', isEqualTo: pairId)
        .get(const GetOptions(source: Source.serverAndCache));
    for (final pairDoc in pairSnap.docs) {
      final pairData = pairDoc.data();
      await GoalDepositService.unlinkBeforeTransactionDelete(
        uid: uid,
        txId: pairDoc.id,
        txData: pairData,
      );
      await pairDoc.reference.delete();
      await _markFixedMonthExcludedIfNeeded(uid, pairData);
    }
    return;
  }
  await deleteFinanceTransactionWithMetaSync(
    uid: uid,
    docId: docId,
    txData: txData,
    txCol: txCol,
  );
}
