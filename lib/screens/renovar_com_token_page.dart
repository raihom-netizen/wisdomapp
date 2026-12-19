import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../l10n/traducoes.dart';

/// Link do e-mail de renovação (dono, 18/12/2026): `/#/renovar?t=<token>`.
///
/// Troca o token (uso único, ligado à conta, válido até o vencimento) por um
/// login (`ctLinkPagamentoEntrar` → custom token) e abre `/escolha-plano` — o
/// MESMO checkout do Android e da web (planos, preços, PIX e cartão). Token
/// inválido, usado ou vencido: pede o login normal e segue para os planos.
class RenovarComTokenPage extends StatefulWidget {
  const RenovarComTokenPage({super.key, required this.token});

  final String token;

  @override
  State<RenovarComTokenPage> createState() => _RenovarComTokenPageState();
}

class _RenovarComTokenPageState extends State<RenovarComTokenPage> {
  String _erro = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _entrar());
  }

  Future<void> _entrar() async {
    try {
      final res = await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('ctLinkPagamentoEntrar')
          .call(<String, dynamic>{'t': widget.token})
          .timeout(const Duration(seconds: 30));
      final raw = res.data;
      final d = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
      final ct = (d['token'] ?? '').toString();
      if (d['ok'] == true && ct.isNotEmpty) {
        await FirebaseAuth.instance.signInWithCustomToken(ct);
        if (!mounted) return;
        Navigator.of(context).pushNamedAndRemoveUntil('/escolha-plano', (_) => false);
        return;
      }
    } catch (_) {}
    if (!mounted) return;
    // Já logado (mesma conta no navegador): segue direto para os planos.
    if (FirebaseAuth.instance.currentUser != null) {
      Navigator.of(context).pushNamedAndRemoveUntil('/escolha-plano', (_) => false);
      return;
    }
    setState(() => _erro = tr('Este link de renovação expirou ou já foi usado. Entre com o seu login para continuar.'));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FB),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('🔑', style: TextStyle(fontSize: 44)),
            const SizedBox(height: 12),
            if (_erro.isEmpty) ...[
              const CircularProgressIndicator(),
              const SizedBox(height: 14),
              Text(tr('Abrindo a renovação do seu plano…'), textAlign: TextAlign.center),
            ] else ...[
              Text(trv(_erro), textAlign: TextAlign.center, style: const TextStyle(fontSize: 15, height: 1.4)),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => Navigator.of(context).pushNamedAndRemoveUntil(
                  '/login-para-plano',
                  (_) => false,
                ),
                child: Text(tr('Entrar')),
              ),
            ],
          ]),
        ),
      ),
    );
  }
}
