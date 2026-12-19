// 🗑️ «Excluir minha conta» — App Store 5.1.1(v) / LGPD (dono, 19/12/2026;
// modelo MoovaUp `account_deletion_service.dart`). Exclusão DE VERDADE pelo
// servidor (`wisdomExcluirMinhaConta`): perfil, todos os dados, arquivos e o
// login. Depois encerra a sessão; a troca de tela vem pelo stream do login.
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:controle_total_premium/l10n/traducoes.dart';

import '../screens/landing_screen.dart';

class AccountDeletionService {
  const AccountDeletionService._();

  static Future<void> deleteMyAccount() async {
    final fn = FirebaseFunctions.instanceFor(region: 'us-central1').httpsCallable(
      'wisdomExcluirMinhaConta',
      options: HttpsCallableOptions(timeout: const Duration(seconds: 120)),
    );
    await fn.call<dynamic>({
      'plataforma': kIsWeb ? 'web' : defaultTargetPlatform.name,
    });
    try {
      await FirebaseAuth.instance.signOut();
    } catch (_) {}
  }

  /// Confirmação + exclusão (reutilizável em qualquer tela).
  static Future<void> confirmAndDelete(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.warning_amber_rounded, color: Color(0xFFDC2626), size: 40),
        title: Text(tr('Excluir minha conta')),
        content: Text(tr(
          'Esta ação é permanente: apaga a sua conta, o login e todos os seus dados '
          '(financeiro, agenda, objetivos, investimentos e anexos). Não pode ser desfeita.',
        )),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Cancelar'))),
          FilledButton(
            key: const ValueKey('excluir_conta_confirmar'),
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('Excluir definitivamente')),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context, rootNavigator: true);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );
    try {
      await deleteMyAccount();
      if (nav.canPop()) nav.pop();
      messenger.showSnackBar(SnackBar(content: Text(tr('Sua conta foi excluída.'))));
      // Volta à tela de entrada (igual ao «Sair»).
      nav.pushAndRemoveUntil(
        MaterialPageRoute<void>(builder: (_) => const LandingScreen()),
        (route) => false,
      );
    } on FirebaseFunctionsException catch (e) {
      if (nav.canPop()) nav.pop();
      final msg = e.code == 'failed-precondition'
          ? tr('Conta da equipe não pode ser excluída pelo app.')
          : tr('Não foi possível excluir agora. Verifique a internet e tente de novo.');
      messenger.showSnackBar(SnackBar(content: Text(msg)));
    } catch (_) {
      if (nav.canPop()) nav.pop();
      messenger.showSnackBar(SnackBar(
        content: Text(tr('Não foi possível excluir agora. Verifique a internet e tente de novo.')),
      ));
    }
  }
}

/// Cartão «Excluir minha conta» (vermelho, à vista).
class ExcluirMinhaContaCard extends StatelessWidget {
  const ExcluirMinhaContaCard({super.key});

  @override
  Widget build(BuildContext context) {
    final escuro = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: const ValueKey('config_excluir_minha_conta'),
        onTap: () => AccountDeletionService.confirmAndDelete(context),
        borderRadius: BorderRadius.circular(18),
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: const Color(0xFFDC2626).withValues(alpha: escuro ? 0.16 : 0.06),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFDC2626).withValues(alpha: 0.4)),
          ),
          child: Row(children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                gradient: const LinearGradient(colors: [Color(0xFFEF4444), Color(0xFFB91C1C)]),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(Icons.person_remove_rounded, color: Colors.white),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                  tr('Excluir minha conta'),
                  style: TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 15,
                    color: escuro ? const Color(0xFFFCA5A5) : const Color(0xFFB91C1C),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  tr('Apaga a conta, o login e todos os seus dados. Permanente.'),
                  style: const TextStyle(fontSize: 12, height: 1.3, fontWeight: FontWeight.w600),
                ),
              ]),
            ),
            const Icon(Icons.chevron_right_rounded, color: Color(0xFFDC2626)),
          ]),
        ),
      ),
    );
  }
}
