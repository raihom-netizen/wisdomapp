import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kDebugMode, kIsWeb, debugPrint;
import 'package:flutter/gestures.dart' show GestureBinding, PointerEvent;
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../utils/finance_server_totals.dart';
import '../utils/finance_transactions_hub.dart';
import 'finance_month_cache.dart';
import 'finance_opening_balance_service.dart';
import 'scale_rates_service.dart';
import 'user_settings_docs_cache.dart';

/// Sincronização automática entre aparelhos (dono, 07/12/2026 — mesmo modelo
/// do Gestão Yahweh e do Controle Total): «qualquer alteração (incluir,
/// editar, remover, excluir, bloquear, liberar) feita num aparelho tem que
/// aparecer sozinha em todos os outros — web, Android, iOS — em todos os
/// módulos, com custo quase zero».
///
/// O servidor (`alteracoesOnUserSubdocWrite`, e o gatilho dos buckets para os
/// lançamentos) deixa um registo em `sync_alteracoes/{uid}/itens` a cada
/// gravação em `users/{uid}/…` — por qualquer caminho: app, web, Open
/// Finance, Mercado Pago, servidor, sub-login.
///
/// Este serviço:
///  1. limpa da memória (RAM) só os caches dos módulos afetados;
///  2. no celular, renova no cache local do Firebase os documentos EXCLUÍDOS
///     (senão a leitura que começa pelo cache ainda mostrava o fantasma);
///  3. avisa as telas: [revisao] + [mexeuEm] (mixin `RecarregaComAlteracoes`)
///     e o [FinanceTransactionsHub] (Financeiro, painel, Agenda, widget).
///
/// 💰 Custo:
///  • escuta SÓ o registo mais novo (`orderBy emMs desc limit 1`) — parado =
///    0 leituras; cada alteração = 1 leitura da escuta + 1 da consulta dos
///    novos (`emMs > visto`, só o que ainda não foi visto);
///  • na web o WisdomApp usa o SDK do Firestore (sem REST), então também
///    escuta. Se a escuta cair (erro interno do SDK JS, regra, rede), entra a
///    consulta econômica do Gestão Yahweh: só com a aba VISÍVEL, a cada 60 s
///    se a pessoa mexeu no app nos últimos 5 min, a cada 5 min parada, nada
///    escondida — e tenta voltar a escutar;
///  • 1.ª vez no aparelho: 1 leitura para marcar o ponto de partida.
abstract final class AlteracoesSyncService {
  AlteracoesSyncService._();

  /// Sobe a cada lote de alterações aplicado.
  static final ValueNotifier<int> revisao = ValueNotifier<int>(0);

  /// Coleções (de `users/{uid}`) mudadas no último lote aplicado.
  static Set<String> ultimasColecoes = const <String>{};

  /// Documentos de `settings` mudados no último lote (ex.: `custom_categories`).
  static Set<String> ultimosSettings = const <String>{};

  /// O último lote tocou alguma de [colecoes]? `settings/<doc>` também vale.
  static bool mexeuEm(Iterable<String> colecoes) {
    for (final c in colecoes) {
      if (ultimasColecoes.contains(c)) return true;
      if (c.startsWith('settings/') &&
          ultimosSettings.contains(c.substring('settings/'.length))) {
        return true;
      }
    }
    return false;
  }

  static String? _uid;
  static StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _vivo;
  static Timer? _vivoDebounce;
  static Timer? _timer;
  static Timer? _religar;
  static int _falhas = 0;
  static bool _rodando = false;
  static bool _pendente = false;
  static _Ciclo? _ciclo;

  // Consulta econômica (só quando a escuta não está de pé).
  static bool _aoVivo = false;
  static bool _visivel = true;
  static DateTime _ultimaInteracao = DateTime.now();
  static DateTime _ultimaConsulta = DateTime.fromMillisecondsSinceEpoch(0);
  static bool _rotaGlobal = false;

  static CollectionReference<Map<String, dynamic>> _col(String uid) =>
      FirebaseFirestore.instance
          .collection('sync_alteracoes')
          .doc(uid)
          .collection('itens');

  static String _chave(String uid) => 'sync_alteracoes_visto_ms_$uid';

  /// Começa a acompanhar os dados do titular [fsUid] (idempotente). Para
  /// sub-login (e-mail autorizado) é o id do TITULAR.
  static void iniciar(String fsUid) {
    final uid = fsUid.trim();
    if (uid.isEmpty) {
      parar();
      return;
    }
    if (_uid == uid && (_vivo != null || _timer != null)) return;
    parar();
    _uid = uid;
    _ciclo ??= _Ciclo();
    _escutar(uid);
    unawaited(sincronizar());
  }

