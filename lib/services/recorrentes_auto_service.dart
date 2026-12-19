import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../utils/agenda_reminder_module_scope.dart';
import '../utils/firestore_web_guard.dart';

/// Compromisso recorrente (atalho): nome, horário e cor prontos para pôr na
/// Agenda com um toque. Fica em `users/{uid}/compromissos_recorrentes`.
///
/// Modelo do Controle Total (aba «Compromissos» dos recorrentes, dono,
/// 07/12/2026). No WisdomApp ele tem coleção própria: os «Locais» de plantão
/// das Escalas não se misturam com os compromissos.
class CompromissoRecorrente {
  const CompromissoRecorrente({
    this.id,
    required this.nome,
    required this.inicio,
    required this.fim,
    required this.colorHex,
    this.notas = '',
    this.autoCriado = false,
    this.vezes = 0,
    this.autoTitulo = '',
  });

  final String? id;
  final String nome;

  /// «HH:mm».
  final String inicio;
  final String fim;

  /// `#RRGGBB`.
  final String colorHex;
  final String notas;

  /// Criado sozinho porque o título apareceu 4+ vezes na Agenda.
  final bool autoCriado;
  final int vezes;

  /// Título normalizado de origem (dos criados sozinhos).
  final String autoTitulo;

  static const String colecao = 'compromissos_recorrentes';

  static CollectionReference<Map<String, dynamic>> col(String userDocId) =>
      FirebaseFirestore.instance
          .collection('users')
          .doc(userDocId)
          .collection(colecao);

  factory CompromissoRecorrente.fromMap(String? id, Map<String, dynamic> m) {
    return CompromissoRecorrente(
      id: id,
      nome: (m['nome'] ?? '').toString(),
      inicio: RecorrentesAutoService.hhmm(m['inicio']).isEmpty
          ? '08:00'
          : RecorrentesAutoService.hhmm(m['inicio']),
      fim: RecorrentesAutoService.hhmm(m['fim']).isEmpty
          ? '09:00'
          : RecorrentesAutoService.hhmm(m['fim']),
      colorHex: (m['colorHex'] ?? '#7C3AED').toString(),
      notas: (m['notas'] ?? '').toString(),
      autoCriado: m[RecorrentesAutoService.campoAuto] == true,
      vezes: (m[RecorrentesAutoService.campoVezes] as num?)?.toInt() ?? 0,
      autoTitulo: (m[RecorrentesAutoService.campoChave] ?? '').toString(),
    );
  }

  Map<String, dynamic> toMap() => {
        'nome': nome.trim(),
        'inicio': inicio,
        'fim': fim,
        'colorHex': colorHex,
        'notas': notas.trim(),
        RecorrentesAutoService.campoAuto: autoCriado,
        RecorrentesAutoService.campoVezes: vezes,
        if (autoTitulo.isNotEmpty) RecorrentesAutoService.campoChave: autoTitulo,
        'atualizadoEm': FieldValue.serverTimestamp(),
      };

  CompromissoRecorrente copyWith({
    String? nome,
    String? inicio,
    String? fim,
    String? colorHex,
    String? notas,
  }) =>
      CompromissoRecorrente(
        id: id,
        nome: nome ?? this.nome,
        inicio: inicio ?? this.inicio,
        fim: fim ?? this.fim,
        colorHex: colorHex ?? this.colorHex,
        notas: notas ?? this.notas,
        autoCriado: autoCriado,
        vezes: vezes,
        autoTitulo: autoTitulo,
      );
}

/// Compromisso que se repetiu na Agenda e virou atalho recorrente sozinho.
class SugestaoRecorrente {
  const SugestaoRecorrente({
    required this.chave,
    required this.nome,
    required this.vezes,
    required this.inicio,
    required this.fim,
  });

  /// Título normalizado (minúsculo, sem acento, espaços colapsados).
  final String chave;

  /// Título mais recente, como o usuário escreveu.
  final String nome;
  final int vezes;
  final String inicio;
  final String fim;
}

/// Recorrentes «criados sozinhos» (dono, 07/12/2026 — igual ao Controle
/// Total): título que apareceu [minimoVezes]+ vezes nos últimos 12 meses
/// vira um compromisso recorrente com `autoCriado: true` e `vezes: N`.
///
/// Excluiu um criado sozinho? A chave vai para a lista de dispensados
/// (`users/{uid}/settings/recorrentes_auto.dispensados` + cópia local) e ele
/// não volta.
class RecorrentesAutoService {
  RecorrentesAutoService._();

  static const int minimoVezes = 4;
  static const String campoAuto = 'autoCriado';
  static const String campoVezes = 'vezes';
  static const String campoChave = 'autoTitulo';

  static String _prefsKey(String uid) => 'recorrentes_auto_dispensados_$uid';

  static const String _de = 'áàâãäéèêëíìîïóòôõöúùûüçñ';
  static const String _para = 'aaaaaeeeeiiiiooooouuuucn';

