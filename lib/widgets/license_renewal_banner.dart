import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/admin_master_config.dart';
import '../models/user_profile.dart';
import '../screens/planos/planos_page.dart';
import '../services/delegate_access_service.dart';
import '../services/ios_payments_gate.dart';
import '../services/link_renovacao_service.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// Card do PAINEL INICIAL avisando o vencimento do plano (porte do
/// `LicenseRenewalBanner` do Controle Total).
///
/// Aparece quando faltam ≤ [diasAntes] dias ou durante os 3 dias de carência
/// ([UserProfile.licenseGracePeriodDays]). O botão abre o pagamento do plano
/// dentro do app ([abrirPagamentoDoPlano] — PIX ou cartão).
///
/// Fechar esconde só até o dia seguinte (lembrado em SharedPreferences).
class LicenseRenewalBanner extends StatefulWidget {
  const LicenseRenewalBanner({
    super.key,
    required this.profile,
    this.bottomSpacing = 0,
  });

  final UserProfile profile;
  final double bottomSpacing;

  /// Dias mostrados antes do vencimento (o e-mail sai a partir de 7).
  static const int diasAntes = 7;

  /// Dias até o vencimento (negativo = já venceu), só pela data civil.
  static int? diasParaVencer(UserProfile p) {
    final exp = p.licenseExpiresAt;
    if (exp == null) return null;
    final n = DateTime.now();
    final hoje = DateTime(n.year, n.month, n.day);
    final dia = DateTime(exp.year, exp.month, exp.day);
    return (dia.difference(hoje).inHours / 24).round();
  }

  static bool _elegivel(UserProfile p) {
    if (DelegateAccessService.isActingAsDelegate) return false;
    if (p.isAdmin || p.isFree) return false;
    if (p.isPartnershipOrAssegoRetailTier) return false; // convênio não é cobrado
    if (AdminMasterConfig.isMasterEmail(p.email)) return false;
    final status = p.planStatus.trim().toLowerCase();
    if (status != 'active' && status != 'ativo') return false;
    return p.licenseExpiresAt != null;
  }

  /// O card cobre o aviso agora (vencendo em ≤ [diasAntes] dias ou em carência)?
  /// Usado pelo painel para não repetir os avisos antigos.
  static bool cobreAgora(UserProfile p) {
    if (!_elegivel(p)) return false;
    final dias = diasParaVencer(p);
    return dias != null &&
        dias <= diasAntes &&
        dias >= -UserProfile.licenseGracePeriodDays;
  }

  @override
  State<LicenseRenewalBanner> createState() => _LicenseRenewalBannerState();
}

class _LicenseRenewalBannerState extends State<LicenseRenewalBanner> {
  static const String _prefsKey = 'license_renewal_banner_dismissed';

  /// Cache em memória: evita piscar ao reconstruir o painel.
  static String? _dismissedMem;

