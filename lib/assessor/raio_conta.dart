import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../models/user_profile.dart';
import '../services/delegate_access_service.dart';
import '../services/user_display_name_service.dart';
import '../widgets/user_display_name_edit_sheet.dart';
import 'raio_intencao.dart' show raioDataCurta;
import 'raio_modelo.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// Raio ⚡ cuidando da CONTA (29/11/2026, igual ao Controle Total):
/// - «alterar meu nome» / «mudar meu nome para Fulano» → prévia → grava pelo
///   MESMO serviço de Configurações ([UserDisplayNameService]);
/// - «criar senha» / «alterar minha senha» → abre a tela OFICIAL de
///   Configurações › «Meu nome e criar/alterar senha» (o chat NUNCA pede nem
///   mostra senha);
/// - «compartilhar minha conta com fulano@x.com», «quem tem acesso à minha
///   conta», «remover acesso de fulano» → [DelegateAccessService] (mesmas
///   validações e mensagens de Configurações). Só o titular (sub-login não).
///
/// Toda prévia é em TELA CHEIA com «Retornar» no topo.

enum RaioContaAcao { nome, senha, compartilhar, listarAcessos, removerAcesso }

class RaioContaPedido {
  RaioContaPedido(this.acao, {this.nomeNovo = '', this.email = '', this.busca = ''});

  final RaioContaAcao acao;
  final String nomeNovo;
  final String email;

  /// Pedaço do nome/e-mail citado em «remover acesso de fulano».
  final String busca;
}

final _reEmail = RegExp(r'[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}');

/// Interpreta pedidos de conta. `null` = não é sobre a conta.
RaioContaPedido? raioInterpretarConta(String frase) {
  final t = raioSemAcento(frase);
  if (t.isEmpty) return null;
  final email = (_reEmail.firstMatch(frase)?.group(0) ?? '').trim().toLowerCase();

  // ── senha (antes do nome: «meu nome e criar senha» abre a tela oficial) ──
  if (RegExp(r'\bsenha\b').hasMatch(t) &&
      RegExp(r'\b(criar|crie|cria|cadastrar|alterar|altere|altera|mudar|mude|muda|trocar|troque|troca|redefinir|definir|nova|esqueci|minha)\b')
          .hasMatch(t)) {
    return RaioContaPedido(RaioContaAcao.senha);
  }

  // ── nome ──
  final mNome = RegExp(
    r'\b(?:alterar|altere|altera|mudar|mude|muda|trocar|troque|troca|atualizar|atualize|corrigir|corrija|editar|edite)\s+(?:o\s+)?meu\s+nome(?:\s+(?:para|pra|p/|por)\s+(.+))?',
    caseSensitive: false,
  ).firstMatch(frase);
  if (mNome != null) {
    return RaioContaPedido(RaioContaAcao.nome, nomeNovo: _limparNome(mNome.group(1) ?? ''));
  }
  final mChame = RegExp(r'\b(?:me\s+chame\s+de|quero\s+ser\s+chamad[oa]\s+(?:de|como))\s+(.+)', caseSensitive: false)
      .firstMatch(frase);
  if (mChame != null) {
    return RaioContaPedido(RaioContaAcao.nome, nomeNovo: _limparNome(mChame.group(1) ?? ''));
  }

  // ── compartilhamento (sub-logins) ──
  final falaDeAcesso = RegExp(
          r'\b(compartilh\w*|acesso|acessar|acessa|autoriz\w*|sub[- ]?login|e-?mails? (?:autorizad|para compartilhar|pra compartilhar))')
      .hasMatch(t);
  if (!falaDeAcesso) return null;
  // «compartilhar o resumo no WhatsApp» NÃO é dar acesso à conta.
  if (email.isEmpty &&
      !RegExp(r'\b(conta|licenca|meus dados|acesso|acessar|acessa|sub[- ]?login|e-?mails?|autoriz\w*)\b').hasMatch(t)) {
    return null;
  }
  if (RegExp(r'\b(remov\w*|tira\w*|tire|revog\w*|exclu\w*|cancel\w*|bloque\w*|desautoriz\w*)\b').hasMatch(t)) {
    var busca = email;
    if (busca.isEmpty) {
      final m = RegExp(r'\b(?:acesso|compartilhamento|autorizacao)\s+(?:d[oae]s?|para|pra)\s+([a-z0-9._\- ]{2,40})$').firstMatch(t);
      busca = (m?.group(1) ?? '').trim();
    }
    return RaioContaPedido(RaioContaAcao.removerAcesso, email: email, busca: busca);
  }
  if (RegExp(r'\b(quem|quais|quantos|lista\w*|ver|mostr\w*|com quem)\b').hasMatch(t) && email.isEmpty) {
    return RaioContaPedido(RaioContaAcao.listarAcessos);
  }
  if (email.isNotEmpty ||
      RegExp(r'\b(compartilh\w*|adicion\w*|autoriz\w*|dar acesso|liberar acesso|incluir)\b').hasMatch(t)) {
    return RaioContaPedido(RaioContaAcao.compartilhar, email: email);
  }
  return null;
}

