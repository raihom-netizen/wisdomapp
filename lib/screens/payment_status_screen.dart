import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../services/functions_service.dart';
import '../utils/navigator_safe_pop.dart';
import '../widgets/checkout_embed_web.dart';
import 'planos/planos_page.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';
import '../services/ios_payments_gate.dart';
import '../widgets/renovacao_ios_info.dart';

/// Checkout em tela cheia, dentro do app (padrão Controle Total):
/// - **PIX**: QR code + copia e cola aqui; a tela confirma sozinha quando o
///   servidor grava `lastPaymentDate` (webhook) e também confere de tempos em
///   tempos pelo `ctCheckMyPayment`.
/// - **Cartão**: Checkout do Mercado Pago num WebView (app) / iframe (web) —
///   nada de abrir navegador ou outro app. O retorno (`/payment?status=`) é
///   interceptado aqui.
///
/// Valor e ativação do plano ficam no servidor (`ctCreateMpPixPayment`,
/// `ctCreateMpCheckout` e webhook) — o app não grava plano/licença.
class CheckoutScreen extends StatefulWidget {
  final String? initialPlanCode;

  /// Documento em `promotions/{id}` — enviado ao MP em metadata; webhook aplica duração e estoque.
  final String? initialPromoId;

  /// 'pix' = gera PIX e mostra código para copiar; 'cartao' = abre checkout em WebView no app.
  final String? paymentMethod;

  const CheckoutScreen({super.key, this.initialPlanCode, this.initialPromoId, this.paymentMethod});
  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

/// Domínio do `back_urls` da preferência (`APP_DOMAIN` em functions/index.js).
const String _kRetornoHost = 'wisdomapp-b9e98.web.app';

class _CheckoutScreenState extends State<CheckoutScreen> {
  late String _planCode;
  String? _promoId;
  String? _error;
  // Pix
  String? _pixCode;
  String? _pixQrBase64;

  /// Valor enviado ao Mercado Pago (retorno da function — confere promo vs plano).
  double? _pixAmountBrl;
  // Cartão
  String? _checkoutUrl;
  WebViewController? _web;
  bool _webCarregando = true;

  /// Retorno do cartão «pendente» (ex.: em análise).
  bool _cartaoPendente = false;

  // ── Confirmação automática ───────────────────────────────────────────
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _confirmacao;
  bool _baseLida = false;
  Object? _ultimoPagamentoAntes;
  bool _pago = false;
  bool _conferindo = false;
  Timer? _poll;
  int _pollVezes = 0;

  String get _metodo => (widget.paymentMethod ?? '').toLowerCase();

  @override
  void initState() {
    super.initState();
    final code = (widget.initialPlanCode ?? '').trim().toLowerCase();
    if (code == 'premium_monthly' || code == 'premium_annual') {
      _planCode = code;
    } else {
      _planCode = 'premium_monthly';
    }
    _promoId = widget.initialPromoId?.trim();
    if (kIsWeb && (_promoId == null || _promoId!.isEmpty)) {
      final q = Uri.base.queryParameters['promo']?.trim();
      if (q != null && q.isNotEmpty) _promoId = q;
    }
    if (_metodo == 'pix') {
      _gerarPix();
    } else if (_metodo == 'cartao') {
      _abrirCheckoutCartao();
    }
  }

  @override
  void dispose() {
    _confirmacao?.cancel();
    _poll?.cancel();
    super.dispose();
  }

  void _escutarConfirmacao() {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || uid.isEmpty || _confirmacao != null) return;
    _confirmacao = FirebaseFirestore.instance.doc('users/$uid').snapshots().listen((d) {
      final v = (d.data() ?? const {})['lastPaymentDate'];
      final marca = v is Timestamp ? v.millisecondsSinceEpoch : v?.toString();
      if (!_baseLida) {
        _baseLida = true;
        _ultimoPagamentoAntes = marca;
        return;
      }
      if (marca != null && marca != _ultimoPagamentoAntes) _confirmado();
    }, onError: (_) {});
  }

  /// Confere o PIX no Mercado Pago a cada 12 s por ~6 min (o webhook costuma
  /// chegar antes; isto cobre o caso de webhook atrasado).
  void _iniciarConferenciaPeriodica() {
    _poll?.cancel();
    _pollVezes = 0;
    _poll = Timer.periodic(const Duration(seconds: 12), (t) async {
      if (!mounted || _pago || _pollVezes >= 30) {
        t.cancel();
        return;
      }
      _pollVezes++;
      try {
        final r = await FunctionsService().checkMyPayment();
        if (r['status'] == 'approved' || r['activated'] == true) _confirmado();
      } catch (_) {}
    });
  }

  void _confirmado() {
    if (!mounted || _pago) return;
    HapticFeedback.mediumImpact();
    setState(() => _pago = true);
    _confirmacao?.cancel();
    _confirmacao = null;
    _poll?.cancel();
  }

