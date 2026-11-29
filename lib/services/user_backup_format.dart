import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';

/// Formato do arquivo de backup do WISDOMAPP (funções puras, sem rede).
///
/// Versão 2 (21/11/2026): os tipos do Firestore viram objetos marcados
/// (`{"__tipo": "timestamp", "iso": ...}`), então a volta é exata — uma data
/// gravada como texto continua texto e um Timestamp volta Timestamp. O
/// formato antigo (versão 1, sem `formatVersion`) continua sendo lido.
abstract final class BackupFormato {
  static const int versaoAtual = 2;

  /// Máximo de operações por lote ao restaurar (o limite do Firestore é 500).
  static const int tamanhoLote = 400;

  /// Documentos lidos por página na exportação.
  static const int tamanhoPagina = 400;

  static const String marcaTipo = '__tipo';
}

/// Uma coleção (ou subcoleção) que entra no backup.
class ColecaoBackup {
  const ColecaoBackup(
    this.nome,
    this.rotulo, {
    this.pai,
    this.restauravel = true,
  });

  /// Nome da subcoleção (`transactions`, `contributions`…).
  final String nome;

  /// Coleção mãe quando é aninhada (`goals` para `goals/{id}/contributions`).
  final String? pai;

  final String rotulo;

  /// `false` = só o servidor grava (as regras negam escrita do app): vai no
  /// arquivo para consulta, mas não é restaurada.
  final bool restauravel;

  /// Chave no JSON: `transactions` ou `goals/contributions`.
  String get chave => pai == null ? nome : '$pai/$nome';
}

/// Catálogo das coleções do usuário no backup (WISDOMAPP).
///
/// Entram os DADOS do usuário (`users/{uid}/…`). Ficam de fora: tokens
/// (fcmTokens, deviceTokens), fila de alertas da agenda (agendaAlerts, é
/// recalculada), lixeira da agenda (agenda_lixeira), caches/estatísticas
/// calculadas (finance_stats, finance_*_buckets, insights_cache), conexões
/// bancárias (bank_connections) e pastas só do servidor (private,
/// entitlement_payments, bank_connection_entitlements).
/// `budgets`, `quotes`, `payments` e `category_types` continuam no catálogo
/// porque os backups antigos do WISDOMAPP traziam essas coleções.
const List<ColecaoBackup> kColecoesBackup = [
  ColecaoBackup('settings', 'Configurações'),
  ColecaoBackup('locations', 'Locais de trabalho'),
  ColecaoBackup('scales', 'Escalas e plantões'),
  ColecaoBackup('reminders', 'Agenda e compromissos'),
  ColecaoBackup('ocorrencias', 'Produtividade / ocorrências'),
  ColecaoBackup('finance_accounts', 'Contas e cartões'),
  ColecaoBackup('transactions', 'Lançamentos financeiros'),
  ColecaoBackup('fixed_expenses', 'Despesas fixas'),
  ColecaoBackup('fixed_incomes', 'Receitas fixas'),
  ColecaoBackup('finance_parceiros', 'Clientes e fornecedores'),
  ColecaoBackup('goals', 'Metas'),
  ColecaoBackup('contributions', 'Lançamentos das metas', pai: 'goals'),
  ColecaoBackup('investimentos', 'Investimentos'),
  ColecaoBackup('course_progress', 'Progresso dos cursos'),
  ColecaoBackup('budgets', 'Orçamentos (antigo)'),
  ColecaoBackup('quotes', 'Cotações (antigo)'),
  ColecaoBackup('payments', 'Pagamentos (antigo)'),
  ColecaoBackup('category_types', 'Categorias (antigo)'),
];

/// Documentos de `settings` que nunca entram no backup nem são restaurados:
/// vínculo com calendários externos e Google Drive (podem ter dados de
/// acesso), credenciais do Mercado Pago e a própria configuração do backup
/// (restaurar apagaria a escolha atual).
const Set<String> kSettingsForaDoBackup = {
  'backup',
  'google_calendar_integration',
  'apple_calendar_integration',
  'googledrive',
  'mercadopago',
  'mercadopago_partner',
};

/// Campos do perfil (`users/{uid}`) que a restauração NUNCA regrava: plano,
/// licença, papel, saldos e direitos comprados (as regras recusam e não faz
/// sentido voltar um plano antigo) e o vínculo com outras contas.
const Set<String> _camposPerfilProtegidos = {
  'role',
  'plan',
  'planStatus',
  'licenseExpiresAt',
  'licenseValidUntilIncludingGrace',
  'email',
  'uid',
  'createdAt',
  'authorizedDelegateEmails',
  'linkedPrincipalUid',
  'callBlockSubLogins',
  'adminLevel',
  'adminCapability',
  'isPremiumPro',
  'premiumPro',
  'premiumProIncludedBankConnections',
  'financeProTeste',
  'testeGratis',
  'isAdmin',
  'planCode',
  'statusAssinatura',
  'status',
  'dataExpiracao',
  'lastPaymentDate',
  'lastPaymentId',
  'lastIosIapProductId',
  'lastIosIapVerifiedAt',
  'partnershipId',
  'partnershipName',
  'partnershipGrantedAt',
  'assegoMember',
  'assegoGrantedAt',
  'removedByAdminAt',
};

