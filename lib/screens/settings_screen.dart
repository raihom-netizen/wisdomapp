import 'dart:async';

import '../services/account_deletion_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:controle_total_premium/l10n/seletor_idioma_page.dart';
import '../assessor/raio_memoria_page.dart';
import '../widgets/fast_text_field.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:firebase_auth/firebase_auth.dart';
import '../models/user_profile.dart';
import '../widgets/user_display_name_edit_sheet.dart';
import '../utils/premium_upgrade.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../utils/firestore_user_doc_id.dart';
import '../utils/firestore_offline_ext.dart';
import '../constants/app_verse.dart';
import '../theme/app_colors.dart';
import '../theme/theme_context.dart';
import 'system_info_screen.dart';
import 'local_notification_settings_screen.dart';
import '../services/biometric_auth_service.dart';
import '../services/produtividade_config_service.dart';
import '../constants/app_business_rules.dart';
import '../services/weekly_summary_in_app_coordinator.dart';
import '../models/weekly_summary_ui_data.dart';
import '../widgets/weekly_summary_premium_body.dart';
import '../utils/app_update_launcher.dart';
import '../constants/app_version.dart';
import '../widgets/home_start_module_picker.dart';
import '../services/account_switch_flow.dart';
import '../utils/keyboard_form_scaffold.dart';
import '../utils/home_shell_layout.dart';
import '../services/delegate_access_service.dart';
import '../services/ios_payments_gate.dart';
import '../widgets/renovacao_ios_info.dart';
import '../services/user_settings_docs_cache.dart';
import '../widgets/app_theme_mode_card.dart';
import '../widgets/call_block_settings_card.dart';
import '../widgets/modern_module_ui.dart';
import '../widgets/conta_acao_tile.dart';
import '../widgets/backup_dados_section.dart';
import '../widgets/footer_modules_settings_card.dart';
import '../services/call_block_service.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

class _BiometricSwitchTile extends StatefulWidget {
  const _BiometricSwitchTile();

  @override
  State<_BiometricSwitchTile> createState() => _BiometricSwitchTileState();
}

class _BiometricSwitchTileState extends State<_BiometricSwitchTile> {
  bool _enabled = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    BiometricPreferences.isEnabled().then((v) {
      if (mounted) setState(() => _enabled = v);
    });
  }

  Future<void> _onToggle(bool wantEnable) async {
    if (_busy) return;
    if (wantEnable) {
      setState(() => _busy = true);
      final ok = await authenticateWithBiometric();
      if (!mounted) return;
      setState(() => _busy = false);
      if (!ok) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr('Não foi possível confirmar digital ou rosto. Tente de novo.')),
          ),
        );
        return;
      }
    }
    await BiometricPreferences.setEnabled(wantEnable);
    await BiometricPreferences.setAsked();
    BiometricStartupCache.invalidate();
    if (mounted) {
      setState(() => _enabled = wantEnable);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            trv(wantEnable
                ? tr('Digital/facial ativado. Ao voltar do app, pede confirmação.')
                : tr('Digital/facial desativado. Entrada direta com sessão salva.')),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return _SettingsCardTile(
      icon: Icons.fingerprint_rounded,
      iconColor: const Color(0xFF0EA5E9),
      title: tr('Acesso por digital ou facial'),
      subtitle: trv(_enabled
          ? tr('Ativado. Sessão mantida no aparelho; após {0} min em segundo plano, pede digital de novo.', [AppBusinessRules.inactivityTimeoutMinutes])
          : tr('Desativado — abre direto com a sessão guardada (como Controle Total). Funciona offline.')),
      onTap: _busy ? null : () => _onToggle(!_enabled),
      trailing: Switch.adaptive(
        value: _enabled,
        onChanged: _busy ? null : _onToggle,
      ),
    );
  }
}

class _PontuacaoParaFolgaCard extends StatefulWidget {
  final String uid;
  final bool canEdit;

  const _PontuacaoParaFolgaCard({required this.uid, this.canEdit = true});

  @override
  State<_PontuacaoParaFolgaCard> createState() =>
      _PontuacaoParaFolgaCardState();
}

