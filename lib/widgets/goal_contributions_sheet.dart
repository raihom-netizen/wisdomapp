import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../models/user_profile.dart';
import '../screens/goal_lancamentos_page.dart';
import '../utils/premium_upgrade.dart';

/// «Lançamentos» da meta — compartilhado entre Início, Meta e Financeiro.
///
/// Abre em TELA CHEIA ([GoalLancamentosPage]): resumo, grade/lista com
/// filtros, editar/excluir (inclusive em lote) e a aba de gráficos. Antes era
/// uma folha (bottom sheet) com três botões «Voltar»; agora há um único
/// «Retornar» + o voltar do sistema. Mesmo nome de função para os chamadores.
Future<void> showGoalContributionsSheet({
  required BuildContext context,
  required QueryDocumentSnapshot<Map<String, dynamic>> goalDoc,
  required String goalTitle,
  required String uid,
  required UserProfile profile,
  int initialTab = 0,
}) async {
  if (!profile.hasActiveLicense) {
    mostrarAvisoSeLicencaInativa(context, profile);
    return;
  }
  if (!context.mounted) return;
  await Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => GoalLancamentosPage(
        goalDoc: goalDoc,
        goalTitle: goalTitle,
        uid: uid,
        profile: profile,
        initialTab: initialTab,
      ),
    ),
  );
}