const List<String> _prefixosPerfilProtegidos = [
  'license',
  'plano',
  'fcm',
  'trial',
  'premium',
  'financePro',
  'subscription',
  'entitlement',
  'mp',
  'lastPayment',
  'lastIos',
  'partnership',
  'assego',
];

bool campoPerfilProtegido(String campo) {
  if (_camposPerfilProtegidos.contains(campo)) return true;
  for (final p in _prefixosPerfilProtegidos) {
    if (campo.startsWith(p)) return true;
  }
  return false;
}

ColecaoBackup? colecaoPorChave(String chave) {
  for (final c in kColecoesBackup) {
    if (c.chave == chave) return c;
  }
  return null;
}

// ---------------------------------------------------------------------------
// Ida: Firestore → JSON
// ---------------------------------------------------------------------------

/// Converte um valor do Firestore em algo que o JSON aceita, marcando os tipos.
Object? valorParaJson(Object? v) {
  if (v == null || v is bool || v is String) return v;
  if (v is num) {
    if (v is double && (v.isNaN || v.isInfinite)) return null;
    return v;
  }
  if (v is Timestamp) {
    return {
      BackupFormato.marcaTipo: 'timestamp',
      'iso': v.toDate().toUtc().toIso8601String(),
    };
  }
  if (v is DateTime) {
    return {
      BackupFormato.marcaTipo: 'timestamp',
      'iso': v.toUtc().toIso8601String(),
    };
  }
  if (v is GeoPoint) {
    return {
      BackupFormato.marcaTipo: 'geopoint',
      'lat': v.latitude,
      'lng': v.longitude,
    };
  }
  if (v is DocumentReference) {
    return {BackupFormato.marcaTipo: 'ref', 'path': v.path};
  }
  if (v is Blob) {
    return {BackupFormato.marcaTipo: 'bytes', 'base64': base64Encode(v.bytes)};
  }
  if (v is Map) {
    return <String, Object?>{
      for (final e in v.entries) e.key.toString(): valorParaJson(e.value),
    };
  }
  if (v is Iterable) return v.map(valorParaJson).toList();
  return v.toString();
}

Map<String, Object?> mapaParaJson(Map<String, dynamic> dados) =>
    valorParaJson(dados)! as Map<String, Object?>;

// ---------------------------------------------------------------------------
// Volta: JSON → Firestore
// ---------------------------------------------------------------------------

/// Data ISO exatamente como a versão 1 gravava (`toUtc().toIso8601String()`,
/// sempre terminando em `Z`). Mais estrito que antes: texto do usuário como
/// «2025-02-18T10:00» não vira Timestamp por engano.
final RegExp _isoV1 =
    RegExp(r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d{1,6})?Z$');

/// Converte o valor lido do arquivo de volta ao tipo do Firestore.
///
/// [versao] 1 = arquivo antigo (datas ISO soltas); 2 = tipos marcados.
/// [resolverRef] monta um DocumentReference a partir do caminho (precisa do
/// Firestore; sem ele, a referência volta como texto do caminho).
Object? valorDoJson(
  Object? v, {
  required int versao,
  Object? Function(String path)? resolverRef,
}) {
  if (v == null || v is bool || v is num) return v;
  if (v is String) {
    if (versao < 2 && _isoV1.hasMatch(v)) {
      final dt = DateTime.tryParse(v);
      if (dt != null) return Timestamp.fromDate(dt);
    }
    return v;
  }
  if (v is Map) {
    final tipo = v[BackupFormato.marcaTipo];
    if (versao >= 2 && tipo is String) {
      switch (tipo) {
        case 'timestamp':
          final dt = DateTime.tryParse('${v['iso']}');
          if (dt != null) return Timestamp.fromDate(dt);
          return null;
        case 'geopoint':
          final lat = v['lat'];
          final lng = v['lng'];
          if (lat is num && lng is num) {
            return GeoPoint(lat.toDouble(), lng.toDouble());
          }
          return null;
        case 'ref':
          final path = '${v['path']}';
          return resolverRef?.call(path) ?? path;
        case 'bytes':
          try {
            return Blob(base64Decode('${v['base64']}'));
          } catch (_) {
            return null;
          }
      }
    }
    return <String, Object?>{
      for (final e in v.entries)
        e.key.toString():
            valorDoJson(e.value, versao: versao, resolverRef: resolverRef),
    };
  }
  if (v is List) {
    return v
        .map((e) => valorDoJson(e, versao: versao, resolverRef: resolverRef))
        .toList();
  }
  return v;
}