String _limparNome(String s) {
  var n = s.replaceAll(RegExp(r'[«»"“”]'), ' ').replaceAll(RegExp(r'[.!?]+$'), '').replaceAll(RegExp(r'\s+'), ' ').trim();
  if (n.length > 80) n = n.substring(0, 80).trim();
  return n;
}

const _verde = Color(0xFF16A34A);
const _azul = Color(0xFF0C2D6B);
const _ambar = Color(0xFFD97706);
const _vermelho = Color(0xFFDC2626);
const _cinza = Color(0xFF64748B);

RaioCard _cancelado() => RaioCard.texto('Tudo bem, não mudei nada. 👍', titulo: tr('Cancelado'), emoji: '✋', cor: _cinza);

/// Executa o pedido (prévia em tela cheia → confirmar → grava) e devolve o
/// cartão colorido do resultado para o chat.
Future<RaioCard> raioExecutarConta(BuildContext context, RaioContaPedido p, {UserProfile? profile}) async {
  final user = FirebaseAuth.instance.currentUser;
  if (user == null) return RaioCard.texto('Entre na sua conta primeiro.', titulo: tr('Conta'), emoji: '🔒', cor: _cinza);
  switch (p.acao) {
    case RaioContaAcao.senha:
      return _senha(context, profile);
    case RaioContaAcao.nome:
      return _nome(context, p, profile);
    case RaioContaAcao.compartilhar:
    case RaioContaAcao.listarAcessos:
    case RaioContaAcao.removerAcesso:
      if (!DelegateAccessService.canManageDelegateSharing()) {
        return RaioCard.texto(
          'Só o titular da licença cuida de quem tem acesso. Você entrou como pessoa autorizada (sub-login) — peça ao titular.',
          titulo: tr('Compartilhar conta'),
          emoji: '🔒',
          cor: _ambar,
        );
      }
      final principalUid = user.uid;
      final principalEmail = (user.email ?? profile?.email ?? '').trim();
      List<DelegateInvite> invites;
      try {
        invites = await DelegateAccessService.loadInvites(principalUid, rethrowErrors: true);
      } catch (_) {
        return RaioCard.texto('Não consegui ler quem tem acesso agora 😕. Confira a internet e tente de novo.',
            titulo: tr('Compartilhar conta'), emoji: '⚠️', cor: _vermelho);
      }
      if (!context.mounted) return _cancelado();
      if (p.acao == RaioContaAcao.listarAcessos) return _cardAcessos(invites);
      if (p.acao == RaioContaAcao.removerAcesso) return _remover(context, p, principalUid, invites);
      return _compartilhar(context, p, principalUid, principalEmail, invites);
  }
}

// ── senha ───────────────────────────────────────────────────────────────────

