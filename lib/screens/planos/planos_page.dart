import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../../models/landing_public_content.dart';
import '../../models/user_profile.dart';
import '../../services/mp_checkout_pricing_service.dart';
import '../../theme/app_colors.dart';
import '../../theme/theme_context.dart';
import '../../utils/navigator_safe_pop.dart';
import '../../widgets/plan_change_acknowledgment_card.dart';
import '../../widgets/plan_change_contract_sheet.dart';
import '../payment_status_screen.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';
import 'package:controle_total_premium/l10n/traducao_conteudo.dart';
import '../../services/ios_payments_gate.dart';
import '../../widgets/renovacao_ios_info.dart';

/// Identidade WISDOMAPP nas telas de plano/pagamento (azul-marinho + dourado).
class WisdomPlanoCores {
  WisdomPlanoCores._();

  static const Color navy = AppColors.deepBlueDark;
  static const Color navyMid = AppColors.deepBlue;
  static const Color navyLight = Color(0xFF1E3A8A);
  static const Color gold = Color(0xFFD4A017);
  static const Color goldLight = Color(0xFFF5C451);

  static const List<Color> barra = [navy, navyMid, navyLight];
  static const List<Color> ouro = [goldLight, gold];
  static const List<Color> pix = [Color(0xFF14B8A6), Color(0xFF0D9488)];
  static const List<Color> cartao = [Color(0xFF2D5BFF), Color(0xFF122B6B)];
}

/// Barra de topo padrão (Controle Total): «Retornar» à esquerda + título.
PreferredSizeWidget wisdomPlanoAppBar(
  BuildContext context, {
  required String titulo,
  List<Color> cores = WisdomPlanoCores.barra,
  VoidCallback? aoRetornar,
  Key? chaveRetornar,
}) {
  return AppBar(
    foregroundColor: Colors.white,
    backgroundColor: cores.first,
    elevation: 0,
    automaticallyImplyLeading: false,
    leadingWidth: 118,
    leading: TextButton.icon(
      key: chaveRetornar,
      onPressed: aoRetornar ?? () => popOrGoHome(context),
      style: TextButton.styleFrom(foregroundColor: Colors.white),
      icon: const Icon(Icons.arrow_back_rounded),
      label: Text(tr('Retornar'), style: TextStyle(fontWeight: FontWeight.w800)),
    ),
    titleSpacing: 0,
    title: Text(
      trc(titulo),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(fontWeight: FontWeight.w900),
    ),
    flexibleSpace: DecoratedBox(
      decoration: BoxDecoration(gradient: LinearGradient(colors: cores)),
    ),
  );
}

String _brl(double v) => MpCheckoutPricingSnapshot.formatBrl(v);