class _PontuacaoParaFolgaCardState extends State<_PontuacaoParaFolgaCard> {
  late TextEditingController _ctrl;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: '30');
    ProdutividadeConfigService()
        .getPontuacaoParaFolga(widget.uid)
        .timeout(const Duration(seconds: 12))
        .then((v) {
      if (mounted) {
        _ctrl.text = v.toString();
        setState(() => _loaded = true);
      }
    }).catchError((Object _) {
      // Falhou/demorou: libera o «Salvar» com o padrão (30) em vez de deixar
      // o botão desligado para sempre.
      if (mounted) setState(() => _loaded = true);
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.emoji_events_rounded,
                    color: AppColors.accent, size: 26),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    tr('Pontuação para folga'),
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              tr('Número de referência da sua unidade (ex.: 30). Ao atingir essa pontuação em aberto, você pode marcar sua folga.'),
              style: TextStyle(
                  fontSize: 12, color: context.appTextMuted, height: 1.3),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                SizedBox(
                  width: 100,
                  child: FastTextField(
                    controller: _ctrl,
                    readOnly: !widget.canEdit,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: tr('Pontos'),
                      border: OutlineInputBorder(),
                      contentPadding:
                          EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                FilledButton(
                  onPressed: _loaded && widget.canEdit
                      ? () async {
                          final n = int.tryParse(_ctrl.text.trim());
                          if (n == null || n < 1 || n > 999) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                  content:
                                      Text(tr('Informe um número entre 1 e 999.'))),
                            );
                            return;
                          }
                          await ProdutividadeConfigService()
                              .setPontuacaoParaFolga(widget.uid, n);
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                  content:
                                      Text(tr('Pontuação para folga atualizada.'))),
                            );
                          }
                        }
                      : null,
                  child: Text(tr('Salvar')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Aviso fixo: sub-login revogado; licença própria + link para planos.
class _DelegateRevokedNoticeCard extends StatelessWidget {
  const _DelegateRevokedNoticeCard();

  @override
  Widget build(BuildContext context) {
    final titular = (DelegateAccessService.revokedPrincipalEmail ?? '').trim();
    // Segue o tema: no claro era um card escuro no meio da tela clara.
    final escuro = context.isDarkMode;
    final texto = escuro ? Colors.white : const Color(0xFF1F2937);
    final destaque = escuro ? Colors.amber.shade200 : Colors.orange.shade900;
    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      elevation: 0,
      color: escuro ? const Color(0xFF1E293B) : const Color(0xFFFFF7ED),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
            color: escuro
                ? Colors.white.withValues(alpha: 0.12)
                : Colors.orange.shade200),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline_rounded,
                    color: escuro ? Colors.amber.shade300 : Colors.orange.shade800,
                    size: 24),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    trv(DelegateAccessService.revokedNoticeMessage),
                    style: TextStyle(
                      color: texto,
                      fontSize: 13,
                      height: 1.4,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            if (titular.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                tr('Licença principal: {0}', [titular]),
                style: TextStyle(
                  color: texto.withValues(alpha: 0.75),
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
            const SizedBox(height: 12),
            // Apple 3.1.1: no iPhone, aviso neutro (sem botão de planos).
            if (IosPaymentsGate.shouldHidePayments)
              const RenovacaoIosAviso()
            else ...[
            Text(
              tr('A partir de agora você usa sua licença própria. Para renovar ou adquirir um plano:'),
              style: TextStyle(
                color: texto.withValues(alpha: 0.88),
                fontSize: 12.5,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => IosPaymentsGate.pushEscolhaPlano(context),
                icon: const Icon(Icons.shopping_bag_rounded, size: 20),
                label: Text(
                  tr('Clique aqui — ver planos e renovar'),
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                style: TextButton.styleFrom(
                  foregroundColor: destaque,
                  backgroundColor: escuro
                      ? Colors.white.withValues(alpha: 0.08)
                      : Colors.orange.withValues(alpha: 0.10),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Titular: cadastra um e-mail autorizado (sub-login) para compartilhar os dados da licença.
class _DelegateSharingCard extends StatefulWidget {
  final String principalUid;
  final String principalEmail;
  final String? initialAuthorizedEmail;

  const _DelegateSharingCard({
    required this.principalUid,
    required this.principalEmail,
    this.initialAuthorizedEmail,
  });

  @override
  State<_DelegateSharingCard> createState() => _DelegateSharingCardState();
}

class _DelegateSharingCardState extends State<_DelegateSharingCard> {
  /// Pessoas autorizadas (até [DelegateAccessService.maxAuthorizedEmails]),
  /// com a situação de cada uma (convite pendente / ativo).
  List<DelegateInvite> _invites = const [];
  bool _busy = false;
  bool _carregou = false;
  bool _erroCarga = false;

  List<String> get _emails => _invites.map((e) => e.email).toList();

  @override
  void initState() {
    super.initState();
    final inicial = widget.initialAuthorizedEmail?.trim().toLowerCase();
    // O perfil traz só o primeiro e-mail: mostra ele na hora e busca a lista
    // completa (com a situação de cada um) em seguida.
    if (inicial != null && inicial.isNotEmpty) {
      _invites = [
        DelegateInvite(
            email: inicial, status: DelegateInviteStatus.pendente),
      ];
    }
    _recarregar();
  }

  @override
  void didUpdateWidget(covariant _DelegateSharingCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialAuthorizedEmail != widget.initialAuthorizedEmail ||
        oldWidget.principalUid != widget.principalUid) {
      _recarregar();
    }
  }

  Future<void> _recarregar() async {
    if (_erroCarga && mounted) setState(() => _erroCarga = false);
    try {
      final lista = await DelegateAccessService.loadInvites(
        widget.principalUid,
        rethrowErrors: true,
      );
      if (!mounted) return;
      setState(() {
        _invites = lista;
        _carregou = true;
        _erroCarga = false;
      });
    } catch (_) {
      // Falhou/demorou: mantém o que já está na tela (não apaga a lista) e
      // oferece «Tentar de novo» — antes o botão ficava desligado para sempre.
      if (!mounted) return;
      setState(() => _erroCarga = true);
    }
  }

  void _snack(String msg, {bool erro = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(trv(msg)),
        backgroundColor: erro ? Colors.red.shade700 : null,
      ),
    );
  }

  /// Grava (adicionar, editar ou reativar). Nunca deixa o card preso no
  /// «carregando»: antes uma exceção do Firestore escapava e o `_busy`
  /// ficava ligado para sempre, sem mensagem nenhuma.
  Future<void> _salvar(String email, {String substituindo = ''}) async {
    setState(() => _busy = true);
    String? saveErr;
    try {
      saveErr = await DelegateAccessService.saveAuthorizedEmailInList(
        principalUid: widget.principalUid,
        principalEmail: widget.principalEmail,
        newEmail: email,
        substituindo: substituindo,
      );
    } catch (e) {
      saveErr = 'Não foi possível salvar: $e';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (saveErr == null) await _recarregar();
    if (saveErr != null) {
      _snack(saveErr, erro: true);
    } else if (substituindo.isEmpty) {
      _snack('Pessoa autorizada. Ela entra no app com Google ou Apple usando '
          '$email e já vê os seus dados.');
    } else if (substituindo == email.trim().toLowerCase()) {
      _snack('Acesso reativado.');
    } else {
      _snack('E-mail atualizado.');
    }
  }

  Future<void> _openEmailDialog({String? initial}) async {
    if (widget.principalUid.trim().isEmpty) {
      _snack('Sessão ainda não confirmada. Aguarde um instante e tente de novo.',
          erro: true);
      return;
    }
    final ctrl = TextEditingController(text: initial ?? '');
    final err = await showDialog<String?>(
      context: context,
      useRootNavigator: true,
      builder: (ctx) {
        String? localErr;
        return StatefulBuilder(
          builder: (context, setLocal) => AlertDialog(
            title: Text(trv(initial == null
                ? tr('Adicionar e-mail autorizado')
                : tr('Editar e-mail autorizado'))),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('Não cria licença nova. O autorizado entra com Google ou Apple usando o e-mail cadastrado.'),
                  style: TextStyle(fontSize: 12.5, height: 1.35),
                ),
                const SizedBox(height: 14),
                FastTextField(
                  controller: ctrl,
                  keyboardType: TextInputType.emailAddress,
                  autocorrect: false,
                  decoration: InputDecoration(
                    labelText: tr('E-mail autorizado'),
                    hintText: 'pessoa@exemplo.com',
                    errorText: trvN(localErr),
                    border: const OutlineInputBorder(),
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(tr('Cancelar')),
              ),
              FilledButton(
                onPressed: () {
                  final e = ctrl.text.trim();
                  if (!DelegateAccessService.isValidEmail(e)) {
                    setLocal(() => localErr = 'Informe um e-mail válido.');
                    return;
                  }
                  Navigator.pop(ctx, e);
                },
                child: Text(tr('Salvar')),
              ),
            ],
          ),
        );
      },
    );
    ctrl.dispose();
    if (err == null || !mounted) return;
    await _salvar(err, substituindo: initial ?? '');
  }

  Future<void> _confirmRemove(String email) async {
    final ok = await showDialog<bool>(
      context: context,
      useRootNavigator: true,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Remover pessoa autorizada?')),
        content: Text(
          tr('{0} deixará de acessar os dados desta licença na hora. '
          'Se estiver com o app aberto, volta para a própria conta.', [email]),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('Cancelar')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('Remover')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    String? erro;
    try {
      erro = await DelegateAccessService.removeAuthorizedEmailFromList(
        principalUid: widget.principalUid,
        email: email,
      );
    } catch (e) {
      erro = 'Não foi possível remover: $e';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (erro == null) await _recarregar();
    _snack(erro ?? 'Pessoa removida do compartilhamento.', erro: erro != null);
  }

  static String _dataCurta(DateTime d) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)}/${d.year}';
  }

  Widget _statusChip(DelegateInvite inv) {
    late final Color cor;
    late final String texto;
    late final IconData icone;
    switch (inv.status) {
      case DelegateInviteStatus.ativo:
        cor = Colors.green.shade700;
        texto = 'Ativo';
        icone = Icons.check_circle_rounded;
      case DelegateInviteStatus.pendente:
        cor = Colors.orange.shade800;
        texto = 'Convite pendente';
        icone = Icons.schedule_rounded;
      case DelegateInviteStatus.semAcesso:
        cor = Colors.red.shade700;
        texto = 'Sem acesso — reativar';
        icone = Icons.error_outline_rounded;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: cor.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: cor.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icone, size: 13, color: cor),
          const SizedBox(width: 4),
          Text(
            trv(texto),
            style: TextStyle(
                fontSize: 11, fontWeight: FontWeight.w800, color: cor),
          ),
        ],
      ),
    );
  }

  Widget _linhaPessoa(DelegateInvite inv) {
    final detalhe = switch (inv.status) {
      DelegateInviteStatus.ativo => inv.lastSeenAt != null
          ? 'Último acesso em ${_dataCurta(inv.lastSeenAt!)}'
          : (inv.acceptedAt != null
              ? 'Entrou em ${_dataCurta(inv.acceptedAt!)}'
              : 'Já entrou com este e-mail'),
      DelegateInviteStatus.pendente =>
        'Aguardando entrar no app com Google ou Apple usando este e-mail',
      DelegateInviteStatus.semAcesso =>
        'O acesso não foi gravado por completo. Toque em reativar.',
    };
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.2)),
      ),
      child: Row(
        children: [
          Icon(Icons.person_outline_rounded,
              color: AppColors.primary, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  trv(inv.email),
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w800),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 4),
                _statusChip(inv),
                const SizedBox(height: 3),
                Text(
                  trv(detalhe),
                  style: TextStyle(
                    fontSize: 11,
                    color: context.appTextMuted,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          if (inv.status == DelegateInviteStatus.semAcesso)
            IconButton(
              tooltip: tr('Reativar acesso'),
              onPressed: _busy
                  ? null
                  : () => _salvar(inv.email, substituindo: inv.email),
              icon: Icon(Icons.refresh_rounded,
                  size: 20, color: Colors.red.shade700),
            ),
          IconButton(
            tooltip: tr('Editar e-mail'),
            onPressed:
                _busy ? null : () => _openEmailDialog(initial: inv.email),
            icon: Icon(Icons.edit_rounded, size: 20, color: AppColors.primary),
          ),
          IconButton(
            tooltip: tr('Remover'),
            onPressed: _busy ? null : () => _confirmRemove(inv.email),
            icon: Icon(Icons.delete_outline_rounded,
                size: 20, color: Colors.red.shade700),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasEmail = _invites.isNotEmpty;
    final max = DelegateAccessService.maxAuthorizedEmails;
    final restam = max - _invites.length;
    final ativos =
        _invites.where((i) => i.status == DelegateInviteStatus.ativo).length;

    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: AppColors.primary.withValues(alpha: 0.18)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                ModernModuleUI.iconBadge(
                  icon: Icons.group_add_rounded,
                  gradient: const [Color(0xFF7C3AED), Color(0xFFEC4899)],
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    tr('Compartilhamento de dados'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: context.appTextPrimary,
                    ),
                  ),
                ),
                // Contador: quantos dos quatro lugares estão em uso.
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    trv('${_invites.length}/$max'),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: AppColors.primary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: context.isDarkMode
                    ? context.appAccentSurface(Colors.orange)
                    : Colors.orange.shade50,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                    color: context.isDarkMode
                        ? Colors.orange.withValues(alpha: 0.4)
                        : Colors.orange.shade200),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.warning_amber_rounded,
                      color: Colors.orange.shade800, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      tr('Cada pessoa autorizada terá permissão total: ver, lançar, editar e '
                      'excluir financeiro, agenda, objetivos e documentos da licença principal. '
                      'Não cria outra licença — fica vinculada a quem cadastrou. '
                      'Você pode autorizar até {0} pessoas, cada uma pelo próprio e-mail.', [max]),
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.35,
                        color: context.isDarkMode
                            ? Colors.orange.shade200
                            : Colors.orange.shade900,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (hasEmail) ...[
              Container(
                padding: const EdgeInsets.all(10),
                margin: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(
                  color: context.isDarkMode
                      ? context.appAccentSurface(Colors.orange)
                      : const Color(0xFFFFF3E0),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFFFB74D)),
                ),
                child: Text(
                  trv(_invites.length == 1
                      ? 'Autonomia ativa: ${_emails.first} pode alterar e remover '
                          'lançamentos e compromissos como se fosse o titular.'
                      : 'Autonomia ativa para ${_invites.length} pessoas '
                          '($ativos já ${ativos == 1 ? 'entrou' : 'entraram'}): todas '
                          'podem alterar e remover lançamentos e compromissos como se '
                          'fossem o titular.'),
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.35,
                    fontWeight: FontWeight.w600,
                    color: context.isDarkMode
                        ? Colors.orange.shade200
                        : Colors.orange.shade900,
                  ),
                ),
              ),
              for (final inv in _invites) _linhaPessoa(inv),
              const SizedBox(height: 2),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed:
                      (_busy || restam <= 0) ? null : () => _openEmailDialog(),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: Text(trv(restam > 0
                      ? 'Adicionar outra pessoa ($restam restante${restam > 1 ? 's' : ''})'
                      : 'Limite de $max pessoas atingido')),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(double.infinity, 46),
                  ),
                ),
              ),
            ] else
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed:
                      (_busy || !_carregou) ? null : () => _openEmailDialog(),
                  icon: const Icon(Icons.add_rounded),
                  label: Text(tr('Adicionar e-mail')),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(double.infinity, 48),
                  ),
                ),
              ),
            if (_erroCarga)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Row(
                  children: [
                    Icon(Icons.cloud_off_rounded,
                        size: 18, color: Colors.orange.shade800),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        tr('Não foi possível carregar a lista de autorizados.'),
                        style: TextStyle(
                            fontSize: 12, color: context.appTextSecondary),
                      ),
                    ),
                    TextButton(
                      onPressed: _busy ? null : _recarregar,
                      child: Text(tr('Tentar de novo')),
                    ),
                  ],
                ),
              ),
            if (_busy)
              const Padding(
                padding: EdgeInsets.only(top: 10),
                child: LinearProgressIndicator(),
              ),
          ],
        ),
      ),
    );
  }
}

