import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../services/functions_service.dart';
import '../../theme/theme_context.dart';
import '../../utils/admin_load_guard.dart';
import 'admin_suporte_acesso.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// «Editar usuário» do painel Admin (porte do Controle Total, 14/11/2026):
/// trocar o nome, definir uma senha de suporte e mudar o vencimento da
/// licença. Senha e vencimento só para o master (o servidor confere de novo).
///
/// Devolve `true` quando algo mudou (quem chama recarrega o card).
Future<bool> showAdminEditarUsuario(
  BuildContext context, {
  required String uid,
  required String nome,
  required String email,
  DateTime? vencimento,
  required bool master,
}) async {
  final r = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    isScrollControlled: true,
    backgroundColor: context.appSurface,
    builder: (_) => _EditarUsuario(uid: uid, nome: nome, email: email, vencimento: vencimento, master: master),
  );
  return r == true;
}

class _EditarUsuario extends StatelessWidget {
  const _EditarUsuario({
    required this.uid,
    required this.nome,
    required this.email,
    required this.vencimento,
    required this.master,
  });
  final String uid;
  final String nome;
  final String email;
  final DateTime? vencimento;
  final bool master;

  Widget _opcao(BuildContext context,
      {required IconData icone,
      required Color cor,
      required String titulo,
      required String texto,
      required VoidCallback? onTap}) {
    return Opacity(
      opacity: onTap == null ? 0.45 : 1,
      child: Material(
        color: cor.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(16),
        child: ListTile(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          leading: Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: [cor, Color.lerp(cor, Colors.black, 0.25)!]),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icone, color: Colors.white, size: 20),
          ),
          title: Text(titulo, style: const TextStyle(fontWeight: FontWeight.w900)),
          subtitle: Text(texto),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: onTap,
        ),
      ),
    );
  }

  Future<void> _rodar(BuildContext context, Future<Map<String, dynamic>> Function() acao, String ok) async {
    final msg = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    try {
      await acao();
      msg.showSnackBar(SnackBar(content: Text(ok)));
      nav.pop(true);
    } catch (e) {
      msg.showSnackBar(SnackBar(content: Text(AdminLoadGuard.mensagem(e)), backgroundColor: const Color(0xFFDC2626)));
    }
  }

  Future<void> _trocarNome(BuildContext context) async {
    final ctrl = TextEditingController(text: nome);
    final novo = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(tr('Alterar nome')),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: InputDecoration(labelText: tr('Nome completo'), border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: Text(tr('Retornar'))),
          FilledButton(onPressed: () => Navigator.pop(d, ctrl.text.trim()), child: Text(tr('Salvar'))),
        ],
      ),
    );
    ctrl.dispose();
    if (novo == null || novo.length < 2 || !context.mounted) return;
    await _rodar(context, () => FunctionsService().adminUpdateUserName(uid: uid, name: novo), 'Nome alterado.');
  }

  Future<void> _definirSenha(BuildContext context) async {
    final ctrl = TextEditingController();
    var ver = false;
    final senha = await showDialog<String>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          title: Text(tr('Definir senha')),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(tr('Para {0}. As sessões abertas dele são encerradas.', [email.isEmpty ? nome : email]),
                style: const TextStyle(fontSize: 12.5)),
            const SizedBox(height: 10),
            TextField(
              controller: ctrl,
              autofocus: true,
              obscureText: !ver,
              decoration: InputDecoration(
                labelText: tr('Nova senha (mín. 8)'),
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  icon: Icon(ver ? Icons.visibility_off_rounded : Icons.visibility_rounded),
                  onPressed: () => set(() => ver = !ver),
                ),
              ),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d), child: Text(tr('Retornar'))),
            FilledButton(
              onPressed: () => Navigator.pop(d, ctrl.text),
              child: Text(tr('Definir')),
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();
    if (senha == null || !context.mounted) return;
    if (senha.length < 8) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(tr('A senha precisa ter pelo menos 8 caracteres.'))));
      return;
    }
    await _rodar(context, () => FunctionsService().adminSetUserPassword(uid: uid, password: senha),
        'Senha definida. Passe a senha ao usuário com cuidado.');
  }

  Future<void> _vencimento(BuildContext context) async {
    final hoje = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: vencimento ?? hoje.add(const Duration(days: 30)),
      firstDate: DateTime(hoje.year - 1),
      lastDate: DateTime(hoje.year + 10),
      helpText: 'Novo vencimento da licença',
    );
    if (d == null || !context.mounted) return;
    await _rodar(context, () => FunctionsService().adminSetLicenseExpiration(uid: uid, vencimento: d),
        'Vencimento alterado para ${DateFormat('dd/MM/yyyy').format(d)}.');
  }

  @override
  Widget build(BuildContext context) {
    final venc = vencimento == null ? 'sem licença' : DateFormat('dd/MM/yyyy').format(vencimento!);
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.paddingOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          OutlinedButton.icon(
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.arrow_back_rounded, size: 18),
            label: Text(tr('Retornar'), style: TextStyle(fontWeight: FontWeight.w900)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr('Editar usuário'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
              Text(email.isEmpty ? nome : email,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.appTextSecondary)),
            ]),
          ),
        ]),
        const SizedBox(height: 14),
        _opcao(context,
            icone: Icons.badge_rounded,
            cor: const Color(0xFF7C3AED),
            titulo: tr('Alterar nome'),
            texto: nome.isEmpty ? 'Sem nome no cadastro' : nome,
            onTap: () => _trocarNome(context)),
        const SizedBox(height: 8),
        _opcao(context,
            icone: Icons.password_rounded,
            cor: const Color(0xFF0EA5E9),
            titulo: tr('Definir senha'),
            texto: master ? 'Senha de suporte; encerra as sessões abertas' : 'Só o master',
            onTap: master ? () => _definirSenha(context) : null),
        const SizedBox(height: 8),
        _opcao(context,
            icone: Icons.event_available_rounded,
            cor: const Color(0xFF16A34A),
            titulo: tr('Vencimento da licença'),
            texto: master ? 'Atual: $venc' : 'Só o master · atual: $venc',
            onTap: master ? () => _vencimento(context) : null),
        const SizedBox(height: 8),
        // Entrar na conta do usuário sem senha (igual ao Controle Total).
        _opcao(context,
            icone: Icons.support_agent_rounded,
            cor: const Color(0xFFDB2777),
            titulo: tr('Entrar como suporte'),
            texto: master ? 'Entra na conta dele sem mudar a senha; fica registrado' : 'Só o master',
            onTap: master
                ? () {
                    Navigator.pop(context);
                    entrarComoSuporte(context, uid: uid, nome: nome, email: email, master: master);
                  }
                : null),
      ]),
    );
  }
}
