import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart' hide showDatePicker;
import 'package:intl/intl.dart';

import '../constants/currency_formats.dart';
import '../services/goal_deposit_service.dart';
import '../theme/app_colors.dart';
import '../theme/theme_context.dart';
import '../utils/date_picker_a11y.dart';
import 'brl_amount_text_field.dart';
import 'goal_finance_account_field.dart';
import 'goal_ui_moderno.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';
import 'package:controle_total_premium/l10n/erro_amigavel.dart';

/// «Resgatar / Retirar da meta»: tira dinheiro guardado da meta e (por
/// padrão) devolve para a conta escolhida no Financeiro — como entrada fora
/// dos totais de receita ([GoalDepositService.withdraw]).
Future<bool> showGoalWithdrawDialog({
  required BuildContext context,
  required DocumentReference<Map<String, dynamic>> goalRef,
  required String goalTitle,
  required String uid,
  required double savedAmount,
  required List<QueryDocumentSnapshot<Map<String, dynamic>>> contribDocs,
  String? initialFinanceAccountId,
}) async {
  // Prévia em TELA CHEIA com «Retornar» no topo (padrão do módulo).
  final ok = await abrirGoalTelaCheia<bool>(
    context,
    (ctx) => _GoalWithdrawDialog(
      goalRef: goalRef,
      goalTitle: goalTitle,
      uid: uid,
      savedAmount: savedAmount,
      hasLegacyIncomeDeposits: contribDocs
          .any((d) => GoalDepositService.isLegacyIncomeContrib(d.data())),
      initialFinanceAccountId: initialFinanceAccountId,
    ),
  );
  if (ok == true && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(tr('Resgate registrado.'))),
    );
  }
  return ok == true;
}

class _GoalWithdrawDialog extends StatefulWidget {
  const _GoalWithdrawDialog({
    required this.goalRef,
    required this.goalTitle,
    required this.uid,
    required this.savedAmount,
    required this.hasLegacyIncomeDeposits,
    this.initialFinanceAccountId,
  });

  final DocumentReference<Map<String, dynamic>> goalRef;
  final String goalTitle;
  final String uid;
  final double savedAmount;
  final bool hasLegacyIncomeDeposits;
  final String? initialFinanceAccountId;

  @override
  State<_GoalWithdrawDialog> createState() => _GoalWithdrawDialogState();
}

class _GoalWithdrawDialogState extends State<_GoalWithdrawDialog> {
  final _amountCtrl = TextEditingController();
  DateTime _date = DateTime.now();
  String? _accountId;
  late bool _backToAccount;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _accountId = widget.initialFinanceAccountId;
    // Depósitos antigos entraram como receita e nunca saíram da conta:
    // devolver de novo somaria duas vezes — começa desligado nesse caso.
    _backToAccount = !widget.hasLegacyIncomeDeposits;
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );
    if (picked != null && mounted) setState(() => _date = picked);
  }

  Future<void> _save() async {
    final amount = CurrencyFormats.parseBRLInput(_amountCtrl.text) ?? 0;
    String? erro;
    if (amount <= 0) erro = 'Informe um valor maior que zero.';
    if (amount > widget.savedAmount + 0.004) {
      erro = 'A meta tem ${CurrencyFormats.formatBRL(widget.savedAmount)} guardado.';
    }
    if (erro != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(trv(erro))));
      return;
    }
    setState(() => _saving = true);
    try {
      await GoalDepositService.withdraw(
        uid: widget.uid,
        goalRef: widget.goalRef,
        goalId: widget.goalRef.id,
        goalTitle: widget.goalTitle,
        amount: amount,
        date: _date,
        financeAccountId: _accountId,
        createFinanceTx: _backToAccount,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(trv('Erro: ${erroAmigavel(e)}'))),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const ambar = Color(0xFFD97706);
    const ambarFundo = Color(0xFF92400E);
    final muted =
        context.isDarkMode ? context.appTextSecondary : Colors.grey.shade700;
    return GoalTelaCheia(
      titulo: tr('Resgatar da meta'),
      subtitulo: widget.goalTitle,
      icone: Icons.undo_rounded,
      cor: ambar,
      rodape: GoalRodapeAcoes(
        rotuloPrincipal: 'Gravar resgate',
        iconePrincipal: Icons.undo_rounded,
        cores: const [ambar, ambarFundo],
        salvando: _saving,
        onCancelar: () => Navigator.of(context).pop(false),
        onPrincipal: _save,
      ),
      children: [
        goalSecaoCard(
          context,
          cor: ambar,
          child: Row(
            children: [
              const Icon(Icons.savings_rounded, color: ambar, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  tr('«{0}» tem '
                  '{1} guardado.', [widget.goalTitle, CurrencyFormats.formatBRL(widget.savedAmount)]),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 13.5,
                      color: context.appTextPrimary,
                      fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        BrlAmountTextField(
          controller: _amountCtrl,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _save(),
          decoration: InputDecoration(
            labelText: tr('Valor a retirar (R\$)'),
            prefixText: 'R\$ ',
            prefixIcon: const Icon(Icons.payments_rounded, color: ambar),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: ambar, width: 2),
            ),
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: () => _amountCtrl.text =
                CurrencyFormats.formatBRLInput(widget.savedAmount),
            icon: const Icon(Icons.select_all_rounded, size: 18),
            label: Text(tr('Retirar tudo')),
          ),
        ),
        goalSecaoCard(
          context,
          cor: AppColors.primary,
          padding: const EdgeInsets.fromLTRB(6, 2, 6, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SwitchListTile.adaptive(
                value: _backToAccount,
                onChanged: (v) => setState(() => _backToAccount = v),
                title: Text(
                  tr('Devolver o valor para a conta'),
                  style: TextStyle(
                      color: context.appTextPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w800),
                ),
                subtitle: Text(
                  tr('Lança uma entrada no Financeiro (não conta como receita).'),
                  style: TextStyle(color: muted, fontSize: 12),
                ),
              ),
              if (widget.hasLegacyIncomeDeposits)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                  child: Text(
                    tr('Atenção: depósitos antigos desta meta entraram como receita '
                    'e não saíram da conta. Se o dinheiro desses depósitos ainda '
                    'está na conta, deixe desligado para não somar duas vezes.'),
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.35,
                      color: context.isDarkMode
                          ? Colors.orange.shade200
                          : Colors.orange.shade900,
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (_backToAccount) ...[
          const SizedBox(height: 14),
          GoalFinanceAccountField(
            uid: widget.uid,
            selectedAccountId: _accountId,
            onChanged: (v) => setState(() => _accountId = v),
          ),
        ],
        const SizedBox(height: 14),
        goalSecaoCard(
          context,
          cor: const Color(0xFF0EA5E9),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              const Icon(Icons.event_rounded, color: Color(0xFF0EA5E9), size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  trv('Data do resgate: ${DateFormat('dd/MM/yyyy').format(_date)}'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: context.appTextPrimary,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: _saving ? null : _pickDate,
                icon: const Icon(Icons.calendar_today_rounded, size: 16),
                label: Text(tr('Alterar')),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
