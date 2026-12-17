import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart' show debugPrint, kIsWeb, visibleForTesting;
import 'package:controle_total_premium/l10n/traducoes.dart';

/// Offline de verdade: o `await` da gravação não prende mais a tela.
///
/// O futuro de `set/update/delete/commit` do Firestore só termina quando o
/// SERVIDOR confirma. Sem internet ele nunca termina, embora o dado já esteja na
/// fila local e na tela: era o «Salvando…» eterno. Todas as gravações do app
/// passam por [GravacaoSemServidor.semEsperarServidor]:
///
/// - sem rede: segue na hora; a fila do Firestore envia quando a rede voltar;
/// - com rede: espera a confirmação normal, para o erro continuar chegando à tela;
/// - rede ruim (Wi-Fi sem internet): espera até [kEsperaComRede] e passa a tratar
///   como offline por [kSemServidorPor], senão cada gravação da sequência
///   esperaria o prazo inteiro de novo.
abstract final class ConexaoApp {
  static const Duration kEsperaComRede = Duration(seconds: 5);
  static const Duration kSemServidorPor = Duration(seconds: 30);

  static bool _semRede = false;
  static DateTime? _semServidorAte;
  static StreamSubscription<List<ConnectivityResult>>? _sub;

  /// Chamar uma vez ao abrir o app.
  static Future<void> iniciar() async {
    if (_sub != null) return;
    try {
      _sub = Connectivity().onConnectivityChanged.listen(_atualizar, onError: (_) {});
      _atualizar(await Connectivity().checkConnectivity());
    } catch (e) {
      debugPrint('[ConexaoApp] $e');
    }
  }

  static void _atualizar(List<ConnectivityResult> r) {
    _semRede = r.isEmpty || r.every((x) => x == ConnectivityResult.none);
    // Rede voltou: tenta o servidor de novo na próxima gravação.
    if (!_semRede) _semServidorAte = null;
  }

  static bool get offline {
    if (_semRede) return true;
    final ate = _semServidorAte;
    return ate != null && DateTime.now().isBefore(ate);
  }

  static void _servidorNaoRespondeu() =>
      _semServidorAte = DateTime.now().add(kSemServidorPor);

  static void _servidorRespondeu() => _semServidorAte = null;

  /// Houve gravação sem confirmação desde a última sincronização. Sem isso, ao
  /// voltar a internet não há o que atualizar e a sincronização nem começa.
  static bool _gravouSemServidor = false;

  /// Devolve se havia gravação pendente e zera a marca.
  static bool consumirGravacaoPendente() {
    final v = _gravouSemServidor;
    _gravouSemServidor = false;
    return v;
  }

  @visibleForTesting
  static void definirParaTeste({bool semRede = false}) {
    _semRede = semRede;
    _semServidorAte = null;
  }
}

/// Segue sem esperar o servidor, e nunca deixa erro solto da fila derrubar o app.
extension GravacaoSemServidor on Future<void> {
  Future<void> semEsperarServidor() async {
    final gravacao = then<void>((_) => ConexaoApp._servidorRespondeu());
    if (ConexaoApp.offline) {
      ConexaoApp._gravouSemServidor = true;
      unawaited(gravacao.catchError(_registrarErro));
      return;
    }
    try {
      await gravacao.timeout(ConexaoApp.kEsperaComRede);
    } on TimeoutException {
      ConexaoApp._servidorNaoRespondeu();
      ConexaoApp._gravouSemServidor = true;
      unawaited(gravacao.catchError(_registrarErro));
    }
  }
}

void _registrarErro(Object e) => debugPrint('[Offline] gravação recusada ao sincronizar: $e');

extension AdicionarSemServidor<T> on CollectionReference<T> {
  /// `add` com o id gerado aqui: o id já existe mesmo sem resposta do servidor.
  Future<DocumentReference<T>> addOffline(T dados) async {
    final ref = doc();
    await ref.set(dados).semEsperarServidor();
    return ref;
  }
}

/// Sem rede, lê direto do cache: a leitura normal fica até 10 s tentando o
/// servidor antes de desistir, e na sequência de leituras de um relatório isso
/// parecia travamento. Com rede, é a leitura normal. Web não tem cache persistente.
extension LeituraOfflineConsulta<T> on Query<T> {
  Future<QuerySnapshot<T>> getOffline() {
    if (kIsWeb || !ConexaoApp.offline) return get();
    return get(const GetOptions(source: Source.cache));
  }
}

extension LeituraOfflineDoc<T> on DocumentReference<T> {
  Future<DocumentSnapshot<T>> getOffline() async {
    if (kIsWeb || !ConexaoApp.offline) return get();
    try {
      return await get(const GetOptions(source: Source.cache));
    } on FirebaseException {
      // Documento que nunca passou por este aparelho: mesmo erro da leitura normal.
      return get();
    }
  }
}

/// Transação só existe no servidor. Sem rede falha NA HORA, em vez de tentar cinco
/// vezes com espera: o `catch` de quem chama já tem o caminho offline.
extension TransacaoOffline on FirebaseFirestore {
  Future<T> runTransactionOffline<T>(TransactionHandler<T> acao) {
    if (ConexaoApp.offline) {
      return Future<T>.error(
        FirebaseException(plugin: 'cloud_firestore', code: 'unavailable', message: tr('Sem conexão.')),
      );
    }
    return runTransaction<T>(acao);
  }
}