class SettingsScreen extends StatelessWidget {
  final String uid;
  final String? userEmail;
  final String? userName;

  /// Perfil do usuário (quando dentro do shell). Usado para bloquear alterações quando licença vencida.
  final UserProfile? profile;

  /// Quando true, exibe AppBar com título e botão voltar (ex.: aberta por push).
  /// Quando false, usada como módulo dentro do shell (sem AppBar).
  final bool showAppBar;
  final void Function(int index)? onNavigateTo;

  /// Quando dentro do [HomeShell]: scroll volta ao topo ao mudar de módulo.
  final ScrollController? shellScrollController;

  const SettingsScreen({
    super.key,
    required this.uid,
    this.userEmail,
    this.userName,
    this.profile,
    this.showAppBar = true,
    this.onNavigateTo,
    this.shellScrollController,
  });

  bool get _blocked => profile != null && !profile!.hasActiveLicense;


  /// Encerra a sessão e abre o login para escolher outro e-mail/conta.
  Future<void> _confirmarTrocarUsuario(BuildContext context) async {
    await AccountSwitchFlow.confirmAndOpenLogin(context);
  }

  String get _docUid => firestoreUserDocIdForAppShell(uid);

  DocumentReference<Map<String, dynamic>> get _planningRef =>
      FirebaseFirestore.instance
          .collection('users')
          .doc(_docUid)
          .collection('settings')
          .doc('planning');

