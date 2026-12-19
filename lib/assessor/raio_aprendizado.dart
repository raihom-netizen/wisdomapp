// 🧠 O Raio aprende como VOCÊ lança — porte do Controle Total
// (`functions/telegram_aprendizado.js`, dono 19/12/2026: «Raio inteligente
// igual no Controle Total»).
//
// O léxico de categorias (`raioCategoriaDoTexto`) é igual para todo mundo:
// «posto do Zé», «mercadinho da esquina» ou «Dona Maria» não estão nele. Aqui
// fica a memória por usuário: o que ele lançou uma vez com uma categoria passa
// a vir com a mesma categoria na próxima frase parecida.
//
// Onde mora: `users/{uid}/settings/raio_memoria_categorias` → `{ mapa: {chave:
// {categoria, tipo, vezes, em}} }` — um documento só (uma leitura por sessão).
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../utils/firestore_user_doc_id.dart';

class RaioAprendizado {
  RaioAprendizado._();
  static final RaioAprendizado instance = RaioAprendizado._();

  static const int maxTermos = 400;

  Map<String, Map<String, dynamic>>? _mapa;
  String _uidCarregado = '';

  static final RegExp _ruido = RegExp(
    r'\b(de|do|da|dos|das|no|na|nos|nas|em|para|pra|pro|por|com|sem|ao|aos|a|o|os|as|um|uma|'
    r'paguei|pago|gastei|comprei|recebi|ganhei|lancar|lancei|lanca|foi|fui|hoje|ontem|'
    r'anteontem|amanha|agora|reais|real|conta|pix|cartao|credito|debito|boleto|dinheiro|'
    r'despesa|receita|gasto|valor|total)\b',
  );

  static String _semAcento(String s) {
    const de = 'áàâãäéèêëíìîïóòôõöúùûüçñ';
    const para = 'aaaaaeeeeiiiiooooouuuucn';
    final b = StringBuffer();
    for (final r in s.toLowerCase().runes) {
      final c = String.fromCharCode(r);
      final i = de.indexOf(c);
      b.write(i >= 0 ? para[i] : c);
    }
    return b.toString();
  }

  /// Chave da descrição: sem valores, datas e palavras de ligação. «paguei 80
  /// no posto do zé ontem» e «posto do zé 92» → `posto ze`. Vazio = sem assunto.
  static String chave(String texto) {
    var t = _semAcento(texto.trim());
    t = t
        .replaceAll(RegExp(r'r\$\s*[\d.,]+'), ' ')
        .replaceAll(RegExp(r'\d{1,2}/\d{1,2}(/\d{2,4})?'), ' ')
        .replaceAll(RegExp(r'\d+[.,]?\d*'), ' ')
        .replaceAll(_ruido, ' ')
        .replaceAll(RegExp(r'[^a-z\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (t.length < 3) return '';
    final palavras = t.split(' ').where((p) => p.length >= 2).toList();
    if (palavras.isEmpty) return '';
    final k = palavras.take(5).join(' ');
    return k.length > 60 ? k.substring(0, 60) : k;
  }

  /// Melhor categoria guardada para [texto] em [mapa] (puro, testável):
  /// acerto exato ou a chave aprendida mais longa contida no texto.
  static String? categoriaDoMapa(Map<String, Map<String, dynamic>> mapa, String texto, {required bool receita}) {
    final k = chave(texto);
    if (k.isEmpty) return null;
    final tipo = receita ? 'income' : 'expense';
    bool serve(Map<String, dynamic>? v) =>
        v != null && (v['categoria'] ?? '').toString().isNotEmpty && (v['tipo'] ?? 'expense') == tipo;
    final exato = mapa[k];
    if (serve(exato)) return exato!['categoria'].toString();
    String? melhor;
    var tam = 0;
    for (final e in mapa.entries) {
      if (e.key.length < 4 || !serve(e.value) || !k.contains(e.key)) continue;
      if (e.key.length > tam) {
        tam = e.key.length;
        melhor = e.value['categoria'].toString();
      }
    }
    return melhor;
  }

  String get _uid => firestoreUserDocIdForAppShell(FirebaseAuth.instance.currentUser?.uid ?? '');

  DocumentReference<Map<String, dynamic>> _doc(String uid) =>
      FirebaseFirestore.instance.doc('users/$uid/settings/raio_memoria_categorias');

  Future<Map<String, Map<String, dynamic>>> _carregar() async {
    final uid = _uid;
    if (uid.isEmpty) return {};
    if (_mapa != null && _uidCarregado == uid) return _mapa!;
    final out = <String, Map<String, dynamic>>{};
    try {
      final d = (await _doc(uid).get()).data() ?? const {};
      final m = d['mapa'];
      if (m is Map) {
        for (final e in m.entries) {
          if (e.value is Map) out['${e.key}'] = Map<String, dynamic>.from(e.value as Map);
        }
      }
    } catch (_) {}
    _mapa = out;
    _uidCarregado = uid;
    return out;
  }

  /// Categoria que o usuário já usou para algo parecido (ou null).
  Future<String?> lembrado(String texto, {required bool receita}) async =>
      categoriaDoMapa(await _carregar(), texto, receita: receita);

  /// Guarda (ou reforça) a categoria escolhida para a descrição.
  Future<void> lembrar(String texto, String? categoria, {required bool receita}) async {
    final k = chave(texto);
    final cat = (categoria ?? '').trim();
    final uid = _uid;
    if (k.isEmpty || cat.isEmpty || uid.isEmpty) return;
    final mapa = await _carregar();
    final antes = mapa[k];
    mapa[k] = {
      'categoria': cat.length > 40 ? cat.substring(0, 40) : cat,
      'tipo': receita ? 'income' : 'expense',
      'vezes': ((antes?['vezes'] as num?) ?? 0).toInt() + 1,
      'em': DateTime.now().millisecondsSinceEpoch,
    };
    if (mapa.length > maxTermos) {
      final ordem = mapa.entries.toList()
        ..sort((a, b) {
          final v = ((b.value['vezes'] as num?) ?? 0).compareTo((a.value['vezes'] as num?) ?? 0);
          return v != 0 ? v : ((b.value['em'] as num?) ?? 0).compareTo((a.value['em'] as num?) ?? 0);
        });
      for (final e in ordem.skip(maxTermos)) {
        mapa.remove(e.key);
      }
    }
    try {
      await _doc(uid).set({'mapa': mapa, 'atualizadoEm': FieldValue.serverTimestamp()}, SetOptions(merge: true));
    } catch (_) {}
  }
}
