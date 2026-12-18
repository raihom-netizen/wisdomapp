import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../theme/theme_context.dart';

import '../models/user_profile.dart';
import '../services/delegate_access_service.dart';
import '../services/user_display_name_service.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// Tela cheia «Como quer ser chamado?» — nome/sobrenome exibidos no painel
/// (emoji permitido) + «Minha senha» (criar/alterar sem a senha antiga).
///
/// O nome mantém o nome antigo da função para não mexer nos chamadores.
Future<bool?> showUserDisplayNameEditSheet(
  BuildContext context, {
  required UserProfile profile,
}) {
  return Navigator.of(context).push<bool>(
    MaterialPageRoute(
      builder: (_) => _UserDisplayNameEditPage(profile: profile),
    ),
  );
}

class _UserDisplayNameEditPage extends StatefulWidget {
  const _UserDisplayNameEditPage({required this.profile});

  final UserProfile profile;

  @override
  State<_UserDisplayNameEditPage> createState() =>
      _UserDisplayNameEditPageState();
}

class _UserDisplayNameEditPageState extends State<_UserDisplayNameEditPage> {
  static const _azul = Color(0xFF2563EB);

  late final TextEditingController _firstCtrl;
  late final TextEditingController _lastCtrl;
  final _senhaCtrl = TextEditingController();
  final _confirmaCtrl = TextEditingController();
  late final TextEditingController _emailCtrl;
  bool _saving = false;
  bool _savingSenha = false;
  bool _mostrarSenha = false;
  bool _mostrarConfirma = false;
  late bool _temSenha;

  /// Sub-login: o nome é do titular (não edita aqui); a senha é da conta logada.
  bool get _ehSubLogin => DelegateAccessService.isActingAsDelegate;

  @override
  void initState() {
    super.initState();
    final parts = widget.profile.displayNamePartsForEdit;
    _firstCtrl = TextEditingController(text: parts.$1);
    _lastCtrl = TextEditingController(text: parts.$2);
    _firstCtrl.addListener(_onFieldsChanged);
    _lastCtrl.addListener(_onFieldsChanged);
    _senhaCtrl.addListener(_onFieldsChanged);
    _confirmaCtrl.addListener(_onFieldsChanged);
    _temSenha = _contaTemSenha();
    _emailCtrl = TextEditingController(
      text: _emailLogado.isEmpty ? 'Conta sem e-mail' : _emailLogado,
    );
  }

  @override
  void dispose() {
    _firstCtrl.removeListener(_onFieldsChanged);
    _lastCtrl.removeListener(_onFieldsChanged);
    _senhaCtrl.removeListener(_onFieldsChanged);
    _confirmaCtrl.removeListener(_onFieldsChanged);
    _firstCtrl.dispose();
    _lastCtrl.dispose();
    _senhaCtrl.dispose();
    _confirmaCtrl.dispose();
    _emailCtrl.dispose();
    super.dispose();
  }

  void _onFieldsChanged() {
    if (mounted) setState(() {});
  }

  static bool _contaTemSenha() {
    final u = FirebaseAuth.instance.currentUser;
    if (u == null) return false;
    return u.providerData.any((p) => p.providerId == 'password');
  }

  String get _emailLogado =>
      (FirebaseAuth.instance.currentUser?.email ?? '').trim();

  String get _previewName {
    final full = UserProfile.composeDisplayNameParts(
      _firstCtrl.text,
      _lastCtrl.text,
    );
    return full.isEmpty ? 'Seu nome aqui' : full;
  }

