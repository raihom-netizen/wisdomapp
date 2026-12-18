import 'package:flutter/material.dart';

import '../constants/finance_account_visuals.dart';
import '../models/finance_account.dart';
import '../services/finance_accounts_service.dart';
import '../theme/theme_context.dart';
import '../utils/finance_account_balance_utils.dart';
import '../widgets/finance_bank_brand_thumb.dart';
import '../screens/finance_accounts_screen.dart'
    show cadastrarContaFinanceiraRetornandoId;
import 'package:controle_total_premium/l10n/traducoes.dart';
import 'package:controle_total_premium/l10n/erro_amigavel.dart';

/// Conta onde o dinheiro da meta será guardado — integrado ao Financeiro.
class GoalFinanceAccountField extends StatelessWidget {
  const GoalFinanceAccountField({
    super.key,
    required this.uid,
    required this.selectedAccountId,
    required this.onChanged,
    this.compact = false,
  });

  final String uid;
  final String? selectedAccountId;
  final ValueChanged<String?> onChanged;
  final bool compact;

  static List<FinanceAccount> goalEligibleAccounts(List<FinanceAccount> all) {
    final debit = FinanceAccountBalanceUtils.debitBankAccounts(all);
    final ids = debit.map((a) => a.id).toSet();
    for (final a in all) {
      if (a.presetId == 'caixa_pessoal' && !ids.contains(a.id)) {
        debit.add(a);
      }
    }
    return debit;
  }

  static FinanceAccount? findCaixaPessoal(List<FinanceAccount> accounts) {
    for (final a in accounts) {
      if (a.presetId == 'caixa_pessoal') return a;
      final nick = (a.nickname ?? '').toLowerCase();
      if (nick.contains('caixa pessoal') || nick.contains('dinheiro em casa')) {
        return a;
      }
    }
    return null;
  }

