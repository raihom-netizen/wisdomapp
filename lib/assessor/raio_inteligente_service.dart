import 'dart:async';
import 'dart:convert';

import 'package:controle_total_premium/l10n/idioma_service.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'raio_resiliencia.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// Raio inteligente (dono, 18/12/2026) — rotina que aprende, memória própria
/// e sugestões no momento certo. Tudo mora no servidor
/// (`wisdomRaioInteligente`): o app só pede e mostra. Porte do Gestão YAHWEH
/// (`lib/services/assistente/raio_inteligente_service.dart`) para pessoa
/// física: sem igreja/tenant — o servidor usa o uid do login.
///
/// «Resolve sozinho» no app:
///   • toda chamada passa por [raioChamar] (tenta de novo o passageiro);
///   • os eventos da rotina vão por uma FILA no aparelho — sem rede ficam
///     guardados e saem na próxima vez ([descarregarFila]);
///   • as últimas sugestões ficam em cache: sem rede, mostra as guardadas.

/// Item do cartão «⚡ Sugestões para você».
@immutable
class RaioSugestao {
  const RaioSugestao({
    required this.chave,
    required this.emoji,
    required this.rotulo,
    required this.frase,
    this.motivo = '',
    this.origem = 'cargo',
    this.modulo = '',
  });

  factory RaioSugestao.fromMap(Map<String, dynamic> m) => RaioSugestao(
        chave: '${m['chave'] ?? ''}',
        emoji: '${m['emoji'] ?? '⚡'}',
        rotulo: '${m['rotulo'] ?? ''}',
        frase: '${m['frase'] ?? ''}',
        motivo: '${m['motivo'] ?? ''}',
        origem: '${m['origem'] ?? 'cargo'}',
        modulo: '${m['modulo'] ?? ''}',
      );

  final String chave;
  final String emoji;
  final String rotulo;

  /// O que o atalho «diz» ao chat (em português — motor de intenções).
  final String frase;
  final String motivo;

  /// habito · momento · mais_usado · cargo
  final String origem;

  /// Módulo do app a abrir (ex.: `cursos`) em vez de mandar a frase.
  final String modulo;

  Map<String, dynamic> toMap() => {
        'chave': chave,
        'emoji': emoji,
        'rotulo': rotulo,
        'frase': frase,
        'motivo': motivo,
        'origem': origem,
        if (modulo.isNotEmpty) 'modulo': modulo,
      };
}

@immutable
class RaioSugestoesCard {
  const RaioSugestoesCard({
    required this.titulo,
    required this.itens,
    this.subtitulo = '',
    this.rodape = '',
    this.doCache = false,
  });

  factory RaioSugestoesCard.fromMap(Map<String, dynamic> m, {bool doCache = false}) => RaioSugestoesCard(
        titulo: trv('${m['titulo'] ?? ''}'),
        subtitulo: trv('${m['subtitulo'] ?? ''}'),
        rodape: '${m['rodape'] ?? ''}',
        itens: [
          for (final i in (m['itens'] as List?) ?? const [])
            if (i is Map) RaioSugestao.fromMap(Map<String, dynamic>.from(i)),
        ],
        doCache: doCache,
      );

  final String titulo;
  final String subtitulo;
  final String rodape;
  final List<RaioSugestao> itens;

  /// Veio do aparelho (sem rede) — o cartão avisa.
  final bool doCache;

  Map<String, dynamic> toMap() => {
        'titulo': titulo,
        'subtitulo': subtitulo,
        'rodape': rodape,
        'itens': [for (final i in itens) i.toMap()],
      };
}

@immutable
class RaioFato {
  const RaioFato({required this.id, required this.texto});
  final String id;
  final String texto;
}

@immutable
class RaioMemoriaDados {
  const RaioMemoriaDados({this.fatos = const [], this.rotina = const [], this.pausado = false});
  final List<RaioFato> fatos;
  final List<String> rotina;
  final bool pausado;
}

/// Filtro barato (sem servidor) — só frases com cara de comando de memória
/// vão ao `wisdomRaioInteligente` (pt · en · es).
bool raioPareceComandoMemoria(String texto) {
  final t = texto.trim().toLowerCase();
  if (t.isEmpty || t.length > 400) return false;
  if (RegExp(r'mem[oó]ri|memory').hasMatch(t)) return true;
  return RegExp(
    r'^(lembr[aeo]\S*\s+(de\s+)?que\b|recuerd\S*\s+que\b|remember\b|note\b|esque[cç]|forget\b|olvid'
    r'|par[ae] de aprender|voltar a aprender|volte a aprender|stop learning|learn again|deja de aprender|volver a aprender)'
    r'|(o )?que (voc[eê]|vc) (lembra|sabe|aprendeu|guardou)|what do you (remember|know) about me|(qu[eé]|lo que) (recuerdas|sabes) (de|sobre) m[ií]'
    r'|(rotina|routine|rutina)\b',
  ).hasMatch(t);
}

class RaioInteligenteService {
  RaioInteligenteService._();

  /// Só para testes (serviço de mentira na tela «Memória do Raio»).
  @visibleForTesting
  RaioInteligenteService.paraTeste();

  static final RaioInteligenteService instance = RaioInteligenteService._();

  static const _kFila = 'raio_fila_eventos_v1';
  static const _kCacheSug = 'raio_sugestoes_cache_v1_';
  static const _maxFila = 60;

