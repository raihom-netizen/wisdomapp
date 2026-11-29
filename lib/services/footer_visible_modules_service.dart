import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../utils/firestore_offline_ext.dart';
import '../utils/firestore_user_doc_id.dart';

/// Campo em `users/{uid}/settings/planning` — módulos que o usuário escondeu
/// do rodapé.
const String kFooterHiddenModulesField = 'footerHiddenModules';

/// Campo em `users/{uid}/settings/planning` — ordem dos atalhos escolhida pelo
/// usuário arrastando em Configurações (Início sempre primeiro). Vazio = padrão.
const String kFooterUserOrderField = 'footerUserOrder';

/// Índice do Início no [HomeShell] (fixo no rodapé).
const int kFooterInicioIndex = 0;

/// Metadados de cada atalho do rodapé (ícone, rótulo e cor).
@immutable
class FooterModuleMeta {
  const FooterModuleMeta({
    required this.icon,
    required this.label,
    required this.narrowLabel,
    required this.accent,
  });

  final IconData icon;
  final String label;

  /// Rótulo abreviado em telas muito estreitas (ícone igual).
  final String narrowLabel;
  final Color accent;
}

/// Atalhos do rodapé do WisdomApp, por índice do [HomeShell].
const Map<int, FooterModuleMeta> kFooterModuleMeta = {
  0: FooterModuleMeta(
    icon: Icons.home_rounded,
    label: 'Início',
    narrowLabel: 'Início',
    accent: Color(0xFF3B82F6),
  ),
  1: FooterModuleMeta(
    icon: Icons.account_balance_wallet_rounded,
    label: 'Financeiro',
    narrowLabel: 'Financ.',
    accent: Color(0xFF14B8A6),
  ),
  3: FooterModuleMeta(
    icon: Icons.calendar_month_rounded,
    label: 'Agenda',
    narrowLabel: 'Agenda',
    accent: Color(0xFF6366F1),
  ),
  2: FooterModuleMeta(
    icon: Icons.flag_rounded,
    label: 'Objetivo',
    narrowLabel: 'Objetivo',
    accent: Color(0xFFEC4899),
  ),
  7: FooterModuleMeta(
    icon: Icons.ondemand_video_rounded,
    label: 'Cursos',
    narrowLabel: 'Cursos',
    accent: Color(0xFF06B6D4),
  ),
  9: FooterModuleMeta(
    icon: Icons.settings_rounded,
    label: 'Configurações',
    narrowLabel: 'Ajustes',
    accent: Color(0xFFF59E0B),
  ),
};

/// Ordem padrão do rodapé (pedido do dono 02/10/2026): Início, Financeiro,
/// Agenda, Objetivo, Cursos e Configurações.
const List<int> kDefaultFooterModuleOrder = [0, 1, 3, 2, 7, 9];

/// Quais atalhos aparecem no rodapé e em que ordem — igual ao Controle Total.
///
/// O padrão é **todos marcados, na ordem padrão**: quem não mexer continua com
/// o rodapé completo. Em Configurações a pessoa desmarca o que não usa e
/// arrasta para mudar a ordem — sem perder nada, porque o menu lateral
/// continua com tudo. Início nunca some (é a âncora da navegação). A escolha
/// vale nos aparelhos da mesma conta (Firestore) com cache local para aplicar
/// antes da rede.
class FooterVisibleModulesService {
  FooterVisibleModulesService._();

  static const _kPrefsUid = 'footer_hidden_modules_uid_v1';
  static const _kPrefsHidden = 'footer_hidden_modules_csv_v1';
  static const _kPrefsOrder = 'footer_user_order_csv_v1';

  /// Nunca escondíveis — sem eles a navegação fica sem saída.
  static const Set<int> naoEscondiveis = {kFooterInicioIndex};

  static Set<int> _memory = <int>{};
  static List<int> _memoryOrder = <int>[];
  static String? _memoryUid;

