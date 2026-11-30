import 'dart:async';
import 'dart:convert';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../utils/course_lessons.dart';
import 'course_progress_service.dart';
import 'course_videos_cache_service.dart';

/// Painel de ACESSOS dos Cursos (29/11/2026) — lê a callable
/// `wisdomCursosAcessos` (servidor valida dono/editor de conteúdo) e monta os
/// números com a MESMA regra de progresso da vitrine ([CourseProgress] +
/// [CourseLessons]), para baterem com o que o aluno vê.

/// Uma aula (vídeo) de um curso no painel.
class AulaAcesso {
  AulaAcesso({required this.key, required this.titulo});
  final String key;
  final String titulo;
  int alunos = 0;
  int concluidos = 0;
}

/// Progresso de um usuário num curso.
class UsuarioCursoAcesso {
  UsuarioCursoAcesso({
    required this.cursoId,
    required this.titulo,
    required this.progresso,
    required this.aulasConcluidas,
    required this.aulasTotal,
    required this.tempoSeg,
    required this.ultimoAcessoMs,
    required this.curtiu,
    required this.aulas,
  });
  final String cursoId;
  final String titulo;
  final double progresso;
  final int aulasConcluidas;
  final int aulasTotal;
  final int tempoSeg;
  final int ultimoAcessoMs;
  final bool curtiu;

  /// (título da aula, fração 0..1, concluída)
  final List<({String titulo, double fracao, bool done})> aulas;

  bool get concluido => aulasTotal > 0 && aulasConcluidas >= aulasTotal;
}

class UsuarioAcesso {
  UsuarioAcesso({
    required this.uid,
    required this.nome,
    required this.email,
    required this.cursos,
    required this.ultimoAcessoMs,
    required this.tempoSeg,
  });
  final String uid;
  final String nome;
  final String email;
  final List<UsuarioCursoAcesso> cursos;
  final int ultimoAcessoMs;
  final int tempoSeg;

  double get progressoMedio {
    if (cursos.isEmpty) return 0;
    return cursos.map((c) => c.progresso).reduce((a, b) => a + b) /
        cursos.length;
  }

  int get concluidos => cursos.where((c) => c.concluido).length;
}

class CursoAcesso {
  CursoAcesso({required this.id, required this.titulo, required this.tipo});
  final String id;
  final String titulo;
  final String tipo;
  int alunos = 0;
  int reproducoesPeriodo = 0;
  int tempoPeriodoSeg = 0;
  int visualizacoesTotal = 0;
  int curtidas = 0;
  int concluidos = 0;
  double _somaProgresso = 0;
  final List<AulaAcesso> aulas = [];

  double get progressoMedio => alunos == 0 ? 0 : _somaProgresso / alunos;
}

class DiaAcesso {
  DiaAcesso(this.dia);
  final String dia; // yyyy-MM-dd
  int reproducoes = 0;
  int tempoSeg = 0;
}

class CursosAcessosDados {
  CursosAcessosDados({
    required this.dias,
    required this.geradoEm,
    required this.parcial,
    required this.master,
    required this.cursos,
    required this.usuarios,
    required this.porDia,
  });

  /// 0 = tudo.
  final int dias;
  final DateTime geradoEm;
  final bool parcial;
  final bool master;
  final List<CursoAcesso> cursos;
  final List<UsuarioAcesso> usuarios;
  final List<DiaAcesso> porDia;

  int get alunos => usuarios.length;
  int get reproducoes => cursos.fold(0, (a, c) => a + c.reproducoesPeriodo);
  int get tempoSeg => cursos.fold(0, (a, c) => a + c.tempoPeriodoSeg);
  int get concluidos => usuarios.fold(0, (a, u) => a + u.concluidos);
  int get curtidas => cursos.fold(0, (a, c) => a + c.curtidas);

  /// Média de progresso por (aluno × curso iniciado).
  double get progressoMedio {
    var n = 0;
    var soma = 0.0;
    for (final u in usuarios) {
      for (final c in u.cursos) {
        n++;
        soma += c.progresso;
      }
    }
    return n == 0 ? 0 : soma / n;
  }

  String get periodoRotulo => dias == 0 ? 'Todo o período' : 'Últimos $dias dias';
}

class CursosAcessosService {
  CursosAcessosService._();
  static final CursosAcessosService instance = CursosAcessosService._();