  /// Sai da conta / troca de titular.
  static void parar() {
    _vivo?.cancel();
    _vivo = null;
    _vivoDebounce?.cancel();
    _timer?.cancel();
    _timer = null;
    _religar?.cancel();
    _uid = null;
    _aoVivo = false;
    _falhas = 0;
    _pendente = false;
  }

  static void _escutar(String uid) {
    _vivo?.cancel();
    try {
      _vivo = _col(uid)
          .orderBy('emMs', descending: true)
          .limit(1)
          .snapshots()
          .listen(
        (snap) {
          _falhas = 0;
          if (!_aoVivo) {
            _aoVivo = true;
            _timer?.cancel();
            _timer = null;
          }
          // Cache é o que JÁ se sabia; só o servidor diz que algo mudou.
          if (snap.metadata.isFromCache || snap.docs.isEmpty) return;
          _vivoDebounce?.cancel();
          _vivoDebounce = Timer(
            const Duration(milliseconds: 1500),
            () => unawaited(sincronizar()),
          );
        },
        onError: (Object e) {
          if (kDebugMode) debugPrint('AlteracoesSyncService: $e');
          _caiuEscuta(uid);
        },
        // Na Web a escuta pode morrer com erro interno do SDK.
        onDone: () => _caiuEscuta(uid),
        cancelOnError: true,
      );
    } catch (_) {
      _caiuEscuta(uid);
    }
  }

  /// Escuta caiu: entra a consulta econômica e tenta escutar de novo depois.
  static void _caiuEscuta(String uid) {
    if (_uid != uid) return;
    _vivo = null;
    _aoVivo = false;
    _timer ??= Timer.periodic(const Duration(seconds: 20), (_) => _tique());
    if (!_rotaGlobal) {
      _rotaGlobal = true;
      try {
        GestureBinding.instance.pointerRouter.addGlobalRoute(_marcarInteracao);
      } catch (_) {}
    }
    _religar?.cancel();
    _falhas++;
    final segundos = (_falhas * 30).clamp(30, 600);
    _religar = Timer(Duration(seconds: segundos), () {
      if (_uid != uid || _vivo != null) return;
      _escutar(uid);
    });
  }

  static void _marcarInteracao(PointerEvent _) {
    _ultimaInteracao = DateTime.now();
  }

  static void _tique() {
    if (_aoVivo || !_visivel || _uid == null) return;
    final agora = DateTime.now();
    final ativo =
        agora.difference(_ultimaInteracao) < const Duration(minutes: 5);
    final intervalo =
        ativo ? const Duration(seconds: 60) : const Duration(minutes: 5);
    if (agora.difference(_ultimaConsulta) >= intervalo) {
      unawaited(sincronizar());
    }
  }

  static void _aoMudarCiclo(AppLifecycleState state) {
    _visivel = state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive;
    // Voltou à aba/app sem escuta de pé: 1 consulta na hora. Com a escuta,
    // ela retoma sozinha do ponto onde parou.
    if (state == AppLifecycleState.resumed && !_aoVivo && _uid != null) {
      _ultimaInteracao = DateTime.now();
      unawaited(sincronizar());
    }
  }

  /// Lê os registos novos e aplica. Devolve quantos foram aplicados.
  static Future<int> sincronizar() async {
    final uid = _uid;
    if (uid == null) return 0;
    if (_rodando) {
      _pendente = true;
      return 0;
    }
    if (FirebaseAuth.instance.currentUser == null) return 0;
    _rodando = true;
    _ultimaConsulta = DateTime.now();
    try {
      final prefs = await SharedPreferences.getInstance();
      final visto = prefs.getInt(_chave(uid)) ?? 0;
      final col = _col(uid);
      // 💰 Só os registos NOVOS: sem novidade = 1 leitura (o mínimo de uma
      // consulta). 1.ª vez no aparelho: só o mais novo, para marcar o ponto.
      final QuerySnapshot<Map<String, dynamic>> snap = visto == 0
          ? await col
              .orderBy('emMs', descending: true)
              .limit(1)
              .get(const GetOptions(source: Source.server))
          : await col
              .where('emMs', isGreaterThan: visto)
              .orderBy('emMs', descending: true)
              .limit(300)
              .get(const GetOptions(source: Source.server));
      if (_uid != uid) return 0;
      var maior = visto;
      final novos = <Map<String, dynamic>>[];
      for (final d in snap.docs) {
        final m = d.data();
        final ms = (m['emMs'] as num?)?.toInt() ?? 0;
        if (ms > maior) maior = ms;
        if (ms > visto) novos.add(m);
      }
      if (visto == 0) {
        // O que está na tela foi lido agora: nada velho a limpar.
        await prefs.setInt(_chave(uid), maior > 0 ? maior : 1);
        return 0;
      }
      if (novos.isEmpty) return 0;
      await _aplicar(uid, novos);
      await prefs.setInt(_chave(uid), maior);
      return novos.length;
    } catch (e) {
      if (kDebugMode) debugPrint('AlteracoesSyncService.sincronizar: $e');
      return 0;
    } finally {
      _rodando = false;
      if (_pendente) {
        _pendente = false;
        unawaited(Future<void>.delayed(
          const Duration(milliseconds: 300),
          sincronizar,
        ));
      }
    }
  }