  /// Muda a cada gravação — o shell escuta para repintar o rodapé na hora.
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);

  static bool _elegivel(int i) => kDefaultFooterModuleOrder.contains(i);

  /// O que está em memória (sem esperar rede) — use para a primeira pintura.
  static Set<int> hiddenSync(String uid) {
    final id = firestoreUserDocIdForAppShell(uid);
    if (_memoryUid != null && _memoryUid != id) return <int>{};
    return Set<int>.from(_memory);
  }

  /// Ordem salva pelo usuário (sem esperar rede). Vazio = padrão.
  static List<int> orderSync(String uid) {
    final id = firestoreUserDocIdForAppShell(uid);
    if (_memoryUid != null && _memoryUid != id) return <int>[];
    return List<int>.from(_memoryOrder);
  }

  /// Ordem final do rodapé: ordem do usuário sobre a padrão, sem os ocultos.
  static List<int> footerFor(String uid) =>
      applyTo(ordered(kDefaultFooterModuleOrder, orderSync(uid)), hiddenSync(uid));

  /// Aplica a ordem do usuário sobre a ordem padrão: Início sempre na frente;
  /// módulos novos (que não estavam na ordem salva) entram logo depois do
  /// vizinho que vinha antes deles no padrão.
  static List<int> ordered(List<int> defaultOrder, List<int> userOrder) {
    if (userOrder.isEmpty) return List<int>.from(defaultOrder);
    final out = <int>[kFooterInicioIndex];
    for (final i in userOrder) {
      if (i == kFooterInicioIndex || !defaultOrder.contains(i) || out.contains(i)) {
        continue;
      }
      out.add(i);
    }
    for (var k = 0; k < defaultOrder.length; k++) {
      final i = defaultOrder[k];
      if (out.contains(i)) continue;
      var pos = out.length;
      for (var j = k - 1; j >= 0; j--) {
        final antes = out.indexOf(defaultOrder[j]);
        if (antes >= 0) {
          pos = antes + 1;
          break;
        }
      }
      out.insert(pos, i);
    }
    return out;
  }

  /// Filtra a ordem do rodapé tirando o que o usuário desmarcou.
  static List<int> applyTo(List<int> order, Set<int> hidden) {
    if (hidden.isEmpty) return List<int>.from(order);
    final out = order
        .where((i) => naoEscondiveis.contains(i) || !hidden.contains(i))
        .toList();
    // Segurança: rodapé nunca fica só com o Início.
    return out.length <= 1 ? List<int>.from(kDefaultFooterModuleOrder) : out;
  }

  static List<int> _parseOrder(dynamic raw) {
    if (raw is! List) return <int>[];
    final out = <int>[];
    for (final v in raw) {
      final i = v is num ? v.toInt() : int.tryParse(v.toString().trim());
      if (i == null || !_elegivel(i) || out.contains(i)) continue;
      out.add(i);
    }
    return out;
  }

  static Set<int> _parse(dynamic raw) {
    if (raw is! List) return <int>{};
    final out = <int>{};
    for (final v in raw) {
      final i = v is num ? v.toInt() : int.tryParse(v.toString().trim());
      if (i == null || naoEscondiveis.contains(i) || !_elegivel(i)) continue;
      out.add(i);
    }
    return out;
  }

  static List<String> _csv(String? s) =>
      (s ?? '').split(',').where((e) => e.trim().isNotEmpty).toList();

  static DocumentReference<Map<String, dynamic>> _ref(String id) =>
      FirebaseFirestore.instance.doc('users/$id/settings/planning');

  /// Lê do cache local e, em seguida, do Firestore (a rede manda).
  static Future<Set<int>> load(String uid) async {
    final id = firestoreUserDocIdForAppShell(uid);
    if (id.isEmpty) return <int>{};

    try {
      final prefs = await SharedPreferences.getInstance();
      if ((prefs.getString(_kPrefsUid) ?? '') == id) {
        final hidden = _parse(_csv(prefs.getString(_kPrefsHidden)));
        final ordem = _parseOrder(_csv(prefs.getString(_kPrefsOrder)));
        final mudou = _memoryUid != id ||
            ordem.join(',') != _memoryOrder.join(',') ||
            (hidden.toList()..sort()).join(',') !=
                (_memory.toList()..sort()).join(',');
        _memory = hidden;
        _memoryOrder = ordem;
        _memoryUid = id;
        if (mudou) revision.value++;
      }
    } catch (_) {
      /* sem cache: segue para a rede */
    }

    try {
      final snap = await _ref(id).getOffline();
      final data = snap.data() ?? const <String, dynamic>{};
      final hidden = _parse(data[kFooterHiddenModulesField]);
      final ordem = _parseOrder(data[kFooterUserOrderField]);
      final mudou = _memoryUid != id ||
          ordem.join(',') != _memoryOrder.join(',') ||
          (hidden.toList()..sort()).join(',') !=
              (_memory.toList()..sort()).join(',');
      _memory = hidden;
      _memoryOrder = ordem;
      _memoryUid = id;
      await _cache(id);
      // Outro aparelho mudou a ordem ou os ocultos: repinta.
      if (mudou) revision.value++;
      return hidden;
    } catch (_) {
      return Set<int>.from(_memory);
    }
  }

  /// Grava os atalhos escondidos.
  static Future<void> save(String uid, Set<int> hidden) async {
    final id = firestoreUserDocIdForAppShell(uid);
    if (id.isEmpty) return;
    final limpo = _parse(hidden.toList());
    _memory = limpo;
    _memoryUid = id;
    revision.value++;
    await _cache(id);
    await _ref(id).set(
      {
        kFooterHiddenModulesField: limpo.toList()..sort(),
        'updatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    ).semEsperarServidor();
  }

  /// Grava a ordem arrastada (ou limpa com lista vazia = padrão).
  static Future<void> saveOrder(String uid, List<int> order) async {
    final id = firestoreUserDocIdForAppShell(uid);
    if (id.isEmpty) return;
    final limpa = _parseOrder(order);
    _memoryOrder = limpa;
    _memoryUid = id;
    revision.value++;
    await _cache(id);
    await _ref(id).set(
      {
        kFooterUserOrderField: limpa,
        'updatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    ).semEsperarServidor();
  }

  static Future<void> _cache(String id) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kPrefsUid, id);
      await prefs.setString(_kPrefsHidden, _memory.join(','));
      await prefs.setString(_kPrefsOrder, _memoryOrder.join(','));
    } catch (_) {
      /* cache é conveniência: a fonte é o Firestore */
    }
  }
}