  /// Minúsculo, sem acento e com espaços colapsados.
  static String normalizar(String s) {
    final b = StringBuffer();
    for (final r in s.toLowerCase().runes) {
      final ch = String.fromCharCode(r);
      final i = _de.indexOf(ch);
      b.write(i >= 0 ? _para[i] : ch);
    }
    return b.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  /// Chaves já cobertas por um recorrente (nome atual e o título de origem,
  /// se foi criado sozinho e depois renomeado).
  static Set<String> chavesExistentes(Iterable<CompromissoRecorrente> itens) {
    final out = <String>{};
    for (final r in itens) {
      final n = normalizar(r.nome);
      if (n.isNotEmpty) out.add(n);
      if (r.autoTitulo.isNotEmpty) out.add(r.autoTitulo);
    }
    return out;
  }

  static String hhmm(Object? v) {
    final s = (v ?? '').toString().trim();
    return RegExp(r'^\d{1,2}:\d{2}$').hasMatch(s) ? s.padLeft(5, '0') : '';
  }

  static DateTime? _data(Object? v) {
    if (v is Timestamp) return v.toDate();
    if (v is DateTime) return v;
    return null;
  }

  static String _maisComum(Map<String, int> m) {
    var melhor = '';
    var n = 0;
    m.forEach((k, v) {
      if (v > n) {
        melhor = k;
        n = v;
      }
    });
    return melhor;
  }

  /// Compromisso particular «avulso» da Agenda (não audiência, não plantão,
  /// não série anual — essa já se repete sozinha).
  static bool contaParaRecorrente(Map<String, dynamic> d) {
    final type = (d['type'] ?? 'compromisso').toString().trim().toLowerCase();
    if (type == 'audiencia') return false;
    if (d['repeatYearly'] == true || d['isYearlyRepeatTemplate'] == true) {
      return false;
    }
    if ((d['yearlyRepeatTemplateId'] ?? '').toString().trim().isNotEmpty) {
      return false;
    }
    return agendaReminderBelongsInAgendaModule(d);
  }

  /// Regra pura (testável): agrupa por título normalizado e devolve os que
  /// chegaram a [minimo] e ainda não têm atalho nem foram dispensados.
  static List<SugestaoRecorrente> sugerir(
    Iterable<Map<String, dynamic>> lembretes, {
    required Set<String> existentes,
    required Set<String> dispensados,
    int minimo = minimoVezes,
  }) {
    final cont = <String, int>{};
    final nomeRecente = <String, String>{};
    final dataRecente = <String, DateTime>{};
    final inicios = <String, Map<String, int>>{};
    final fins = <String, Map<String, int>>{};
    for (final d in lembretes) {
      if (!contaParaRecorrente(d)) continue;
      final titulo = (d['title'] ?? '').toString().trim();
      final chave = normalizar(titulo);
      if (chave.isEmpty) continue;
      cont[chave] = (cont[chave] ?? 0) + 1;
      final dt = _data(d['date']) ?? DateTime(1970);
      final ant = dataRecente[chave];
      if (ant == null || !dt.isBefore(ant)) {
        dataRecente[chave] = dt;
        nomeRecente[chave] = titulo;
      }
      final hi = hhmm(d['time']);
      if (hi.isNotEmpty) {
        final m = inicios.putIfAbsent(chave, () => {});
        m[hi] = (m[hi] ?? 0) + 1;
      }
      final hf = hhmm(d['endTime']);
      if (hf.isNotEmpty) {
        final m = fins.putIfAbsent(chave, () => {});
        m[hf] = (m[hf] ?? 0) + 1;
      }
    }
    final out = <SugestaoRecorrente>[];
    cont.forEach((chave, n) {
      if (n < minimo) return;
      if (existentes.contains(chave) || dispensados.contains(chave)) return;
      final ini = _maisComum(inicios[chave] ?? const {});
      var fim = _maisComum(fins[chave] ?? const {});
      final inicio = ini.isEmpty ? '08:00' : ini;
      if (fim.isEmpty) fim = maisUmaHora(inicio);
      out.add(SugestaoRecorrente(
        chave: chave,
        nome: nomeRecente[chave] ?? chave,
        vezes: n,
        inicio: inicio,
        fim: fim,
      ));
    });
    out.sort((a, b) => b.vezes.compareTo(a.vezes));
    return out;
  }

  static String maisUmaHora(String hhmm) {
    final p = hhmm.split(':');
    final h = ((int.tryParse(p.first) ?? 8) + 1) % 24;
    final m = p.length > 1 ? p[1] : '00';
    return '${h.toString().padLeft(2, '0')}:$m';
  }

  /// Quantas vezes cada título (normalizado) aparece no mês corrente.
  static Map<String, int> contagemNoMes(
    Iterable<Map<String, dynamic>> lembretes,
    DateTime ref,
  ) {
    final out = <String, int>{};
    for (final d in lembretes) {
      if (!contaParaRecorrente(d)) continue;
      final dt = _data(d['date']);
      if (dt == null || dt.year != ref.year || dt.month != ref.month) continue;
      final chave = normalizar((d['title'] ?? '').toString());
      if (chave.isEmpty) continue;
      out[chave] = (out[chave] ?? 0) + 1;
    }
    return out;
  }

  /// Cor padrão pelo assunto do título.
  static String corPadraoHex(String titulo) {
    final t = normalizar(titulo);
    if (RegExp(r'academia|treino|muscula|pilates|corrida').hasMatch(t)) {
      return '#059669';
    }
    if (RegExp(r'dentist|odonto').hasMatch(t)) return '#0284C7';
    if (RegExp(r'culto|igreja|missa|celula').hasMatch(t)) return '#E11D48';
    if (RegExp(r'medic|consulta|exame|aplicac|vacina|terapia|fisio')
        .hasMatch(t)) {
      return '#7C3AED';
    }
    if (RegExp(r'aula|escola|curso|faculdade').hasMatch(t)) return '#D97706';
    return '#7C3AED';
  }

  /// O que é gravado para uma sugestão criada sozinha.
  static Map<String, dynamic> mapaParaGravar(SugestaoRecorrente s) {
    return CompromissoRecorrente(
      nome: s.nome.trim(),
      inicio: s.inicio,
      fim: s.fim,
      colorHex: corPadraoHex(s.nome),
      autoCriado: true,
      vezes: s.vezes,
      autoTitulo: s.chave,
    ).toMap()
      ..['autoCriadoEm'] = FieldValue.serverTimestamp();
  }

  /// Id estável: dois aparelhos ao mesmo tempo gravam o MESMO documento.
  static String idAuto(String chave) {
    final id = 'auto_${chave.replaceAll(RegExp(r'[^a-z0-9]+'), '_')}';
    return id.length > 80 ? id.substring(0, 80) : id;
  }

  static DocumentReference<Map<String, dynamic>> _cfgRef(String userDocId) =>
      FirebaseFirestore.instance
          .collection('users')
          .doc(userDocId)
          .collection('settings')
          .doc('recorrentes_auto');

  /// Dispensados: Firestore (vale em todos os aparelhos) + cópia local.
  static Future<Set<String>> lerDispensados(String userDocId) async {
    final out = <String>{};
    try {
      final p = await SharedPreferences.getInstance();
      out.addAll(p.getStringList(_prefsKey(userDocId)) ?? const []);
    } catch (_) {}
    try {
      final snap = await FirestoreWebGuard.runFirestoreOpSafe(
          () => _cfgRef(userDocId).get());
      final l = snap.data()?['dispensados'];
      if (l is List) out.addAll(l.map((e) => e.toString()));
    } catch (_) {}
    return out;
  }

  /// Excluiu um criado sozinho: não recria mais.
  static Future<void> dispensar(String userDocId, String chave) async {
    if (chave.trim().isEmpty) return;
    try {
      final p = await SharedPreferences.getInstance();
      final l = (p.getStringList(_prefsKey(userDocId)) ?? <String>[]).toSet()
        ..add(chave);
      await p.setStringList(_prefsKey(userDocId), l.toList());
    } catch (_) {}
    try {
      await _cfgRef(userDocId).set(
        {
          'dispensados': FieldValue.arrayUnion([chave]),
        },
        SetOptions(merge: true),
      );
    } catch (_) {}
  }

  /// Lê a Agenda (12 meses, 1 consulta) e cria os recorrentes que faltam.
  /// Devolve (criados agora, contagem de cada título no mês corrente).
  static Future<(List<SugestaoRecorrente>, Map<String, int>)> verificarECriar({
    required String userDocId,
    required Iterable<CompromissoRecorrente> atuais,
    DateTime? agora,
  }) async {
    final hoje = agora ?? DateTime.now();
    final corte = hoje.subtract(const Duration(days: 366));
    final remRef = FirebaseFirestore.instance
        .collection('users')
        .doc(userDocId)
        .collection('reminders');
    final snap = await FirestoreWebGuard.runFirestoreOpSafe(() => remRef
        .where('date', isGreaterThanOrEqualTo: Timestamp.fromDate(corte))
        .limit(1000)
        .get());
    final lembretes = snap.docs.map((d) => d.data()).toList();
    final noMes = contagemNoMes(lembretes, hoje);
    final dispensados = await lerDispensados(userDocId);
    final sugestoes = sugerir(
      lembretes,
      existentes: chavesExistentes(atuais),
      dispensados: dispensados,
    );
    if (sugestoes.isEmpty) return (const <SugestaoRecorrente>[], noMes);
    final col = CompromissoRecorrente.col(userDocId);
    for (final s in sugestoes) {
      await col.doc(idAuto(s.chave)).set(mapaParaGravar(s));
    }
    return (sugestoes, noMes);
  }
}