Future<RaioCard> _senha(BuildContext context, UserProfile? profile) async {
  if (profile == null) {
    return RaioCard.texto(
      'Abra Configurações › «Meu nome e criar/alterar senha». Por segurança eu nunca peço nem mostro senha aqui no chat.',
      titulo: tr('Criar ou alterar senha'),
      emoji: '🔐',
      cor: _azul,
    );
  }
  await showUserDisplayNameEditSheet(context, profile: profile);
  final temSenha = FirebaseAuth.instance.currentUser?.providerData.any((x) => x.providerId == 'password') == true;
  return RaioCard(
    tipo: 'conta',
    titulo: tr('Senha'),
    emoji: '🔐',
    cor: temSenha ? _verde : _azul,
    linhas: [
      RaioCardLinha(
        emoji: temSenha ? '✅' : 'ℹ️',
        texto: trv(temSenha ? 'Sua conta tem senha' : 'Sua conta ainda não tem senha'),
        detalhe: trv(temSenha
            ? 'Você entra com ${FirebaseAuth.instance.currentUser?.email ?? 'seu e-mail'} e a senha (além de Google/Apple).'
            : 'Quando quiser, peça «criar senha» de novo.'),
      ),
    ],
    dicas: const ['🔒 Abri a tela oficial de Configurações. Eu nunca peço, guardo nem mostro sua senha no chat.'],
    acaoRotulo: 'Abrir Configurações',
    acaoModulo: 'configuracoes',
  );
}

// ── nome ────────────────────────────────────────────────────────────────────