/// Divide [itens] em lotes de no máximo [tamanho].
List<List<T>> dividirEmLotes<T>(List<T> itens,
    [int tamanho = BackupFormato.tamanhoLote]) {
  assert(tamanho > 0);
  final out = <List<T>>[];
  for (var i = 0; i < itens.length; i += tamanho) {
    out.add(itens.sublist(
        i, i + tamanho > itens.length ? itens.length : i + tamanho));
  }
  return out;
}

// ---------------------------------------------------------------------------
// Leitura do arquivo
// ---------------------------------------------------------------------------

/// Backup já lido do arquivo (antigo ou novo).
class BackupLido {
  BackupLido({
    required this.versao,
    required this.exportadoEm,
    required this.uid,
    required this.perfil,
    required this.colecoes,
    required this.puladasNaExportacao,
  });

  final int versao;
  final String exportadoEm;
  final String? uid;
  final Map<String, dynamic>? perfil;

  /// chave → documentos (cada um com `id` e, se aninhado, `_parentId`).
  final Map<String, List<Map<String, dynamic>>> colecoes;

  /// Coleções que a exportação não conseguiu ler (só informativo).
  final List<String> puladasNaExportacao;

  int contagem(String chave) => colecoes[chave]?.length ?? 0;

  /// Chaves que esta versão sabe restaurar e que têm itens.
  List<ColecaoBackup> get restauraveis => [
        for (final c in kColecoesBackup)
          if (c.restauravel && contagem(c.chave) > 0) c,
      ];

  /// Chaves do arquivo que não serão restauradas (somente leitura ou
  /// coleções antigas que não existem mais, ex.: `budgets`).
  Map<String, String> get naoRestauraveis {
    final out = <String, String>{};
    for (final e in colecoes.entries) {
      if (e.value.isEmpty) continue;
      final c = colecaoPorChave(e.key);
      if (c == null) {
        out[e.key] = 'coleção antiga, não existe mais no app';
      } else if (!c.restauravel) {
        out[e.key] = 'somente leitura (gravada pelo servidor)';
      }
    }
    return out;
  }
}

/// Lê o mapa já decodificado do JSON. Retorna `null` se não for um backup.
BackupLido? lerBackup(Object? decodificado) {
  if (decodificado is! Map) return null;
  final cols = decodificado['collections'];
  if (cols is! Map) return null;
  final versaoRaw = decodificado['formatVersion'];
  final versao = versaoRaw is num ? versaoRaw.toInt() : 1;
  final colecoes = <String, List<Map<String, dynamic>>>{};
  for (final e in cols.entries) {
    final lista = e.value;
    if (lista is! List) continue;
    colecoes[e.key.toString()] = [
      for (final item in lista)
        if (item is Map) Map<String, dynamic>.from(item),
    ];
  }
  final puladas = <String>[];
  final sk = decodificado['skipped'];
  if (sk is List) {
    for (final s in sk) {
      if (s is Map && s['colecao'] != null) {
        puladas.add('${s['colecao']}');
      } else if (s is String) {
        puladas.add(s);
      }
    }
  }
  final perfil = decodificado['profile'];
  return BackupLido(
    versao: versao,
    exportadoEm: decodificado['exportedAt']?.toString() ?? '',
    uid: decodificado['uid']?.toString(),
    perfil: perfil is Map ? Map<String, dynamic>.from(perfil) : null,
    colecoes: colecoes,
    puladasNaExportacao: puladas,
  );
}

/// Uma gravação da restauração: `users/{uid}/<caminhoColecao>/<id>`.
class OperacaoRestauro {
  const OperacaoRestauro({
    required this.chave,
    required this.caminhoColecao,
    required this.id,
    required this.dados,
  });

  /// Chave da coleção no backup (para o resumo).
  final String chave;

  /// Segmentos abaixo de `users/{uid}`: `['transactions']` ou
  /// `['goals', '<idDaMeta>', 'contributions']`.
  final List<String> caminhoColecao;
  final String id;
  final Map<String, dynamic> dados;

  String get caminhoRelativo => '${caminhoColecao.join('/')}/$id';
}