  @override
  Widget build(BuildContext context) {
    final isNarrow = MediaQuery.sizeOf(context).width < 720;
    final embeddedInShell = shellScrollController != null;
    return Scaffold(
      backgroundColor: ModernModuleUI.scaffoldBgOf(context),
      resizeToAvoidBottomInset: scaffoldKeyboardResizeToAvoidBottomInset(
        embeddedInHomeShell: embeddedInShell,
      ),
      appBar: showAppBar
          ? ModernModuleUI.appBar(
              context: context,
              title: tr('Configurações'),
            )
          : null,
      // Topo: o shell já respeita status bar (barra gradiente + SafeArea). Evita
      // segundo recuo que deixava Configurações “desalinhada” no painel.
      body: SafeArea(
        top: false,
        bottom: homeShellSafeAreaBottom(embeddedInHomeShell: embeddedInShell),
        child: ListView(
          controller: shellScrollController,
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            16,
            showAppBar ? (isNarrow ? 6 : 4) : 0,
            16,
            homeShellScrollBottomPadding(
              context,
              embeddedInHomeShell: embeddedInShell,
              tail: 12,
            ),
          ),
          children: [
            // 1.º cartão de TODOS os perfis: idioma do app (dono, 17/12/2026).
            const CartaoIdiomaConfiguracoes(),
            const SizedBox(height: 14),
            // Card de identidade do usuário: nome, e-mail usado e vencimento da
            // licença. Fica sempre no topo (com ou sem AppBar) — a pedido do
            // usuário, ele precisa saber qual e-mail está usando para entrar.
            _userIdentityCard(context),
            const SizedBox(height: 14),
            // Raio inteligente (18/12/2026): o que o Raio lembra e aprendeu
            // da rotina — só a própria pessoa vê; ver, apagar e pausar.
            _SettingsCardTile(
              icon: Icons.psychology_rounded,
              iconColor: const Color(0xFF7C3AED),
              title: tr('🧠 Memória do Raio'),
              subtitle: tr('O que o Raio lembra de você e aprendeu da sua rotina — ver, apagar ou pausar.'),
              onTap: () => unawaited(abrirRaioMemoria(context)),
            ),
            const SizedBox(height: 10),
            // 🗑️ Excluir minha conta À VISTA no 1.º bloco (App Store 5.1.1(v) —
            // dono 19/12/2026, lição do MoovaUp).
            const ExcluirMinhaContaCard(),
            const SizedBox(height: 4),
            ListenableBuilder(
              listenable: DelegateAccessService.sessionRevision,
              builder: (context, _) {
                if (!DelegateAccessService.showRevokedBannerInSettings) {
                  return const SizedBox.shrink();
                }
                return const _DelegateRevokedNoticeCard();
              },
            ),
            if (DelegateAccessService.canManageDelegateSharing()) ...[
              _DelegateSharingCard(
                principalUid: FirebaseAuth.instance.currentUser?.uid ?? uid,
                principalEmail: userEmail ?? profile?.email ?? '',
                initialAuthorizedEmail: profile?.authorizedDelegateEmail,
              ),
              const SizedBox(height: 14),
            ],
            // Bloqueio de chamadas de desconhecidos — só no app Android (nem
            // card nem tela na web/iPhone). Mesma posição do Controle Total:
            // logo abaixo de «Compartilhamento de dados».
            if (CallBlockService.platformSupported) ...[
              const CallBlockSettingsCard(),
              const SizedBox(height: 14),
            ],
            if (!showAppBar) ...[
              ModernModuleUI.infoBanner(
                context: context,
                icon: Icons.tune_rounded,
                iconGradient: AppColors.logoGradient,
                text:
                    'Personalize o app: aparência, tela inicial, rodapé, notificações, agenda e backup.',
              ),
              const SizedBox(height: 20),
            ],
            _sectionTitle(context, 'APARÊNCIA E NAVEGAÇÃO',
                accent: const Color(0xFF6366F1)),
            const AppThemeModeCard(),
            const SizedBox(height: 14),
            _PlanningSettingsSection(
              uid: _docUid,
              blocked: _blocked,
              planningRef: _planningRef,
            ),
            const SizedBox(height: 4),
            FooterModulesSettingsCard(
              uid: _docUid,
              blocked: _blocked,
            ),
            const SizedBox(height: 24),
            _sectionTitle(context, 'NOTIFICAÇÕES E SEGURANÇA',
                accent: const Color(0xFFF97316)),
            _tile(
              context,
              icon: Icons.notifications_active_rounded,
              iconColor: const Color(0xFFF97316),
              title: tr('Notificações'),
              subtitle:
                  tr('Financeiro, novos cursos — ativar ou não; 1 dia ou 1 hora antes'),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                    builder: (_) => const LocalNotificationSettingsScreen()),
              ),
            ),
            _tileBiometria(context),
            const SizedBox(height: 24),
            // «Agenda» (Google Agenda / Calendário da Apple) saiu (dono,
            // 07/12/2026): os compromissos ficam só na Agenda do WisdomApp.
            _sectionTitle(context, 'BACKUP E DADOS',
                accent: const Color(0xFF0EA5E9)),
            // Backup e dados padrão Controle Total (29/11/2026): destino
            // (aparelho ou Google Drive), exportar, automático e restaurar.
            _DeferredSettingsSection(
              child: BackupDadosSection(
                uid: _docUid,
                bloqueado: _blocked,
                onBloqueado: (ctx) {
                  if (profile != null) {
                    mostrarAvisoSeLicencaInativa(ctx, profile!);
                  }
                },
              ),
            ),
            const SizedBox(height: 24),
            _DeferredSettingsSection(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _sectionTitle(context, 'SUPORTE E INFORMAÇÕES',
                      accent: const Color(0xFF7C3AED)),
                  if (!kIsWeb && showAndroidStoreUi)
                    _tile(
                      context,
                      icon: Icons.shop_rounded,
                      iconColor: const Color(0xFF16A34A),
                      title: tr('Atualizar aplicativo'),
                      subtitle:
                          tr('Abre a Google Play para instalar a versão mais recente'),
                      onTap: () => launchControleTotalAppUpdate(context),
                    ),
                  if (!kIsWeb && showIosStoreUi)
                    _tile(
                      context,
                      icon: Icons.apple_rounded,
                      iconColor: const Color(0xFF475569),
                      title: tr('Atualizar aplicativo'),
                      subtitle:
                          tr('Abre o TestFlight para instalar a versão mais recente'),
                      onTap: () => launchControleTotalAppUpdate(context),
                    ),
                  _PlanningFinanceTipsTile(
                    uid: _docUid,
                    blocked: _blocked,
                    planningRef: _planningRef,
                  ),
                  _tile(
                    context,
                    icon: Icons.tips_and_updates_rounded,
                    iconColor: const Color(0xFF7C3AED),
                    title: tr('Informações e sugestões'),
                    subtitle:
                        tr('Sobre o app, versão, créditos e envie sua sugestão, elogio ou problema'),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => SystemInfoScreen(
                          uid: _docUid,
                          userEmail: userEmail,
                          userName: userName,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            // «Sair da conta» no fim das Configurações (padrão Controle Total).
            _sairDaContaCard(context),
            const SizedBox(height: 10),
            const ExcluirMinhaContaCard(),
            const SizedBox(height: 22),
            // Logo sem fundo no rodapé das Configurações.
            Center(
              child: Image.asset(
                'assets/images/icon_no_bg.png',
                height: 56,
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
              ),
            ),
            const SizedBox(height: 10),
            // Atalhos do rodapé: Termos, Privacidade e Suporte.
            Wrap(
              key: const ValueKey('config_rodape_atalhos'),
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (rotulo, icone, cor, rota) in const [
                  ('Termos de uso', Icons.description_rounded, Color(0xFF4F46E5), '/termos'),
                  ('Privacidade', Icons.shield_rounded, Color(0xFF0891B2), '/privacidade'),
                  ('Suporte', Icons.support_agent_rounded, Color(0xFF16A34A), '/suporte'),
                ])
                  ActionChip(
                    avatar: Icon(icone, size: 18, color: cor),
                    label: Text(trv(rotulo),
                        style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: context.appTextPrimary)),
                    side: BorderSide(color: cor.withValues(alpha: 0.45)),
                    backgroundColor: cor.withValues(alpha: 0.08),
                    shape: const StadiumBorder(),
                    onPressed: () => Navigator.of(context).pushNamed(rota),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Center(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Text(
                  tr('Versão {0} · {1}', [AppVersion.current, AppVersion.internalLabel]),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 13,
                      color: context.appTextMuted,
                      fontWeight: FontWeight.w500),
                ),
              ),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  /// Card «Sair da conta» no fim das Configurações (padrão Controle Total).
  Widget _sairDaContaCard(BuildContext context) {
    const cores = [Color(0xFFF43F5E), Color(0xFFDC2626)];
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: const ValueKey('config_sair_da_conta'),
        onTap: () => _confirmarTrocarUsuario(context),
        borderRadius: BorderRadius.circular(18),
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: cores.first.withValues(alpha: context.isDarkMode ? 0.18 : 0.07),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: cores.first.withValues(alpha: 0.45)),
          ),
          child: Row(
            children: [
              ModernModuleUI.iconBadge(
                icon: Icons.power_settings_new_rounded,
                gradient: cores,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('Sair da conta'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 15,
                        color: context.isDarkMode
                            ? const Color(0xFFFDA4AF)
                            : const Color(0xFFB91C1C),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      tr('Encerra a sessão neste aparelho e volta à tela de login.'),
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.3,
                        fontWeight: FontWeight.w600,
                        color: context.appTextSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              const Icon(Icons.logout_rounded, color: Color(0xFFDC2626)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _cardPontuacaoParaFolga(BuildContext context) {
    return _PontuacaoParaFolgaCard(uid: _docUid, canEdit: !_blocked);
  }

  Widget _sectionTitle(BuildContext context, String label, {Color? accent}) {
    return ModernModuleUI.sectionTitle(context, label, accent: accent);
  }

  /// Card moderno no topo de Configurações: nome, e-mail usado pelo usuário e
  /// vencimento da licença. O e-mail é o que está logado neste aparelho —
  /// fundamental para o usuário conferir qual conta está em uso (e qual usar
  /// para entrar de novo).
  Widget _userIdentityCard(BuildContext context) {
    final name = (userName ?? profile?.name ?? '').trim();
    final email = (userEmail ?? profile?.email ?? '').trim();
    final sessionEmail =
        FirebaseAuth.instance.currentUser?.email?.trim() ?? '';
    final displayName = name.isEmpty ? 'Usuário' : name;
    final initial = displayName.characters.first.toUpperCase();
    final exp = profile?.licenseExpiresAt;
    final access = profile?.licenseAccessState ?? 'ATIVO';
    final planLabel =
        profile == null ? 'Plano —' : profile!.planDisplayLabelForUi;
    final temSenha = FirebaseAuth.instance.currentUser?.providerData
            .any((p) => p.providerId == 'password') ==
        true;

    String? expText;
    if (exp != null) {
      final dd = exp.day.toString().padLeft(2, '0');
      final mm = exp.month.toString().padLeft(2, '0');
      expText = 'Válido até $dd/$mm/${exp.year}';
    }

    final (
      Color statusBg,
      Color statusFg,
      IconData statusIcon,
      String statusLabel
    ) = switch (access) {
      'BLOQUEADO' => (
          const Color(0xFFFFE9E9),
          const Color(0xFFC62828),
          Icons.lock_outline_rounded,
          'Bloqueado'
        ),
      'CARENCIA' => (
          const Color(0xFFFFF3E0),
          const Color(0xFFE65100),
          Icons.warning_amber_rounded,
          'Em carência'
        ),
      _ => (
          const Color(0xFFE8F5E9),
          const Color(0xFF2E7D32),
          Icons.verified_rounded,
          'Ativa'
        ),
    };

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF1A237E), Color(0xFF2D5BFF), Color(0xFF0D9488)],
        ),
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF1A237E).withValues(alpha: 0.18),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 52,
                height: 52,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.18),
                  shape: BoxShape.circle,
                  border: Border.all(
                      color: Colors.white.withValues(alpha: 0.35), width: 1),
                ),
                child: Text(
                  trv(initial),
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      trv(displayName),
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                        letterSpacing: 0.2,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      trv(DelegateAccessService.isActingAsDelegate
                          ? 'Sub-login · licença de ${(DelegateAccessService.principalEmail ?? '').trim().isNotEmpty ? DelegateAccessService.principalEmail!.trim() : 'titular'}'
                          : 'Conta em uso neste aparelho'),
                      style: TextStyle(
                        fontSize: 11.5,
                        color: Colors.white.withValues(alpha: 0.80),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          // E-mail: linha destacada com ícone, em "card branco translúcido".
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
            ),
            child: Row(
              children: [
                const Icon(Icons.alternate_email_rounded,
                    color: Colors.white, size: 18),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    trv(DelegateAccessService.isActingAsDelegate
                        ? (sessionEmail.isNotEmpty
                            ? 'Sessão: $sessionEmail'
                            : 'E-mail da sessão')
                        : (email.isEmpty ? 'E-mail não disponível' : email)),
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                      letterSpacing: 0.2,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (email.isNotEmpty)
                  Tooltip(
                    message: tr('Copiar e-mail'),
                    child: InkWell(
                      onTap: () async {
                        await Clipboard.setData(ClipboardData(text: email));
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                              content: Text(tr('E-mail copiado.')),
                              duration: Duration(seconds: 2)),
                        );
                      },
                      borderRadius: BorderRadius.circular(20),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(Icons.copy_rounded,
                            color: Colors.white.withValues(alpha: 0.85), size: 18),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          // Plano + vencimento + status, junto ao bloco do e-mail (fonte grande: Wrap).
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.28)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.workspace_premium_rounded,
                        color: Colors.white, size: 15),
                    const SizedBox(width: 6),
                    Text(
                      trv(planLabel),
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
              if (expText != null)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.event_available_rounded,
                          color: Colors.white, size: 15),
                      const SizedBox(width: 6),
                      Text(
                        trv(expText),
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: statusBg,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(statusIcon, color: statusFg, size: 15),
                    const SizedBox(width: 6),
                    Text(
                      trv(statusLabel),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: statusFg,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          // Ações da conta em vidro sobre o degradê (padrão Controle Total).
          ContaAcaoTile(
            icone: Icons.switch_account_rounded,
            titulo: tr('Entrar com outra conta'),
            texto: 'Encerra a sessão neste aparelho e volta à tela de login.',
            onTap: () => _confirmarTrocarUsuario(context),
          ),
          const SizedBox(height: 10),
          ContaAcaoTile(
            destaque: true,
            icone: temSenha ? Icons.lock_reset_rounded : Icons.password_rounded,
            titulo: trv(temSenha ? tr('Meu nome e alterar senha') : tr('Meu nome e criar senha')),
            texto: trv(DelegateAccessService.isActingAsDelegate
                ? 'Defina a senha deste acesso.'
                : 'Defina sua senha e ajuste como quer ser chamado.'),
            onTap: profile == null
                ? null
                : () => showUserDisplayNameEditSheet(context, profile: profile!),
          ),
        ],
      ),
    );
  }

  Widget _tileBiometria(BuildContext context) {
    if (kIsWeb) {
      return _SettingsCardTile(
        icon: Icons.lock_open_rounded,
        iconColor: Color(0xFF0EA5E9),
        title: tr('Sessão neste navegador'),
        subtitle: tr('Permanece logada até «Sair da conta». Com internet off, '
            'continua a usar dados guardados no aparelho.'),
      );
    }
    return const _BiometricSwitchTile();
  }

  Widget _tile(
    BuildContext context, {
    required IconData icon,
    required Color iconColor,
    required String title,
    String? subtitle,
    required VoidCallback onTap,
  }) {
    return _SettingsCardTile(
      icon: icon,
      iconColor: iconColor,
      title: trv(title),
      subtitle: trvN(subtitle),
      onTap: onTap,
    );
  }

  void _openResumoSemanal(BuildContext context) {
    final ref = FirebaseFirestore.instance
        .collection('users')
        .doc(_docUid)
        .collection('settings')
        .doc('weekly_summary');
    showDialog<void>(
      context: context,
      useRootNavigator: true,
      barrierDismissible: true,
      barrierColor: Colors.black.withValues(alpha: 0.45),
      builder: (ctx) {
        final mq = MediaQuery.sizeOf(ctx);
        final w = (mq.width - 40).clamp(280.0, 440.0);
        final h = (mq.height * 0.52).clamp(320.0, 520.0);
        return Center(
          child: Material(
            color: Colors.transparent,
            child: SizedBox(
              width: w,
              height: h,
              child: _WeeklySummarySettingsDialog(ref: ref),
            ),
          ),
        );
      },
    );
  }

  static Future<void> _showAboutDialog(BuildContext context) async {
    final info = await PackageInfo.fromPlatform();
    if (!context.mounted) return;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Sobre o App')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('WISDOMAPP'),
                style: TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            Text(tr('Versão {0} ({1})', [info.version, info.buildNumber]),
                style: TextStyle(fontSize: 14, color: ctx.appTextMuted)),
            const SizedBox(height: 16),
            Text(
                tr('Sabedoria financeira com princípios bíblicos: Financeiro, Agenda e Cursos em um só app.'),
                style: TextStyle(fontSize: 13, color: ctx.appTextSecondary)),
            const SizedBox(height: 16),
            Text(
              AppVerse.fullNoIdioma,
              style: TextStyle(
                  fontSize: 10,
                  color: ctx.appTextMuted.withValues(alpha: 0.8),
                  fontStyle: FontStyle.italic),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('OK')),
        ],
      ),
    );
  }

  static Future<void> _openSuggestionsEmail(BuildContext context) async {
    String version = '';
    try {
      final info = await PackageInfo.fromPlatform();
      version = 'Versão: ${info.version}+${info.buildNumber}\n\n';
    } catch (_) {}
    final uri = Uri(
      scheme: 'mailto',
      path: 'raihom@gmail.com',
      queryParameters: <String, String>{
        'subject': 'WISDOMAPP – Sugestão ou problema',
        'body': '${version}Descreva sua sugestão ou o problema encontrado:\n\n',
      },
    );
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(tr('Não foi possível abrir o e-mail.'))));
      }
    }
  }
}

