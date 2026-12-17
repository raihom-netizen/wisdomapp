import 'package:flutter/material.dart';

import '../services/financial_tips_catalog_service.dart';
import '../services/financial_tips_home_sync_service.dart';
import '../theme/theme_context.dart';
import '../utils/navigator_safe_pop.dart';
import '../widgets/finance_tip_modern_card.dart';
import '../widgets/navy_back_app_bar.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';
import 'package:controle_total_premium/l10n/traducao_conteudo.dart';

/// Módulo Dicas: últimos 3 dias + botão voltar (Início ou pop).
class FinancialTipsFullscreenPage extends StatelessWidget {
  const FinancialTipsFullscreenPage({
    super.key,
    required this.tips,
    this.config,
    this.onReturn,
    this.embeddedInShell = false,
  });

  final List<FinancialTipDisplayItem> tips;
  final FinancialTipsHomeConfig? config;
  final VoidCallback? onReturn;
  final bool embeddedInShell;

  @override
  Widget build(BuildContext context) {
    final entries = FinancialTipsCatalogService.recentTipDays(
      tips,
      config,
      days: FinancialTipsCatalogService.kModuleHistoryDays,
    );

    void handleReturn() {
      if (onReturn != null) {
        onReturn!();
        return;
      }
      // Sem tela anterior (link direto/recarga na web): vai ao início em vez
      // de o botão não fazer nada.
      popOrGoHome(context);
    }

    final body = ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        Text(
          tr('Últimos {0} dias — '
          'cada dia traz uma dica diferente, alternando conforme a programação do app.', [FinancialTipsCatalogService.kModuleHistoryDays]),
          style: TextStyle(
            color: context.isDarkMode
                ? context.appTextPrimary
                : Colors.grey.shade800,
            fontWeight: FontWeight.w600,
            height: 1.45,
          ),
        ),
        const SizedBox(height: 16),
        ...entries.map(
          (entry) => Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(left: 4, bottom: 8),
                  child: Row(
                    children: [
                      Icon(
                        entry.isToday
                            ? Icons.wb_sunny_rounded
                            : Icons.history_rounded,
                        size: 18,
                        color: entry.isToday
                            ? const Color(0xFFD97706)
                            : (context.isDarkMode
                                ? context.appTextMuted
                                : Colors.grey.shade600),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        trc(entry.label),
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 15,
                          color: context.isDarkMode
                              ? context.appTextPrimary
                              : (entry.isToday
                                  ? const Color(0xFF0B1B4B)
                                  : Colors.grey.shade800),
                        ),
                      ),
                    ],
                  ),
                ),
                FinanceTipModernCard(
                  tip: entry.tip,
                  index: 0,
                  isTipOfDay: entry.isToday,
                  showFullText: true,
                ),
              ],
            ),
          ),
        ),
      ],
    );

    if (embeddedInShell) {
      return Container(
        color: context.isDarkMode
            ? context.appScaffold
            : const Color(0xFFF0F4FF),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _TipsModuleTopBar(onReturn: handleReturn),
            Expanded(child: body),
          ],
        ),
      );
    }

    return Scaffold(
      backgroundColor: context.isDarkMode
          ? context.appScaffold
          : const Color(0xFFF0F4FF),
      appBar: AppBar(
        backgroundColor: kAppNavyBar,
        foregroundColor: Colors.white,
        title: Text(
          tr('Dicas Financeiras'),
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
        ),
        leadingWidth: 118,
        leading: NavyBackButton(onPressed: handleReturn),
      ),
      body: body,
    );
  }
}

class _TipsModuleTopBar extends StatelessWidget {
  const _TipsModuleTopBar({required this.onReturn});

  final VoidCallback onReturn;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF0B1B4B),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 8, 12),
          child: Row(
            children: [
              IconButton(
                icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                tooltip: tr('Voltar ao Início'),
                onPressed: onReturn,
              ),
              Expanded(
                child: Text(
                  tr('Dicas Financeiras'),
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 17,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> openFinancialTipsFullscreen(
  BuildContext context, {
  required List<FinancialTipDisplayItem> tips,
  FinancialTipsHomeConfig? config,
}) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => FinancialTipsFullscreenPage(
        tips: tips,
        config: config,
      ),
    ),
  );
}
