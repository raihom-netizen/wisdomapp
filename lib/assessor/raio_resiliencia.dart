import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';
import 'package:flutter/foundation.dart';

/// O Raio que RESOLVE SOZINHO (dono, 18/12/2026: «se tiver problemas ele mesmo
/// se resolver») — lado do app. Porte do Gestão YAHWEH
/// (`lib/services/assistente/raio_resiliencia.dart`).
///
/// Toda chamada do Raio inteligente ao servidor passa por [raioChamar]:
///   1. erro passageiro (rede, tempo, servidor fora) → espera 400 ms, 800 ms…
///      e tenta de novo; permissão/login/«não existe» não insistem;
///   2. deu certo depois de falhar → conta «autocorrigida» no painel admin;
///   3. não resolveu → [RaioFalha] com a mensagem simples nos 3 idiomas
///      (nunca o texto técnico do erro) e a falha vai ao painel (sem dado
///      pessoal: só o código e a origem).
const String kRaioCallable = 'wisdomRaioInteligente';

const List<String> kRaioCodigosFalha = [
  'rede',
  'tempo',
  'permissao',
  'nao_encontrado',
  'limite',
  'ia_fora',
  'login',
  'desconhecido',
];

class RaioFalha implements Exception {
  const RaioFalha(this.codigo);
  final String codigo;

  /// O que a pessoa lê (sem nada técnico).
  String get mensagem => raioMensagemAmigavel(codigo);

  @override
  String toString() => 'RaioFalha($codigo)';
}

/// Mensagem simples por código, já no idioma do app (central `lib/l10n`).
String raioMensagemAmigavel(String codigo) {
  switch (codigo) {
    case 'rede':
      return tr('📶 A internet parece ter caído. Tentei de novo algumas vezes — confira o Wi-Fi ou os dados móveis e repita.');
    case 'tempo':
      return tr('⏳ O servidor demorou para responder. Já tentei de novo; aguarde um instante e repita.');
    case 'permissao':
      return tr('🔒 Você não tem acesso a isso agora — confira o seu plano ou a sua licença.');
    case 'nao_encontrado':
      return tr('🔎 Não achei esse dado — ele pode ter sido apagado ou ainda não foi cadastrado.');
    case 'limite':
      return tr('🚦 Muitas perguntas seguidas. Espere um minutinho e tente de novo.');
    case 'ia_fora':
      return tr('🤖 As IAs que me ajudam estão ocupadas. Troquei entre elas e nenhuma respondeu — tente de novo em alguns minutos.');
    case 'login':
      return tr('🔑 Sua sessão expirou. Saia e entre de novo no app.');
    default:
      return tr('⚠️ Algo não saiu como esperado. Já anotei para a equipe olhar; tente de novo em instantes.');
  }
}

/// Qualquer erro → código simples.
String raioClassificarErro(Object e) {
  if (e is RaioFalha) return e.codigo;
  if (e is TimeoutException) return 'tempo';
  if (e is FirebaseFunctionsException) {
    switch (e.code) {
      case 'unavailable':
        return 'rede';
      case 'deadline-exceeded':
        return 'tempo';
      case 'permission-denied':
        return 'permissao';
      case 'not-found':
        return 'nao_encontrado';
      case 'resource-exhausted':
        return 'limite';
      case 'unauthenticated':
        return 'login';
    }
  }
  final m = e.toString().toLowerCase();
  if (m.contains('socketexception') ||
      m.contains('failed host lookup') ||
      m.contains('network') ||
      m.contains('xmlhttprequest') ||
      m.contains('connection') ||
      m.contains('internal')) {
    return 'rede';
  }
  if (m.contains('timeout') || m.contains('deadline')) return 'tempo';
  if (m.contains('permission')) return 'permissao';
  return 'desconhecido';
}

bool raioRepetivel(String codigo) => codigo == 'rede' || codigo == 'tempo' || codigo == 'ia_fora';

/// Tenta [fn] até [tentativas] vezes (só erros passageiros). Puro: testável.
Future<({T valor, int tentativas})> raioComRetentativa<T>(
  Future<T> Function(int tentativa) fn, {
  int tentativas = 3,
  Duration espera = const Duration(milliseconds: 400),
  Future<void> Function(Duration)? dormir,
}) async {
  final max = tentativas.clamp(1, 5);
  var d = espera;
  Object? ultimo;
  for (var i = 1; i <= max; i++) {
    try {
      return (valor: await fn(i), tentativas: i);
    } catch (e) {
      ultimo = e;
      final c = raioClassificarErro(e);
      if (!raioRepetivel(c) || i == max) break;
      await (dormir ?? (x) => Future<void>.delayed(x))(d);
      d *= 2;
    }
  }
  throw RaioFalha(raioClassificarErro(ultimo ?? 'desconhecido'));
}

/// Conta a falha/autocorreção no painel admin (nunca derruba nada).
void raioReportarFalha(String codigo, String origem, {bool autocorrigido = false}) {
  unawaited(() async {
    try {
      await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable(
            kRaioCallable,
            options: HttpsCallableOptions(timeout: const Duration(seconds: 10)),
          )
          .call({
            'acao': 'falha',
            'codigo': codigo,
            'origem': origem,
            'autocorrigido': autocorrigido,
          });
    } catch (e) {
      debugPrint('[raio] reportar falha: $e');
    }
  }());
}

/// Chamada resiliente a uma callable do Raio. Devolve o mapa da resposta.
Future<Map<String, dynamic>> raioChamar(
  String nome,
  Map<String, dynamic> dados, {
  Duration timeout = const Duration(seconds: 25),
  int tentativas = 3,
  String origem = 'chat',
}) async {
  try {
    final r = await raioComRetentativa((_) async {
      final res = await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable(nome, options: HttpsCallableOptions(timeout: timeout))
          // Na web `call<Map<String,dynamic>>` rebenta no cast: `.call()` cru.
          .call(dados);
      final raw = res.data;
      return raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
    }, tentativas: tentativas);
    if (r.tentativas > 1) raioReportarFalha('rede', origem, autocorrigido: true);
    return r.valor;
  } on RaioFalha catch (f) {
    // Sem rede o relatório também não chega — só conta o que dá para contar.
    if (f.codigo != 'rede') raioReportarFalha(f.codigo, origem);
    rethrow;
  }
}
