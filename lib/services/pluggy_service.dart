import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../screens/pluggy_connect_webview_screen.dart';
import '../utils/pluggy_web_open.dart';
import 'functions_service.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// Integração **Pluggy** no app.
///
/// **Nunca** armazene `Client ID` / `Client Secret` no Flutter. A autenticação na API Pluggy
/// (`POST https://api.pluggy.ai/auth` + `POST /connect_token`) fica na **Cloud Function**
/// `ctCreatePluggyConnectToken`, que lê credenciais de `app_config/pluggy` (painel Admin).
///
/// Este serviço apenas obtém o **connect token** já gerado no servidor e abre o widget na WebView.
class PluggyService {
  PluggyService._();
  static final PluggyService instance = PluggyService._();

  final FunctionsService _functions = FunctionsService();

  /// Obtém o connect token (accessToken) via Callable — equivalente seguro a chamar o backend.
  Future<String?> getConnectToken({String? redirectUri}) async {
    final map = await _functions.createPluggyConnectToken(redirectUri: redirectUri);
    if (map['ok'] == true) {
      final t = (map['accessToken'] ?? map['connectToken'] ?? '').toString().trim();
      if (t.isNotEmpty) return t;
    }
    return null;
  }

  /// Abre o **Pluggy Connect** em WebView (CDN oficial). Retorna `null` se não houver token.
  Future<Map<String, dynamic>?> openConnectWebView(
    BuildContext context, {
    String? redirectUri,
    bool? includeSandbox,
  }) async {
    final map = await _functions.createPluggyConnectToken(redirectUri: redirectUri);
    final ok = map['ok'] == true;
    final token = (map['accessToken'] ?? map['connectToken'] ?? '').toString().trim();
    if (!ok || token.isEmpty) {
      if (context.mounted) {
        final msg = (map['message'] ?? 'Pluggy não configurado ou sem permissão.')
            .toString();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(trv(msg))),
        );
      }
      return null;
    }
    final sandbox = includeSandbox ?? (map['includeSandbox'] == true);
    if (!context.mounted) return null;
    return openConnectWithToken(context, token: token, includeSandbox: sandbox);
  }

  /// Abre o widget com um connect token JÁ gerado no servidor — usado pelos
  /// fluxos que filtram a instituição (ex.: conta Mercado Pago do Financeiro,
  /// `ctMpOpenFinanceIniciar`). [extraOptions]: `connectorIds`,
  /// `selectedConnectorId`, `updateItem` (docs.pluggy.ai).
  Future<Map<String, dynamic>?> openConnectWithToken(
    BuildContext context, {
    required String token,
    bool includeSandbox = false,
    Map<String, dynamic>? extraOptions,
    String? titulo,
  }) async {
    final sandbox = includeSandbox;
    if (kIsWeb) {
      final c = Completer<Map<String, dynamic>?>();
      var webWindowOpened = false;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        useRootNavigator: true,
        builder: (dctx) {
          return PopScope(
            onPopInvokedWithResult: (bool didPop, Object? r) {
              if (didPop && !webWindowOpened && !c.isCompleted) c.complete(null);
            },
            child: AlertDialog(
              title: Text(titulo ?? 'Conexão bancária (navegador)'),
              content: Text(
                tr('Abriremos uma janela segura do Pluggy. Conclua a ligação ao banco nessa janela. '
                'Se a janela for bloqueada, permita popups para este site na barra de endereço e tente de novo.'),
              ),
              actions: [
                TextButton(
                  onPressed: () {
                    if (!c.isCompleted) c.complete(null);
                    Navigator.of(dctx).pop();
                  },
                  child: Text(tr('Cancelar')),
                ),
                FilledButton(
                  onPressed: () {
                    final opened = startPluggyConnectInWebPopup(
                      token,
                      sandbox,
                      extraOptions: extraOptions,
                      onDone: (m) {
                        if (!c.isCompleted) c.complete(m);
                      },
                    );
                    if (opened) {
                      webWindowOpened = true;
                      Navigator.of(dctx).pop();
                    } else if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            tr('A janela foi bloqueada. Permita popups para este site e tente de novo.'),
                          ),
                        ),
                      );
                    }
                  },
                  child: Text(tr('Abrir janela')),
                ),
              ],
            ),
          );
        },
      );
      return c.future;
    }

    return Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => PluggyConnectWebViewScreen(
          connectToken: token,
          includeSandbox: sandbox,
          extraOptions: extraOptions,
        ),
      ),
    );
  }
}