Future<RaioCard> _nome(BuildContext context, RaioContaPedido p, UserProfile? profile) async {
  if (DelegateAccessService.isActingAsDelegate) {
    return RaioCard.texto('O nome exibido é o do titular da licença — só ele pode trocar.',
        titulo: tr('Meu nome'), emoji: '🔒', cor: _ambar);
  }
  if (profile == null) {
    return RaioCard.texto('Abra Configurações › «Meu nome e criar/alterar senha» para trocar o nome.',
        titulo: tr('Meu nome'), emoji: '✏️', cor: _azul);
  }
  final atual = profile.name.trim();
  final partes = p.nomeNovo.split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toList();
  final first = TextEditingController(text: partes.isEmpty ? '' : partes.first);
  final last = TextEditingController(text: partes.length > 1 ? partes.sublist(1).join(' ') : '');
  final ok = await _abrirTela(
    context,
    titulo: tr('Alterar meu nome'),
    subtitulo: tr('Como o app vai te chamar'),
    cor: const Color(0xFF2563EB),
    rotuloConfirmar: 'Salvar nome',
    iconeConfirmar: Icons.check_rounded,
    podeConfirmar: () => UserProfile.composeDisplayNameParts(first.text, last.text).trim().isNotEmpty,
    corpo: (setLocal) => [
      _bloco(cor: _cinza, filhos: [
        Text(tr('Nome atual'), style: TextStyle(fontSize: 12, color: _cinza, fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text(trv(atual.isEmpty ? '(sem nome)' : atual),
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: Color(0xFF0F172A))),
      ]),
      _bloco(cor: _verde, filhos: [
        Text(tr('Nome novo'), style: TextStyle(fontSize: 12, color: _verde, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        TextField(
          controller: first,
          maxLength: UserDisplayNameService.maxPartLength,
          textCapitalization: TextCapitalization.words,
          onChanged: (_) => setLocal(),
          decoration: InputDecoration(labelText: tr('Nome'), border: OutlineInputBorder(), counterText: ''),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: last,
          maxLength: UserDisplayNameService.maxPartLength,
          textCapitalization: TextCapitalization.words,
          onChanged: (_) => setLocal(),
          decoration: InputDecoration(labelText: tr('Sobrenome (opcional)'), border: OutlineInputBorder(), counterText: ''),
        ),
        const SizedBox(height: 10),
        Text(trv('Vai aparecer: ${UserProfile.composeDisplayNameParts(first.text, last.text).trim().isEmpty ? '—' : UserProfile.composeDisplayNameParts(first.text, last.text)}'),
            style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF334155))),
      ]),
    ],
  );
  final fn = first.text;
  final ln = last.text;
  first.dispose();
  last.dispose();
  if (!ok) return _cancelado();
  try {
    await UserDisplayNameService.instance.saveDisplayNameParts(
      uid: profile.uid,
      firstName: fn,
      lastName: ln,
      currentProfile: profile,
    );
  } catch (e) {
    return RaioCard.texto(
      e is ArgumentError ? '${e.message ?? 'Preencha nome ou sobrenome.'}' : 'Não foi possível salvar. Tente novamente.',
      titulo: tr('Nome não salvo'),
      emoji: '⚠️',
      cor: _vermelho,
    );
  }
  final novo = UserProfile.composeDisplayNameParts(fn, ln);
  return RaioCard(
    tipo: 'feito',
    titulo: tr('Nome atualizado'),
    emoji: '✏️',
    cor: _verde,
    linhas: [
      RaioCardLinha(emoji: '⬅️', texto: 'Antes', valor: atual.isEmpty ? '—' : atual),
      RaioCardLinha(emoji: '✅', texto: 'Agora', valor: novo, destaque: true),
    ],
    dicas: const ['Nome atualizado no painel e no menu.'],
  );
}

// ── compartilhamento ────────────────────────────────────────────────────────

const _textoAcessoTotal = 'Cada pessoa autorizada terá permissão total: ver, lançar, editar e '
    'excluir financeiro, agenda, objetivos e documentos da licença principal. '
    'Não cria outra licença — fica vinculada a quem cadastrou. '
    'Você pode autorizar até ${DelegateAccessService.maxAuthorizedEmails} pessoas, cada uma pelo próprio e-mail.';

String _rotuloStatus(DelegateInvite i) {
  switch (i.status) {
    case DelegateInviteStatus.ativo:
      return i.lastSeenAt != null ? 'Ativo · último acesso ${raioDataCurta(i.lastSeenAt!)}' : 'Ativo';
    case DelegateInviteStatus.pendente:
      return 'Aguardando entrar com Google ou Apple';
    case DelegateInviteStatus.semAcesso:
      return 'Acesso incompleto — reative em Configurações';
  }
}

String _emojiStatus(DelegateInvite i) => switch (i.status) {
      DelegateInviteStatus.ativo => '🟢',
      DelegateInviteStatus.pendente => '🟡',
      DelegateInviteStatus.semAcesso => '🔴',
    };

RaioCard _cardAcessos(List<DelegateInvite> invites, {String titulo = 'Quem tem acesso à sua conta', String dica = ''}) {
  const max = DelegateAccessService.maxAuthorizedEmails;
  return RaioCard(
    tipo: 'conta',
    titulo: trv(titulo),
    emoji: '👥',
    cor: const Color(0xFF7C3AED),
    topoGrande: '${invites.length} de $max',
    topoEmoji: '👥',
    topoTexto: 'pessoas autorizadas',
    linhas: invites.isEmpty
        ? const [RaioCardLinha(emoji: '🔒', texto: 'Ninguém além de você tem acesso.')]
        : [for (final i in invites) RaioCardLinha(emoji: _emojiStatus(i), texto: trv(i.email), detalhe: _rotuloStatus(i))],
    dicas: [
      if (dica.isNotEmpty) dica,
      '💡 Para dar acesso: «compartilhar minha conta com fulano@email.com». Para tirar: «remover acesso de fulano».',
    ],
    acaoRotulo: 'Abrir Configurações',
    acaoModulo: 'configuracoes',
  );
}

Future<RaioCard> _compartilhar(
  BuildContext context,
  RaioContaPedido p,
  String principalUid,
  String principalEmail,
  List<DelegateInvite> invites,
) async {
  const max = DelegateAccessService.maxAuthorizedEmails;
  final ctrl = TextEditingController(text: p.email);
  String? erro;
  final ok = await _abrirTela(
    context,
    titulo: tr('Compartilhar minha conta'),
    subtitulo: tr('{0} de {1} pessoas autorizadas', [invites.length, max]),
    cor: const Color(0xFF7C3AED),
    rotuloConfirmar: 'Autorizar acesso',
    iconeConfirmar: Icons.person_add_alt_1_rounded,
    podeConfirmar: () => invites.length < max && DelegateAccessService.isValidEmail(ctrl.text.trim()),
    corpo: (setLocal) => [
      _bloco(cor: _ambar, filhos: [
        Row(children: [
          Icon(Icons.warning_amber_rounded, color: _ambar, size: 20),
          SizedBox(width: 8),
          Expanded(child: Text(tr('Acesso TOTAL à sua conta'), style: TextStyle(fontWeight: FontWeight.w900, color: Color(0xFF92400E)))),
        ]),
        const SizedBox(height: 6),
        Text(trv(_textoAcessoTotal), style: TextStyle(fontSize: 13, height: 1.4, color: Color(0xFF334155))),
      ]),
      _bloco(cor: const Color(0xFF7C3AED), filhos: [
        Text(tr('Já autorizados: {0} de {1}', [invites.length, max]),
            style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF5B21B6))),
        const SizedBox(height: 6),
        if (invites.isEmpty) Text(tr('Ninguém ainda.'), style: TextStyle(color: _cinza)),
        for (final i in invites)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(children: [
              Text(trv(_emojiStatus(i))),
              const SizedBox(width: 8),
              Expanded(child: Text(trv(i.email), maxLines: 1, overflow: TextOverflow.ellipsis)),
            ]),
          ),
        if (invites.length >= max)
          Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(tr('Você já tem {0} pessoas autorizadas. Remova uma para adicionar outra.', [max]),
                style: TextStyle(color: _vermelho, fontWeight: FontWeight.w700)),
          ),
      ]),
      _bloco(cor: _verde, filhos: [
        Text(tr('E-mail da pessoa'), style: TextStyle(fontSize: 12, color: _verde, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        TextField(
          controller: ctrl,
          keyboardType: TextInputType.emailAddress,
          autocorrect: false,
          onChanged: (_) => setLocal(),
          decoration: const InputDecoration(hintText: 'fulano@email.com', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 6),
        Text(tr('Não cria licença nova. O autorizado entra com Google ou Apple usando o e-mail cadastrado.'),
            style: TextStyle(fontSize: 12, color: _cinza, height: 1.35)),
      ]),
    ],
  );
  final email = ctrl.text.trim().toLowerCase();
  ctrl.dispose();
  if (!ok) return _cancelado();
  try {
    erro = await DelegateAccessService.saveAuthorizedEmailInList(
      principalUid: principalUid,
      principalEmail: principalEmail,
      newEmail: email,
    );
  } catch (e) {
    erro = 'Não foi possível salvar: $e';
  }
  if (erro != null) {
    return RaioCard.texto(erro, titulo: tr('Acesso não autorizado'), emoji: '⚠️', cor: _vermelho);
  }
  List<DelegateInvite> agora;
  try {
    agora = await DelegateAccessService.loadInvites(principalUid);
  } catch (_) {
    agora = invites;
  }
  return _cardAcessos(
    agora,
    titulo: tr('Acesso autorizado ✅'),
    dica: tr('✅ Pessoa autorizada. Ela entra no app com Google ou Apple usando {0} e já vê os seus dados.', [email]),
  );
}