  Future<void> _jaPaguei() async {
    if (_conferindo) return;
    setState(() => _conferindo = true);
    try {
      final r = await FunctionsService().checkMyPayment();
      if (!mounted) return;
      if (r['status'] == 'approved' || r['activated'] == true) {
        _confirmado();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(tr('Ainda não chegou a confirmação do banco. Assim que chegar, esta tela avisa sozinha.')),
        ));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(tr('Não consegui conferir agora. A confirmação chega sozinha em instantes.')),
        ));
      }
    } finally {
      if (mounted) setState(() => _conferindo = false);
    }
  }

  Future<void> _gerarPix() async {
    setState(() {
      _error = null;
      _pixCode = null;
    });
    try {
      final res = await FunctionsService().createPixPayment(plan: _planCode, promoId: _promoId);
      final code = (res['qr_code'] ?? res['ticket_url'] ?? '').toString();
      if (code.isEmpty) throw Exception('Código PIX não retornado');
      if (!mounted) return;
      final rawAmt = res['transaction_amount'];
      double? amt;
      if (rawAmt is num) {
        amt = rawAmt.toDouble();
      } else if (rawAmt != null) {
        amt = double.tryParse(rawAmt.toString().replaceAll(',', '.'));
      }
      setState(() {
        _pixCode = code;
        _pixQrBase64 = res['qr_code_base64']?.toString();
        _pixAmountBrl = amt;
      });
      _escutarConfirmacao();
      _iniciarConferenciaPeriodica();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        FocusManager.instance.primaryFocus?.unfocus();
      });
    } catch (e) {
      if (mounted) setState(() => _error = _extractError(e));
    }
  }

  String _extractError(dynamic e) {
    if (e is FirebaseFunctionsException) {
      final msg = (e.message ?? e.code).toString();
      if (msg.isNotEmpty) return msg;
    }
    final s = e.toString().replaceFirst(RegExp(r'^Exception:?\s*'), '');
    return s.isNotEmpty ? s : 'Erro ao processar pagamento. Tente novamente.';
  }

  /// `https://wisdomapp-b9e98.web.app/payment?status=...` → trata aqui mesmo.
  bool _tratarRetorno(String url) {
    final u = Uri.tryParse(url);
    if (u == null || u.host != _kRetornoHost || !u.path.startsWith('/payment')) return false;
    final st = (u.queryParameters['status'] ?? u.queryParameters['collection_status'] ?? '').toLowerCase();
    if (!mounted) return true;
    if (st == 'success' || st == 'approved') {
      _confirmado();
    } else if (st == 'pending' || st == 'in_process') {
      setState(() {
        _checkoutUrl = null;
        _web = null;
        _cartaoPendente = true;
      });
    } else {
      setState(() {
        _checkoutUrl = null;
        _web = null;
        _error = 'O pagamento no cartão não foi aprovado. Tente outro cartão ou pague com PIX.';
      });
    }
    return true;
  }

  WebViewController _criarWebView(String url) {
    return WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(NavigationDelegate(
        onPageStarted: (_) {
          if (mounted) setState(() => _webCarregando = true);
        },
        onPageFinished: (_) {
          if (mounted) setState(() => _webCarregando = false);
        },
        onNavigationRequest: (req) {
          if (_tratarRetorno(req.url)) return NavigationDecision.prevent;
          final scheme = Uri.tryParse(req.url)?.scheme.toLowerCase() ?? '';
          // Não deixa o Mercado Pago abrir o app dele nem outro navegador.
          if (scheme != 'http' && scheme != 'https' && scheme != 'about' && scheme != 'data') {
            return NavigationDecision.prevent;
          }
          return NavigationDecision.navigate;
        },
      ))
      ..loadRequest(Uri.parse(url));
  }

  Future<void> _abrirCheckoutCartao() async {
    setState(() {
      _error = null;
      _checkoutUrl = null;
      _cartaoPendente = false;
    });
    try {
      final res = await FunctionsService().createCheckout(plan: _planCode, promoId: _promoId);
      final url = (res['init_point'] ?? res['sandbox_init_point'] ?? '').toString();
      if (url.isEmpty) throw Exception('Link de pagamento não disponível');
      if (!mounted) return;
      setState(() {
        _checkoutUrl = url;
        _web = kIsWeb ? null : _criarWebView(url);
        _webCarregando = true;
      });
      _escutarConfirmacao();
    } catch (e) {
      if (mounted) setState(() => _error = _extractError(e));
    }
  }

  // ── Telas ────────────────────────────────────────────────────────────
  static const _fundo = Color(0xFF071330);
  static const _cartaoFundo = Color(0xFF0F1E45);

  Scaffold _base({required String titulo, required Widget corpo, List<Color>? cores}) {
    return Scaffold(
      backgroundColor: _fundo,
      appBar: wisdomPlanoAppBar(
        context,
        titulo: titulo,
        cores: cores ?? WisdomPlanoCores.barra,
        aoRetornar: () {
          FocusManager.instance.primaryFocus?.unfocus();
          popOrGoHome(context);
        },
      ),
      body: SafeArea(child: corpo),
    );
  }

  Widget _icone(IconData i, List<Color> cores, {double tam = 80}) {
    return Center(
      child: Container(
        width: tam,
        height: tam,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: cores),
          boxShadow: [
            BoxShadow(color: cores.first.withValues(alpha: 0.4), blurRadius: 22, offset: const Offset(0, 10)),
          ],
        ),
        child: Icon(i, size: tam * 0.5, color: Colors.white),
      ),
    );
  }

  Widget _botao({
    required String texto,
    required IconData icone,
    required VoidCallback? onPressed,
    List<Color> cores = WisdomPlanoCores.ouro,
    Color corTexto = WisdomPlanoCores.navy,
    Key? key,
  }) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: LinearGradient(colors: cores),
        boxShadow: [
          BoxShadow(color: cores.last.withValues(alpha: 0.35), blurRadius: 16, offset: const Offset(0, 8)),
        ],
      ),
      child: FilledButton.icon(
        key: key,
        onPressed: onPressed,
        icon: Icon(icone),
        label: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(trv(texto), maxLines: 1, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
        ),
        style: FilledButton.styleFrom(
          backgroundColor: Colors.transparent,
          disabledBackgroundColor: Colors.transparent,
          foregroundColor: corTexto,
          disabledForegroundColor: corTexto.withValues(alpha: 0.6),
          shadowColor: Colors.transparent,
          padding: const EdgeInsets.symmetric(vertical: 16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
      ),
    );
  }

  Widget _telaPago() {
    return _base(
      titulo: tr('Pagamento confirmado'),
      cores: const [Color(0xFF15803D), Color(0xFF059669)],
      corpo: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(28),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _icone(Icons.check_rounded, const [Color(0xFF22C55E), Color(0xFF059669)], tam: 96),
              const SizedBox(height: 22),
              Text(tr('Pagamento confirmado!'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900)),
              const SizedBox(height: 8),
              Text(tr('Seu WISDOMAPP Premium está ativo (ou é liberado em instantes). Obrigado!'),
                  textAlign: TextAlign.center, style: TextStyle(color: Colors.white70, fontSize: 15, height: 1.35)),
              const SizedBox(height: 26),
              _botao(
                key: const ValueKey('checkout_pago_continuar'),
                texto: 'Continuar',
                icone: Icons.arrow_forward_rounded,
                onPressed: () => Navigator.of(context).pushNamedAndRemoveUntil('/', (r) => false),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _telaCartao() {
    return _base(
      titulo: tr('Pagamento com cartão'),
      cores: WisdomPlanoCores.cartao,
      corpo: Stack(
        children: [
          Positioned.fill(
            child: kIsWeb
                ? buildCheckoutEmbed(_checkoutUrl!)
                : (_web == null ? const SizedBox.shrink() : WebViewWidget(controller: _web!)),
          ),
          if (!kIsWeb && _webCarregando)
            const Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: LinearProgressIndicator(minHeight: 3, color: WisdomPlanoCores.gold),
            ),
        ],
      ),
    );
  }

  Widget _telaCartaoPendente() {
    return _base(
      titulo: tr('Pagamento em análise'),
      corpo: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _icone(Icons.hourglass_top_rounded, WisdomPlanoCores.ouro),
              const SizedBox(height: 18),
              Text(tr('Pagamento em análise'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900)),
              const SizedBox(height: 8),
              Text(
                tr('O Mercado Pago está analisando o pagamento. Assim que for aprovado, esta tela avisa sozinha e o plano é liberado.'),
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white70, fontSize: 14, height: 1.4),
              ),
              const SizedBox(height: 22),
              const Center(child: CircularProgressIndicator(color: WisdomPlanoCores.gold)),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _telaPix() {
    final amt = _pixAmountBrl;
    final amtLabel = amt != null ? 'R\$ ${amt.toStringAsFixed(2).replaceAll('.', ',')}' : null;
    final qr = _pixQrBase64;
    Uint8List? qrBytes;
    if (qr != null && qr.isNotEmpty) {
      try {
        qrBytes = base64Decode(qr);
      } catch (_) {}
    }
    return _base(
      titulo: tr('Pagar com PIX'),
      cores: const [WisdomPlanoCores.navy, Color(0xFF0D9488)],
      corpo: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: _cartaoFundo,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(color: WisdomPlanoCores.gold.withValues(alpha: 0.5)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(colors: WisdomPlanoCores.pix),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: const Icon(Icons.pix_rounded, color: Colors.white),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              trv('WISDOMAPP Premium · ${_planCode == 'premium_annual' ? 'Anual' : 'Mensal'}'),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w900),
                            ),
                          ),
                          if (amtLabel != null) ...[
                            const SizedBox(width: 8),
                            Text(trv(amtLabel),
                                style: const TextStyle(
                                    color: WisdomPlanoCores.goldLight, fontSize: 18, fontWeight: FontWeight.w900)),
                          ],
                        ],
                      ),
                      const SizedBox(height: 16),
                      if (qrBytes != null)
                        Center(
                          child: Container(
                            padding: const EdgeInsets.all(14),
                            decoration:
                                BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
                            child: Image.memory(qrBytes, width: 230, height: 230, fit: BoxFit.contain),
                          ),
                        ),
                      const SizedBox(height: 12),
                      Text(
                        tr('Abra o app do seu banco, escolha PIX › Ler QR code, ou copie o código abaixo (copia e cola).'),
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white70, fontSize: 13.5, height: 1.4),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: _cartaoFundo,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFF14B8A6).withValues(alpha: 0.5)),
                  ),
                  child: Text(
                    trv(_pixCode!),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 12, fontFamily: 'monospace'),
                  ),
                ),
                const SizedBox(height: 14),
                _botao(
                  key: const ValueKey('checkout_pix_copiar'),
                  texto: 'Copiar código PIX',
                  icone: Icons.copy_rounded,
                  cores: WisdomPlanoCores.pix,
                  corTexto: Colors.white,
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: _pixCode ?? ''));
                    FocusManager.instance.primaryFocus?.unfocus();
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                      behavior: SnackBarBehavior.floating,
                      content: Text(tr('Código PIX copiado. Cole no app do seu banco.')),
                    ));
                  },
                ),
                const SizedBox(height: 12),
                _botao(
                  key: const ValueKey('checkout_pix_ja_paguei'),
                  texto: trv(_conferindo ? 'Conferindo…' : 'Já paguei'),
                  icone: Icons.verified_rounded,
                  onPressed: _conferindo ? null : _jaPaguei,
                ),
                const SizedBox(height: 18),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2, color: WisdomPlanoCores.goldLight),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        tr('Aguardando a confirmação do banco — esta tela avisa sozinha.'),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 12.5),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _telaErro() {
    final cartao = _metodo == 'cartao';
    return _base(
      titulo: cartao ? 'Pagamento com cartão' : 'PIX',
      corpo: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _icone(cartao ? Icons.credit_card_off_rounded : Icons.error_outline_rounded,
                    const [Color(0xFFEF4444), Color(0xFFB91C1C)]),
                const SizedBox(height: 16),
                Text(trv(_error!),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 15, height: 1.35)),
                if (cartao) ...[
                  const SizedBox(height: 8),
                  Text(
                    tr('Se o banco recusar, use PIX ou tente outro cartão.'),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white54, fontSize: 13),
                  ),
                ],
                const SizedBox(height: 24),
                _botao(
                  texto: 'Tentar novamente',
                  icone: Icons.refresh_rounded,
                  onPressed: cartao ? _abrirCheckoutCartao : _gerarPix,
                ),
                if (cartao) ...[
                  const SizedBox(height: 12),
                  _botao(
                    texto: 'Pagar com PIX',
                    icone: Icons.pix_rounded,
                    cores: WisdomPlanoCores.pix,
                    corTexto: Colors.white,
                    onPressed: () => Navigator.of(context).pushReplacement(MaterialPageRoute<void>(
                      builder: (_) => CheckoutScreen(
                        initialPlanCode: _planCode,
                        initialPromoId: _promoId,
                        paymentMethod: 'pix',
                      ),
                    )),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Apple 3.1.1 (18/12/2026): no iPhone nada de planos/preço/checkout.
    if (IosPaymentsGate.shouldHidePayments) return const RenovacaoIosInfoPage();
    // Rota `/checkout` sem método: a tela de planos moderna.
    if (_metodo != 'pix' && _metodo != 'cartao') {
      return PlanosPage(promoId: _promoId);
    }
    if (_pago) return _telaPago();
    if (_checkoutUrl != null) return _telaCartao();
    if (_cartaoPendente) return _telaCartaoPendente();
    if (_pixCode != null) return _telaPix();
    if (_error != null) return _telaErro();
    return _base(
      titulo: _metodo == 'cartao' ? tr('Pagamento com cartão') : tr('Pagar com PIX'),
      corpo: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: WisdomPlanoCores.gold),
            SizedBox(height: 16),
            Text(tr('Gerando pagamento seguro…'), style: TextStyle(color: Colors.white70)),
          ],
        ),
      ),
    );
  }
}
