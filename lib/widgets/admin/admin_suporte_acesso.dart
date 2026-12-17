import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';


/// «Entrar como suporte» (só master): entra na conta do usuário SEM senha e
/// sem mexer na senha que ele criou. O servidor registra cada entrada.
/// Para voltar: «Sair do suporte» na faixa do app e entrar de novo com a sua conta.
Future<void> entrarComoSuporte(BuildContext context,
    {required String uid, required String nome, required String email, required bool master}) async {
  final messenger = ScaffoldMessenger.of(context);
  if (!master) {
    messenger.showSnackBar(SnackBar(content: Text(tr('Só o master pode fazer isso.'))));
    return;
  }
  if (!context.mounted) return;
  final motivo = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      icon: const Icon(Icons.support_agent_rounded, color: Color(0xFF7C3AED), size: 40),
      title: Text(tr('Entrar como suporte?')),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Você vai entrar na conta de ${nome.isEmpty ? email : nome}${email.isEmpty ? '' : ' ($email)'}.'),
        const SizedBox(height: 8),
        Text(tr('A senha do usuário NÃO muda. A entrada fica registrada. Para voltar, toque em «Sair do suporte» e entre de novo com a sua conta.'),
            style: TextStyle(fontSize: 12.5)),
        const SizedBox(height: 10),
        TextField(
          controller: motivo,
          maxLength: 200,
          decoration: InputDecoration(labelText: tr('Motivo (opcional)'), border: OutlineInputBorder()),
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Cancelar'))),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFF7C3AED)),
          onPressed: () => Navigator.pop(c, true),
          icon: const Icon(Icons.login_rounded),
          label: Text(tr('Entrar')),
        ),
      ],
    ),
  );
  final texto = motivo.text;
  motivo.dispose();
  if (ok != true) return;
  try {
    final r = await FirebaseFunctions.instanceFor(region: 'us-central1')
        .httpsCallable('ctSuporteEntrar')
        .call<Map<Object?, Object?>>({'uid': uid, 'motivo': texto});
    final token = '${r.data['token'] ?? ''}';
    if (token.isEmpty) throw StateError('sem token');
    await FirebaseAuth.instance.signInWithCustomToken(token);
    messenger.showSnackBar(SnackBar(content: Text(tr('🛟 Modo suporte: você está na conta de {0}.', [nome.isEmpty ? email : nome]))));
    if (context.mounted) Navigator.of(context, rootNavigator: true).popUntil((r) => r.isFirst);
  } on FirebaseFunctionsException catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.message ?? 'Não consegui entrar como suporte.'), backgroundColor: const Color(0xFFDC2626)));
  } catch (_) {
    messenger.showSnackBar(SnackBar(content: Text(tr('Não consegui entrar como suporte.')), backgroundColor: Color(0xFFDC2626)));
  }
}

/// Faixa no topo quando a sessão é de suporte (token com `suporte: true`).
class SuporteModoFaixa extends StatelessWidget {
  const SuporteModoFaixa({super.key});

  @override
  Widget build(BuildContext context) => StreamBuilder<User?>(
        stream: FirebaseAuth.instance.idTokenChanges(),
        builder: (context, s) {
          final u = s.data;
          if (u == null) return const SizedBox.shrink();
          return FutureBuilder<IdTokenResult>(
            future: u.getIdTokenResult(),
            builder: (context, t) {
              if (t.data?.claims?['suporte'] != true) return const SizedBox.shrink();
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: [Color(0xFF7C3AED), Color(0xFFDB2777)]),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(children: [
                  const Icon(Icons.support_agent_rounded, color: Colors.white),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(tr('Modo suporte · conta de {0}', [u.email ?? u.uid]),
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                  ),
                  TextButton.icon(
                    style: TextButton.styleFrom(foregroundColor: Colors.white, backgroundColor: Colors.white.withValues(alpha: 0.18)),
                    onPressed: () => FirebaseAuth.instance.signOut(),
                    icon: const Icon(Icons.logout_rounded, size: 18),
                    label: Text(tr('Sair do suporte')),
                  ),
                ]),
              );
            },
          );
        },
      );
}