  Future<void> _createCaixaPessoal(BuildContext context) async {
    final existing = await FinanceAccountsService().listOnce(uid);
    final found = findCaixaPessoal(existing);
    if (found != null) {
      onChanged(found.id);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('Conta «{0}» selecionada.', [found.displayName]))),
        );
      }
      return;
    }
    try {
      final id = await FinanceAccountsService().addAccount(
        uid: uid,
        presetId: 'caixa_pessoal',
        productType: FinanceAccount.kChecking,
        nickname: 'Caixa pessoal',
      );
      onChanged(id);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('Cofrinho / caixa pessoal criado e vinculado à meta.'))),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(trv('Erro: ${erroAmigavel(e)}'))),
        );
      }
    }
  }

  /// Abre a MESMA tela de «Cadastrar banco» do Financeiro (tela cheia com
  /// «Retornar», logos, Pix…). A conta gravada volta já selecionada na meta.
  Future<void> _openQuickBankSheet(BuildContext context) async {
    final created =
        await cadastrarContaFinanceiraRetornandoId(context, uid: uid);
    if (created == null || created.isEmpty) return;
    // Meta só guarda em conta bancária (ou caixa pessoal) — cartão não serve.
    try {
      final todas = await FinanceAccountsService().listOnce(uid);
      final ok = goalEligibleAccounts(todas).any((a) => a.id == created);
      if (!ok) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                  tr('Conta salva no Financeiro. Para a meta, escolha um banco (conta corrente ou poupança), não cartão.')),
            ),
          );
        }
        return;
      }
    } catch (_) {}
    onChanged(created);
  }

  Widget _accountDropdownItem(BuildContext context, FinanceAccount account) {
    final vis = financeAccountVisualFor(account);
    return Row(
      children: [
        FinanceBankBrandThumb(preset: account.preset, size: 26),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                trv(account.displayName),
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 13,
                  color: vis.color,
                ),
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                trv(account.productTypeLabel),
                style: TextStyle(
                    fontSize: 10.5,
                    color: context.isDarkMode
                        ? context.appTextSecondary
                        : Colors.grey.shade600),
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ],
    );
  }

  String? _effectiveSelectedId(List<FinanceAccount> accounts) {
    if (selectedAccountId == null) return null;
    if (accounts.any((a) => a.id == selectedAccountId)) return selectedAccountId;
    return null;
  }

  Widget _buildAccountDropdown(
    BuildContext context,
    List<FinanceAccount> accounts, {
    bool dense = false,
  }) {
    return DropdownButtonFormField<String?>(
      initialValue: _effectiveSelectedId(accounts),
      isExpanded: true,
      decoration: InputDecoration(
        labelText: tr('Conta que guarda o dinheiro'),
        hintText: tr('Escolha banco ou cofrinho'),
        prefixIcon: Icon(Icons.savings_rounded, color: Colors.teal.shade700, size: 22),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
        filled: true,
        fillColor: context.isDarkMode ? context.appInputFill : Colors.white,
        isDense: dense,
      ),
      items: [
        for (final a in accounts)
          DropdownMenuItem<String?>(
            value: a.id,
            child: _accountDropdownItem(context, a),
          ),
      ],
      onChanged: accounts.isEmpty ? null : onChanged,
    );
  }

  /// Contas em cards coloridos (logo + cor do banco) — toque para escolher.
  Widget _buildAccountCards(
    BuildContext context,
    List<FinanceAccount> accounts,
  ) {
    final selected = _effectiveSelectedId(accounts);
    return LayoutBuilder(
      builder: (context, c) {
        final w = c.maxWidth;
        final cols = w >= 560 ? 3 : (w >= 300 ? 2 : 1);
        const gap = 10.0;
        final cardW = (w - gap * (cols - 1)) / cols;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final a in accounts)
              SizedBox(
                width: cardW,
                child: _accountCard(context, a, a.id == selected),
              ),
          ],
        );
      },
    );
  }

  Widget _accountCard(BuildContext context, FinanceAccount a, bool sel) {
    final vis = financeAccountVisualFor(a);
    final c1 = vis.color;
    final c2 = vis.gradient.length > 1 ? vis.gradient.last : c1;
    final dark = context.isDarkMode;
    final idleBg = dark ? context.appSurfaceHigh : Colors.white;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => onChanged(a.id),
        borderRadius: BorderRadius.circular(16),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
          decoration: BoxDecoration(
            gradient: sel
                ? LinearGradient(
                    colors: [c1, c2],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  )
                : null,
            color: sel ? null : idleBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: sel
                  ? Colors.transparent
                  : c1.withValues(alpha: dark ? 0.55 : 0.35),
              width: 1.4,
            ),
            boxShadow: sel
                ? [
                    BoxShadow(
                      color: c1.withValues(alpha: 0.35),
                      blurRadius: 14,
                      offset: const Offset(0, 5),
                    ),
                  ]
                : null,
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: FinanceBankBrandThumb(preset: a.preset, size: 28),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      trv(a.displayName),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 13,
                        color: sel
                            ? Colors.white
                            : (dark ? context.appTextPrimary : c1),
                      ),
                    ),
                    Text(
                      trv(a.productTypeLabel),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: sel
                            ? Colors.white.withValues(alpha: 0.85)
                            : context.appTextSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                child: sel
                    ? const Icon(Icons.check_circle_rounded,
                        key: ValueKey('on'), color: Colors.white, size: 20)
                    : Icon(Icons.radio_button_unchecked_rounded,
                        key: const ValueKey('off'),
                        color: c1.withValues(alpha: 0.5),
                        size: 20),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyAccountActions(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.isDarkMode ? context.appSurface : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
            color: context.isDarkMode
                ? context.appChipIdleBorder
                : Colors.grey.shade300),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.info_outline_rounded,
                  size: 18,
                  color: context.isDarkMode
                      ? context.appTextSecondary
                      : Colors.grey.shade700),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  tr('Nenhuma conta cadastrada. Crie um cofrinho ou cadastre seu banco.'),
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: context.isDarkMode
                        ? context.appTextPrimary
                        : Colors.grey.shade800,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _modernAddTile(
            context,
            onTap: () => _createCaixaPessoal(context),
            gradient: const [Color(0xFF059669), Color(0xFF10B981)],
            icon: Icons.savings_rounded,
            title: tr('Cofrinho / Caixa pessoal'),
            subtitle: tr('Dinheiro em casa, sem banco'),
            light: true,
          ),
          const SizedBox(height: 10),
          _modernAddTile(
            context,
            onTap: () => _openQuickBankSheet(context),
            borderColor: const Color(0xFF6366F1),
            icon: Icons.account_balance_rounded,
            title: tr('Cadastrar banco'),
            subtitle: tr('Nubank, Bradesco, Caixa...'),
            light: false,
          ),
        ],
      ),
    );
  }

  Widget _modernAddTile(
    BuildContext context, {
    required VoidCallback onTap,
    List<Color>? gradient,
    Color? borderColor,
    required IconData icon,
    required String title,
    required String subtitle,
    required bool light,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Ink(
          decoration: BoxDecoration(
            gradient: gradient != null
                ? LinearGradient(colors: gradient, begin: Alignment.topLeft, end: Alignment.bottomRight)
                : null,
            color: gradient == null
                ? (context.isDarkMode ? context.appSurfaceHigh : Colors.white)
                : null,
            borderRadius: BorderRadius.circular(16),
            border: borderColor != null ? Border.all(color: borderColor.withValues(alpha: 0.45), width: 2) : null,
            boxShadow: gradient != null
                ? [
                    BoxShadow(
                      color: gradient.last.withValues(alpha: 0.28),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ]
                : null,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: light
                        ? Colors.white.withValues(alpha: 0.22)
                        : borderColor!.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, color: light ? Colors.white : borderColor, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        trv(title),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: light ? Colors.white : borderColor,
                          fontWeight: FontWeight.w900,
                          fontSize: 14,
                        ),
                      ),
                      Text(
                        trv(subtitle),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: light
                              ? Colors.white70
                              : (context.isDarkMode
                                  ? context.appTextSecondary
                                  : Colors.grey.shade700),
                          fontWeight: FontWeight.w600,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.add_circle_rounded,
                  color: light ? Colors.white : borderColor,
                  size: 24,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAddAccountRow(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () => _createCaixaPessoal(context),
            icon: Icon(Icons.savings_rounded, size: 18, color: Colors.green.shade700),
            label: Text(
              tr('Cofrinho'),
              style: TextStyle(fontWeight: FontWeight.w800, color: Colors.green.shade800),
            ),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 10),
              side: BorderSide(color: Colors.green.shade400),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () => _openQuickBankSheet(context),
            icon: Icon(Icons.add_business_rounded, size: 18, color: Colors.indigo.shade700),
            label: Text(
              tr('Novo banco'),
              style: TextStyle(fontWeight: FontWeight.w800, color: Colors.indigo.shade800),
            ),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 10),
              side: BorderSide(color: Colors.indigo.shade300),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildFieldShell({required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            const Color(0xFF0D9488).withValues(alpha: 0.08),
            const Color(0xFF6366F1).withValues(alpha: 0.06),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFF0D9488).withValues(alpha: 0.28)),
      ),
      child: child,
    );
  }

  Widget _buildHeaderRow(BuildContext context) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF14B8A6), Color(0xFF6366F1)],
            ),
            borderRadius: BorderRadius.circular(14),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF0D9488).withValues(alpha: 0.25),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: const Icon(Icons.savings_rounded, color: Colors.white, size: 22),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr('Onde guardar o dinheiro'),
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14),
              ),
              Text(
                tr('Vinculado ao Financeiro - depósitos entram nesta conta.'),
                style: TextStyle(
                    fontSize: 11.5,
                    color: context.isDarkMode
                        ? context.appTextSecondary
                        : Colors.grey.shade700,
                    height: 1.3),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<FinanceAccount>>(
      stream: FinanceAccountsService().streamAccounts(uid),
      builder: (context, snap) {
        final all = snap.data ?? const <FinanceAccount>[];
        final accounts = goalEligibleAccounts(all);

        if (compact) {
          if (accounts.isEmpty) {
            return _buildFieldShell(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildHeaderRow(context),
                  const SizedBox(height: 12),
                  _buildEmptyAccountActions(context),
                ],
              ),
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildAccountDropdown(context, accounts, dense: true),
              const SizedBox(height: 8),
              _buildAddAccountRow(context),
            ],
          );
        }

        return _buildFieldShell(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildHeaderRow(context),
              const SizedBox(height: 12),
              if (accounts.isEmpty)
                _buildEmptyAccountActions(context)
              else ...[
                _buildAccountCards(context, accounts),
                const SizedBox(height: 10),
                _buildAddAccountRow(context),
              ],
            ],
          ),
        );
      },
    );
  }
}

/// Cabeçalho moderno dos diálogos de meta (cofrinho).
Widget goalFormDialogHeader({
  required String title,
  required IconData icon,
  String? subtitle,
}) {
  return Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF6366F1), Color(0xFF0D9488), Color(0xFFEC4899)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF6366F1).withValues(alpha: 0.28),
              blurRadius: 12,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: Icon(icon, color: Colors.white, size: 24),
      ),
      const SizedBox(width: 14),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Builder(
              builder: (context) => Text(
                trv(title),
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w900,
                  color: context.isDarkMode
                      ? context.appTextPrimary
                      : const Color(0xFF0B1B4B),
                  height: 1.2,
                ),
              ),
            ),
            if (subtitle != null && subtitle.isNotEmpty) ...[
              const SizedBox(height: 4),
              Builder(
                builder: (context) => Text(
                  trv(subtitle),
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: context.isDarkMode
                          ? context.appTextSecondary
                          : Colors.grey.shade700),
                ),
              ),
            ],
          ],
        ),
      ),
    ],
  );
}
