import 'package:flutter/material.dart';
import '../theme/theme_context.dart';

import '../models/finance_account.dart';
import '../theme/app_colors.dart';
import 'finance_bank_brand_thumb.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// Confirma a exclusão de banco/cartão.
///
/// Pedido do dono (14/11/2026): prévia moderna e colorida e confirmação
/// EXPLÍCITA — o botão «Excluir» só liga depois de marcar «Estou ciente de que
/// esta operação não tem reversão». Vale para banco manual e conectado.
Future<bool> showConfirmDeleteFinanceAccountDialog(
  BuildContext context, {
  required FinanceAccount account,
  required int linkedTransactionsCount,
  bool openFinanceLinked = false,
}) async {
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _ExcluirContaDialog(
      account: account,
      linkedTransactionsCount: linkedTransactionsCount,
      conectado: openFinanceLinked,
    ),
  );
  return result == true;
}

class _ExcluirContaDialog extends StatefulWidget {
  const _ExcluirContaDialog({
    required this.account,
    required this.linkedTransactionsCount,
    required this.conectado,
  });

  final FinanceAccount account;
  final int linkedTransactionsCount;
  final bool conectado;

  @override
  State<_ExcluirContaDialog> createState() => _ExcluirContaDialogState();
}

class _ExcluirContaDialogState extends State<_ExcluirContaDialog> {
  bool _ciente = false;

  Widget _linha(IconData icone, Color cor, String texto) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: cor.withValues(alpha: 0.09),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: cor.withValues(alpha: 0.30)),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: [cor, Color.lerp(cor, Colors.black, 0.25)!]),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icone, size: 18, color: Colors.white),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(trv(texto),
                  style: TextStyle(fontSize: 13.2, height: 1.35, fontWeight: FontWeight.w700, color: context.appTextPrimary)),
            ),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final a = widget.account;
    final nome = a.displayName;
    final n = widget.linkedTransactionsCount;
    final tipo = a.productType == FinanceAccount.kCard
        ? 'Cartão'
        : a.productType == FinanceAccount.kBankAndCard
            ? 'Conta + cartão'
            : (a.isVaultProduct ? 'Cofre' : 'Conta');
    final preset = a.preset;
    final historico = n == 0
        ? 'Nenhum lançamento vinculado: só o cadastro do banco é removido.'
        : n == 1
            ? '1 lançamento vinculado é apagado e sai do saldo.'
            : '$n lançamentos vinculados são apagados e saem do saldo.';

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
      clipBehavior: Clip.antiAlias,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            // Cabeçalho colorido com o banco.
            Container(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF7F1D1D), Color(0xFFDC2626), Color(0xFF9333EA)],
                ),
              ),
              child: Row(children: [
                Container(
                  width: 54,
                  height: 54,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: preset != null
                      ? FinanceBankBrandThumb(preset: preset, size: 42)
                      : const Icon(Icons.account_balance_rounded, color: Colors.white, size: 28),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(tr('Remover banco'),
                        style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w800, fontSize: 12.5)),
                    const SizedBox(height: 2),
                    Text(trv(nome),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 19)),
                    const SizedBox(height: 6),
                    Wrap(spacing: 6, runSpacing: 4, children: [
                      if (widget.conectado) _selo(Icons.link_rounded, 'Banco conectado', const Color(0xFF22C55E)),
                      _selo(a.isCardProduct ? Icons.credit_card_rounded : Icons.account_balance_wallet_rounded, tipo,
                          const Color(0xFF93C5FD)),
                      _selo(Icons.receipt_long_rounded, n == 1 ? '1 lançamento' : '$n lançamentos', const Color(0xFFFDE68A)),
                    ]),
                  ]),
                ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _linha(Icons.delete_forever_rounded, const Color(0xFFDC2626), historico),
                if (widget.conectado)
                  _linha(Icons.sync_disabled_rounded, const Color(0xFFD97706),
                      'Vem do banco pelo Open Finance: a sincronização para. Se era o último item desse banco, a conexão também é removida e a vaga fica livre — ele só volta se você conectar de novo.'),
                _linha(Icons.warning_amber_rounded, const Color(0xFF7C3AED),
                    'Esta operação não tem reversão: os dados apagados não voltam.'),
                // Confirmação explícita.
                Material(
                  color: (_ciente ? const Color(0xFF16A34A) : const Color(0xFFDC2626)).withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    key: const ValueKey('excluir_banco_ciente'),
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => setState(() => _ciente = !_ciente),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(6, 6, 12, 6),
                      child: Row(children: [
                        Checkbox(
                          value: _ciente,
                          activeColor: const Color(0xFF16A34A),
                          onChanged: (v) => setState(() => _ciente = v == true),
                        ),
                        Expanded(
                          child: Text(
                            tr('Estou ciente de que esta operação não tem reversão'),
                            style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13.5, color: context.appTextPrimary),
                          ),
                        ),
                      ]),
                    ),
                  ),
                ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: Row(children: [
                Expanded(
                  child: OutlinedButton.icon(
                    autofocus: true,
                    onPressed: () => Navigator.pop(context, false),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 50),
                      foregroundColor: AppColors.primary,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    icon: const Icon(Icons.arrow_back_rounded),
                    label: Text(tr('Retornar'), style: TextStyle(fontWeight: FontWeight.w900)),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    key: const ValueKey('excluir_banco_confirmar'),
                    onPressed: _ciente ? () => Navigator.pop(context, true) : null,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 50),
                      backgroundColor: const Color(0xFFDC2626),
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: const Color(0xFFDC2626).withValues(alpha: 0.25),
                      disabledForegroundColor: Colors.white70,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    icon: const Icon(Icons.delete_rounded),
                    label: Text(tr('Excluir'), style: TextStyle(fontWeight: FontWeight.w900)),
                  ),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

Widget _selo(IconData icone, String texto, Color cor) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: cor.withValues(alpha: 0.2),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: cor.withValues(alpha: 0.7)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icone, size: 13, color: Colors.white),
        const SizedBox(width: 4),
        Text(trv(texto), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 11)),
      ]),
    );