  bool _prefsLoaded = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadDismissed());
  }

  Future<void> _loadDismissed() async {
    if (_dismissedMem != null) {
      if (mounted) setState(() => _prefsLoaded = true);
      return;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      _dismissedMem = prefs.getString(_prefsKey) ?? '';
    } catch (_) {
      _dismissedMem = '';
    }
    if (mounted) setState(() => _prefsLoaded = true);
  }

  static String _hojeIso() {
    final n = DateTime.now();
    return '${n.year}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')}';
  }

  String _dismissKey(DateTime exp) =>
      '${_hojeIso()}|${exp.year}-${exp.month}-${exp.day}';

  Future<void> _dismissToday(DateTime exp) async {
    final key = _dismissKey(exp);
    setState(() => _dismissedMem = key);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, key);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.profile;
    if (!_prefsLoaded || !LicenseRenewalBanner.cobreAgora(p)) {
      return const SizedBox.shrink();
    }
    final dias = LicenseRenewalBanner.diasParaVencer(p)!;
    const carencia = UserProfile.licenseGracePeriodDays;
    final exp = p.licenseExpiresAt!;
    if (_dismissedMem == _dismissKey(exp)) return const SizedBox.shrink();

    final visual = _Visual.para(dias, carencia);
    final plano =
        (p.plan.trim().isEmpty || p.plan.trim().toLowerCase() == 'trial')
            ? 'Período de teste'
            : p.planDisplayLabelForUi;
    final data =
        '${exp.day.toString().padLeft(2, '0')}/${exp.month.toString().padLeft(2, '0')}/${exp.year}';
    final iphone = IosPaymentsGate.shouldHidePayments;
    // Apple 3.1.1: no iPhone, sem chamada de compra nem botão (só o aviso).
    final subtitulo = iphone
        ? '${tr('Vencimento')}: $data · ${tr('Enviamos as informações de renovação para o seu e-mail.')}'
        : dias < 0
        ? 'Plano $plano · venceu em $data. Renove agora para não perder o acesso.'
        : 'Plano $plano · vencimento $data';
    if (iphone) LinkRenovacaoService.enviar();
    final anual = p.plan.toLowerCase().contains('annual');

    return Padding(
      padding: EdgeInsets.fromLTRB(12, 10, 12, 4 + widget.bottomSpacing),
      child: Semantics(
        container: true,
        label: trv('${visual.titulo}. $subtitulo'),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: LinearGradient(
              colors: visual.cores,
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            boxShadow: [
              BoxShadow(
                color: visual.cores.last.withValues(alpha: 0.32),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 6, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.20),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(visual.icone, color: Colors.white, size: 26),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              trv(visual.titulo),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                height: 1.2,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              trv(subtitulo),
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.92),
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                height: 1.3,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: tr('Fechar por hoje'),
                      onPressed: () => unawaited(_dismissToday(exp)),
                      icon: Icon(
                        Icons.close_rounded,
                        color: Colors.white.withValues(alpha: 0.9),
                      ),
                    ),
                  ],
                ),
                if (!iphone) ...[
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: visual.cores.first,
                      minimumSize: const Size.fromHeight(48),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: () =>
                        unawaited(abrirPagamentoDoPlano(context, anual: anual)),
                    icon: const Icon(Icons.payments_rounded, size: 22),
                    label: Text(
                      tr('Pagar agora — PIX ou cartão'),
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 8, top: 2),
                  child: TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(40),
                    ),
                    onPressed: () =>
                        unawaited(IosPaymentsGate.pushEscolhaPlano(context)),
                    icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                    label: Text(
                      tr('Ver planos'),
                      style:
                          TextStyle(fontSize: 13, fontWeight: FontWeight.w900),
                    ),
                  ),
                ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Visual {
  const _Visual(this.titulo, this.icone, this.cores);

  final String titulo;
  final IconData icone;
  final List<Color> cores;

  static _Visual para(int dias, int carencia) {
    if (dias < 0) {
      // Vence no dia D, usa até D+carência, bloqueia em D+carência+1.
      final bloqueioEm = carencia + 1 + dias;
      return _Visual(
        bloqueioEm <= 1
            ? 'Seu plano venceu — bloqueio amanhã'
            : 'Seu plano venceu — bloqueio em $bloqueioEm dias',
        Icons.lock_clock_rounded,
        const [Color(0xFF7F1D1D), Color(0xFFDC2626)],
      );
    }
    if (dias == 0) {
      return const _Visual(
        'Seu plano vence hoje',
        Icons.warning_amber_rounded,
        [Color(0xFFB91C1C), Color(0xFFF97316)],
      );
    }
    if (dias == 1) {
      return const _Visual(
        'Seu plano vence amanhã',
        Icons.hourglass_bottom_rounded,
        [Color(0xFFC2410C), Color(0xFFF59E0B)],
      );
    }
    if (dias <= 3) {
      return _Visual(
        'Seu plano vence em $dias dias',
        Icons.hourglass_top_rounded,
        const [Color(0xFFB45309), Color(0xFFF59E0B)],
      );
    }
    // Marca WisdomApp: azul profundo com dourado.
    return _Visual(
      'Seu plano vence em $dias dias',
      Icons.event_available_rounded,
      const [Color(0xFF0B1F4B), Color(0xFF2D5BFF)],
    );
  }
}
