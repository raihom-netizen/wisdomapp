// ⚠️ Erro técnico → mensagem amigável no idioma do app (dono, 18/12/2026:
// «tudo nos três idiomas»). Nunca mostrar na tela «[cloud_firestore/
// permission-denied] …», «SocketException: …» ou «Exception: …» cru.
//
// Uso: `Text(tr('Erro ao salvar: {0}', [erroAmigavel(e)]))` ou
// `_erro = erroAmigavel(e);`. O detalhe técnico continua no `debugPrint`.

import 'traducoes.dart';

/// Texto curto e amigável para o erro [e], já no idioma do app.
String erroAmigavel(Object? e) {
  if (e == null) return tr('Algo deu errado. Tente de novo.');
  final bruto = e.toString();
  final s = bruto.toLowerCase();
  bool tem(List<String> ps) => ps.any(s.contains);

  if (tem(['permission-denied', 'permission denied', 'insufficient permissions', 'missing or insufficient'])) {
    return tr('Sem permissão para esta ação.');
  }
  if (tem(['unauthenticated', 'requires-recent-login', 'user-token-expired', 'id-token-expired'])) {
    return tr('Sua sessão expirou. Entre de novo.');
  }
  if (tem(['socketexception', 'failed host lookup', 'network', 'unavailable', 'connection', 'xmlhttprequest',
      'clientexception', 'handshake'])) {
    return tr('Sem conexão com a internet. Confira a rede e tente de novo.');
  }
  if (tem(['timeout', 'deadline-exceeded', 'deadline exceeded', 'timed out'])) {
    return tr('Demorou demais para responder. Tente de novo.');
  }
  if (tem(['not-found', 'not found', 'no document', 'object-not-found'])) {
    return tr('Não encontrado.');
  }
  if (tem(['already-exists', 'already exists', 'email-already-in-use'])) {
    return tr('Já existe um registro igual.');
  }
  if (tem(['resource-exhausted', 'quota', 'too-many-requests', 'too many requests'])) {
    return tr('Muitas tentativas. Aguarde um pouco e tente de novo.');
  }
  if (tem(['wrong-password', 'invalid-credential', 'invalid-login-credentials', 'user-not-found'])) {
    return tr('E-mail ou senha incorretos.');
  }
  if (tem(['invalid-email'])) return tr('E-mail inválido.');
  if (tem(['weak-password'])) return tr('Senha fraca: use pelo menos 6 caracteres.');
  if (tem(['canceled', 'cancelled', 'aborted'])) return tr('Operação cancelada.');
  if (tem(['formatexception', 'invalid argument', 'invalid-argument', 'type \'', 'is not a subtype',
      'null check', 'rangeerror', 'stateerror'])) {
    return tr('Dados inválidos. Confira e tente de novo.');
  }
  if (tem(['storage/', 'file', 'arquivo']) && tem(['too large', 'size'])) {
    return tr('Arquivo grande demais.');
  }

  // Mensagem nossa (Exception('Texto em português')) → limpa o prefixo e
  // traduz pelo dicionário/modelo; código técnico vira mensagem genérica.
  var msg = bruto
      .replaceFirst(RegExp(r'^(?:Exception|StateError|Bad state|FirebaseException|PlatformException)\s*:?\s*'), '')
      .replaceFirst(RegExp(r'^\[[^\]]+\]\s*'), '')
      .split('\n')
      .first
      .trim();
  final tecnico = msg.isEmpty ||
      msg.length > 160 ||
      RegExp(r'[_{}<>]|\b[a-z]+[A-Z]\w*|#\d|dart:|package:|0x[0-9a-fA-F]').hasMatch(msg) ||
      RegExp(r'^[a-z\-/]+$').hasMatch(msg);
  if (tecnico) return tr('Algo deu errado. Tente de novo.');
  return trv(msg);
}