/// Diálogo central (Android, iOS, Web) — resumo semanal super premium nas definições.
class _WeeklySummarySettingsDialog extends StatefulWidget {
  final DocumentReference<Map<String, dynamic>> ref;

  const _WeeklySummarySettingsDialog({required this.ref});

  @override
  State<_WeeklySummarySettingsDialog> createState() =>
      _WeeklySummarySettingsDialogState();
}

class _WeeklySummarySettingsDialogState
    extends State<_WeeklySummarySettingsDialog> {
  bool _enabled = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    // Com prazo e erro tratado: antes uma falha deixava o diálogo girando.
    widget.ref.get().timeout(const Duration(seconds: 12)).then((snap) {
      if (!mounted) return;
      setState(() {
        _enabled = snap.data()?['enabled'] == true;
        _loading = false;
      });
    }).catchError((Object _) {
      if (!mounted) return;
      setState(() => _loading = false);
    });
  }

  Future<void> _toggle(bool v) async {
    try {
      await widget.ref.set(
          {'enabled': v, 'updatedAt': FieldValue.serverTimestamp()},
          SetOptions(merge: true)).timeout(const Duration(seconds: 12));
    } on TimeoutException {
      // Fica na fila do Firestore e sobe quando a conexão voltar.
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(tr('Não foi possível salvar agora. Tente de novo.'))),
        );
      }
      return;
    }
    if (mounted) {
      setState(() => _enabled = v);
      if (!v) {
        WeeklySummaryInAppCoordinator.clearBecauseDisabled();
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(
                trv(v ? tr('Resumo semanal ativado.') : tr('Resumo semanal desativado.')))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: context.isDarkMode ? context.appSurface : Colors.white,
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: AppColors.deepBlueDark.withValues(alpha: 0.2),
            blurRadius: 28,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: Column(
          mainAxisSize: MainAxisSize.max,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              height: 5,
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Color(0xFF0F172A),
                    AppColors.deepBlue,
                    AppColors.accent
                  ],
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 8, 0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: context.isDarkMode
                          ? context.appSurfaceHigh
                          : Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                          color: AppColors.primary.withValues(alpha: 0.14)),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.primary.withValues(alpha: 0.1),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: const Icon(Icons.summarize_rounded,
                        color: AppColors.primary, size: 26),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr('Resumo semanal'),
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: context.isDarkMode
                                ? context.appTextPrimary
                                : const Color(0xFF0F172A),
                            height: 1.25,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          tr('Super premium · WISDOMAPP'),
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: context.appTextMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: () =>
                        Navigator.of(context, rootNavigator: true).pop(),
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.primary,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text('OK',
                        style: TextStyle(
                            fontWeight: FontWeight.w900, fontSize: 15)),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      tr('Uma vez por semana mostramos um cartão com o resumo financeiro: contas a pagar, '
                      'valores pagos e a receber e saldo do período. '
                      'Funciona em Android, iPhone e Web.'),
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.45,
                        color: context.appTextSecondary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 18),
                    if (_loading)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 20),
                        child: Center(
                            child: CircularProgressIndicator(strokeWidth: 2)),
                      )
                    else
                      Container(
                        decoration: BoxDecoration(
                          color: context.appChipIdleBg,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                              color: AppColors.primary.withValues(alpha: 0.12)),
                        ),
                        child: SwitchListTile(
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 8),
                          value: _enabled,
                          onChanged: _toggle,
                          title: Text(
                            tr('Mostrar resumo semanal'),
                            style: TextStyle(
                                fontWeight: FontWeight.w800, fontSize: 15),
                          ),
                          subtitle: Text(
                            tr('Padrão do app: desligado. Ative só se quiser ver o cartão semanal.'),
                            style: TextStyle(
                                fontSize: 12.5, color: context.appTextMuted),
                          ),
                          activeThumbColor: Colors.white,
                          activeTrackColor: AppColors.primary,
                        ),
                      ),
                    const SizedBox(height: 22),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: context.isDarkMode
                            ? context.appSurfaceHigh
                            : Colors.white,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                            color: AppColors.accent.withValues(alpha: 0.28)),
                        boxShadow: [
                          BoxShadow(
                            color:
                                AppColors.deepBlueDark.withValues(alpha: 0.06),
                            blurRadius: 14,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.visibility_rounded,
                                  color: AppColors.deepBlue, size: 22),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  tr('Pré-visualização (exemplo)'),
                                  style: TextStyle(
                                    fontWeight: FontWeight.w900,
                                    fontSize: 15,
                                    color: context.isDarkMode
                                        ? context.appTextPrimary
                                        : const Color(0xFF0F172A),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            tr('Ilustração fictícia com o mesmo layout do cartão semanal. O rótulo de semana segue a data atual; os valores são só para ver o desenho.'),
                            style: TextStyle(
                              fontSize: 12.5,
                              height: 1.4,
                              color: context.appTextMuted,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.fromLTRB(10, 12, 10, 14),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                  color:
                                      AppColors.primary.withValues(alpha: 0.1)),
                            ),
                            child: WeeklySummaryPremiumBody(
                              data: WeeklySummaryUiData.previewSample(),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}


/// Monta seções abaixo da dobra no frame seguinte — 1º paint mais leve.
class _DeferredSettingsSection extends StatefulWidget {
  const _DeferredSettingsSection({required this.child});

  final Widget child;

  @override
  State<_DeferredSettingsSection> createState() => _DeferredSettingsSectionState();
}

class _DeferredSettingsSectionState extends State<_DeferredSettingsSection> {
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _ready = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) {
      return const SizedBox(height: 8);
    }
    return widget.child;
  }
}

