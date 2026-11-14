import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../utils/firestore_user_doc_id.dart';

/// Pessoa ou empresa com quem o dinheiro entra ou sai.
///
/// Cadastro simples (pedido do dono, 14/11/2026): nome, tipo (pessoa/empresa)
/// e, opcional, CPF/CNPJ e telefone. O lançamento guarda `parceiroId`,
/// `parceiroNome` e `parceiroTipo` — os mesmos campos do Controle Total — para
/// o Financeiro somar, filtrar e gerar PDF por pessoa/empresa, além da
/// categoria.
class FinanceParceiro {
  const FinanceParceiro({
    required this.id,
    required this.nome,
    required this.tipo,
    this.documento = '',
    this.telefone = '',
    this.nascimento = '',
  });

  final String id;
  final String nome;

  /// `pessoa` ou `empresa`.
  final String tipo;
  final String documento;
  final String telefone;

  /// Data de nascimento (pessoa), `dd/MM/aaaa`. Vazio = não informada.
  final String nascimento;

  bool get empresa => tipo == FinanceParceirosService.kEmpresa;

  factory FinanceParceiro.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? const <String, dynamic>{};
    return FinanceParceiro(
      id: d.id,
      nome: (m['nome'] ?? '').toString().trim(),
      tipo: (m['tipo'] ?? FinanceParceirosService.kPessoa).toString(),
      documento: (m['documento'] ?? '').toString().trim(),
      telefone: (m['telefone'] ?? '').toString().trim(),
      nascimento: (m['nascimento'] ?? '').toString().trim(),
    );
  }
}

class FinanceParceirosService {
  FinanceParceirosService._();

  static const String kPessoa = 'pessoa';
  static const String kEmpresa = 'empresa';

  /// Campos gravados no lançamento.
  static const String fId = 'parceiroId';
  static const String fNome = 'parceiroNome';
  static const String fTipo = 'parceiroTipo';

  static CollectionReference<Map<String, dynamic>> _col(String uid) =>
      FirebaseFirestore.instance
          .collection('users')
          .doc(firestoreUserDocIdForAppShell(uid))
          .collection('finance_parceiros');

  // Uma escuta por usuário, com o último resultado reenviado a quem chega
  // depois (nunca `.snapshots()` no build — Target ID na Web).
  static final Map<String, Stream<List<FinanceParceiro>>> _streams = {};
  static final Map<String, List<FinanceParceiro>> _ultimo = {};

  static List<FinanceParceiro>? ultimo(String uid) =>
      _ultimo[firestoreUserDocIdForAppShell(uid)];

  static Stream<List<FinanceParceiro>> stream(String uid) {
    final k = firestoreUserDocIdForAppShell(uid);
    return _streams.putIfAbsent(k, () {
      final ctrl = StreamController<List<FinanceParceiro>>.broadcast();
      StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? sub;
      ctrl.onListen = () {
        final u = _ultimo[k];
        if (u != null) scheduleMicrotask(() => ctrl.add(u));
        sub ??= _col(uid).snapshots().listen((s) {
          final l = s.docs.map(FinanceParceiro.fromDoc).where((p) => p.nome.isNotEmpty).toList()
            ..sort((a, b) => a.nome.toLowerCase().compareTo(b.nome.toLowerCase()));
          _ultimo[k] = l;
          ctrl.add(l);
        }, onError: ctrl.addError);
      };
      return ctrl.stream;
    });
  }

  static Future<FinanceParceiro> criar(
    String uid, {
    required String nome,
    required String tipo,
    String documento = '',
    String telefone = '',
    String nascimento = '',
  }) async {
    final ref = _col(uid).doc();
    final dados = {
      'nome': nome.trim(),
      'tipo': tipo,
      if (documento.trim().isNotEmpty) 'documento': documento.trim(),
      if (telefone.trim().isNotEmpty) 'telefone': telefone.trim(),
      if (nascimento.trim().isNotEmpty) 'nascimento': nascimento.trim(),
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    };
    // Grava sem esperar o servidor (funciona offline; o cache local já tem).
    unawaited(ref.set(dados).catchError((Object _) {}));
    return FinanceParceiro(
        id: ref.id,
        nome: nome.trim(),
        tipo: tipo,
        documento: documento.trim(),
        telefone: telefone.trim(),
        nascimento: nascimento.trim());
  }

  static Future<void> atualizar(String uid, FinanceParceiro p) async {
    unawaited(_col(uid).doc(p.id).set({
      'nome': p.nome,
      'tipo': p.tipo,
      'documento': p.documento,
      'telefone': p.telefone,
      'nascimento': p.nascimento,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true)).catchError((Object _) {}));
  }

  /// Apaga só o cadastro: os lançamentos continuam com o nome gravado.
  static Future<void> excluir(String uid, String id) async {
    unawaited(_col(uid).doc(id).delete().catchError((Object _) {}));
  }

  /// Campos para o lançamento novo (vazio = sem pessoa/empresa).
  static Map<String, dynamic> camposNovos(FinanceParceiro? p) => p == null
      ? const {}
      : {fId: p.id, fNome: p.nome, fTipo: p.tipo};

  /// Campos na edição: tirar a pessoa/empresa apaga os três campos.
  static Map<String, dynamic> camposEdicao(FinanceParceiro? p) => p == null
      ? {fId: FieldValue.delete(), fNome: FieldValue.delete(), fTipo: FieldValue.delete()}
      : {fId: p.id, fNome: p.nome, fTipo: p.tipo};

  /// Pessoa/empresa gravada no lançamento (sem ler o cadastro).
  static FinanceParceiro? doLancamento(Map<String, dynamic>? d) {
    final nome = (d?[fNome] ?? '').toString().trim();
    if (nome.isEmpty) return null;
    return FinanceParceiro(
      id: (d?[fId] ?? '').toString().trim(),
      nome: nome,
      tipo: (d?[fTipo] ?? kPessoa).toString(),
    );
  }
}
