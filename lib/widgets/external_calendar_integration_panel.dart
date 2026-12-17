import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../services/apple_calendar_sync_service.dart';
import '../services/external_calendar_bidirectional_sync.dart';
import '../services/external_calendar_scheduled_sync.dart';
import '../services/google_calendar_auth_helper.dart';
import '../services/google_calendar_oauth_return.dart';
import '../services/google_calendar_sync_service.dart';
import '../theme/theme_context.dart';
import '../utils/firestore_web_guard.dart';
import 'google_calendar_connect_sheet.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

const Color _kGoogleAzul = Color(0xFF4285F4);
const Color _kAppleCor = Color(0xFF1C1C1E);
const Color _kVerde = Color(0xFF16A34A);
const Color _kVermelho = Color(0xFFDC2626);
const Color _kMarinho = Color(0xFF0B1B4B);
const Color _kSyncA = Color(0xFF2563EB);

enum _Calendario { google, apple }

/// Escolha feita na prévia «Desconectar».
class _EscolhaDesconectar {
  const _EscolhaDesconectar({required this.removerImportados});
  final bool removerImportados;
}

/// Painel de conexão dos calendários — **um cartão por calendário**:
/// - **Google Agenda** (OAuth — web, Android e iPhone);
/// - **Apple Calendário** (EventKit nativo — só no app do iPhone/iPad).
///
/// Conectado → pílula verde «Conectado · conta · última sinc HH:mm» + botão
/// vermelho «Desconectar» (prévia em tela cheia). Desconectado → botão grande
/// «Conectar…». Embaixo, «Sincronizar agora» (Google + Apple).
///
/// Desconectar para TUDO (token apagado no app e no servidor, timers parados)
/// até o usuário conectar de novo.
class ExternalCalendarIntegrationPanel extends StatefulWidget {
  const ExternalCalendarIntegrationPanel({
    super.key,
    required this.userDocId,
    this.compact = false,
    this.showChangeGoogleAccountAction = false,
    this.onGoogleChanged,
    this.onAppleChanged,
    this.focusMonth,
  });

  final String userDocId;
  final bool compact;
  final bool showChangeGoogleAccountAction;
  final VoidCallback? onGoogleChanged;
  final VoidCallback? onAppleChanged;

  /// Mês visível na Agenda: o «Sincronizar agora» sincroniza só ele ± 1 mês.
  final DateTime? focusMonth;

  @override
  State<ExternalCalendarIntegrationPanel> createState() =>
      _ExternalCalendarIntegrationPanelState();
}