class _PlanningSettingsSection extends StatefulWidget {
  const _PlanningSettingsSection({
    required this.uid,
    required this.blocked,
    required this.planningRef,
  });

  final String uid;
  final bool blocked;
  final DocumentReference<Map<String, dynamic>> planningRef;

  @override
  State<_PlanningSettingsSection> createState() => _PlanningSettingsSectionState();
}

class _PlanningSettingsSectionState extends State<_PlanningSettingsSection> {
  Map<String, dynamic> _data = const {};

  @override
  void initState() {
    super.initState();
    final cached = UserSettingsDocsCache.peek(widget.uid, 'planning');
    if (cached != null) {
      _data = Map<String, dynamic>.from(cached);
    }
    UserSettingsDocsCache.ensure(widget.uid, 'planning').then((d) {
      if (!mounted || d == null) return;
      setState(() => _data = Map<String, dynamic>.from(d));
    });
  }

  @override
  Widget build(BuildContext context) {
    final raw = _data[kHomeDefaultStartModuleField];
    final selected = normalizeHomeStartModuleIndex(
      raw is num ? raw.toInt() : kHomeStartModulePadrao,
    );
    final label = kHomeDefaultStartModuleLabels[selected] ??
        kHomeDefaultStartModuleLabels[kHomeStartModulePadrao]!;
    return _SettingsCardTile(
      icon: Icons.home_max_rounded,
      iconColor: const Color(0xFF2563EB),
      title: tr('Tela inicial padrão'),
      subtitle: tr('Ao abrir o app: {0}', [label]),
      onTap: () => showHomeStartModulePickerSheet(
        context,
        uid: widget.uid,
        initialSelected: selected,
      ),
    );
  }
}