Future<RaioCard> _remover(BuildContext context, RaioContaPedido p, String principalUid, List<DelegateInvite> invites) async {
  if (invites.isEmpty) return _cardAcessos(invites, titulo: tr('Ninguém para remover'));
  final b = raioSemAcento(p.email.isNotEmpty ? p.email : p.busca);
  String? sel;
  if (b.isNotEmpty) {
    final achados = invites.where((i) => i.email == b || raioSemAcento(i.email).contains(b.replaceAll(' ', ''))).toList();
    if (achados.length == 1) sel = achados.first.email;
  }
  if (sel == null && invites.length == 1) sel = invites.first.email;
  final ok = await _abrirTela(
    context,
    titulo: tr('Remover acesso'),
    subtitulo: tr('A pessoa deixa de ver seus dados na hora'),
    cor: _vermelho,
    rotuloConfirmar: 'Remover acesso',
    iconeConfirmar: Icons.person_remove_alt_1_rounded,
    podeConfirmar: () => sel != null,
    corpo: (setLocal) => [
      _bloco(cor: _vermelho, filhos: [
        Text(tr('Escolha quem perde o acesso'), style: TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF991B1B))),
        const SizedBox(height: 6),
        RadioGroup<String>(
          groupValue: sel,
          onChanged: (v) {
            sel = v;
            setLocal();
          },
          child: Column(children: [
            for (final i in invites)
              RadioListTile<String>(
                value: i.email,
                contentPadding: EdgeInsets.zero,
                title: Text(trv(i.email), maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(trv(_rotuloStatus(i)), maxLines: 2, overflow: TextOverflow.ellipsis),
              ),
          ]),
        ),
      ]),
      _bloco(cor: _cinza, filhos: [
        Text(tr('Os dados continuam seus. Para devolver o acesso depois, é só autorizar o e-mail de novo.'),
            style: TextStyle(fontSize: 12.5, color: _cinza, height: 1.35)),
      ]),
    ],
  );
  if (!ok || sel == null) return _cancelado();
  final alvo = sel!;
  String? erro;
  try {
    erro = await DelegateAccessService.removeAuthorizedEmailFromList(principalUid: principalUid, email: alvo);
  } catch (e) {
    erro = 'Não foi possível remover: $e';
  }
  if (erro != null) return RaioCard.texto(erro, titulo: tr('Não removi'), emoji: '⚠️', cor: _vermelho);
  List<DelegateInvite> agora;
  try {
    agora = await DelegateAccessService.loadInvites(principalUid);
  } catch (_) {
    agora = invites.where((i) => i.email != alvo).toList();
  }
  return _cardAcessos(agora, titulo: tr('Acesso removido'), dica: tr('✅ {0} foi removido do compartilhamento.', [alvo]));
}

