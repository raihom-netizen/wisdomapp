import 'package:flutter/material.dart';
import '../widgets/fast_text_field.dart';
import '../services/auth_service.dart';
import '../theme/app_colors.dart';
import '../utils/br_masks.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';
import 'package:controle_total_premium/l10n/erro_amigavel.dart';

/// Tela para o usuário que fez cadastro rápido completar seus dados (ex.: CPF) e poder usar login por CPF depois.
class CompleteProfileScreen extends StatefulWidget {
  final String uid;
  final String currentEmail;
  final String currentName;

  const CompleteProfileScreen({
    super.key,
    required this.uid,
    required this.currentEmail,
    required this.currentName,
  });

  @override
  State<CompleteProfileScreen> createState() => _CompleteProfileScreenState();
}

class _CompleteProfileScreenState extends State<CompleteProfileScreen> {
  final _cpfController = TextEditingController();
  final _auth = AuthService();
  bool _saving = false;

  @override
  void dispose() {
    _cpfController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await _auth.completeProfile(
        widget.uid,
        cpf: _cpfController.text.trim().isEmpty ? null : _cpfController.text.trim(),
        email: widget.currentEmail,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Perfil atualizado. Você pode usar CPF para login quando quiser.')), backgroundColor: AppColors.success),
      );
      Navigator.of(context).pop();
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
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => Navigator.of(context).pop(),
          tooltip: tr('Voltar'),
        ),
        title: Text(tr('Completar meus dados')),
      ),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(24, 24, 24, 24 + MediaQuery.paddingOf(context).bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              tr('Se quiser, informe seu CPF para poder entrar também com CPF e senha depois.'),
              style: TextStyle(fontSize: 15),
            ),
            const SizedBox(height: 24),
            FastTextField(
              controller: _cpfController,
              inputFormatters: [CpfCnpjInputFormatter()],
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: tr('CPF (opcional)'),
                hintText: '000.000.000-00',
                prefixIcon: const Icon(Icons.badge_outlined),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
            const SizedBox(height: 32),
            FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: _saving ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.check_rounded),
              label: Text(trv(_saving ? tr('Salvando...') : tr('Concluir'))),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.accent,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
            ),
            const SizedBox(height: 12),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(tr('Deixar para depois')),
            ),
          ],
        ),
      ),
      ),
    );
  }
}