class _ExternalCalendarIntegrationPanelState
    extends State<ExternalCalendarIntegrationPanel> {
  bool _loading = true;
  bool _googleBusy = false;
  bool _appleBusy = false;
  bool _syncBusy = false;
  bool _googleEnabled = false;
  String? _googleEmail;
  bool _hasRefreshToken = false;
  DateTime? _googleLastSync;
  bool _appleEnabled = false;
  DateTime? _appleLastSync;

  /// Etapa mostrada enquanto conecta/desconecta.
  String? _googleStage;
  String? _appleStage;

  /// Último erro (fica visível no cartão com «Tentar de novo»).
  String? _googleError;
  String? _appleError;

  static const Duration _googleDeadline = Duration(seconds: 45);
  static const Duration _appleDeadline = Duration(seconds: 90);
  Map<String, dynamic> _landingCfg = const {};
  StreamSubscription<GoogleCalendarEnableResult>? _oauthSub;

  @override
  void initState() {
    super.initState();
    _oauthSub = GoogleCalendarOAuthReturn.stream.listen(_onOAuthReturn);
    unawaited(_bootstrapOAuthReturn());
    _refresh();
  }

  @override
  void dispose() {
    _oauthSub?.cancel();
    super.dispose();
  }

  Future<void> _bootstrapOAuthReturn() async {
    if (widget.userDocId.isEmpty) return;
    GoogleCalendarEnableResult? result;
    try {
      result = await GoogleCalendarSyncService.completeWebOAuthReturnIfNeeded()
          .timeout(_googleDeadline);
    } on TimeoutException {
      result = GoogleCalendarEnableResult.fail(
        'O Google demorou para concluir a conexão. Toque em «Tentar de novo».',
      );
    } catch (_) {
      result = GoogleCalendarEnableResult.fail(
        'Não foi possível concluir a conexão com o Google Agenda. Tente de novo.',
      );
    }
    if (!mounted || result == null) return;
    await _finishGoogleEnable(result);
    widget.onGoogleChanged?.call();
  }

  void _onOAuthReturn(GoogleCalendarEnableResult result) {
    if (!mounted) return;
    unawaited(_finishGoogleEnable(result));
    widget.onGoogleChanged?.call();
  }

  Future<void> _refresh() async {
    if (widget.userDocId.isEmpty) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    try {
      final futures = <Future<Object?>>[
        GoogleCalendarSyncService.readLandingAgendaConfig(),
        GoogleCalendarSyncService.readIntegrationState(widget.userDocId),
      ];
      if (AppleCalendarSyncService.isPlatformSupported) {
        futures.add(AppleCalendarSyncService.readState(widget.userDocId));
      }
      // Prazo: o cartão nunca fica só com o indicador girando.
      final results =
          await Future.wait(futures).timeout(const Duration(seconds: 15));
      if (!mounted) return;
      final g = results[1] as ({
        bool enabled,
        String? email,
        bool hasRefreshToken,
        DateTime? lastSyncAt,
      });
      var appleOn = false;
      DateTime? appleLast;
      if (AppleCalendarSyncService.isPlatformSupported && results.length > 2) {
        final a = results[2] as ({
          bool enabled,
          bool permissionGranted,
          DateTime? lastSyncAt,
        });
        appleOn = a.enabled;
        appleLast = a.lastSyncAt;
      }
      setState(() {
        _landingCfg = results[0] as Map<String, dynamic>;
        _googleEnabled = g.enabled;
        _googleEmail = g.email;
        _hasRefreshToken = g.hasRefreshToken;
        _googleLastSync = g.lastSyncAt;
        _appleEnabled = appleOn;
        _appleLastSync = appleLast;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _snack(String msg, {Color? cor, VoidCallback? retry}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(trv(msg)),
        backgroundColor: cor,
        behavior: SnackBarBehavior.floating,
        duration: Duration(seconds: retry != null ? 6 : 3),
        action: retry == null
            ? null
            : SnackBarAction(label: tr('Tentar de novo'), onPressed: retry),
      ),
    );
  }

  String _msgErro(Object e, String acao) {
    if (FirestoreWebGuard.isClientTerminatedError(e)) {
      return 'Atualize a página (F5) e tente de novo.';
    }
    if (e is TimeoutException) {
      return 'Demorou demais para $acao. Verifique a internet e tente de novo.';
    }
    return 'Não foi possível $acao agora. Tente de novo.';
  }

  // ── Google ────────────────────────────────────────────────────────────────

  Future<void> _finishGoogleEnable(GoogleCalendarEnableResult res) async {
    if (!mounted) return;
    if (!res.ok) {
      setState(() => _googleStage = null);
      if (res.cancelled) return;
      final msg = res.message?.trim().isNotEmpty == true
          ? res.message!.trim()
          : 'Não foi possível conectar ao Google Agenda.';
      setState(() => _googleError = msg);
      _snack(msg, retry: _conectarGoogle);
      return;
    }
    setState(() {
      _googleError = null;
      _googleStage = null;
      _googleEnabled = true;
      _googleEmail = res.email?.trim().isNotEmpty == true
          ? res.email!.trim()
          : _googleEmail;
    });
    unawaited(ExternalCalendarScheduledSync.reavaliar(widget.userDocId));
    _snack(
      _googleEmail != null && _googleEmail!.isNotEmpty
          ? 'Google Agenda conectado · $_googleEmail'
          : 'Google Agenda conectado.',
      cor: _kVerde,
    );
    unawaited(_sincronizarAgora(silencioso: true));
  }

  Future<void> _abrirConectarGoogle() async {
    final ok = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => const _ConectarCalendarioPage(tipo: _Calendario.google),
      ),
    );
    if (ok == true && mounted) await _conectarGoogle();
  }

  Future<void> _conectarGoogle() async {
    if (_googleBusy || widget.userDocId.isEmpty) return;
    setState(() {
      _googleBusy = true;
      _googleError = null;
      _googleStage = 'Conectando ao Google Agenda…';
    });
    var redirecting = false;
    try {
      final res =
          await GoogleCalendarSyncService.tryEnableSilent(widget.userDocId)
              .timeout(_googleDeadline);
      if (!mounted) return;
      if (res.needsInteractiveAuth) {
        setState(() {
          _googleBusy = false;
          _googleStage = null;
        });
        if (kIsWeb) {
          redirecting = true;
          setState(() => _googleStage = 'Abrindo a autorização do Google…');
          GoogleCalendarAuthHelper.startWebOAuthRedirect(
            preferredEmail: res.email,
            enableUserDocId: widget.userDocId,
            promptNone: _hasRefreshToken,
            forceConsent: !_hasRefreshToken,
          );
          widget.onGoogleChanged?.call();
          return;
        }
        final sheet = await GoogleCalendarConnectSheet.show(
          context,
          userDocId: widget.userDocId,
          preferredEmail: res.email,
        );
        if (sheet != null) await _finishGoogleEnable(sheet);
      } else {
        await _finishGoogleEnable(res);
      }
      widget.onGoogleChanged?.call();
    } catch (e) {
      if (mounted) {
        final msg = _msgErro(e, 'conectar ao Google Agenda');
        setState(() => _googleError = msg);
        _snack(msg, retry: _conectarGoogle);
      }
    } finally {
      if (mounted) {
        setState(() {
          _googleBusy = false;
          if (!redirecting) _googleStage = null;
        });
      }
    }
  }

  Future<void> _abrirDesconectarGoogle() async {
    final escolha = await Navigator.of(context).push<_EscolhaDesconectar>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => _DesconectarCalendarioPage(
          tipo: _Calendario.google,
          conta: _googleEmail,
        ),
      ),
    );
    if (escolha == null || !mounted) return;
    await _desconectarGoogle(escolha.removerImportados);
  }

  Future<void> _desconectarGoogle(bool removerImportados) async {
    if (_googleBusy || widget.userDocId.isEmpty) return;
    setState(() {
      _googleBusy = true;
      _googleError = null;
      _googleStage = removerImportados
          ? 'Desconectando e limpando a Agenda…'
          : 'Desconectando…';
    });
    try {
      final removidos = await GoogleCalendarSyncService.disable(
        widget.userDocId,
        removerEventosImportados: removerImportados,
      ).timeout(const Duration(seconds: 45));
      await ExternalCalendarScheduledSync.reavaliar(widget.userDocId);
      if (!mounted) return;
      setState(() {
        _googleEnabled = false;
        _hasRefreshToken = false;
      });
      _snack(
        removerImportados
            ? 'Google Agenda desconectado. '
                '${removidos == 0 ? 'Nenhum evento do Google estava na Agenda.' : '$removidos evento(s) do Google saíram da Agenda.'}'
            : 'Google Agenda desconectado. Nada mais será sincronizado até você conectar de novo.',
      );
      widget.onGoogleChanged?.call();
    } catch (e) {
      // O corte local já valeu (nada sincroniza); só a limpeza pode ter falhado.
      if (mounted) {
        setState(() => _googleEnabled = false);
        _snack(
          'Google Agenda desligado neste aparelho. ${_msgErro(e, 'concluir no servidor')}',
          retry: () => _desconectarGoogle(removerImportados),
        );
      }
      widget.onGoogleChanged?.call();
    } finally {
      if (mounted) {
        setState(() {
          _googleBusy = false;
          _googleStage = null;
        });
      }
    }
  }

  Future<void> _changeGoogleAccount() async {
    if (_googleBusy) return;
    final email = _googleEmail;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Trocar conta Google?')),
        content: Text(
          trv(email != null && email.isNotEmpty
              ? tr('A conta {0} será desvinculada. Ao conectar de novo, escolha outro Gmail.', [email])
              : tr('Ao conectar, escolha qual Gmail usar.')),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('Cancelar'))),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr('Trocar'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _googleBusy = true);
    try {
      await GoogleCalendarSyncService.prepareGoogleAccountChange(
          widget.userDocId);
      await ExternalCalendarScheduledSync.reavaliar(widget.userDocId);
      if (mounted) {
        setState(() {
          _googleEnabled = false;
          _googleEmail = null;
        });
      }
      widget.onGoogleChanged?.call();
    } finally {
      if (mounted) setState(() => _googleBusy = false);
    }
  }

  // ── Apple ─────────────────────────────────────────────────────────────────

  Future<void> _abrirConectarApple() async {
    final ok = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => const _ConectarCalendarioPage(tipo: _Calendario.apple),
      ),
    );
    if (ok == true && mounted) await _conectarApple();
  }

  Future<void> _conectarApple() async {
    if (_appleBusy || widget.userDocId.isEmpty) return;
    setState(() {
      _appleBusy = true;
      _appleError = null;
      _appleStage = 'Pedindo permissão do Calendário…';
    });
    try {
      final r = await AppleCalendarSyncService.enable(widget.userDocId)
          .timeout(_appleDeadline);
      if (!mounted) return;
      if (r.ok) {
        setState(() => _appleEnabled = true);
        unawaited(ExternalCalendarScheduledSync.reavaliar(widget.userDocId));
        _snack('Apple Calendário conectado.', cor: _kVerde);
        unawaited(_sincronizarAgora(silencioso: true));
      } else {
        final msg = r.message ?? 'Não foi possível conectar.';
        setState(() => _appleError = msg);
        _snack(msg, retry: _conectarApple);
      }
      widget.onAppleChanged?.call();
    } catch (e) {
      if (mounted) {
        final msg = e is TimeoutException
            ? 'A permissão do Calendário não foi concluída. Confira em Ajustes › WISDOMAPP › Calendários.'
            : _msgErro(e, 'conectar ao Apple Calendário');
        setState(() => _appleError = msg);
        _snack(msg, retry: _conectarApple);
      }
    } finally {
      if (mounted) {
        setState(() {
          _appleBusy = false;
          _appleStage = null;
        });
      }
    }
  }

  Future<void> _abrirDesconectarApple() async {
    final escolha = await Navigator.of(context).push<_EscolhaDesconectar>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) =>
            const _DesconectarCalendarioPage(tipo: _Calendario.apple),
      ),
    );
    if (escolha == null || !mounted) return;
    await _desconectarApple();
  }

  Future<void> _desconectarApple() async {
    if (_appleBusy || widget.userDocId.isEmpty) return;
    setState(() {
      _appleBusy = true;
      _appleError = null;
      _appleStage = 'Desconectando…';
    });
    try {
      await AppleCalendarSyncService.disable(widget.userDocId)
          .timeout(const Duration(seconds: 20));
      await ExternalCalendarScheduledSync.reavaliar(widget.userDocId);
      if (!mounted) return;
      setState(() => _appleEnabled = false);
      _snack(
        'Apple Calendário desconectado. Nada mais será sincronizado até você conectar de novo.',
      );
      widget.onAppleChanged?.call();
    } catch (e) {
      if (mounted) {
        setState(() => _appleEnabled = false);
        _snack(_msgErro(e, 'desconectar'), retry: _desconectarApple);
      }
      widget.onAppleChanged?.call();
    } finally {
      if (mounted) {
        setState(() {
          _appleBusy = false;
          _appleStage = null;
        });
      }
    }
  }

  // ── Sincronizar agora ─────────────────────────────────────────────────────

  Future<void> _sincronizarAgora({bool silencioso = false}) async {
    if (_syncBusy || widget.userDocId.isEmpty) return;
    setState(() => _syncBusy = true);
    try {
      final r = await ExternalCalendarBidirectionalSync.runNow(
        widget.userDocId,
        focusMonth: widget.focusMonth,
      ).timeout(const Duration(minutes: 2));
      if (!mounted) return;
      await _refresh();
      widget.onGoogleChanged?.call();
      widget.onAppleChanged?.call();
      if (silencioso) return;
      _snack(
        r.nenhumConectado
            ? 'Nenhum calendário conectado. Toque em «Conectar» primeiro.'
            : r.hadChanges
                ? 'Sincronizado: ${r.totalPulled} trazido(s)'
                    '${r.totalPushed > 0 ? ', ${r.totalPushed} enviado(s)' : ''}'
                    '${r.totalRemoved > 0 ? ', ${r.totalRemoved} removido(s)' : ''}.'
                : 'Tudo em dia — nada novo para sincronizar.',
        cor: r.nenhumConectado ? null : _kVerde,
      );
    } catch (e) {
      if (mounted && !silencioso) {
        _snack(_msgErro(e, 'sincronizar'), retry: _sincronizarAgora);
      }
    } finally {
      if (mounted) setState(() => _syncBusy = false);
    }
  }

  // ── UI ────────────────────────────────────────────────────────────────────

  String _hora(DateTime? d) =>
      d == null ? '' : ' · última sinc ${DateFormat('HH:mm').format(d.toLocal())}';

  Widget _botaoGrande({
    required IconData icone,
    required String rotulo,
    required Color fundo,
    Color texto = Colors.white,
    VoidCallback? onTap,
    bool carregando = false,
  }) {
    return SizedBox(
      height: 50,
      child: FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: fundo,
          foregroundColor: texto,
          disabledBackgroundColor: fundo.withValues(alpha: 0.7),
          disabledForegroundColor: texto.withValues(alpha: 0.85),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          elevation: 2,
        ),
        onPressed: onTap,
        icon: carregando
            ? SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2.4, color: texto),
              )
            : Icon(icone, size: 22),
        label: Text(
          trv(rotulo),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15),
        ),
      ),
    );
  }

  Widget _pilulaConectado(String texto) {
    return Container(
      constraints: const BoxConstraints(minHeight: 50),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: _kVerde,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          const Icon(Icons.check_circle_rounded, size: 22, color: Colors.white),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              trv(texto),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w900,
                fontSize: 14,
                height: 1.25,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _logo(_Calendario tipo) => _LogoCalendario(tipo: tipo);

  Widget _cartao({
    required _Calendario tipo,
    required String titulo,
    required String descricao,
    required bool conectado,
    required bool busy,
    String? etapa,
    String? erro,
    required String textoConectado,
    required String rotuloConectar,
    required VoidCallback onConectar,
    required VoidCallback onDesconectar,
    String? indisponivel,
    Widget? extra,
  }) {
    final cor = tipo == _Calendario.google ? _kGoogleAzul : _kAppleCor;
    final escuro = context.isDarkMode;
    final acoes = <Widget>[
      if (indisponivel != null)
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: context.appSurfaceHigh,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline_rounded,
                  size: 20, color: context.appTextSecondary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  trv(indisponivel),
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.4,
                    color: context.appTextSecondary,
                  ),
                ),
              ),
            ],
          ),
        )
      else if (busy)
        Container(
          height: 50,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: cor.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2.4,
                  color: escuro ? Colors.white : cor,
                ),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  trv(etapa ?? 'Aguarde…'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: context.appTextPrimary,
                  ),
                ),
              ),
            ],
          ),
        )
      else if (conectado) ...[
        _pilulaConectado(textoConectado),
        const SizedBox(height: 8),
        _botaoGrande(
          icone: Icons.link_off_rounded,
          rotulo: tr('Desconectar'),
          fundo: _kVermelho,
          onTap: onDesconectar,
        ),
      ] else
        _botaoGrande(
          icone: Icons.link_rounded,
          rotulo: trv(rotuloConectar),
          fundo: tipo == _Calendario.google ? _kGoogleAzul : _kAppleCor,
          onTap: onConectar,
        ),
    ];

    return Container(
      margin: EdgeInsets.only(bottom: widget.compact ? 8 : 12),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      decoration: BoxDecoration(
        color: context.appSurface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: conectado
              ? _kVerde.withValues(alpha: 0.55)
              : context.appBorderSubtle,
          width: conectado ? 1.6 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: escuro ? 0.25 : 0.06),
            blurRadius: 14,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _logo(tipo),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      trv(titulo),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 16,
                        color: context.appTextPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      trv(descricao),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.3,
                        color: context.appTextSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (erro != null && !busy && indisponivel == null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: _kVermelho.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _kVermelho.withValues(alpha: 0.35)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.error_outline_rounded,
                      color: _kVermelho, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      trv(erro),
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.35,
                        color: context.appTextPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          ...acoes,
          if (extra != null) extra,
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.userDocId.isEmpty) return const SizedBox.shrink();
    if (_landingCfg['googleAgendaEnabled'] == false) {
      return const SizedBox.shrink();
    }

    if (_loading) {
      return SizedBox(
        height: widget.compact ? 88 : 120,
        child: const Center(
          child: SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }

    final appleSuportado = AppleCalendarSyncService.isPlatformSupported;
    final algumConectado = _googleEnabled || _appleEnabled;
    final contaG = (_googleEmail ?? '').trim();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _cartao(
          tipo: _Calendario.google,
          titulo: tr('Google Agenda'),
          descricao: trv(_googleEnabled
              ? 'Seus compromissos vão e voltam entre o app e o Google.'
              : 'Gmail / Google — funciona na web, no Android e no iPhone.'),
          conectado: _googleEnabled,
          busy: _googleBusy,
          etapa: _googleStage,
          erro: _googleError,
          textoConectado:
              'Conectado${contaG.isNotEmpty ? ' · $contaG' : ''}${_hora(_googleLastSync)}',
          rotuloConectar: 'Conectar ao Google Agenda',
          onConectar: _abrirConectarGoogle,
          onDesconectar: _abrirDesconectarGoogle,
          extra: widget.showChangeGoogleAccountAction &&
                  _googleEnabled &&
                  !_googleBusy
              ? Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: _changeGoogleAccount,
                    icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                    label: Text(tr('Trocar conta Google')),
                  ),
                )
              : null,
        ),
        _cartao(
          tipo: _Calendario.apple,
          titulo: tr('Apple Calendário'),
          descricao: trv(appleSuportado
              ? 'Calendário do iPhone/iPad (iCloud) — lê e grava no app Calendário.'
              : 'Calendário do iPhone/iPad (iCloud).'),
          conectado: appleSuportado && _appleEnabled,
          busy: _appleBusy,
          etapa: _appleStage,
          erro: _appleError,
          textoConectado: 'Conectado · este iPhone${_hora(_appleLastSync)}',
          rotuloConectar: 'Conectar ao Apple Calendário',
          onConectar: _abrirConectarApple,
          onDesconectar: _abrirDesconectarApple,
          indisponivel: appleSuportado
              ? null
              : AppleCalendarSyncService.indisponivelNaPlataforma,
        ),
        if (algumConectado)
          Padding(
            padding: EdgeInsets.only(bottom: widget.compact ? 4 : 8),
            child: _botaoGrande(
              icone: Icons.sync_rounded,
              rotulo: trv(_syncBusy ? tr('Sincronizando…') : tr('Sincronizar agora')),
              fundo: _kSyncA,
              carregando: _syncBusy,
              onTap: _syncBusy || _googleBusy || _appleBusy
                  ? null
                  : () => _sincronizarAgora(),
            ),
          ),
        if (algumConectado)
          Padding(
            padding: const EdgeInsets.only(left: 4, right: 4, bottom: 4),
            child: Text(
              tr('Também sincroniza sozinho à meia-noite e ao meio-dia.'),
              style: TextStyle(fontSize: 11.5, color: context.appTextMuted),
            ),
          ),
      ],
    );
  }
}