/// Monta as gravações da restauração para as coleções em [chaves].
/// Pais vêm antes dos filhos (a ordem do catálogo garante isso).
List<OperacaoRestauro> planejarRestauro(
  BackupLido backup, {
  required Set<String> chaves,
  Object? Function(String path)? resolverRef,
}) {
  final ops = <OperacaoRestauro>[];
  for (final c in kColecoesBackup) {
    if (!c.restauravel || !chaves.contains(c.chave)) continue;
    final lista = backup.colecoes[c.chave];
    if (lista == null) continue;
    for (final item in lista) {
      final id = item['id']?.toString() ?? '';
      if (id.isEmpty || id.contains('/')) continue;
      if (c.chave == 'settings' && kSettingsForaDoBackup.contains(id)) continue;
      final dados = Map<String, dynamic>.from(item)..remove('id');
      List<String> caminho;
      if (c.pai != null) {
        final pai = dados.remove('_parentId')?.toString() ?? '';
        if (pai.isEmpty || pai.contains('/')) continue;
        caminho = [c.pai!, pai, c.nome];
      } else {
        caminho = [c.nome];
      }
      ops.add(OperacaoRestauro(
        chave: c.chave,
        caminhoColecao: caminho,
        id: id,
        dados: Map<String, dynamic>.from(valorDoJson(dados,
            versao: backup.versao, resolverRef: resolverRef)! as Map),
      ));
    }
  }
  return ops;
}

/// Perfil a regravar: sem os campos protegidos. `null` se não sobrar nada.
Map<String, dynamic>? perfilParaRestaurar(
  BackupLido backup, {
  Object? Function(String path)? resolverRef,
}) {
  final p = backup.perfil;
  if (p == null || p.isEmpty) return null;
  final filtrado = <String, dynamic>{
    for (final e in p.entries)
      if (!campoPerfilProtegido(e.key)) e.key: e.value,
  };
  if (filtrado.isEmpty) return null;
  return Map<String, dynamic>.from(valorDoJson(filtrado,
      versao: backup.versao, resolverRef: resolverRef)! as Map);
}

// ---------------------------------------------------------------------------
// Agenda do backup automático
// ---------------------------------------------------------------------------

/// Último horário agendado que já passou (o «período» atual).
///
/// Diário: hoje às [hora] (ou ontem, se ainda não chegou a hora).
/// Semanal: o dia mais recente de [diasSemana] (1 = segunda … 7 = domingo)
/// às [hora].
DateTime ultimoHorarioAgendado({
  required DateTime agora,
  required String frequencia,
  required int hora,
  required List<int> diasSemana,
}) {
  final h = hora.clamp(0, 23);
  final hoje = DateTime(agora.year, agora.month, agora.day, h);
  if (frequencia != 'weekly') {
    return agora.isBefore(hoje) ? hoje.subtract(const Duration(days: 1)) : hoje;
  }
  final dias = diasSemana.where((d) => d >= 1 && d <= 7).toSet();
  if (dias.isEmpty) dias.add(1);
  for (var i = 0; i <= 7; i++) {
    final d = DateTime(agora.year, agora.month, agora.day - i, h);
    if (dias.contains(d.weekday) && !agora.isBefore(d)) return d;
  }
  return hoje.subtract(const Duration(days: 7));
}

/// `true` quando o backup do período atual ainda não foi feito.
/// No máximo uma vez por período escolhido.
bool backupAutomaticoVencido({
  required DateTime agora,
  required DateTime? ultimaExecucao,
  required String frequencia,
  required int hora,
  required List<int> diasSemana,
}) {
  if (ultimaExecucao == null) return true;
  final ultimo = ultimoHorarioAgendado(
    agora: agora,
    frequencia: frequencia,
    hora: hora,
    diasSemana: diasSemana,
  );
  return ultimaExecucao.isBefore(ultimo);
}

/// Lê `weeklyDays` do doc de configuração (lista de 1..7; padrão segunda).
List<int> diasSemanaDoDoc(Object? raw) {
  if (raw is! List) return [1];
  final dias = raw
      .map((e) => e is num ? e.toInt() : int.tryParse('$e') ?? 0)
      .where((d) => d >= 1 && d <= 7)
      .toSet()
      .toList()
    ..sort();
  return dias.isEmpty ? [1] : dias;
}

/// Nome do arquivo: `wisdomapp-backup-2026-11-29-2230.json`.
///
/// A restauração lê o CONTEÚDO (não o nome): arquivos antigos do WISDOMAPP
/// (`controle-total-backup-AAAA-MM-DD.json`) continuam aceitos.
String nomeArquivoBackup(DateTime agora) {
  String dois(int n) => n.toString().padLeft(2, '0');
  return 'wisdomapp-backup-${agora.year}-${dois(agora.month)}-'
      '${dois(agora.day)}-${dois(agora.hour)}${dois(agora.minute)}.json';
}

/// Prefixos de nome que o app já usou para o arquivo de backup.
const List<String> kPrefixosArquivoBackup = [
  'wisdomapp-backup-',
  'controle-total-backup-',
];