  final _fn = FirebaseFunctions.instanceFor(region: 'us-central1');

  // ── Carga rápida (29/11/2026 — painel lento) ─────────────────────────────
  // Uma ÚNICA chamada traz a base inteira («Tudo», `dias: 0`); 7/30/90/365
  // são recortes LOCAIS dessa base (trocar de período não chama o servidor).
  // A base fica em memória e no disco (por conta): ao abrir a aba os números
  // aparecem na hora e a atualização corre em segundo plano.
  static const _kFresco = Duration(minutes: 5);
  static const _kPrefsPrefixo = 'cursos_acessos_base_v1_';
  static const _kTetoDisco = 1500000; // caracteres (localStorage da web)
  static const _dia = 86400000;

  Map<String, dynamic>? _base;
  DateTime? _baseEm;
  String _baseUid = '';
  String _discoLidoUid = '';
  Future<void>? _emVoo;
  final Map<int, CursosAcessosDados> _recortes = {};

  String get _uid => FirebaseAuth.instance.currentUser?.uid ?? '';

  /// A base em memória é desta conta e foi buscada há pouco?
  bool get fresco =>
      _base != null &&
      _baseUid == _uid &&
      _baseEm != null &&
      DateTime.now().difference(_baseEm!) < _kFresco;

  /// Dados do período JÁ disponíveis (memória/disco), sem rede. `null` se
  /// ainda não há base desta conta — chame [aquecer] antes.
  CursosAcessosDados? emCache(int dias) {
    final base = _base;
    if (base == null || _baseUid != _uid) return null;
    return _recortes[dias] ??= _montar(base, dias, _catalogo());
  }

  /// Lê a base guardada no disco (uma vez por conta e sessão).
  Future<void> aquecer() async {
    final uid = _uid;
    if (uid.isEmpty || _discoLidoUid == uid) return;
    _discoLidoUid = uid;
    if (_base != null && _baseUid == uid) return;
    try {
      // Títulos/aulas: o cache do módulo também vem do disco.
      await CourseVideosCacheService.warmUp();
      final prefs = await SharedPreferences.getInstance();
      final s = prefs.getString('$_kPrefsPrefixo$uid');
      if (s == null || s.isEmpty) return;
      final m = _mapa(jsonDecode(s));
      if (m.isEmpty || (_base != null && _baseUid == uid)) return;
      _definirBase(m, uid, DateTime.fromMillisecondsSinceEpoch(_int(m['_salvoEm'])));
    } catch (e) {
      debugPrint('CursosAcessosService.aquecer: $e');
    }
  }

  /// Período pedido, buscando a base no servidor só se ela não estiver fresca
  /// (ou com [forcar]). Pedidos simultâneos partilham a mesma chamada.
  Future<CursosAcessosDados> carregar({int dias = 30, bool forcar = false}) async {
    await aquecer();
    if (forcar || !fresco) {
      final voo = _emVoo ??=
          _buscarBase(forcar: forcar).whenComplete(() => _emVoo = null);
      await voo;
    }
    return emCache(dias)!;
  }

  Future<void> _buscarBase({required bool forcar}) async {
    final uid = _uid;
    final cache = CourseVideosCacheService.instance;
    // Catálogo e callable em PARALELO (antes: um depois do outro).
    final catalogo = cache.docs.isEmpty
        ? cache.ensureLoaded().catchError((_) {})
        : Future<void>.value();
    final res = await _fn
        .httpsCallable(
          'wisdomCursosAcessos',
          options: HttpsCallableOptions(timeout: const Duration(seconds: 120)),
        )
        // Sem `call<Map<…>>`: na web o tipo genérico rebenta o cast.
        .call(<String, dynamic>{'dias': 0, if (forcar) 'forcar': true});
    final raw = _mapa(res.data);
    await catalogo;
    _definirBase(raw, uid, DateTime.now());
    unawaited(_salvarDisco(raw, uid));
  }

  void _definirBase(Map<String, dynamic> raw, String uid, DateTime em) {
    _base = raw;
    _baseUid = uid;
    _baseEm = em;
    _recortes.clear();
  }

