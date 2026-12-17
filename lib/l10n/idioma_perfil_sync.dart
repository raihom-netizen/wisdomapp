// Grava o idioma escolhido no perfil (users/{uid}.idioma = 'pt' | 'en' | 'es')
// para o Raio ⚡ e o Telegram responderem no mesmo idioma do app
// (dono, 17/12/2026: «mudança total do app para o idioma escolhido»).
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'idioma_service.dart';

class IdiomaPerfilSync {
  IdiomaPerfilSync._();
  static final IdiomaPerfilSync instance = IdiomaPerfilSync._();

  StreamSubscription<User?>? _auth;
  String? _gravado;

  void iniciar() {
    IdiomaService.instance.addListener(_gravar);
    _auth ??= FirebaseAuth.instance.authStateChanges().listen((_) {
      _gravado = null;
      _gravar();
    });
  }

  void _gravar() {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    final cod = IdiomaService.instance.codigo;
    final v = (cod == 'en' || cod == 'es') ? cod : 'pt';
    final chave = '$uid:$v';
    if (_gravado == chave) return;
    _gravado = chave;
    FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .set({'idioma': v}, SetOptions(merge: true))
        .catchError((_) => _gravado = null);
  }
}
