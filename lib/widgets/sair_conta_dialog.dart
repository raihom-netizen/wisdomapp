import 'package:flutter/material.dart';

import '../services/account_deletion_service.dart';
import '../theme/theme_context.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// Diálogo moderno de «Sair / Entrar com outra conta» — padrão Controle Total:
/// ícone em degradê vermelho, texto claro e dois botões grandes.
/// Retorna `true` quando o usuário confirma.
Future<bool> mostrarDialogoSairConta(
  BuildContext context, {
  String titulo = 'Sair da conta?',
  String mensagem = 'Encerramos a sessão neste aparelho. '
      'Na tela inicial, use Google ou Apple para entrar de novo ou com outra conta.',
  String confirmar = 'Sair',
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => SairContaDialog(
      titulo: trv(titulo),
      mensagem: trv(mensagem),
      confirmar: confirmar,
    ),
  );
  return ok == true;
}

class SairContaDialog extends StatelessWidget {
  const SairContaDialog({
    super.key,
    required this.titulo,
    required this.mensagem,
    required this.confirmar,
  });

  final String titulo;
  final String mensagem;
  final String confirmar;

  static const _cores = [Color(0xFFF43F5E), Color(0xFFDC2626)];

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      backgroundColor: context.appSurface,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: _cores,
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: [
                    BoxShadow(
                      color: _cores.last.withValues(alpha: 0.4),
                      blurRadius: 16,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: const Icon(Icons.power_settings_new_rounded,
                    color: Colors.white, size: 34),
              ),
              const SizedBox(height: 16),
              Text(
                trv(titulo),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w900,
                  color: context.appTextPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                trv(mensagem),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.4,
                  color: context.appTextSecondary,
                ),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(colors: _cores),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: FilledButton.icon(
                    onPressed: () => Navigator.of(context).pop(true),
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.transparent,
                      shadowColor: Colors.transparent,
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(50),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14)),
                    ),
                    icon: const Icon(Icons.logout_rounded, size: 20),
                    label: Text(
                      trv(confirmar),
                      style: const TextStyle(
                          fontWeight: FontWeight.w900, fontSize: 15),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    foregroundColor: context.appTextPrimary,
                    side: BorderSide(
                        color: context.appTextMuted.withValues(alpha: 0.4)),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                  child: Text(tr('Cancelar'),
                      style: TextStyle(fontWeight: FontWeight.w800)),
                ),
              ),
              // 🗑️ «Excluir minha conta» também no Sair do topo (App Store
              // 5.1.1(v) — dono 19/12/2026, lição do MoovaUp).
              const SizedBox(height: 4),
              TextButton.icon(
                key: const ValueKey('sair_excluir_minha_conta'),
                onPressed: () {
                  final raiz = Navigator.of(context, rootNavigator: true).context;
                  Navigator.of(context).pop(false);
                  AccountDeletionService.confirmAndDelete(raiz);
                },
                icon: const Icon(Icons.person_remove_rounded, size: 18, color: Color(0xFFB91C1C)),
                label: Text(
                  tr('Excluir minha conta'),
                  style: const TextStyle(color: Color(0xFFB91C1C), fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