  /// Coleções do Financeiro: limpar saldos/mês e avisar o hub.
  static const colecoesFinanceiro = <String>{
    'transactions',
    'finance_accounts',
    'fixed_expenses',
    'fixed_incomes',
    'bank_connections',
    'finance_parceiros',
    'investimentos',
    'goals',
    'contributions',
  };

  static Future<void> _aplicar(
    String uid,
    List<Map<String, dynamic>> novos,
  ) async {
    final colecoes = <String>{
      for (final m in novos)
        if ('${m['colecao'] ?? ''}'.isNotEmpty) '${m['colecao']}',
    };
    final settings = <String>{
      for (final m in novos)
        if (m['colecao'] == 'settings' && '${m['docId'] ?? ''}'.isNotEmpty)
          '${m['docId']}',
    };

    // 1) Memória (RAM) só dos módulos afetados.
    purgarModulosAlterados(uid, colecoes, settings);

    // 2) Celular (cache persistente do Firebase): o documento EXCLUÍDO em
    //    outro aparelho ainda estaria no cache local — a leitura do servidor
    //    o tira de lá. Editado/criado chega pela releitura da tela. Na web
    //    não há cache persistente: nada a renovar.
    if (!kIsWeb) {
      var n = 0;
      for (final m in novos) {
        if (m['tipo'] != 'excluido') continue;
        final p = '${m['path'] ?? ''}';
        if (p.isEmpty) continue;
        if (n++ >= 60) break;
        try {
          await FirebaseFirestore.instance
              .doc(p)
              .get(const GetOptions(source: Source.server))
              .timeout(const Duration(seconds: 6));
        } catch (_) {}
      }
    }

    // 3) Telas.
    ultimasColecoes = colecoes;
    ultimosSettings = settings;
    if (colecoes.any(colecoesFinanceiro.contains)) {
      FinanceTransactionsHub.notifyMutated(uid: uid);
    }
    revisao.value++;
  }

  /// Limpa da memória só o que os módulos de [colecoes] guardam. Coleção sem
  /// cache em RAM (Agenda, Escalas, Ocorrências, Locais…) não precisa: as
  /// telas escutam ao vivo ou relêem pelo mixin `RecarregaComAlteracoes`.
  static void purgarModulosAlterados(
    String uid,
    Set<String> colecoes, [
    Set<String> settings = const <String>{},
  ]) {
    if (colecoes.any(colecoesFinanceiro.contains)) {
      FinanceMonthCache.clearUid(uid);
      FinanceOpeningBalanceService.invalidateForUser(uid);
      FinanceServerTotals.invalidateForUser(uid);
    }
    if (colecoes.contains('settings')) {
      if (settings.isEmpty) {
        UserSettingsDocsCache.invalidate(uid);
      } else {
        for (final s in settings) {
          UserSettingsDocsCache.invalidate(uid, s);
        }
      }
      // Tarifas de hora extra (Escalas/Calculadora) mudadas em outro aparelho.
      if (settings.isEmpty ||
          settings.contains('scale_rates') ||
          settings.contains('controle_total_config')) {
        ScaleRatesService().invalidateMemory(uid);
      }
    }
  }
}

/// Sincroniza ao voltar o app/aba para o primeiro plano.
class _Ciclo with WidgetsBindingObserver {
  _Ciclo() {
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    AlteracoesSyncService._aoMudarCiclo(state);
  }
}
