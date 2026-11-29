import 'package:cloud_functions/cloud_functions.dart';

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

  /// Última resposta por período (abrir/voltar à aba não chama o servidor de
  /// novo; «Atualizar» força).
  final Map<int, ({DateTime at, CursosAcessosDados dados})> _memo = {};

  Future<CursosAcessosDados> carregar({int dias = 30, bool forcar = false}) async {
    final hit = _memo[dias];
    if (!forcar &&
        hit != null &&
        DateTime.now().difference(hit.at) < const Duration(minutes: 5)) {
      return hit.dados;
    }
    final res = await _fn
        .httpsCallable(
          'wisdomCursosAcessos',
          options: HttpsCallableOptions(timeout: const Duration(seconds: 120)),
        )
        // Sem `call<Map<…>>`: na web o tipo genérico rebenta o cast.
        .call(<String, dynamic>{'dias': dias});
    final raw = _mapa(res.data);
    // Catálogo (títulos e aulas) do cache do módulo.
    final cache = CourseVideosCacheService.instance;
    if (cache.docs.isEmpty) {
      try {
        await cache.ensureLoaded();
      } catch (_) {}
    }
    final dados = _montar(raw, dias, {
      for (final d in cache.docs) d.id: d.data,
    });
    _memo[dias] = (at: DateTime.now(), dados: dados);
    return dados;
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
        final n = _int(d.value);
        c.reproducoesPeriodo += n;
        porDia.putIfAbsent(d.key, () => DiaAcesso(d.key)).reproducoes += n;
      }
      final watch = _mapa(m['dailyWatch']);
      for (final d in watch.entries) {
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