/// Logo do calendário (quadradinho branco com «G» colorido / maçã).
class _LogoCalendario extends StatelessWidget {
  const _LogoCalendario({required this.tipo, this.tamanho = 44});

  final _Calendario tipo;
  final double tamanho;

  @override
  Widget build(BuildContext context) {
    final google = tipo == _Calendario.google;
    return Container(
      width: tamanho,
      height: tamanho,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: google ? Colors.white : _kAppleCor,
        borderRadius: BorderRadius.circular(tamanho * 0.27),
        border: Border.all(color: Colors.black.withValues(alpha: 0.08)),
      ),
      child: google
          ? ShaderMask(
              shaderCallback: (r) => const SweepGradient(
                colors: [
                  Color(0xFFEA4335),
                  Color(0xFFFBBC05),
                  Color(0xFF34A853),
                  Color(0xFF4285F4),
                  Color(0xFFEA4335),
                ],
              ).createShader(r),
              child: Text(
                'G',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                  fontSize: tamanho * 0.58,
                  height: 1,
                ),
              ),
            )
          : Icon(Icons.apple, color: Colors.white, size: tamanho * 0.6),
    );
  }
}

/// Topo das prévias em tela cheia (degradê + «Retornar»).
class _TopoTelaCheia extends StatelessWidget {
  const _TopoTelaCheia({
    required this.titulo,
    required this.subtitulo,
    required this.cor,
    required this.tipo,
  });

