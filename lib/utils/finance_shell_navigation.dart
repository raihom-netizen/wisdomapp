import 'package:flutter/foundation.dart';

/// Pedido do Painel (ou shell) para abrir o Financeiro já filtrado por conta.
class FinanceShellNavigation {
  FinanceShellNavigation._();

  /// `null` = sem pedido; `''` = todas as contas; id = conta específica.
  static final ValueNotifier<String?> pendingAccountId = ValueNotifier<String?>(null);

  static void requestOpenFinanceiro({String? accountId}) {
    if (accountId == null) {
      pendingAccountId.value = '';
      return;
    }
    final t = accountId.trim();
    pendingAccountId.value = t.isEmpty ? '' : t;
  }

  /// Pedido vindo de FORA do shell (toque no push «💰 Nova venda»): o shell
  /// escuta e troca para o módulo Financeiro; o filtro de conta vai por
  /// [pendingAccountId], como no Painel.
  static final ValueNotifier<int> openShellRequests = ValueNotifier<int>(0);

  /// `true` até o shell atender (app aberto pelo push antes do shell existir).
  static bool outsideOpenPending = false;

  static void requestOpenFinanceiroFromOutside({String? accountId}) {
    requestOpenFinanceiro(accountId: accountId);
    outsideOpenPending = true;
    openShellRequests.value++;
  }
}
