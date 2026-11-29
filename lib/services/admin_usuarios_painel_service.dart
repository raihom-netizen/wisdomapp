import 'package:cloud_functions/cloud_functions.dart';

/// Painel admin › Usuários: números que vêm do SERVIDOR (porte do Controle
/// Total, 29/11/2026).
///
/// Lê `ctAdminUsuariosPainel` (functions/admin_usuarios_painel.js do
/// WISDOMAPP — admin/suporte; master sempre) e converte para o mesmo modelo
/// que o cabeçalho moderno do CT usa: base real (titulares, sub-logins, sem
/// e-mail, removidos), KPIs de cadastros, séries de novos cadastros, os mais
/// recentes e receita × taxas do Mercado Pago. Assim Web, Android e iPhone
/// mostram o mesmo — o celular não depende do cache offline do Firestore.
///
/// O servidor guarda 10 min de cache (`admin_stats/usuarios_painel`);
/// `forcar: true` refaz a conta.
class AdminUsuariosPainelService {
  AdminUsuariosPainelService._();

  static Future<AdminUsuariosPainel>? _emAndamento;
  static DateTime? _em;

  static HttpsCallable get _fn =>
      FirebaseFunctions.instanceFor(region: 'us-central1').httpsCallable(
        'ctAdminUsuariosPainel',
        options: HttpsCallableOptions(timeout: const Duration(seconds: 120)),
      );

  /// Cache de 60 s no aparelho (a lista e o cabeçalho usam a mesma leitura).
  static Future<AdminUsuariosPainel> carregar({bool forcar = false}) {
    final velho =
        _em == null || DateTime.now().difference(_em!) > const Duration(seconds: 60);
    if (forcar || velho || _emAndamento == null) {
      _em = DateTime.now();
      _emAndamento = _buscar(forcar).catchError((Object e) {
        _emAndamento = null; // erro não fica preso no cache
        throw e;
      });
    }
    return _emAndamento!;
  }

  static Future<AdminUsuariosPainel> _buscar(bool forcar) async {
    final r = await _fn.call<Object?>({if (forcar) 'forcar': true});
    return AdminUsuariosPainel.fromServidor(_mapa(r.data));
  }
}

Map<String, dynamic> _mapa(Object? v) =>
    v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};

List<Map<String, dynamic>> _lista(Object? v) => v is List
    ? [
        for (final e in v)
          if (e is Map) Map<String, dynamic>.from(e)
      ]
    : const [];