  final String titulo;
  final String subtitulo;
  final Color cor;
  final _Calendario tipo;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [cor, Color.lerp(cor, Colors.black, 0.25)!],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 16, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: Colors.white),
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.arrow_back_rounded),
                label: Text(
                  tr('Retornar'),
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                ),
              ),
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Row(
                  children: [
                    _LogoCalendario(tipo: tipo, tamanho: 48),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            trv(titulo),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w900,
                              fontSize: 20,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            trv(subtitulo),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.88),
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Widget _itemExplicacao(BuildContext context, IconData i, String t, Color c) {
  return Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(i, color: c, size: 22),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            trv(t),
            style: TextStyle(
              fontSize: 14,
              height: 1.4,
              color: context.appTextPrimary,
            ),
          ),
        ),
      ],
    ),
  );
}

/// Prévia em tela cheia: «Conectar» (explica o que acontece).
class _ConectarCalendarioPage extends StatelessWidget {
  const _ConectarCalendarioPage({required this.tipo});

  final _Calendario tipo;

  @override
  Widget build(BuildContext context) {
    final google = tipo == _Calendario.google;
    final cor = google ? _kGoogleAzul : _kAppleCor;
    return Scaffold(
      backgroundColor: context.appScaffold,
      body: Column(
        children: [
          _TopoTelaCheia(
            titulo: trv(google ? tr('Conectar Google Agenda') : tr('Conectar Apple Calendário')),
            subtitulo: trv(google
                ? tr('Use a sua conta Gmail / Google')
                : tr('Calendário deste iPhone/iPad (iCloud)')),
            cor: cor,
            tipo: tipo,
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 32),
              children: [
                Text(
                  tr('O que acontece ao conectar'),
                  style: TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 17,
                    color: context.appDeepTitle,
                  ),
                ),
                const SizedBox(height: 12),
                _itemExplicacao(
                  context,
                  Icons.upload_rounded,
                  google
                      ? 'Os compromissos que você cria no app vão para o seu Google Agenda.'
                      : 'Os compromissos que você cria no app vão para o Calendário do iPhone.',
                  _kVerde,
                ),
                _itemExplicacao(
                  context,
                  Icons.download_rounded,
                  google
                      ? 'Os eventos do Google Agenda aparecem na Agenda do app.'
                      : 'Os eventos do Calendário do iPhone aparecem na Agenda do app.',
                  _kVerde,
                ),
                _itemExplicacao(
                  context,
                  Icons.schedule_rounded,
                  'Sincroniza sozinho à meia-noite e ao meio-dia, e quando você tocar em «Sincronizar agora».',
                  _kSyncA,
                ),
                _itemExplicacao(
                  context,
                  Icons.lock_outline_rounded,
                  google
                      ? 'Você autoriza uma vez na tela do Google. Pode desconectar quando quiser.'
                      : 'O iPhone pede a sua permissão uma vez. Pode desconectar quando quiser.',
                  Colors.blueGrey,
                ),
                const SizedBox(height: 20),
                SizedBox(
                  height: 52,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: cor,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    onPressed: () => Navigator.of(context).pop(true),
                    icon: const Icon(Icons.link_rounded),
                    label: Text(
                      trv(google
                          ? tr('Conectar ao Google Agenda')
                          : tr('Conectar ao Apple Calendário')),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 15.5,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(double.infinity, 48),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  onPressed: () => Navigator.of(context).pop(false),
                  icon: const Icon(Icons.arrow_back_rounded),
                  label: Text(tr('Retornar')),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Prévia em tela cheia: «Desconectar» — explica, e no Google pergunta se
/// mantém ou remove da Agenda os eventos que vieram de lá.
class _DesconectarCalendarioPage extends StatefulWidget {
  const _DesconectarCalendarioPage({required this.tipo, this.conta});

  final _Calendario tipo;
  final String? conta;

  @override
  State<_DesconectarCalendarioPage> createState() =>
      _DesconectarCalendarioPageState();
}

class _DesconectarCalendarioPageState
    extends State<_DesconectarCalendarioPage> {
  bool _remover = false; // padrão: MANTER os eventos já trazidos

  @override
  Widget build(BuildContext context) {
    final google = widget.tipo == _Calendario.google;
    final conta = (widget.conta ?? '').trim();
    Widget opcao(bool valor, String titulo, String sub) {
      final sel = _remover == valor;
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Material(
          color: sel
              ? (valor ? _kVermelho : _kVerde).withValues(alpha: 0.1)
              : context.appSurface,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => setState(() => _remover = valor),
            child: Container(
              padding: const EdgeInsets.fromLTRB(8, 10, 12, 10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: sel
                      ? (valor ? _kVermelho : _kVerde)
                      : context.appBorderSubtle,
                  width: sel ? 1.6 : 1,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    sel
                        ? Icons.radio_button_checked_rounded
                        : Icons.radio_button_off_rounded,
                    color: sel
                        ? (valor ? _kVermelho : _kVerde)
                        : context.appTextSecondary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          trv(titulo),
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                            color: context.appTextPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          trv(sub),
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.35,
                            color: context.appTextSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: context.appScaffold,
      body: Column(
        children: [
          _TopoTelaCheia(
            titulo: trv(google
                ? tr('Desconectar Google Agenda')
                : tr('Desconectar Apple Calendário')),
            subtitulo: trv(google
                ? (conta.isNotEmpty ? conta : 'Conta Google')
                : 'Calendário deste iPhone/iPad'),
            cor: _kVermelho,
            tipo: widget.tipo,
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 32),
              children: [
                Text(
                  tr('O que acontece ao desconectar'),
                  style: TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 17,
                    color: context.appDeepTitle,
                  ),
                ),
                const SizedBox(height: 12),
                _itemExplicacao(
                  context,
                  Icons.sync_disabled_rounded,
                  'A sincronização PARA por completo — nada é trazido nem enviado até você conectar de novo.',
                  _kVermelho,
                ),
                _itemExplicacao(
                  context,
                  Icons.timer_off_rounded,
                  'A sincronização automática (meia-noite e meio-dia) também é desligada.',
                  _kVermelho,
                ),
                _itemExplicacao(
                  context,
                  Icons.lock_rounded,
                  google
                      ? 'A autorização do Google é apagada do app e do servidor.'
                      : 'O app deixa de ler e gravar no Calendário do iPhone.',
                  Colors.blueGrey,
                ),
                _itemExplicacao(
                  context,
                  Icons.event_available_rounded,
                  google
                      ? 'Nada é apagado no seu Google Agenda.'
                      : 'Nada é apagado no Calendário do iPhone; os eventos de lá deixam de aparecer na Agenda do app.',
                  _kVerde,
                ),
                if (google) ...[
                  const SizedBox(height: 8),
                  Text(
                    tr('E os eventos que já vieram do Google?'),
                    style: TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 15,
                      color: context.appDeepTitle,
                    ),
                  ),
                  const SizedBox(height: 10),
                  opcao(
                    false,
                    'Manter os eventos já trazidos',
                    'Ficam na Agenda como compromissos normais do app.',
                  ),
                  opcao(
                    true,
                    'Remover da agenda',
                    'Tira da Agenda do app os eventos que vieram do Google. '
                        'Os compromissos criados no app ficam.',
                  ),
                ],
                const SizedBox(height: 16),
                SizedBox(
                  height: 52,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: _kVermelho,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    onPressed: () => Navigator.of(context).pop(
                      _EscolhaDesconectar(removerImportados: google && _remover),
                    ),
                    icon: const Icon(Icons.link_off_rounded),
                    label: Text(
                      tr('Desconectar'),
                      style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15.5),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(double.infinity, 48),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.arrow_back_rounded),
                  label: Text(tr('Manter conectado e retornar')),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Botão compacto «SINCRONIZAR CALENDÁRIOS» — libera espaço para o calendário
/// no módulo Agenda. Ao tocar, abre a [ExternalCalendarSyncScreen] completa.
class ExternalCalendarSyncCollapsedButton extends StatelessWidget {
  const ExternalCalendarSyncCollapsedButton({
    super.key,
    required this.googleActive,
    required this.appleActive,
    required this.onTap,
  });

  final bool googleActive;
  final bool appleActive;
  final VoidCallback onTap;

  static const _primary = _kMarinho;
  static const _accent = Color(0xFFE8C547);

  @override
  Widget build(BuildContext context) {
    final statusLabel = googleActive && appleActive
        ? 'GOOGLE + APPLE'
        : googleActive
            ? 'GOOGLE'
            : appleActive
                ? 'APPLE'
                : null;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            gradient: LinearGradient(
              colors: [_primary, _primary.withValues(alpha: 0.92)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            boxShadow: [
              BoxShadow(
                color: _primary.withValues(alpha: 0.25),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.sync_rounded, color: _accent, size: 18),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('SINCRONIZAR CALENDÁRIOS'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        fontSize: 12.5,
                        letterSpacing: 0.45,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      trv(statusLabel == null
                          ? tr('Toque para conectar Google · Apple')
                          : tr('Toque para sincronizar ou desconectar')),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.78),
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              if (statusLabel != null) ...[
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: _accent.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: _accent.withValues(alpha: 0.45)),
                  ),
                  child: Text(
                    trv(statusLabel),
                    style: const TextStyle(
                      color: _accent,
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.35,
                    ),
                  ),
                ),
              ],
              const SizedBox(width: 4),
              const Icon(Icons.chevron_right_rounded,
                  color: Colors.white70, size: 22),
            ],
          ),
        ),
      ),
    );
  }
}

/// Tela completa de calendários (Google + Apple) — aberta pela Agenda,
/// com «Retornar» no topo.
class ExternalCalendarSyncScreen extends StatelessWidget {
  const ExternalCalendarSyncScreen({
    super.key,
    required this.userDocId,
    this.onGoogleChanged,
    this.onAppleChanged,
    this.focusMonth,
  });

  final String userDocId;
  final VoidCallback? onGoogleChanged;
  final VoidCallback? onAppleChanged;
  final DateTime? focusMonth;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.isDarkMode
          ? context.appScaffold
          : const Color(0xFFF4F6FB),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [_kMarinho, Color(0xFF1E3A8A)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 6, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextButton.icon(
                      style:
                          TextButton.styleFrom(foregroundColor: Colors.white),
                      onPressed: () => Navigator.of(context).maybePop(),
                      icon: const Icon(Icons.arrow_back_rounded),
                      label: Text(
                        tr('Retornar'),
                        style: TextStyle(
                            fontWeight: FontWeight.w800, fontSize: 15),
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.only(left: 8, top: 4),
                      child: Text(
                        tr('Calendários conectados'),
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 20,
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(left: 8, top: 2),
                      child: Text(
                        tr('Google Agenda e Apple Calendário'),
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.85),
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              children: [
                ExternalCalendarIntegrationPanel(
                  userDocId: userDocId,
                  showChangeGoogleAccountAction: true,
                  onGoogleChanged: onGoogleChanged,
                  onAppleChanged: onAppleChanged,
                  focusMonth: focusMonth,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
