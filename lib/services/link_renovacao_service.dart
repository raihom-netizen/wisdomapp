import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../l10n/traducoes.dart';

/// Resultado do pedido das informações de renovação.
class LinkRenovacaoResultado {
  const LinkRenovacaoResultado({
    this.email = false,
    this.jaEnviado = false,
    this.podeRenovar = true,
    this.semEmail = false,
    this.falhou = false,
  });

  final bool email;
  final bool jaEnviado;
  final bool podeRenovar;
  final bool semEmail;
  final bool falhou;

  bool get enviado => email || jaEnviado;

  /// Texto do aviso — SEM preço, botão nem link (Apple 3.1.1).
  String get texto {
    if (!podeRenovar) return tr('A renovação é feita pelo titular da conta.');
    if (semEmail) {
      return tr('Cadastre um e-mail na sua conta para receber as informações de renovação.');
    }
    if (falhou || !enviado) {
      return tr('Não foi possível enviar agora. Tentaremos de novo na próxima vez que você abrir esta tela.');
    }
    return tr('Enviamos as informações de renovação para o seu e-mail.');
  }
}

/// Pede ao servidor o e-mail de renovação (dono, 18/12/2026 — Apple 3.1.1).
///
/// No iPhone o app não mostra preço nem botão de pagar: ao abrir a tela de
/// renovação o app chama `ctLinkPagamentoEnviar` SOZINHO (sem botão «me manda
/// o link») e o servidor manda o link do checkout por e-mail. Uma chamada por
/// sessão do app; o servidor ainda limita a 1 envio por dia.
class LinkRenovacaoService {
  LinkRenovacaoService._();

  static Future<LinkRenovacaoResultado>? _pedido;
  static LinkRenovacaoResultado? ultimo;

  static Future<LinkRenovacaoResultado> enviar() {
    return _pedido ??= _chamar().then((r) {
      ultimo = r;
      if (r.falhou) _pedido = null;
      return r;
    });
  }

  static Future<LinkRenovacaoResultado> _chamar() async {
    try {
      if (FirebaseAuth.instance.currentUser == null) {
        return const LinkRenovacaoResultado(falhou: true);
      }
      final res = await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('ctLinkPagamentoEnviar')
          .call(<String, dynamic>{})
          .timeout(const Duration(seconds: 30));
      final raw = res.data;
      final d = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
      return LinkRenovacaoResultado(
        email: d['email'] == true,
        jaEnviado: d['jaEnviado'] == true,
        podeRenovar: d['podeRenovar'] != false,
        semEmail: d['semEmail'] == true,
        falhou: d['podeRenovar'] != false && d['ok'] != true && d['jaEnviado'] != true && d['semEmail'] != true,
      );
    } catch (_) {
      return const LinkRenovacaoResultado(falhou: true);
    }
  }
}