  Future<void> _salvarDisco(Map<String, dynamic> raw, String uid) async {
    if (uid.isEmpty) return;
    try {
      final s = jsonEncode({
        ...raw,
        '_salvoEm': DateTime.now().millisecondsSinceEpoch,
      });
      final prefs = await SharedPreferences.getInstance();
      if (s.length > _kTetoDisco) {
        await prefs.remove('$_kPrefsPrefixo$uid');
        return;
      }
      await prefs.setString('$_kPrefsPrefixo$uid', s);
    } catch (e) {
      debugPrint('CursosAcessosService.salvarDisco: $e');
    }
  }

  Map<String, Map<String, dynamic>> _catalogo() => {
        for (final d in CourseVideosCacheService.instance.docs) d.id: d.data,
      };

  /// Mesmo dia «yyyy-MM-dd» do servidor (UTC-3 fixo).
  static String _diaBrasilia(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms - 3 * 3600000, isUtc: true);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)}';
  }

  static Map<String, dynamic> _mapa(Object? v) {
    if (v is Map) {
      return v.map((k, val) => MapEntry(k.toString(), _valor(val)));
    }
    return <String, dynamic>{};
  }

  static Object? _valor(Object? v) {
    if (v is Map) return _mapa(v);
    if (v is List) return v.map(_valor).toList();
    return v;
  }

  static int _int(Object? v) => v is num ? v.round() : int.tryParse('$v') ?? 0;

  CursosAcessosDados _montar(
    Map<String, dynamic> raw,
    int dias,
    Map<String, Map<String, dynamic>> catalogo,
  ) {
    final cursosRaw = _mapa(raw['cursos']);
    final cursos = <String, CursoAcesso>{};
    // Recorte local do período sobre a base «Tudo» (mesma regra do servidor:
    // série diária a partir do dia de corte; aluno pelo último acesso).
    final agoraMs = DateTime.now().millisecondsSinceEpoch;
    final desdeMs = dias > 0 ? agoraMs - dias * _dia : 0;
    final desdeDia = dias > 0 ? _diaBrasilia(desdeMs) : '';
    final porDia = <String, DiaAcesso>{};

    CursoAcesso cursoDe(String id, {String tituloStats = '', String tipo = ''}) {
      return cursos.putIfAbsent(id, () {
        final cat = catalogo[id];
        final titulo = (cat?['title'] ?? '').toString().trim();
        final c = CursoAcesso(
          id: id,
          titulo: titulo.isNotEmpty
              ? titulo
              : (tituloStats.isNotEmpty ? tituloStats : 'Conteúdo removido'),
          tipo: (cat?['type'] ?? (tipo.isEmpty ? 'curso' : tipo)).toString(),
        );
        if (cat != null) {
          for (final l in CourseLessons.fromData(cat)) {
            c.aulas.add(AulaAcesso(key: l.key, titulo: l.title));
          }
        }
        return c;
      });
    }

    for (final e in cursosRaw.entries) {
      final m = _mapa(e.value);
      final c = cursoDe(
        e.key,
        tituloStats: (m['titulo'] ?? '').toString(),
        tipo: (m['tipo'] ?? '').toString(),
      );
      c.visualizacoesTotal = _int(m['viewCount']);
      c.curtidas = _int(m['likeCount']);
      final daily = _mapa(m['daily']);
      for (final d in daily.entries) {
        if (desdeDia.isNotEmpty && d.key.compareTo(desdeDia) < 0) continue;
        final n = _int(d.value);
        c.reproducoesPeriodo += n;
        porDia.putIfAbsent(d.key, () => DiaAcesso(d.key)).reproducoes += n;
      }
      final watch = _mapa(m['dailyWatch']);
      for (final d in watch.entries) {
        if (desdeDia.isNotEmpty && d.key.compareTo(desdeDia) < 0) continue;
        final n = _int(d.value);
        c.tempoPeriodoSeg += n;
        porDia.putIfAbsent(d.key, () => DiaAcesso(d.key)).tempoSeg += n;
      }
    }

    final usuarios = <UsuarioAcesso>[];
    final lista = raw['usuarios'];
    if (lista is List) {
      for (final item in lista) {
        final u = _mapa(item);
        if (desdeMs > 0 && _int(u['ultimoAcessoMs']) < desdeMs) continue;
        final cursosU = _mapa(u['cursos']);
        final itens = <UsuarioCursoAcesso>[];
        for (final e in cursosU.entries) {
          final cm = _mapa(e.value);
          final progresso = CourseProgress.fromJson({
            'lessons': _mapa(cm['lessons']),
            'lastOpenedMs': _int(cm['lastOpenedMs']),
          });
          final curso = cursoDe(e.key);
          var keys = curso.aulas.map((a) => a.key).toList();
          // Legado (aulas descobertas no Storage / curso mudou): usa as
          // aulas que o aluno tem, para não zerar o progresso.
          if (keys.isEmpty ||
              (progresso.lessons.isNotEmpty &&
                  !keys.any(progresso.lessons.containsKey))) {
            keys = progresso.lessons.keys.toList();
          }
          final abriu = progresso.lessons.isNotEmpty ||
              _int(cm['lastOpenedMs']) > 0 ||
              _int(cm['watchCount']) > 0;
          if (!abriu) continue; // só curtiu, nunca abriu
          final fr = keys.isEmpty
              ? 0.0
              : progresso.courseFraction(keys).clamp(0.0, 1.0);
          final done = progresso.doneCount(keys);
          var tempo = _int(cm['watchSeconds']);
          if (tempo <= 0) tempo = _int(cm['posicaoEstimadaSeg']);
          final ultimo = [
            _int(cm['lastOpenedMs']),
            _int(cm['lastWatchedMs']),
          ].reduce((a, b) => a > b ? a : b);
          final tituloAula = {for (final a in curso.aulas) a.key: a.titulo};
          final aulas = <({String titulo, double fracao, bool done})>[];
          var i = 0;
          for (final k in keys) {
            i++;
            final lp = progresso.lesson(k);
            aulas.add((
              titulo: tituloAula[k] ?? 'Aula $i',
              fracao: lp.fraction,
              done: lp.done,
            ));
          }
          // Agregados do curso e de cada aula.
          curso.alunos++;
          curso._somaProgresso += fr;
          if (keys.isNotEmpty && done >= keys.length) curso.concluidos++;
          for (final a in curso.aulas) {
            final lp = progresso.lessons[a.key];
            if (lp == null) continue;
            a.alunos++;
            if (lp.done) a.concluidos++;
          }
          itens.add(UsuarioCursoAcesso(
            cursoId: e.key,
            titulo: curso.titulo,
            progresso: fr,
            aulasConcluidas: done,
            aulasTotal: keys.length,
            tempoSeg: tempo,
            ultimoAcessoMs: ultimo,
            curtiu: cm['liked'] == true,
            aulas: aulas,
          ));
        }
        if (itens.isEmpty) continue;
        itens.sort((a, b) => b.ultimoAcessoMs.compareTo(a.ultimoAcessoMs));
        usuarios.add(UsuarioAcesso(
          uid: (u['uid'] ?? '').toString(),
          nome: (u['nome'] ?? 'Usuário').toString(),
          email: (u['email'] ?? '').toString(),
          cursos: itens,
          ultimoAcessoMs: _int(u['ultimoAcessoMs']),
          tempoSeg: itens.fold(0, (a, c) => a + c.tempoSeg),
        ));
      }
    }
    usuarios.sort((a, b) => b.ultimoAcessoMs.compareTo(a.ultimoAcessoMs));

    final listaCursos = cursos.values
        .where((c) => c.alunos > 0 || c.reproducoesPeriodo > 0 || c.visualizacoesTotal > 0)
        .toList()
      ..sort((a, b) {
        final r = b.alunos.compareTo(a.alunos);
        return r != 0 ? r : b.reproducoesPeriodo.compareTo(a.reproducoesPeriodo);
      });
    final dias0 = porDia.values.toList()..sort((a, b) => a.dia.compareTo(b.dia));

    return CursosAcessosDados(
      dias: dias,
      geradoEm: DateTime.fromMillisecondsSinceEpoch(
        _int(raw['geradoEm']) > 0
            ? _int(raw['geradoEm'])
            : DateTime.now().millisecondsSinceEpoch,
      ),
      parcial: raw['parcial'] == true,
      master: raw['master'] == true,
      cursos: listaCursos,
      usuarios: usuarios,
      porDia: dias0,
    );
  }
}

/// «1h05», «12 min», «40 s».
String formatarTempoAcesso(int segundos) {
  if (segundos <= 0) return '0 min';
  if (segundos < 60) return '$segundos s';
  final min = (segundos / 60).round();
  if (min < 60) return '$min min';
  final h = min ~/ 60;
  final m = min % 60;
  return m == 0 ? '${h}h' : '${h}h${m.toString().padLeft(2, '0')}';
}