  String get _uid => FirebaseAuth.instance.currentUser?.uid ?? '';

  Future<Map<String, dynamic>> _chamar(String acao, [Map<String, dynamic> extra = const {}]) {
    return raioChamar(kRaioCallable, {
      'acao': acao,
      'idioma': IdiomaService.instance.codigo,
      ...extra,
    }, origem: 'app_$acao');
  }

  /// Sugestões pela rotina, pelo calendário e pelos seus dados. Falhou? As
  /// últimas guardadas neste aparelho para esta conta (ou null).
  Future<RaioSugestoesCard?> sugestoes() async {
    final uid = _uid;
    if (uid.isEmpty) return null;
    final prefs = await SharedPreferences.getInstance();
    try {
      final r = await _chamar('sugestoes');
      if (r['ok'] != true || r['card'] is! Map) return _doCache(prefs, uid);
      final card = RaioSugestoesCard.fromMap(Map<String, dynamic>.from(r['card'] as Map));
      await prefs.setString('$_kCacheSug$uid', jsonEncode(card.toMap()));
      return card;
    } catch (_) {
      return _doCache(prefs, uid);
    }
  }

  RaioSugestoesCard? _doCache(SharedPreferences prefs, String uid) {
    final s = prefs.getString('$_kCacheSug$uid');
    if (s == null) return null;
    try {
      return RaioSugestoesCard.fromMap(Map<String, dynamic>.from(jsonDecode(s) as Map), doCache: true);
    } catch (_) {
      return null;
    }
  }

  /// Ensina a rotina (assunto do mapa do servidor). Vai pela fila do aparelho.
  Future<void> registrar(String chave, {String tipo = 'assunto'}) async {
    final uid = _uid;
    if (uid.isEmpty || chave.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    final fila = _lerFila(prefs)..add({'uid': uid, 'tipo': tipo, 'chave': chave});
    while (fila.length > _maxFila) {
      fila.removeAt(0);
    }
    await prefs.setString(_kFila, jsonEncode(fila));
    unawaited(descarregarFila());
  }

  List<Map<String, dynamic>> _lerFila(SharedPreferences prefs) {
    try {
      final l = jsonDecode(prefs.getString(_kFila) ?? '[]') as List;
      return [
        for (final x in l)
          if (x is Map) Map<String, dynamic>.from(x),
      ];
    } catch (_) {
      return [];
    }
  }

  bool _descarregando = false;

  /// Manda a fila da conta logada. O que não foi fica para a próxima; o de
  /// outra conta (troca de login no aparelho) espera aquela conta voltar.
  Future<void> descarregarFila() async {
    if (_descarregando) return;
    final uid = _uid;
    if (uid.isEmpty) return;
    _descarregando = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final minhas = [
        for (final e in _lerFila(prefs))
          if ('${e['uid']}' == uid) {'tipo': e['tipo'], 'chave': e['chave']},
      ];
      if (minhas.isEmpty) return;
      try {
        await _chamar('registrar', {'eventos': minhas.take(30).toList()});
      } catch (_) {
        return; // Sem rede: continua na fila.
      }
      final enviados = minhas.take(30).length;
      var tirados = 0;
      final resto = <Map<String, dynamic>>[];
      for (final e in _lerFila(prefs)) {
        if ('${e['uid']}' == uid && tirados < enviados) {
          tirados++;
          continue;
        }
        resto.add(e);
      }
      await prefs.setString(_kFila, jsonEncode(resto));
    } finally {
      _descarregando = false;
    }
  }

  /// Frase do chat. `null` = não era comando de memória (o chat segue).
  /// Falhou de vez → lança [RaioFalha] (o chat mostra a mensagem simples).
  Future<Map<String, dynamic>?> mensagem(String texto) async {
    if (_uid.isEmpty || !raioPareceComandoMemoria(texto)) return null;
    final r = await _chamar('mensagem', {'texto': texto});
    if (r['ok'] != true) throw RaioFalha('${r['motivo'] ?? 'desconhecido'}');
    if (r['tratado'] != true || r['card'] is! Map) return null;
    return Map<String, dynamic>.from(r['card'] as Map);
  }

  Future<RaioMemoriaDados> listar() async {
    final r = await _chamar('memoria_listar');
    if (r['ok'] != true) throw RaioFalha('${r['motivo'] ?? 'desconhecido'}');
    return RaioMemoriaDados(
      fatos: [
        for (final f in (r['itens'] as List?) ?? const [])
          if (f is Map) RaioFato(id: '${f['id']}', texto: '${f['texto']}'),
      ],
      rotina: [for (final x in (r['rotina'] as List?) ?? const []) '$x'],
      pausado: r['pausado'] == true,
    );
  }

  Future<void> apagar(String id) => _ok(_chamar('memoria_apagar', {'id': id}));
  Future<void> apagarTudo() => _ok(_chamar('memoria_apagar_tudo'));
  Future<void> esquecerRotina() => _ok(_chamar('rotina_esquecer'));
  Future<void> pausarRotina(bool pausar) => _ok(_chamar('rotina_pausar', {'pausar': pausar}));

  Future<void> _ok(Future<Map<String, dynamic>> f) async {
    final r = await f;
    if (r['ok'] != true) throw RaioFalha('${r['motivo'] ?? 'desconhecido'}');
  }
}
