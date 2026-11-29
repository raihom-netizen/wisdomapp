// Origem da aplicação: MANUAL (o usuário lança) ou AUTOMÁTICA (Open Finance
// do Finance Pro — `functions/polp_investimentos.js` grava a posição do banco).
//
// Automática: o valor é o DO BANCO (`valorBrutoBanco`/`valorLiquidoBanco`).
// O doc vem com `indexador: manual` + `valorAtual` = bruto do banco, então o
// cálculo (investimentos_calculo.dart) segue igual; aqui só se lê o que o
// banco informou e o vínculo com a manual (`vinculadoA`), que tira a manual
// da soma para não contar duas vezes.

import 'package:cloud_firestore/cloud_firestore.dart';

import 'investimentos_calculo.dart';

extension InvestimentoOrigem on Investimento {
  Map<String, dynamic> get _x => extras;

  double? _num(String k) {
    final v = _x[k];
    if (v is num) return v.toDouble();
    return double.tryParse('${v ?? ''}');
  }

  String _str(String k) => (_x[k] ?? '').toString();

  /// Posição lida do banco pelo Open Finance.
  bool get automatico => _str('origem') == 'openfinance';

  /// Manual vinculada a uma automática (fica de fora das somas).
  String get vinculadoA => _str('vinculadoA');
  bool get vinculada => vinculadoA.isNotEmpty;

  /// Entra no total/bancos/gráficos da carteira.
  bool get contaNaCarteira => ativo && !vinculada;

  double? get valorBrutoBanco => _num('valorBrutoBanco');
  double? get valorLiquidoBanco => _num('valorLiquidoBanco');
  double? get irBanco => _num('irBanco');
  double? get iofBanco => _num('iofBanco');

  DateTime? get atualizadoBancoEm {
    final v = _x['atualizadoBancoEm'] ?? _x['sincronizadoEm'];
    if (v is Timestamp) return v.toDate();
    if (v is DateTime) return v;
    return v == null ? null : DateTime.tryParse(v.toString());
  }

  String get rotuloTaxaBanco => _str('rotuloTaxaBanco');
  String get nomeBanco => _str('nomeBanco');
  String get consentId => _str('consentId');
  bool get encerradaNoBanco => _x['encerradaNoBanco'] == true;
  bool get saldoPendente => _x['saldoPendente'] == true;
  String get vinculoManualId => _str('vinculoManualId');

  /// Manual parecida que o servidor sugeriu vincular.
  ({String id, String nome})? get sugestaoVinculo {
    final s = _x['sugestaoVinculo'];
    if (s is! Map) return null;
    final id = (s['investimentoId'] ?? '').toString();
    if (id.isEmpty) return null;
    return (id: id, nome: (s['nome'] ?? 'Aplicação').toString());
  }

  /// Movimentos que o banco informou (só exibição).
  List<Map<String, dynamic>> get movimentosBanco =>
      ((_x['movimentosBanco'] as List?) ?? const []).whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();

  /// Taxa para mostrar: a do banco (automática) ou a do cadastro.
  String get rotuloTaxaExibicao =>
      automatico ? (rotuloTaxaBanco.isNotEmpty ? rotuloTaxaBanco : 'Valor do banco') : rotuloTaxa(this);

  /// Aporte mensal programado (manual).
  ({double valor, int dia, String contaId, String ultimoMes})? get aporteMensal {
    final a = _x['aporteMensal'];
    if (a is! Map || a['ativo'] == false) return null;
    final v = a['valor'];
    final valor = v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;
    if (valor <= 0) return null;
    final d = a['dia'];
    return (
      valor: valor,
      dia: ((d is num ? d.toInt() : int.tryParse('${d ?? ''}') ?? 1)).clamp(1, 28),
      contaId: (a['contaId'] ?? '').toString(),
      ultimoMes: (a['ultimoMes'] ?? '').toString(),
    );
  }
}

/// Líquido para somar: o do banco na automática; o estimado na manual.
double liquidoParaSomar(Investimento i, PosicaoInvestimento p) {
  if (i.automatico) {
    final l = i.valorLiquidoBanco;
    if (l != null && l > 0) return l;
  }
  return p.liquido;
}

/// «atualizado às 14:32» (hoje) / «atualizado em 03/10 às 09:15».
String rotuloAtualizadoBanco(DateTime? em, {DateTime? agora}) {
  if (em == null) return 'aguardando o banco';
  final l = em.toLocal();
  final n = (agora ?? DateTime.now()).toLocal();
  String dd(int v) => v.toString().padLeft(2, '0');
  final hora = '${dd(l.hour)}:${dd(l.minute)}';
  if (l.year == n.year && l.month == n.month && l.day == n.day) return 'atualizado às $hora';
  return 'atualizado em ${dd(l.day)}/${dd(l.month)} às $hora';
}

/// Aporte mensal que já venceu no mês e ainda não foi feito.
bool aporteMensalPendente(Investimento i, String hojeIso) {
  final a = i.aporteMensal;
  if (a == null || !i.ativo || i.automatico) return false;
  final mes = hojeIso.substring(0, 7);
  if (a.ultimoMes == mes) return false;
  final dia = int.tryParse(hojeIso.substring(8, 10)) ?? 1;
  return dia >= a.dia;
}