class _PlanningFinanceTipsTile extends StatefulWidget {
  const _PlanningFinanceTipsTile({
    required this.uid,
    required this.blocked,
    required this.planningRef,
  });

  final String uid;
  final bool blocked;
  final DocumentReference<Map<String, dynamic>> planningRef;

  @override
  State<_PlanningFinanceTipsTile> createState() => _PlanningFinanceTipsTileState();
}

class _PlanningFinanceTipsTileState extends State<_PlanningFinanceTipsTile> {
  // Padrão LIGADO: as dicas aparecem no Início até a pessoa desligar.
  bool _enabled = true;

  @override
  void initState() {
    super.initState();
    final cached = UserSettingsDocsCache.peek(widget.uid, 'planning');
    if (cached != null) {
      _enabled = cached['dailyTipsEnabled'] != false;
    }
    UserSettingsDocsCache.ensure(widget.uid, 'planning').then((d) {
      if (!mounted || d == null) return;
      setState(() => _enabled = d['dailyTipsEnabled'] != false);
    });
  }

  Future<void> _alterar(bool v) async {
    setState(() => _enabled = v);
    final prev = UserSettingsDocsCache.peek(widget.uid, 'planning') ?? {};
    UserSettingsDocsCache.put(widget.uid, 'planning', {
      ...prev,
      'dailyTipsEnabled': v,
    });
    try {
      await widget.planningRef.set({
        'dailyTipsEnabled': v,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true)).semEsperarServidor();
    } catch (_) {
      UserSettingsDocsCache.put(widget.uid, 'planning', prev);
      if (mounted) setState(() => _enabled = !v);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _SettingsCardTile(
      icon: Icons.lightbulb_rounded,
      iconColor: const Color(0xFFF59E0B),
      title: tr('Dicas financeiras diárias'),
      subtitle: trv(_enabled
          ? tr('Ligado — dica bíblica sobre economia e planejamento no Início.')
          : tr('Desligado — o Início não mostra a dica do dia.')),
      onTap: widget.blocked ? null : () => _alterar(!_enabled),
      trailing: Switch.adaptive(
        value: _enabled,
        onChanged: widget.blocked ? null : _alterar,
      ),
    );
  }
}

/// Card de item das Configurações — padrão Controle Total: ícone colorido em
/// degradê (cada item com a sua cor), título forte, explicação e seta (ou um
/// controle à direita, ex.: chave liga/desliga). Texto quebra em linhas.
class _SettingsCardTile extends StatelessWidget {
  const _SettingsCardTile({
    required this.icon,
    required this.iconColor,
    required this.title,
    this.subtitle,
    this.onTap,
    this.trailing,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;

  /// Substitui a seta (ex.: [Switch.adaptive]).
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final gradient = [
      iconColor,
      Color.lerp(iconColor, AppColors.primary, 0.35) ?? iconColor,
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: Ink(
            decoration: BoxDecoration(
              color: ModernModuleUI.cardBg(context),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: ModernModuleUI.subtleBorder(context)),
              boxShadow: [
                BoxShadow(
                  color: iconColor.withValues(alpha: 0.08),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                ModernModuleUI.iconBadge(icon: icon, gradient: gradient),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        trv(title),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                          color: context.appTextPrimary,
                        ),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 3),
                        Text(
                          trv(subtitle!),
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.3,
                            fontWeight: FontWeight.w600,
                            color: context.appTextSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                trailing ??
                    (onTap == null
                        ? const SizedBox.shrink()
                        : Icon(Icons.chevron_right_rounded,
                            color: context.appTextMuted)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
