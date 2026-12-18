import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart' hide showDatePicker;
import 'package:intl/intl.dart';

import '../constants/currency_formats.dart';
import '../services/goal_deposit_service.dart';
import '../theme/app_colors.dart';
import '../theme/theme_context.dart';
import '../utils/date_picker_a11y.dart';
import '../utils/fifty_two_weeks_plan.dart';
import 'goal_deposit_ui.dart';
import 'goal_finance_account_field.dart';
import 'goal_ui_moderno.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';
import 'package:controle_total_premium/l10n/erro_amigavel.dart';

/// Edição moderna de depósito (paridade com lançamento financeiro).
Future<bool> showGoalDepositEditSheet({
  required BuildContext context,
  required QueryDocumentSnapshot<Map<String, dynamic>> contribDoc,
  required QueryDocumentSnapshot<Map<String, dynamic>> goalDoc,
  required String uid,
  required String goalTitle,
  required String initialAccountId,
}) async {
  final d = contribDoc.data();
  final goalData = goalDoc.data();
  final is52 = FiftyTwoWeeksPlan.is52WeeksGoal(goalData);
  final target = (goalData['targetAmount'] as num?)?.toDouble() ?? 0;
  final planStart = FiftyTwoWeeksPlan.planStartFromData(goalData) ?? DateTime.now();
  final schedule = is52
      ? FiftyTwoWeeksPlan.buildSchedule(target: target, planStart: planStart)
      : const <FiftyTwoWeeksWeekEntry>[];

  final amountCtrl =
      // Resgate é gravado negativo na meta; aqui o usuário edita o valor positivo.
      TextEditingController(text: CurrencyFormats.formatBRLInput(((d['amount'] ?? 0) as num).abs()));
  final focusNode = FocusNode();
  DateTime date = (d['date'] as Timestamp?)?.toDate() ?? DateTime.now();
  String? financeAccountId = initialAccountId.isEmpty ? null : initialAccountId;
  double? accountBalance;
  List<int> previewWeeks = _weeksFromContrib(d);
  var saving = false;

  Future<void> loadBalance(String? id, void Function(void Function()) setState) async {
    if (id != null && id.isNotEmpty) {
      final bal = await GoalDepositService.accountBalanceAllTime(
        uid: uid,
        financeAccountId: id,
      );
      if (context.mounted) setState(() => accountBalance = bal);
    } else {
      setState(() => accountBalance = null);
    }
  }

  if (financeAccountId != null && financeAccountId.isNotEmpty) {
    accountBalance = await GoalDepositService.accountBalanceAllTime(
      uid: uid,
      financeAccountId: financeAccountId,
    );
  }

  void recalcWeeks(void Function(void Function()) setState) {
    // Redesenha SEMPRE: o botão «Gravar» lê o valor do último desenho — sem
    // isto, numa meta comum, digitar 300 gravava os 250 de antes.
    if (!is52) {
      setState(() {});
      return;
    }
    final amount = CurrencyFormats.parseBRLInput(amountCtrl.text) ?? 0;
    final oldWeeks = _weeksFromContrib(d);
    previewWeeks = computeGoalDepositPreviewWeeks(
      goalData: goalData,
      schedule: schedule,
      oldWeeks: oldWeeks,
      amount: amount,
    );
    setState(() {});
  }

  if (!context.mounted) return false;

  // PRÉVIA TELA CHEIA com «Retornar» no topo (padrão do módulo).
  final saved = await abrirGoalTelaCheia<bool>(
    context,
    (ctx) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (focusNode.canRequestFocus) focusNode.requestFocus();
      });
      return StatefulBuilder(
        builder: (ctx, setState) {
          final amount = CurrencyFormats.parseBRLInput(amountCtrl.text) ?? 0;
          Future<void> gravar() async {
            // Valor lido do campo NA HORA de gravar (não do último desenho).
            final valor = CurrencyFormats.parseBRLInput(amountCtrl.text) ?? 0;
            if (valor <= 0) return;
            setState(() => saving = true);
            try {
              await GoalDepositService.updateDeposit(
                uid: uid,
                goalRef: goalDoc.reference,
                goalTitle: goalTitle,
                contribDoc: contribDoc,
                amount: valor,
                date: date,
                financeAccountId: financeAccountId,
              );
              if (ctx.mounted) Navigator.pop(ctx, true);
            } catch (e) {
              if (ctx.mounted) {
                ScaffoldMessenger.of(ctx).showSnackBar(
                  SnackBar(
                    content: Text(
                      trv('Erro: ${erroAmigavel(e)}'),
                    ),
                  ),
                );
              }
              setState(() => saving = false);
            }
          }

          return GoalTelaCheia(
            titulo: tr('Editar depósito'),
            subtitulo: goalTitle,
            icone: Icons.savings_rounded,
            cor: GoalDepositUi.green,
            rodape: GoalRodapeAcoes(
              rotuloPrincipal: 'Gravar',
              iconePrincipal: Icons.check_rounded,
              cores: const [GoalDepositUi.green, GoalDepositUi.greenDark],
              salvando: saving,
              onCancelar: () => Navigator.pop(ctx, false),
              onPrincipal: amount <= 0 ? null : gravar,
            ),
            children: [
            GoalDepositAmountField(
              controller: amountCtrl,
              focusNode: focusNode,
              label: tr('Valor do depósito'),
              onChanged: (_) => recalcWeeks(setState),
            ),
            if (is52 && previewWeeks.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: GoalDepositUi.green.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: GoalDepositUi.green.withValues(alpha: 0.22)),
                ),
                child: Text(
                  trv(previewWeeks.length == 1
                      ? 'Semana ${previewWeeks.first} será marcada automaticamente'
                      : 'Semanas ${previewWeeks.join(', ')} serão marcadas automaticamente'),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: GoalDepositUi.greenDark,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 14),
            GoalFinanceAccountField(
              uid: uid,
              selectedAccountId: financeAccountId,
              onChanged: (v) async {
                setState(() => financeAccountId = v);
                await loadBalance(v, setState);
              },
            ),
            if (accountBalance != null) ...[
              const SizedBox(height: 8),
              Text(
                tr('Saldo atual: {0}', [CurrencyFormats.formatBRL(accountBalance!)]),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: GoalDepositUi.greenDark,
                ),
              ),
            ],
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: ctx.isDarkMode
                    ? ctx.appInputFill
                    : const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.primary.withValues(alpha: 0.15)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr('Data do depósito'),
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                            color: ctx.isDarkMode
                                ? ctx.appTextPrimary
                                : Colors.grey.shade800,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          DateFormat('dd/MM/yyyy', 'pt_BR').format(date),
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                          ),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: () async {
                      final picked = await showDatePicker(
                        context: ctx,
                        initialDate: date,
                        firstDate: DateTime(2020),
                        lastDate: DateTime.now(),
                      );
                      if (picked != null) setState(() => date = picked);
                    },
                    child: Text(tr('Alterar')),
                  ),
                ],
              ),
            ),
            ],
          );
        },
      );
    },
  );

  // Espera a animação de saída da tela antes de liberar os campos.
  Future<void>.delayed(const Duration(milliseconds: 700), () {
    amountCtrl.dispose();
    focusNode.dispose();
  });
  return saved == true;
}

List<int> _weeksFromContrib(Map<String, dynamic> data) {
  final week = data['weekNumber'] as int?;
  final weeks = (data['weekNumbers'] as List?)?.whereType<int>().toList() ?? [];
  if (week != null) return [week];
  return weeks;
}