// ── tela cheia (prévia) ─────────────────────────────────────────────────────

Widget _bloco({required Color cor, required List<Widget> filhos}) {
  return Container(
    width: double.infinity,
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border(left: BorderSide(color: cor, width: 4)),
      boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 8, offset: const Offset(0, 3))],
    ),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: filhos),
  );
}

/// Prévia em tela cheia com «Retornar» no topo e Cancelar · Confirmar no pé.
Future<bool> _abrirTela(
  BuildContext context, {
  required String titulo,
  required String subtitulo,
  required Color cor,
  required String rotuloConfirmar,
  required IconData iconeConfirmar,
  required bool Function() podeConfirmar,
  required List<Widget> Function(VoidCallback setLocal) corpo,
}) async {
  final r = await Navigator.of(context).push<bool>(MaterialPageRoute(
    fullscreenDialog: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        void setLocal() => setState(() {});
        return Scaffold(
          backgroundColor: const Color(0xFFF1F5FB),
          body: Column(children: [
            Container(
              decoration: BoxDecoration(gradient: LinearGradient(colors: [Color.lerp(cor, Colors.black, 0.25)!, cor])),
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(6, 6, 12, 12),
                  child: Row(children: [
                    TextButton.icon(
                      onPressed: () => Navigator.of(ctx).pop(false),
                      style: TextButton.styleFrom(foregroundColor: Colors.white),
                      icon: const Icon(Icons.arrow_back_rounded),
                      label: Text(tr('Retornar'), style: TextStyle(fontWeight: FontWeight.w700)),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(trv(titulo),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 17)),
                        Text(trv(subtitulo),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Color(0xFFFFE08A), fontSize: 12.5, fontWeight: FontWeight.w600)),
                      ]),
                    ),
                  ]),
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(14),
                children: [
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 720),
                      child: Column(children: corpo(setLocal)),
                    ),
                  ),
                ],
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Row(children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(ctx).pop(false),
                      style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
                      child: Text(tr('Cancelar'), style: TextStyle(fontWeight: FontWeight.w800)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: FilledButton.icon(
                      onPressed: podeConfirmar() ? () => Navigator.of(ctx).pop(true) : null,
                      style: FilledButton.styleFrom(backgroundColor: cor, padding: const EdgeInsets.symmetric(vertical: 14)),
                      icon: Icon(iconeConfirmar),
                      label: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(trv(rotuloConfirmar), style: const TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ),
                  ),
                ]),
              ),
            ),
          ]),
        );
      },
    ),
  ));
  return r == true;
}