String _dmy(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

/// Parcelas do cartão no Premium anual (espelho de `maxInstallmentsForMpPreference`
/// no servidor — quem decide de fato é a preferência criada lá).
const int kParcelasCartaoAnual = 6;

/// Promoção carregada de `promotions/{id}` (só leitura — o servidor confere tudo).
class PlanoPromo {
  const PlanoPromo({
    required this.id,
    required this.titulo,
    required this.precoBrl,
    required this.dias,
    required this.restam,
    required this.anual,
  });

  final String id;
  final String titulo;
  final double? precoBrl;
  final int dias;
  final int restam;
  final bool anual;

  static PlanoPromo fromDoc(String id, Map<String, dynamic> m) {
    final total = (m['quantityTotal'] as num?)?.toInt() ?? 0;
    final sold = (m['quantitySold'] as num?)?.toInt() ?? 0;
    final pc = (m['planCode'] ?? 'premium_monthly').toString().toLowerCase();
    final pb = m['priceBrl'];
    return PlanoPromo(
      id: id,
      titulo: (m['title'] ?? 'Promoção').toString(),
      precoBrl: pb is num ? pb.toDouble() : null,
      dias: (m['durationDays'] as num?)?.toInt() ?? 30,
      restam: total - sold,
      anual: pc.contains('annual') || pc.contains('yearly'),
    );
  }
}

/// Abre o pagamento do Premium em tela cheia (resumo, Mensal × Anual, PIX ou
/// cartão e um botão só). Usado pela tela de planos e pela licença vencida.
Future<void> abrirPagamentoDoPlano(
  BuildContext context, {
  bool anual = true,
  PlanoPromo? promo,
}) async {
  if (IosPaymentsGate.shouldHidePayments) {
    await IosPaymentsGate.pushEscolhaPlano(context);
    return;
  }
  MpCheckoutPricingSnapshot precos;
  try {
    final s = await FirebaseFirestore.instance
        .doc('app_config/mp_checkout_prices')
        .get()
        .timeout(const Duration(seconds: 6));
    precos = MpCheckoutPricingSnapshot.fromFirestore(s.data());
  } catch (_) {
    // Só exibição: o valor cobrado é sempre o do servidor.
    precos = MpCheckoutPricingSnapshot.defaults();
  }
  if (!context.mounted) return;
  await Navigator.of(context).push(MaterialPageRoute<void>(
    fullscreenDialog: true,
    builder: (_) => PagamentoPlanoPage(precos: precos, anual: promo?.anual ?? anual, promo: promo),
  ));
}

/// «Planos» — tela cheia no padrão Controle Total: plano atual, Mensal × Anual,
/// cards com comparativo e pagamento (PIX/cartão) dentro do app.
class PlanosPage extends StatefulWidget {
  const PlanosPage({super.key, this.promoId, this.abrirPagamentoAoCarregarPromo = false});

  /// `promotions/{id}` (link `?promo=` ou argumento da rota).
  final String? promoId;

  /// Link de divulgação: ao carregar a promoção, já abre o pagamento.
  final bool abrirPagamentoAoCarregarPromo;

  @override
  State<PlanosPage> createState() => _PlanosPageState();
}

class _PlanosPageState extends State<PlanosPage> {
  bool _anual = true;

  String? _promoId;
  PlanoPromo? _promo;
  bool _promoLoading = false;
  String? _promoError;
  bool _promoAutoAberta = false;

  late final String _uid = FirebaseAuth.instance.currentUser?.uid ?? '';

  late final Stream<Map<String, dynamic>> _perfil = _uid.isEmpty
      ? Stream.value(const <String, dynamic>{})
      : FirebaseFirestore.instance
          .collection('users')
          .doc(_uid)
          .snapshots()
          .map((s) => s.data() ?? const <String, dynamic>{});

  late final Stream<MpCheckoutPricingSnapshot> _precos = MpCheckoutPricingService.watch();

  late final Stream<DocumentSnapshot<Map<String, dynamic>>> _landing =
      FirebaseFirestore.instance.collection('landing_content').doc('main').snapshots();

  @override
  void initState() {
    super.initState();
    var id = widget.promoId?.trim();
    if ((id == null || id.isEmpty) && kIsWeb) {
      id = Uri.base.queryParameters['promo']?.trim();
    }
    if (id != null && id.isNotEmpty) {
      _promoId = id;
      _carregarPromo(id);
    }
  }

  Future<void> _carregarPromo(String id) async {
    setState(() {
      _promoLoading = true;
      _promoError = null;
      _promo = null;
    });
    try {
      final snap = await FirebaseFirestore.instance
          .collection('promotions')
          .doc(id)
          .get()
          .timeout(const Duration(seconds: 15));
      if (!mounted) return;
      final m = snap.data();
      if (!snap.exists || m == null) {
        setState(() {
          _promoError = 'Promoção não encontrada.';
          _promoLoading = false;
        });
        return;
      }
      final promo = PlanoPromo.fromDoc(id, m);
      if (m['active'] == false || promo.restam <= 0) {
        setState(() {
          _promoError = 'Promoção indisponível ou esgotada.';
          _promoLoading = false;
        });
        return;
      }
      setState(() {
        _promo = promo;
        _anual = promo.anual;
        _promoLoading = false;
      });
      if (widget.abrirPagamentoAoCarregarPromo && !_promoAutoAberta) {
        _promoAutoAberta = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) abrirPagamentoDoPlano(context, promo: promo);
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _promoError = e is TimeoutException
            ? 'Não foi possível carregar a promoção agora. Verifique a conexão e tente de novo.'
            : 'Não foi possível carregar a promoção.';
        _promoLoading = false;
      });
    }
  }

  void _escolher(MpCheckoutPricingSnapshot precos, bool anual) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => PagamentoPlanoPage(precos: precos, anual: anual, promo: _promo),
    ));
  }

  @override
  Widget build(BuildContext context) {
    // Apple 3.1.1 (18/12/2026): no iPhone nada de planos/preço/checkout.
    if (IosPaymentsGate.shouldHidePayments) return const RenovacaoIosInfoPage();
    return Scaffold(
      backgroundColor: context.isDarkMode ? context.appScaffold : const Color(0xFFF1F4FA),
      appBar: wisdomPlanoAppBar(context, titulo: tr('Planos WISDOMAPP'), chaveRetornar: const ValueKey('planos_retornar')),
      body: StreamBuilder<Map<String, dynamic>>(
        stream: _perfil,
        builder: (context, perfilSnap) {
          return StreamBuilder<MpCheckoutPricingSnapshot>(
            stream: _precos,
            initialData: MpCheckoutPricingSnapshot.defaults(),
            builder: (context, precoSnap) {
              final precos = precoSnap.data ?? MpCheckoutPricingSnapshot.defaults();
              return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                stream: _landing,
                builder: (context, landSnap) {
                  final landing = LandingPublicContent.fromMap(landSnap.data?.data())
                      .applyPremiumTextsFromCheckoutPricing(precos);
                  final beneficios = landing.divPremiumBeneficiosList.isNotEmpty
                      ? landing.divPremiumBeneficiosList
                      : const [
                          'Finanças, metas e escalas: lançamentos e controles completos',
                          'Gráficos, relatórios e comprovantes',
                          'Gestão completa num só lugar',
                        ];
                  return LayoutBuilder(builder: (context, c) {
                    final largo = c.maxWidth >= 820;
                    return Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1080),
                        child: ListView(
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
                          children: [
                            if (_uid.isNotEmpty) ...[
                              _cardAtual(context, perfilSnap.data ?? const <String, dynamic>{}),
                              const SizedBox(height: 16),
                            ],
                            _bannerPromo(context),
                            if (_promo == null) ...[
                              _seletorPeriodo(context, precos),
                              const SizedBox(height: 16),
                            ],
                            _cards(context, precos, beneficios, largo),
                            const SizedBox(height: 18),
                            if (_promo == null) _comparativo(context, precos),
                            const SizedBox(height: 16),
                            _rodapeInfo(context),
                          ],
                        ),
                      ),
                    );
                  });
                },
              );
            },
          );
        },
      ),
    );
  }

  // ── Plano atual ───────────────────────────────────────────────────────
  Widget _cardAtual(BuildContext context, Map<String, dynamic> dados) {
    final perfil = UserProfile.fromFirestoreMap(_uid, dados);
    final vence = perfil.licenseExpiresAt;
    final pagou = dados['lastPaymentDate'] != null;
    final teste = !pagou && perfil.isNewUserTrial && !perfil.isFree;
    final nome = teste ? 'Teste grátis do Premium' : perfil.planDisplayLabelForUi;
    final vencido = UserProfile.isLicenseExpiredByDate(vence);
    String venceTxt;
    if (vence == null) {
      venceTxt = 'Sem data de vencimento';
    } else if (vencido) {
      venceTxt = 'Venceu em ${_dmy(vence)}';
    } else {
      final hoje = DateTime.now();
      final dias = DateTime(vence.year, vence.month, vence.day)
          .difference(DateTime(hoje.year, hoje.month, hoje.day))
          .inDays;
      venceTxt = 'Vale até ${_dmy(vence)} · ${dias == 1 ? 'falta 1 dia' : 'faltam $dias dias'}';
    }
    return Container(
      key: const ValueKey('planos_atual'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [WisdomPlanoCores.navy, WisdomPlanoCores.navyLight],
        ),
        border: Border.all(color: WisdomPlanoCores.gold.withValues(alpha: 0.45)),
        boxShadow: [
          BoxShadow(
            color: WisdomPlanoCores.navy.withValues(alpha: 0.30),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: WisdomPlanoCores.ouro),
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Icon(Icons.workspace_premium_rounded, color: WisdomPlanoCores.navy, size: 30),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('SEU PLANO ATUAL'),
                  style: TextStyle(
                    color: WisdomPlanoCores.goldLight,
                    fontSize: 12,
                    letterSpacing: 0.8,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  trc(nome),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 2),
                Text(
                  trc(venceTxt),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: vencido ? const Color(0xFFFCA5A5) : Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (teste)
                  Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: Text(
                      tr('Você está testando o Premium. Escolha o plano para continuar depois do teste.'),
                      style: TextStyle(color: Colors.white70, fontSize: 12.5),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── Promoção ──────────────────────────────────────────────────────────
  Widget _bannerPromo(BuildContext context) {
    if (_promoId == null) return const SizedBox.shrink();
    if (_promoLoading) {
      return const Padding(
        padding: EdgeInsets.only(bottom: 16),
        child: Center(
          child: SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 2)),
        ),
      );
    }
    if (_promoError != null) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Material(
          color: Colors.red.shade50,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(trc(_promoError!),
                    textAlign: TextAlign.center, style: TextStyle(color: Colors.red.shade900, fontSize: 13)),
                TextButton.icon(
                  onPressed: () => _carregarPromo(_promoId!),
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: Text(tr('Tentar de novo')),
                  style: TextButton.styleFrom(foregroundColor: Colors.red.shade900),
                ),
              ],
            ),
          ),
        ),
      );
    }
    final p = _promo;
    if (p == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          gradient: const LinearGradient(colors: [Color(0xFF16A34A), Color(0xFF059669)]),
        ),
        child: Row(
          children: [
            const Icon(Icons.local_offer_rounded, color: Colors.white),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(trc(p.titulo),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 15)),
                  const SizedBox(height: 4),
                  Text(
                    tr('Após o pagamento aprovado, sua licença é estendida em {0} dias. Restam {1} vagas.', [p.dias, p.restam]),
                    style: const TextStyle(color: Colors.white, fontSize: 12.5, height: 1.3),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Mensal × Anual ────────────────────────────────────────────────────
  int _economiaPct(MpCheckoutPricingSnapshot p) {
    final cheio = p.premiumMonthly * 12;
    if (cheio <= 0 || p.premiumAnnual >= cheio) return 0;
    return ((1 - p.premiumAnnual / cheio) * 100).round();
  }

  Widget _seletorPeriodo(BuildContext context, MpCheckoutPricingSnapshot precos) {
    final eco = _economiaPct(precos);
    return SegmentedButton<bool>(
      key: const ValueKey('planos_periodo'),
      showSelectedIcon: false,
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith((s) =>
            s.contains(WidgetState.selected) ? WisdomPlanoCores.navyMid : null),
        foregroundColor: WidgetStateProperty.resolveWith((s) =>
            s.contains(WidgetState.selected) ? Colors.white : context.appTextPrimary),
      ),
      segments: [
        ButtonSegment(
          value: false,
          icon: Icon(Icons.calendar_view_month_rounded, size: 18),
          label: Text(tr('Mensal')),
        ),
        ButtonSegment(
          value: true,
          icon: const Icon(Icons.star_rounded, size: 18),
          label: Text(trc(eco > 0 ? tr('Anual · economize {0}%', [eco]) : tr('Anual'))),
        ),
      ],
      selected: {_anual},
      onSelectionChanged: (s) => setState(() => _anual = s.first),
    );
  }

  Widget _cards(BuildContext context, MpCheckoutPricingSnapshot precos, List<String> beneficios, bool largo) {
    final promo = _promo;
    if (promo != null) {
      return _cardPlano(
        context,
        precos,
        anual: promo.anual,
        beneficios: beneficios,
        destaque: true,
        precoOverride: promo.precoBrl,
        periodoOverride: 'promoção · +${promo.dias} dias',
      );
    }
    final mensal = _cardPlano(context, precos, anual: false, beneficios: beneficios, destaque: !_anual);
    final anual = _cardPlano(context, precos, anual: true, beneficios: beneficios, destaque: _anual);
    if (largo) {
      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: mensal),
            const SizedBox(width: 14),
            Expanded(child: anual),
          ],
        ),
      );
    }
    // No celular, o período escolhido vem primeiro.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: _anual
          ? [anual, const SizedBox(height: 14), mensal]
          : [mensal, const SizedBox(height: 14), anual],
    );
  }

  Widget _cardPlano(
    BuildContext context,
    MpCheckoutPricingSnapshot precos, {
    required bool anual,
    required List<String> beneficios,
    required bool destaque,
    double? precoOverride,
    String? periodoOverride,
  }) {
    final preco = precoOverride ?? (anual ? precos.premiumAnnual : precos.premiumMonthly);
    final eq = MpCheckoutPricingSnapshot.premiumAnnualEquivalentMonthlyFloor(precos.premiumAnnual);
    final cores = anual
        ? const [WisdomPlanoCores.navy, WisdomPlanoCores.navyLight]
        : const [Color(0xFF1E3A8A), Color(0xFF2D5BFF)];
    final selo = periodoOverride != null ? 'PROMOÇÃO' : (anual ? 'MELHOR CUSTO' : null);
    return AnimatedContainer(
      key: ValueKey('planos_card_${anual ? 'anual' : 'mensal'}'),
      duration: const Duration(milliseconds: 180),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: cores),
        border: Border.all(
          color: destaque ? WisdomPlanoCores.gold : Colors.white.withValues(alpha: 0.10),
          width: destaque ? 2.6 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: (destaque ? WisdomPlanoCores.gold : cores.first).withValues(alpha: destaque ? 0.35 : 0.22),
            blurRadius: destaque ? 22 : 14,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  anual ? Icons.workspace_premium_rounded : Icons.event_repeat_rounded,
                  color: WisdomPlanoCores.goldLight,
                  size: 26,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  trc('Premium ${anual ? 'Anual' : 'Mensal'}'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w900),
                ),
              ),
              if (selo != null) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(colors: WisdomPlanoCores.ouro),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(trc(selo),
                      style: const TextStyle(
                          color: WisdomPlanoCores.navy, fontSize: 10, fontWeight: FontWeight.w900)),
                ),
              ],
            ],
          ),
          const SizedBox(height: 14),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text.rich(
              TextSpan(children: [
                TextSpan(
                  text: _brl(preco),
                  style: const TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.w900),
                ),
                TextSpan(
                  text: trc(periodoOverride != null ? '  $periodoOverride' : (anual ? ' /ano' : ' /mês')),
                  style: const TextStyle(color: Colors.white70, fontSize: 14, fontWeight: FontWeight.w700),
                ),
              ]),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            trc(periodoOverride != null
                ? 'Valor da promoção conferido pelo servidor no pagamento.'
                : anual
                    ? tr('Equivale a {0}/mês · PIX ou cartão em até {1}x', [_brl(eq), kParcelasCartaoAnual])
                    : tr('30 dias de acesso · PIX ou cartão')),
            style: const TextStyle(color: WisdomPlanoCores.goldLight, fontSize: 12.5, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 12),
          Divider(color: Colors.white.withValues(alpha: 0.18), height: 1),
          const SizedBox(height: 10),
          for (final b in beneficios)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.check_circle_rounded, size: 18, color: WisdomPlanoCores.goldLight),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(trc(b), style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.3)),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            height: 50,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                gradient: destaque ? const LinearGradient(colors: WisdomPlanoCores.ouro) : null,
                color: destaque ? null : Colors.white.withValues(alpha: 0.12),
                border: destaque ? null : Border.all(color: Colors.white.withValues(alpha: 0.35)),
              ),
              child: TextButton(
                key: ValueKey('planos_escolher_${anual ? 'anual' : 'mensal'}'),
                onPressed: () => _escolher(precos, anual),
                style: TextButton.styleFrom(
                  foregroundColor: destaque ? WisdomPlanoCores.navy : Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    trc(periodoOverride != null ? 'Assinar com a promoção' : 'Escolher ${anual ? 'Anual' : 'Mensal'}'),
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Comparativo ───────────────────────────────────────────────────────
  Widget _comparativo(BuildContext context, MpCheckoutPricingSnapshot p) {
    final eq = MpCheckoutPricingSnapshot.premiumAnnualEquivalentMonthlyFloor(p.premiumAnnual);
    final economiaAno = p.premiumMonthly * 12 - p.premiumAnnual;
    final linhas = <List<String>>[
      ['Valor', '${_brl(p.premiumMonthly)}/mês', '${_brl(p.premiumAnnual)}/ano'],
      ['Por mês', _brl(p.premiumMonthly), _brl(eq)],
      ['Em 12 meses', _brl(p.premiumMonthly * 12), _brl(p.premiumAnnual)],
      ['Economia', '—', economiaAno > 0 ? _brl(economiaAno) : '—'],
      ['PIX', 'Sim', 'Sim'],
      ['Cartão', 'Sim', 'Até ${kParcelasCartaoAnual}x'],
      ['Todos os módulos', 'Sim', 'Sim'],
    ];
    final borda = context.appBorderSubtle;
    TextStyle cab(Color c) => TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: c);
    return Container(
      key: const ValueKey('planos_comparativo'),
      decoration: BoxDecoration(
        color: context.appSurface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: borda),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            decoration: const BoxDecoration(gradient: LinearGradient(colors: WisdomPlanoCores.barra)),
            child: Row(
              children: [
                Icon(Icons.compare_arrows_rounded, color: WisdomPlanoCores.goldLight),
                SizedBox(width: 8),
                Expanded(
                  child: Text(tr('Compare: Mensal × Anual'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 15)),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
            child: Row(
              children: [
                const Expanded(flex: 4, child: SizedBox()),
                Expanded(flex: 3, child: Text(tr('Mensal'), textAlign: TextAlign.center, style: cab(context.appTextPrimary))),
                Expanded(
                    flex: 3,
                    child: Text(tr('Anual'), textAlign: TextAlign.center, style: cab(WisdomPlanoCores.gold))),
              ],
            ),
          ),
          for (var i = 0; i < linhas.length; i++)
            Container(
              color: i.isEven ? Colors.transparent : WisdomPlanoCores.navyMid.withValues(alpha: 0.05),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              child: Row(
                children: [
                  Expanded(
                    flex: 4,
                    child: Text(trc(linhas[i][0]),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.w700, color: context.appTextSecondary)),
                  ),
                  Expanded(
                    flex: 3,
                    child: Text(trc(linhas[i][1]),
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: context.appTextPrimary)),
                  ),
                  Expanded(
                    flex: 3,
                    child: Text(trc(linhas[i][2]),
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w900,
                            color: context.isDarkMode ? WisdomPlanoCores.goldLight : WisdomPlanoCores.navyMid)),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 6),
        ],
      ),
    );
  }

  Widget _rodapeInfo(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.lock_rounded, size: 16, color: context.appTextMuted),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            tr('Pagamento seguro pelo Mercado Pago, aqui mesmo no app — sem abrir outra página. '
            'O plano é liberado assim que o pagamento é aprovado. Sem propagandas, limpo e seguro.'),
            style: TextStyle(fontSize: 12, color: context.appTextMuted, height: 1.35),
          ),
        ),
      ],
    );
  }
}