double _n(Object? v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
int _i(Object? v) => _n(v).round();
DateTime? _t(Object? v) {
  final ms = _n(v).toInt();
  return ms > 0 ? DateTime.fromMillisecondsSinceEpoch(ms) : null;
}

/// Contagens da base (servidor).
class AdminUsuariosContagem {
  AdminUsuariosContagem(this._m);
  final Map<String, dynamic> _m;

  int get totalDocs => _i(_m['totalDocs']);
  int get titulares => _i(_m['titulares']);
  int get sublogins => _i(_m['sublogins']);
  int get fantasmas => _i(_m['fantasmas']);
  int get removidos => _i(_m['removidos']);
  int get equipe => _i(_m['equipe']);
  int get novosHoje => _i(_m['novosHoje']);
  int get novos7 => _i(_m['novos7']);
  int get novos30 => _i(_m['novos30']);
  int get novosMes => _i(_m['novosMes']);
  int get novosMesAnterior => _i(_m['novosMesAnterior']);
  int get semCreatedAt => _i(_m['semCreatedAt']);
  int get ativos => _i(_m['licencaAtiva']);
  int get vencidos => _i(_m['licencaVencida']);
  int get semLicenca => _i(_m['semLicenca']);
  int get vencendo7 => _i(_m['vencendo7']);
  int get vencendo30 => _i(_m['vencendo30']);
  int get pagantesAtivos => _i(_m['pagante_ativo']);
  int get pagantesVencidos => _i(_m['pagante_vencido']);
  int get cortesia => _i(_m['cortesia']);
  int get convenio => _i(_m['convenio']);
  int get free => _i(_m['free']);
  int get ativos7Ping => _i(_m['ativos7']);
  int get ativos30Ping => _i(_m['ativos30']);

  /// android | ios | web | outra | sem_ping
  Map<String, int> get plataforma {
    final m = <String, int>{
      for (final e in _mapa(_m['plataforma']).entries) e.key: _i(e.value),
    };
    m['sem_ping'] = (m.remove('sem_registro') ?? 0) + (m['sem_ping'] ?? 0);
    return m;
  }
}

/// Um titular/sub-login como o servidor devolve.
class AdminUsuarioLinha {
  AdminUsuarioLinha(Map<String, dynamic> m)
      : uid = (m['uid'] ?? '').toString(),
        nome = (m['nome'] ?? '').toString(),
        email = (m['email'] ?? '').toString(),
        plano = (m['plano'] ?? '').toString(),
        plataforma = (m['plataforma'] ?? '').toString(),
        comercial = (m['situacao'] ?? '').toString(),
        removido = m['removido'] == true,
        criado = _t(m['criadoEm']),
        criadoPeloServidor = m['criadoFonte'] == 'createTime',
        ultimoPing = _t(m['ultimoAcesso']),
        vence = _t(m['vence']),
        pagoBruto = _n(m['totalPago']),
        pagamentos = _i(m['pagamentos']),
        ultimoPagamento = _t(m['ultimoPagamento']);

  final String uid;
  final String nome;
  final String email;
  final String plano;
  final String plataforma;

  /// equipe | convenio | pagante_ativo | pagante_vencido | cortesia | free | subconta
  final String comercial;
  final bool removido;
  final DateTime? criado;

  /// Doc antigo sem `createdAt`: a data é o `createTime` do documento.
  final bool criadoPeloServidor;
  final DateTime? ultimoPing;
  final DateTime? vence;
  final double pagoBruto;
  final int pagamentos;
  final DateTime? ultimoPagamento;
}

/// Mantém o nome do CT (os cartões «mais recentes» usam o mesmo tipo).
typedef AdminUsuarioRecente = AdminUsuarioLinha;

/// Receita do mês (Mercado Pago aprovado − estornos).
class AdminUsuariosFinanceiro {
  AdminUsuariosFinanceiro(this._m);
  final Map<String, dynamic> _m;

  String get mes => (_m['mes'] ?? '').toString();
  double get receitaBruta => _n(_m['receitaBruta']);
  double get receitaLiquida => _n(_m['receitaLiquida']);
  double get estornos => _n(_m['estornos']);
  int get pagamentos => _i(_m['pagamentos']);

  /// Taxa do Mercado Pago = bruto − líquido recebido.
  double get taxaMp {
    final t = receitaBruta - receitaLiquida;
    return t > 0 ? t : 0;
  }

  double get totalDespesas => taxaMp + estornos;
  double get lucro => receitaBruta - totalDespesas;
  double? get margem =>
      receitaBruta <= 0 ? null : (lucro / receitaBruta) * 100;
}

class AdminUsuariosPainel {
  AdminUsuariosPainel({
    required this.geradoEm,
    required this.mesAtual,
    required this.doCache,
    required this.avisos,
    required this.contagem,
    required this.serieDiaria,
    required this.serieMensal,
    required this.recentes,
    required this.porUid,
    required this.financeiro,
    required this.historico,
  });

  factory AdminUsuariosPainel.fromServidor(Map<String, dynamic> m) {
    final porUid = <String, AdminUsuarioLinha>{
      for (final u in _lista(m['usuarios']))
        if ((u['uid'] ?? '').toString().isNotEmpty)
          (u['uid'] ?? '').toString(): AdminUsuarioLinha(u),
    };
    final recentesIds = (m['recentes'] is List)
        ? [for (final e in m['recentes'] as List) '$e']
        : const <String>[];
    final hist = _lista(m['historico']);
    return AdminUsuariosPainel(
      geradoEm: _t(m['geradoEm']),
      mesAtual: (m['mesAtual'] ?? '').toString(),
      doCache: m['doCache'] == true,
      avisos: [for (final a in (m['avisos'] as List?) ?? const []) '$a'],
      contagem: AdminUsuariosContagem(_mapa(m['contagem'])),
      serieDiaria: [
        for (final d in _lista(m['serieDiaria']))
          (dia: (d['dia'] ?? '').toString(), novos: _i(d['novos'])),
      ],
      serieMensal: [
        for (final d in _lista(m['serieMensal']))
          (mes: (d['mes'] ?? '').toString(), novos: _i(d['novos'])),
      ],
      recentes: [
        for (final id in recentesIds)
          if (porUid[id] != null) porUid[id]!,
      ],
      porUid: porUid,
      financeiro: AdminUsuariosFinanceiro(
          hist.isEmpty ? _mapa(m['financeiroMes']) : hist.last),
      historico: [
        for (final h in hist) AdminUsuariosFinanceiro(h),
      ],
    );
  }

  final DateTime? geradoEm;
  final String mesAtual;
  final bool doCache;
  final List<String> avisos;
  final AdminUsuariosContagem contagem;
  final List<({String dia, int novos})> serieDiaria;
  final List<({String mes, int novos})> serieMensal;
  final List<AdminUsuarioLinha> recentes;
  final Map<String, AdminUsuarioLinha> porUid;
  final AdminUsuariosFinanceiro financeiro;
  final List<AdminUsuariosFinanceiro> historico;
}
