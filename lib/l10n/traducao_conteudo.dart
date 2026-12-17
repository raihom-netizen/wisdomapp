// 🌐 Conteúdo escrito pelo ADMIN (dicas, cursos, avisos/novidades, página de
// divulgação editada no painel) no idioma do app — dono, 17/12/2026: «mudança
// total do app para o idioma escolhido».
//
//   Text(trc(dica.titulo))
//
// 1.º o dicionário do app (`trv`: texto padrão do código já traduzido);
// 2.º o cache do aparelho; 3.º pede à function `wisdomTraduzirConteudo` (IA
// gratuita + cache permanente no servidor) e repinta a tela quando chega.
// Enquanto isso mostra o português. NUNCA usar em dado do usuário (nome,
// descrição de lançamento, comentário): esse texto iria para a IA.
import 'dart:async';
import 'dart:convert';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'idioma_service.dart';
import 'traducoes.dart';

String trc(String texto) => TraducaoConteudo.instance.traduzir(texto);

class TraducaoConteudo {
  TraducaoConteudo._();
  static final TraducaoConteudo instance = TraducaoConteudo._();

  static const int _maxCache = 3000;
  static const int _lote = 40;

  final Map<String, Map<String, String>> _cache = {'en': {}, 'es': {}};
  final Set<String> _carregados = {};
  final Set<String> _pedidos = {}; // 'en|texto' já pedidos nesta sessão
  final Set<String> _fila = {};
  Timer? _timer;

  /// Só para testes: chamada de tradução trocável.
  @visibleForTesting
  Future<List<String>> Function(String idioma, List<String> textos)? chamarParaTeste;

  @visibleForTesting
  void limparParaTeste() {
    _cache['en']!.clear();
    _cache['es']!.clear();
    _carregados.clear();
    _pedidos.clear();
    _fila.clear();
    _timer?.cancel();
  }

  static final RegExp _letras = RegExp(r'[A-Za-zÀ-ÿ]{2}');

  String traduzir(String texto) {
    final cod = IdiomaService.instance.codigo;
    if ((cod != 'en' && cod != 'es') || texto.trim().isEmpty) return texto;
    final doDicionario = trv(texto);
    if (doDicionario != texto) return doDicionario;
    if (!_letras.hasMatch(texto)) return texto;
    final mapa = _cache[cod]!;
    final achou = mapa[texto];
    if (achou != null) return achou;
    _carregar(cod);
    final chave = '$cod|$texto';
    if (_pedidos.add(chave)) {
      _fila.add(chave);
      _timer?.cancel();
      _timer = Timer(const Duration(milliseconds: 150), _enviar);
    }
    return texto;
  }

  Future<void> _carregar(String cod) async {
    if (!_carregados.add(cod)) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('trc_cache_$cod');
      if (raw == null) return;
      final m = jsonDecode(raw);
      if (m is Map) {
        var novos = 0;
        m.forEach((k, v) {
          if (k is String && v is String && !_cache[cod]!.containsKey(k)) {
            _cache[cod]![k] = v;
            novos++;
          }
        });
        if (novos > 0) repintarAppInteiro();
      }
    } catch (_) {}
  }

  Future<void> _salvar(String cod) async {
    try {
      final mapa = _cache[cod]!;
      if (mapa.length > _maxCache) {
        final sobra = mapa.keys.take(mapa.length - _maxCache).toList();
        sobra.forEach(mapa.remove);
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('trc_cache_$cod', jsonEncode(mapa));
    } catch (_) {}
  }

  Future<List<String>> _chamar(String idioma, List<String> textos) async {
    final teste = chamarParaTeste;
    if (teste != null) return teste(idioma, textos);
    final res = await FirebaseFunctions.instanceFor(region: 'us-central1')
        .httpsCallable('wisdomTraduzirConteudo',
            options: HttpsCallableOptions(timeout: const Duration(seconds: 60)))
        .call({'idioma': idioma, 'textos': textos});
    final raw = res.data;
    if (raw is Map && raw['textos'] is List) {
      return [for (final t in raw['textos'] as List) '${t ?? ''}'];
    }
    return textos;
  }

  Future<void> _enviar() async {
    final itens = _fila.toList();
    _fila.clear();
    final porIdioma = <String, List<String>>{};
    for (final c in itens) {
      final i = c.indexOf('|');
      porIdioma.putIfAbsent(c.substring(0, i), () => []).add(c.substring(i + 1));
    }
    var mudou = false;
    for (final e in porIdioma.entries) {
      for (var i = 0; i < e.value.length; i += _lote) {
        final lote = e.value.sublist(i, (i + _lote).clamp(0, e.value.length));
        try {
          final out = await _chamar(e.key, lote);
          if (out.length != lote.length) continue;
          for (var k = 0; k < lote.length; k++) {
            final t = out[k].trim();
            if (t.isNotEmpty && out[k] != lote[k]) {
              _cache[e.key]![lote[k]] = out[k];
              mudou = true;
            }
          }
        } catch (_) {
          // sem rede: tenta de novo na próxima vez que a tela pedir
          for (final t in lote) {
            _pedidos.remove('${e.key}|$t');
          }
        }
      }
      if (mudou) unawaited(_salvar(e.key));
    }
    if (mudou) repintarAppInteiro();
  }
}
