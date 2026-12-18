import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart' hide showDatePicker;
import 'package:intl/intl.dart';

import '../constants/currency_formats.dart';
import '../theme/theme_context.dart';
import '../models/user_profile.dart';
import '../services/goal_deposit_service.dart';
import '../utils/premium_upgrade.dart';
import '../utils/date_picker_a11y.dart';
import 'goal_finance_account_field.dart';
import 'brl_amount_text_field.dart';
import 'goal_ui_moderno.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';
import 'package:controle_total_premium/l10n/erro_amigavel.dart';

/// Abre o diálogo «Registrar depósito» (meta clássica ou complemento).
Future<bool> showRegistrarDepositoDialog({
  required BuildContext context,
  required DocumentReference<Map<String, dynamic>> goalRef,
  required String goalId,
  required String goalTitle,
  required String uid,
  required UserProfile profile,
  double? initialAmount,
  List<int>? weekNumbers,
  String? initialFinanceAccountId,
}) async {
  if (!profile.hasActiveLicense) {
    mostrarAvisoSeLicencaInativa(context, profile);
    return false;
  }
  // Prévia em TELA CHEIA com «Retornar» no topo (padrão do módulo).
  final saved = await abrirGoalTelaCheia<bool>(
    context,
    (ctx) => _RegistrarDepositoDialogContent(
      goalRef: goalRef,
      goalId: goalId,
      goalTitle: goalTitle,
      uid: uid,
      initialAmount: initialAmount,
      weekNumbers: weekNumbers,
      initialFinanceAccountId: initialFinanceAccountId,
    ),
  );
  return saved == true;
}

/// Compatibilidade com chamadas antigas.
Future<bool> showRegistrarAporteDialog({
  required BuildContext context,
  required DocumentReference<Map<String, dynamic>> goalRef,
  required UserProfile profile,
  double? initialAmount,
  int? weekNumber,
  String? goalId,
  String? goalTitle,
  String? uid,
}) {
  final gSnap = goalRef.parent.parent;
  return showRegistrarDepositoDialog(
    context: context,
    goalRef: goalRef,
    goalId: goalId ?? goalRef.id,
    goalTitle: goalTitle ?? 'Objetivo',
    uid: uid ?? gSnap?.id ?? '',
    profile: profile,
    initialAmount: initialAmount,
    weekNumbers: weekNumber != null ? [weekNumber] : null,
  );
}

class _RegistrarDepositoDialogContent extends StatefulWidget {
  const _RegistrarDepositoDialogContent({
    required this.goalRef,
    required this.goalId,
    required this.goalTitle,
    required this.uid,
    this.initialAmount,
    this.weekNumbers,
    this.initialFinanceAccountId,
  });

  final DocumentReference<Map<String, dynamic>> goalRef;
  final String goalId;
  final String goalTitle;
  final String uid;
  final double? initialAmount;
  final List<int>? weekNumbers;
  final String? initialFinanceAccountId;

  @override
  State<_RegistrarDepositoDialogContent> createState() =>
      _RegistrarDepositoDialogContentState();
}

class _RegistrarDepositoDialogContentState
    extends State<_RegistrarDepositoDialogContent> {
  final TextEditingController _amountCtrl = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  DateTime _date = DateTime.now();
  String? _financeAccountId;
  double? _accountBalance;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final seedAccount = widget.initialFinanceAccountId?.trim();
    if (seedAccount != null && seedAccount.isNotEmpty) {
      _financeAccountId = seedAccount;
    }
    final seed = widget.initialAmount;
    if (seed != null && seed > 0) {
      _amountCtrl.text = CurrencyFormats.formatBRLInput(seed);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
      if (_financeAccountId != null) _loadBalance(_financeAccountId);
    });
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _focusNode.dispose();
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

  Future<void> _loadBalance(String? accountId) async {
    if (accountId == null || accountId.isEmpty) {
      setState(() {
        _accountBalance = null;
      });
      return;
    }
    final bal = await GoalDepositService.accountBalanceAllTime(
      uid: widget.uid,
      financeAccountId: accountId,
    );
    if (mounted) setState(() => _accountBalance = bal);
  }

  Future<void> _salvar() async {
    final amount = CurrencyFormats.parseBRLInput(_amountCtrl.text) ?? 0;
    if (amount <= 0) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Informe um valor maior que zero.'))),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      await GoalDepositService.saveDeposit(
        uid: widget.uid,
        goalRef: widget.goalRef,
        goalId: widget.goalId,
        goalTitle: widget.goalTitle,
        amount: amount,
        date: _date,
        financeAccountId: _financeAccountId,
        weekNumbers: widget.weekNumbers,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            trv('Erro ao registrar depósito: ${erroAmigavel(e)}'),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const verde = Color(0xFF059669);
    const verdeFundo = Color(0xFF065F46);
    final dark = context.isDarkMode;
    final semanas = widget.weekNumbers;
    return GoalTelaCheia(
      titulo: tr('Registrar depósito'),
      subtitulo: widget.goalTitle,
      icone: Icons.savings_rounded,
      cor: verde,
      rodape: GoalRodapeAcoes(
        rotuloPrincipal: 'Gravar depósito',
        iconePrincipal: Icons.check_circle_rounded,
        cores: const [verde, verdeFundo],
        salvando: _saving,
        onCancelar: () => Navigator.of(context).pop(false),
        onPrincipal: _salvar,
      ),
      children: [
        if (semanas != null && semanas.isNotEmpty) ...[
          goalSecaoCard(
            context,
            cor: const Color(0xFF6366F1),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                const Icon(Icons.calendar_view_week_rounded,
                    color: Color(0xFF6366F1), size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    trv(semanas.length == 1
                        ? 'Semana ${semanas.first}'
                        : '${semanas.length} semanas: ${semanas.join(', ')}'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: context.appTextPrimary,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                verde.withValues(alpha: dark ? 0.26 : 0.12),
                verdeFundo.withValues(alpha: dark ? 0.18 : 0.06),
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: verde.withValues(alpha: dark ? 0.5 : 0.3)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr('VALOR DO DEPÓSITO'),
                style: TextStyle(
                  fontSize: 11,
                  letterSpacing: 1.2,
                  fontWeight: FontWeight.w900,
                  color: dark ? context.appTextSecondary : verdeFundo,
                ),
              ),
              BrlAmountTextField(
                controller: _amountCtrl,
                focusNode: _focusNode,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _salvar(),
                style: TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w900,
                  color: dark ? Colors.white : verdeFundo,
                ),
                decoration: InputDecoration(
                  hintText: '0,00',
                  prefixText: 'R\$ ',
                  prefixStyle: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: dark ? context.appTextSecondary : verde,
                  ),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  isDense: true,
                  contentPadding: const EdgeInsets.only(top: 6, bottom: 2),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        GoalFinanceAccountField(
          uid: widget.uid,
          selectedAccountId: _financeAccountId,
          onChanged: (v) {
            setState(() => _financeAccountId = v);
            _loadBalance(v);
          },
        ),
        if (_accountBalance != null) ...[
          const SizedBox(height: 8),
          Text(
            tr('Saldo atual da conta: {0}', [CurrencyFormats.formatBRL(_accountBalance!)]),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              color: dark ? Colors.teal.shade300 : Colors.teal.shade700,
            ),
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
                  trv('Data do depósito: ${DateFormat('dd/MM/yyyy').format(_date)}'),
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
