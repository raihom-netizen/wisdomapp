import 'package:cloud_firestore/cloud_firestore.dart';

/// Liga/desliga a rede do Firestore SEM o efeito colateral do SDK web
/// (porte do Gestão YAHWEH, 29/11/2026).
///
/// CAUSA RAIZ do «INTERNAL ASSERTION FAILED (ID: ca9)»: `enableNetwork()` com a
/// rede JÁ ligada reinicia o canal Listen aberto sem fechá-lo — o SDK abre um
/// SEGUNDO canal e o contador de respostas do alvo fica negativo (ca9); a fila
/// do SDK morre (b815) e aparece «A conexão com o banco travou».
///
/// Regra: nunca chamar `enableNetwork()` / `disableNetwork()` direto — usar
/// [religar] / [desligar]. [religar] só age se a rede foi desligada por aqui.
class FirestoreNetworkToggle {
  FirestoreNetworkToggle._();

  static bool _desligadaPeloApp = false;

  static bool get desligadaPeloApp => _desligadaPeloApp;

  static Future<void> desligar([FirebaseFirestore? fs]) async {
    await (fs ?? FirebaseFirestore.instance).disableNetwork();
    _desligadaPeloApp = true;
  }

  /// No-op quando a rede já está ligada (o caso normal).
  static Future<void> religar([FirebaseFirestore? fs]) async {
    if (!_desligadaPeloApp) return;
    await (fs ?? FirebaseFirestore.instance).enableNetwork();
    _desligadaPeloApp = false;
  }
}