/// Checkout rápido (tela cheia): resumo colorido, Mensal × Anual, forma de
/// pagamento, aceite do termo e um botão só. Quem cobra é a [CheckoutScreen]
/// (callables `ctCreateMpPixPayment` / `ctCreateMpCheckout` — valor no servidor).
class PagamentoPlanoPage extends StatefulWidget {
  const PagamentoPlanoPage({super.key, required this.precos, required this.anual, this.promo});

  final MpCheckoutPricingSnapshot precos;
  final bool anual;
  final PlanoPromo? promo;

  @override
  State<PagamentoPlanoPage> createState() => _PagamentoPlanoPageState();
}

class _PagamentoPlanoPageState extends State<PagamentoPlanoPage> {
  late bool _anual = widget.promo?.anual ?? widget.anual;
  String _metodo = 'pix';
  bool _aceito = false;

  bool get _comPromo => widget.promo != null;

  double get _preco {
    final pp = widget.promo?.precoBrl;
    if (pp != null) return pp;
    return _anual ? widget.precos.premiumAnnual : widget.precos.premiumMonthly;
  }

  String get _planCode => _anual ? 'premium_annual' : 'premium_monthly';

  Future<void> _pagar() async {
    if (!_aceito) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(tr('Marque a confirmação do termo acima para continuar.')),
          action: SnackBarAction(
            label: tr('Ver termo'),
            textColor: WisdomPlanoCores.goldLight,
            onPressed: () => showPlanChangeContractBottomSheet(context),
          ),
        ),
      );
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => CheckoutScreen(
        initialPlanCode: _planCode,
        initialPromoId: widget.promo?.id,
        paymentMethod: _metodo,
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    // Apple 3.1.1 (18/12/2026): no iPhone nada de planos/preço/checkout.
    if (IosPaymentsGate.shouldHidePayments) return const RenovacaoIosInfoPage();
    final cartao = _metodo == 'cartao';
    final parcelas = _comPromo ? 4 : (_anual ? kParcelasCartaoAnual : 6);
    return Scaffold(
      key: const ValueKey('planos_pagamento_tela'),
      backgroundColor: context.isDarkMode ? context.appScaffold : const Color(0xFFF1F4FA),
      appBar: wisdomPlanoAppBar(
        context,
        titulo: tr('Pagamento'),
        chaveRetornar: const ValueKey('planos_pagamento_retornar'),
        aoRetornar: () => Navigator.of(context).maybePop(),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            children: [
              _resumo(context),
              const SizedBox(height: 16),
              if (!_comPromo) ...[
                _seletor(context),
                const SizedBox(height: 18),
              ],
              Text(tr('Como você quer pagar?'),
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: context.appTextPrimary)),
              const SizedBox(height: 10),
              _opcao(
                context,
                chave: 'planos_pagar_pix',
                metodo: 'pix',
                icone: Icons.pix_rounded,
                cores: WisdomPlanoCores.pix,
                titulo: trc(_anual ? 'PIX à vista' : 'PIX'),
                texto: 'Aprovação na hora · QR code ou copia e cola aqui no app',
                valor: _brl(_preco),
              ),
              const SizedBox(height: 10),
              _opcao(
                context,
                chave: 'planos_pagar_cartao',
                metodo: 'cartao',
                icone: Icons.credit_card_rounded,
                cores: WisdomPlanoCores.cartao,
                titulo: tr('Cartão de crédito'),
                texto: trc('Tela segura do Mercado Pago aqui mesmo · até ${parcelas}x (juros do Mercado Pago a partir de 2x)'),
                valor: 'até ${parcelas}x',
              ),
              const SizedBox(height: 18),
              PlanChangeAcknowledgmentCard(
                accepted: _aceito,
                onAcceptedChanged: (v) => setState(() => _aceito = v),
              ),
              const SizedBox(height: 14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.lock_rounded, size: 16, color: context.appTextMuted),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      tr('Pagamento seguro pelo Mercado Pago. O valor é conferido pelo servidor e o plano '
                      'vale assim que o pagamento é aprovado.'),
                      style: TextStyle(fontSize: 12, color: context.appTextMuted, height: 1.3),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: SizedBox(
          height: 58,
          child: Opacity(
            opacity: _aceito ? 1 : 0.6,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                gradient: const LinearGradient(colors: WisdomPlanoCores.ouro),
                boxShadow: [
                  BoxShadow(
                    color: WisdomPlanoCores.gold.withValues(alpha: 0.35),
                    blurRadius: 14,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: TextButton.icon(
                key: const ValueKey('planos_pagar_confirmar'),
                onPressed: _pagar,
                style: TextButton.styleFrom(
                  foregroundColor: WisdomPlanoCores.navy,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                ),
                icon: Icon(cartao ? Icons.credit_card_rounded : Icons.pix_rounded),
                label: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    trc(cartao ? tr('Pagar no cartão (até {0}x)', [parcelas]) : tr('Pagar {0} com PIX', [_brl(_preco)])),
                    maxLines: 1,
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _resumo(BuildContext context) {
    final promo = widget.promo;
    return Container(
      key: const ValueKey('planos_pagamento_resumo'),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [WisdomPlanoCores.navy, WisdomPlanoCores.navyLight],
        ),
        border: Border.all(color: WisdomPlanoCores.gold.withValues(alpha: 0.6), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: WisdomPlanoCores.navy.withValues(alpha: 0.30),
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
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: WisdomPlanoCores.ouro),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(Icons.workspace_premium_rounded, color: WisdomPlanoCores.navy, size: 26),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  trc(promo != null ? promo.titulo : 'WISDOMAPP Premium · ${_anual ? 'Anual' : 'Mensal'}'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              trc('${_brl(_preco)}${promo != null ? '' : (_anual ? '/ano' : '/mês')}'),
              style: const TextStyle(color: Colors.white, fontSize: 34, fontWeight: FontWeight.w900),
            ),
          ),
          Text(
            trc(promo != null
                ? 'Licença estendida em ${promo.dias} dias após a aprovação'
                : _anual
                    ? '12 meses de acesso · equivale a ${_brl(MpCheckoutPricingSnapshot.premiumAnnualEquivalentMonthlyFloor(widget.precos.premiumAnnual))}/mês'
                    : '30 dias de acesso · renova quando você quiser'),
            style: const TextStyle(color: WisdomPlanoCores.goldLight, fontSize: 13, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }

  Widget _seletor(BuildContext context) {
    Widget botao(bool anual, String titulo, String apoio) {
      final sel = _anual == anual;
      return Expanded(
        child: GestureDetector(
          key: ValueKey('planos_pagamento_${anual ? 'anual' : 'mensal'}'),
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _anual = anual),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
            decoration: BoxDecoration(
              color: sel ? WisdomPlanoCores.navyMid : Colors.transparent,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              children: [
                Text(trc(titulo),
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                        color: sel ? Colors.white : context.appTextPrimary)),
                const SizedBox(height: 2),
                Text(trc(apoio),
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: sel ? WisdomPlanoCores.goldLight : context.appTextSecondary)),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: context.appSurface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: WisdomPlanoCores.gold.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: [
          botao(false, 'Mensal', '${_brl(widget.precos.premiumMonthly)}/mês'),
          botao(true, 'Anual', '${_brl(widget.precos.premiumAnnual)}/ano'),
        ],
      ),
    );
  }

  Widget _opcao(
    BuildContext context, {
    required String chave,
    required String metodo,
    required IconData icone,
    required List<Color> cores,
    required String titulo,
    required String texto,
    required String valor,
  }) {
    final sel = _metodo == metodo;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: ValueKey(chave),
        borderRadius: BorderRadius.circular(18),
        onTap: () => setState(() => _metodo = metodo),
        child: Ink(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: sel ? Color.alphaBlend(cores.first.withValues(alpha: 0.10), context.appSurface) : context.appSurface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: sel ? cores.first : context.appBorderSubtle, width: sel ? 2.2 : 1),
          ),
          child: Row(
            children: [
              Container(
                width: 50,
                height: 50,
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: cores),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Icon(icone, color: Colors.white, size: 26),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(trc(titulo),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: context.appTextPrimary)),
                    const SizedBox(height: 2),
                    Text(trc(texto),
                        style: TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.w600, color: context.appTextSecondary)),
                  ],
                ),
              ),
              if (valor.isNotEmpty) ...[
                const SizedBox(width: 8),
                Text(trc(valor), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: cores.first)),
              ],
              const SizedBox(width: 8),
              Icon(
                sel ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                color: sel ? cores.first : context.appTextMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
