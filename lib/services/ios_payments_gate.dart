import 'dart:async';
import 'dart:io' show Platform;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:flutter/material.dart';

import '../widgets/renovacao_ios_info.dart';

/// Pagamento do plano por plataforma (dono, 18/12/2026 — Apple 3.1.1).
///
/// O WisdomApp é de PESSOA FÍSICA: não tem a exceção 3.1.3(c). No **iPhone
/// nativo** não pode haver tela de planos, preço, checkout, botão de pagar
/// nem link/site para comprar. A renovação vai PELO SERVIDOR: o app pede
/// (`ctLinkPagamentoEnviar`) e o usuário recebe no e-mail o link do checkout
/// (o mesmo do Android e da web). **Android e web** seguem com tudo.
///
/// Chave no servidor `config/pagamento_externo` → `{ios: false, android:
/// true, web: true}`. Se um dia a Apple liberar (entitlement de link externo
/// do Brasil), o master grava `ios: true` e o iPhone passa a ter os botões
/// sem app novo. Até ler o servidor vale o padrão (iPhone sem botão).
class IosPaymentsGate {
  IosPaymentsGate._();

  static bool _initialized = false;

  static const String docChaveServidor = 'config/pagamento_externo';
  static bool _iosLiberado = false;
  static bool _androidLiberado = true;
  static bool _webLiberado = true;

  /// Avisa as telas abertas quando a chave do servidor chega/muda.
  static final ValueNotifier<int> chaveServidorMudou = ValueNotifier<int>(0);

  /// `--dart-define=WIS_SIMULAR_IOS=true` — prévia web/teste do iPhone.
  static const bool _simularIos = bool.fromEnvironment('WIS_SIMULAR_IOS');

  /// Só para teste de widget: força a plataforma (null = a real).
  @visibleForTesting
  static bool? simularIosParaTeste;

  static bool get isIosNative {
    if (simularIosParaTeste != null) return simularIosParaTeste!;
    if (_simularIos) return true;
    if (kIsWeb) return false;
    try {
      return Platform.isIOS;
    } catch (_) {
      return false;
    }
  }

  static bool get _pagamentoBloqueado {
    if (isIosNative) return !_iosLiberado;
    if (kIsWeb) return !_webLiberado;
    try {
      if (Platform.isAndroid) return !_androidLiberado;
    } catch (_) {}
    return false;
  }

  /// Esta plataforma pode mostrar planos, preços, checkout e botões de pagar.
  static bool get paymentsAllowed => !_pagamentoBloqueado;

  /// `true` no iPhone nativo (salvo a chave do servidor): esconder tudo de compra.
  static bool get shouldHidePayments => _pagamentoBloqueado;

  /// Lê a chave por plataforma (nunca lança; sem rede fica o padrão).
  static Future<void> carregarChaveServidor() async {
    try {
      final snap = await FirebaseFirestore.instance
          .doc(docChaveServidor)
          .get()
          .timeout(const Duration(seconds: 8));
      final d = snap.data() ?? const <String, dynamic>{};
      bool b(String k, bool padrao) => d[k] is bool ? d[k] as bool : padrao;
      final ios = b('ios', false);
      final android = b('android', true);
      final web = b('web', true);
      final mudou = ios != _iosLiberado ||
          android != _androidLiberado ||
          web != _webLiberado;
      _iosLiberado = ios;
      _androidLiberado = android;
      _webLiberado = web;
      if (mudou) chaveServidorMudou.value++;
    } catch (_) {
      // segue com o padrão
    }
  }

  static Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    unawaited(carregarChaveServidor());
  }

  /// Rotas de plano/pagamento: no iPhone viram a tela neutra de renovação.
  static bool isPlanPurchasePath(String path) {
    if (!_pagamentoBloqueado) return false;
    final low = path.toLowerCase().split('?').first;
    return const {
      '/escolha-plano',
      '/checkout',
      '/premium-pro-paywall',
      '/planos',
      '/login-para-plano',
      '/payment',
    }.contains(low);
  }

  /// Compatibilidade: antes abria o site no Safari. No iPhone NÃO abre nada
  /// (link para comprar = Apple 3.1.1); a renovação vai pelo e-mail.
  static Future<bool> openReaderPlansInSafari({String source = 'ios_app'}) async {
    return false;
  }

  /// Abre os planos (Android/web) ou, no iPhone, a tela neutra de renovação
  /// (sem preço, botão nem link — pede o envio do e-mail sozinha).
  static Future<void> pushEscolhaPlano(BuildContext context) async {
    if (!context.mounted) return;
    if (_pagamentoBloqueado) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const RenovacaoIosInfoPage()),
      );
      return;
    }
    await Navigator.of(context).pushNamed('/escolha-plano');
  }
}
