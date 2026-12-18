import 'package:flutter/material.dart';

import '../screens/landing_screen.dart';
import 'app_session_cache.dart';
import 'auth_service.dart';
import 'delegate_access_service.dart';
import 'login_preferences.dart';
import 'session_restore_service.dart';
import '../widgets/sair_conta_dialog.dart';
import 'package:controle_total_premium/l10n/erro_amigavel.dart';

/// Único fluxo de «sair / trocar conta»: encerra sessão e abre a landing com login expresso.
class AccountSwitchFlow {
  AccountSwitchFlow._();

  static Future<void> confirmAndOpenLogin(
    BuildContext context, {
    String title = 'Sair da conta?',
    String message = 'Encerramos a sessão neste aparelho. '
        'Na tela inicial, use Google ou Apple para entrar de novo ou com outra conta.',
    String confirmLabel = 'Sair',
  }) async {
    // Diálogo moderno (padrão Controle Total, 29/11/2026).
    final ok = await mostrarDialogoSairConta(
      context,
      titulo: title,
      mensagem: message,
      confirmar: confirmLabel,
    );
    if (!ok || !context.mounted) return;
    try {
      await LoginPreferences.prepareForAccountSwitch(preferEmailForm: false);
      await AppSessionCache.clear();
      await AuthService().signOut(forAccountSwitch: true);
      await DelegateAccessService.clear();
      SessionRestoreService.resetAttemptFlag();
      if (!context.mounted) return;
      Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
        MaterialPageRoute<void>(
          builder: (_) => const LandingScreen(),
        ),
        (route) => false,
      );
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Não foi possível sair agora: ${erroAmigavel(e)}',
            ),
          ),
        );
      }
    }
  }
}