  String get _previewInitial {
    final name = _previewName;
    if (name == 'Seu nome aqui') return '?';
    final first = name.characters.first;
    if (RegExp(r'[A-Za-zÀ-ÖØ-öø-ÿ]', unicode: true).hasMatch(first)) {
      return first.toUpperCase();
    }
    return first;
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await UserDisplayNameService.instance.saveDisplayNameParts(
        uid: widget.profile.uid,
        firstName: _firstCtrl.text,
        lastName: _lastCtrl.text,
        currentProfile: widget.profile,
      );
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context, true);
      messenger.showSnackBar(
        SnackBar(content: Text(tr('Nome atualizado no painel e no menu.'))),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            trv(e is ArgumentError
                ? e.message?.toString() ?? tr('Preencha nome ou sobrenome.')
                : tr('Não foi possível salvar. Tente novamente.')),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  // ── Senha ────────────────────────────────────────────────────────────────

  /// 0 = vazia, 1 fraca, 2 média, 3 forte.
  static int _forca(String s) {
    if (s.isEmpty) return 0;
    var pts = 0;
    if (s.length >= 6) pts++;
    if (s.length >= 10) pts++;
    if (RegExp(r'[a-z]').hasMatch(s) && RegExp(r'[A-Z]').hasMatch(s)) pts++;
    if (RegExp(r'\d').hasMatch(s)) pts++;
    if (RegExp(r'[^A-Za-z0-9]').hasMatch(s)) pts++;
    if (s.length < 6 || pts <= 2) return 1;
    if (pts <= 3) return 2;
    return 3;
  }

  String? get _erroSenha {
    final s = _senhaCtrl.text;
    final c = _confirmaCtrl.text;
    if (s.isEmpty) return 'Digite a nova senha.';
    if (s.length < 6) return 'A senha precisa ter pelo menos 6 caracteres.';
    if (s.length > 128) return 'A senha pode ter no máximo 128 caracteres.';
    if (c != s) return 'As duas senhas não são iguais.';
    return null;
  }

  Future<void> _salvarSenha() async {
    if (_savingSenha) return;
    FocusScope.of(context).unfocus();
    final problema = _erroSenha;
    if (problema != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(trv(problema))));
      return;
    }
    final senha = _senhaCtrl.text;
    setState(() => _savingSenha = true);
    try {
      final r = await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('ctDefinirMinhaSenha')
          .call(<String, dynamic>{'senha': senha});
      final data = r.data is Map ? Map<String, dynamic>.from(r.data as Map) : {};
      final email = (data['email'] ?? _emailLogado).toString();

      // Trocar a senha invalida os refresh tokens no Firebase: entra de novo
      // na hora com a senha nova para este aparelho não cair.
      final u = FirebaseAuth.instance.currentUser;
      if (u != null && email.isNotEmpty) {
        try {
          await u.reauthenticateWithCredential(
            EmailAuthProvider.credential(email: email, password: senha),
          );
          if (!kIsWeb) await u.reload();
        } catch (_) {
          // Sem efeito na senha salva; no pior caso pede login mais tarde.
        }
      }
      if (!mounted) return;
      _senhaCtrl.clear();
      _confirmaCtrl.clear();
      setState(() => _temSenha = true);
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: const Icon(Icons.verified_rounded,
              color: Color(0xFF16A34A), size: 40),
          title: Text(tr('Senha salva')),
          content: Text(
              tr('Pronto! Agora você também entra com {0} e essa senha.', [email])),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    } on FirebaseFunctionsException catch (e) {
      if (!mounted) return;
      final msg = (e.message ?? '').trim();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(trv(msg.isNotEmpty && e.code != 'internal'
              ? msg
              : 'Não foi possível salvar a senha. Tente novamente.')),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr('Não foi possível salvar a senha. Tente novamente.')),
        ),
      );
    } finally {
      if (mounted) setState(() => _savingSenha = false);
    }
  }

  // ── UI ───────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.appScaffold,
      appBar: AppBar(
        leading: IconButton(
          tooltip: tr('Voltar'),
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => Navigator.maybePop(context),
        ),
        title: Text(
          tr('Meu perfil'),
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        foregroundColor: Colors.white,
        elevation: 0,
        flexibleSpace: const DecoratedBox(
          decoration: BoxDecoration(gradient: BrandPalette.splashGradientDiagonal),
        ),
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
              children: [
                _hero(),
                const SizedBox(height: 18),
                if (!_ehSubLogin) ...[
                  _secaoNome(),
                  const SizedBox(height: 18),
                ],
                _secaoSenha(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _hero() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: BrandPalette.splashGradientDiagonal,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: context.appDeepTitle.withValues(alpha: 0.25),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [BrandPalette.goldBright, BrandPalette.goldMuted],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.5),
                  ),
                ),
                alignment: Alignment.center,
                child: Text(
                  trv(_previewInitial),
                  style: const TextStyle(
                    color: BrandPalette.navyDeep,
                    fontWeight: FontWeight.w900,
                    fontSize: 26,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('Prévia no painel'),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: Colors.white.withValues(alpha: 0.82),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      tr('Olá, {0}', [_previewName]),
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                        height: 1.2,
                      ),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (_emailLogado.isNotEmpty) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Icon(Icons.alternate_email_rounded,
                      size: 16, color: Colors.white.withValues(alpha: 0.9)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      trv(_emailLogado),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _cartao({
    required IconData icone,
    required Color cor,
    required String titulo,
    required String subtitulo,
    required List<Widget> filhos,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.appSurface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: context.appBorderSubtle),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: cor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icone, color: cor, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      trv(titulo),
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                        color: context.appTextPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      trv(subtitulo),
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.35,
                        color: context.appTextSecondary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          ...filhos,
        ],
      ),
    );
  }

  Widget _secaoNome() {
    return _cartao(
      icone: Icons.badge_rounded,
      cor: _azul,
      titulo: tr('Como quer ser chamado?'),
      subtitulo:
          tr('Nome e sobrenome aparecem no painel inicial e no menu. Emoji permitido. Sincroniza em todos os aparelhos.'),
      filhos: [
        _campo(
          controller: _firstCtrl,
          label: tr('Nome'),
          hint: 'Ex.: Flávio ou 🚓 Flávio',
          icone: Icons.person_rounded,
          maxLength: UserDisplayNameService.maxPartLength,
          capitalizar: true,
        ),
        const SizedBox(height: 12),
        _campo(
          controller: _lastCtrl,
          label: tr('Sobrenome'),
          hint: 'Ex.: Henrique',
          icone: Icons.person_outline_rounded,
          maxLength: UserDisplayNameService.maxPartLength,
          capitalizar: true,
        ),
        const SizedBox(height: 18),
        _botao(
          ocupado: _saving,
          onPressed: _savingSenha ? null : _save,
          icone: Icons.check_rounded,
          texto: 'Salvar nome',
          textoOcupado: 'Salvando…',
          cores: const [Color(0xFF2563EB), Color(0xFF7C3AED)],
        ),
      ],
    );
  }

  Widget _secaoSenha() {
    final titulo = _temSenha ? 'Alterar minha senha' : 'Criar minha senha';
    final sub = _temSenha
        ? 'Esqueceu a senha? Defina uma nova aqui, sem precisar da antiga.'
        : 'Você entrou com Google/Apple. Crie uma senha para também entrar com seu e-mail.';
    final forca = _forca(_senhaCtrl.text);
    const coresForca = [
      Colors.transparent,
      Color(0xFFDC2626),
      Color(0xFFF59E0B),
      Color(0xFF16A34A),
    ];
    const rotulosForca = ['', 'Fraca', 'Média', 'Forte'];
    final confirmaDiferente = _confirmaCtrl.text.isNotEmpty &&
        _confirmaCtrl.text != _senhaCtrl.text;

    return _cartao(
      icone: Icons.lock_rounded,
      cor: const Color(0xFF16A34A),
      titulo: tr('Minha senha'),
      subtitulo: trv(sub),
      filhos: [
        if (_ehSubLogin) ...[
          _aviso('Esta senha é do seu acesso (sub-login), não a do titular.'),
          const SizedBox(height: 12),
        ],
        TextField(
          controller: _emailCtrl,
          readOnly: true,
          enableInteractiveSelection: true,
          decoration: _decoracao(
            label: tr('E-mail da conta'),
            icone: Icons.email_rounded,
          ).copyWith(
            suffixIcon: Tooltip(
              message: tr('Somente leitura'),
              child: Icon(Icons.lock_outline_rounded, size: 18),
            ),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _senhaCtrl,
          obscureText: !_mostrarSenha,
          enableSuggestions: false,
          autocorrect: false,
          maxLength: 128,
          autofillHints: const [AutofillHints.newPassword],
          decoration: _decoracao(
            label: tr('Nova senha'),
            hint: 'Mínimo 6 caracteres',
            icone: Icons.key_rounded,
          ).copyWith(
            counterText: '',
            suffixIcon: IconButton(
              tooltip: trv(_mostrarSenha ? tr('Ocultar senha') : tr('Mostrar senha')),
              icon: Icon(_mostrarSenha
                  ? Icons.visibility_off_rounded
                  : Icons.visibility_rounded),
              onPressed: () => setState(() => _mostrarSenha = !_mostrarSenha),
            ),
          ),
        ),
        if (forca > 0) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              for (var i = 1; i <= 3; i++) ...[
                Expanded(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    height: 6,
                    decoration: BoxDecoration(
                      color: i <= forca
                          ? coresForca[forca]
                          : context.appBorderSubtle,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                if (i < 3) const SizedBox(width: 6),
              ],
              const SizedBox(width: 10),
              Text(
                trv(rotulosForca[forca]),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: coresForca[forca],
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        TextField(
          controller: _confirmaCtrl,
          obscureText: !_mostrarConfirma,
          enableSuggestions: false,
          autocorrect: false,
          maxLength: 128,
          onSubmitted: (_) => _salvarSenha(),
          decoration: _decoracao(
            label: tr('Confirmar nova senha'),
            icone: Icons.key_rounded,
          ).copyWith(
            counterText: '',
            errorText: confirmaDiferente ? 'As senhas não são iguais' : null,
            suffixIcon: IconButton(
              tooltip: trv(_mostrarConfirma ? tr('Ocultar senha') : tr('Mostrar senha')),
              icon: Icon(_mostrarConfirma
                  ? Icons.visibility_off_rounded
                  : Icons.visibility_rounded),
              onPressed: () =>
                  setState(() => _mostrarConfirma = !_mostrarConfirma),
            ),
          ),
        ),
        const SizedBox(height: 18),
        _botao(
          ocupado: _savingSenha,
          onPressed: (_saving || _emailLogado.isEmpty) ? null : _salvarSenha,
          icone: Icons.lock_reset_rounded,
          texto: trv(titulo),
          textoOcupado: 'Salvando senha…',
          cores: const [Color(0xFF16A34A), Color(0xFF0D9488)],
        ),
      ],
    );
  }

  Widget _aviso(String texto) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFF59E0B).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline_rounded,
              size: 18, color: Color(0xFFB45309)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              trv(texto),
              style: TextStyle(
                fontSize: 12.5,
                color: context.appTextPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  InputDecoration _decoracao({
    required String label,
    String? hint,
    required IconData icone,
  }) {
    return InputDecoration(
      labelText: trv(label),
      hintText: trvN(hint),
      prefixIcon: Icon(icone),
      filled: true,
      fillColor: context.appInputFill,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: context.appBorderSubtle),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: context.appBorderSubtle),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: _azul, width: 2),
      ),
    );
  }

  Widget _campo({
    required TextEditingController controller,
    required String label,
    required String hint,
    required IconData icone,
    required int maxLength,
    bool capitalizar = false,
  }) {
    return TextField(
      controller: controller,
      textCapitalization:
          capitalizar ? TextCapitalization.words : TextCapitalization.none,
      maxLength: maxLength,
      decoration: _decoracao(label: trv(label), hint: trv(hint), icone: icone)
          .copyWith(counterText: ''),
    );
  }

  Widget _botao({
    required bool ocupado,
    required VoidCallback? onPressed,
    required IconData icone,
    required String texto,
    required String textoOcupado,
    required List<Color> cores,
  }) {
    final ativo = onPressed != null && !ocupado;
    return Opacity(
      opacity: ativo || ocupado ? 1 : 0.55,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: cores),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: ativo ? onPressed : null,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 52),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (ocupado)
                      const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    else
                      Icon(icone, color: Colors.white),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        trv(ocupado ? textoOcupado : texto),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Cores da marca usadas nesta tela (as mesmas do Controle Total).
abstract final class BrandPalette {
  static const Color navyDeep = Color(0xFF051937);
  static const Color navyBlack = Color(0xFF020810);
  static const Color goldBright = Color(0xFFE8C547);
  static const Color goldMuted = Color(0xFFB8960C);
  static const LinearGradient splashGradientDiagonal = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [navyDeep, Color(0xFF0A1628), navyBlack],
  );
}
