import 'package:controle_total_premium/l10n/traducoes.dart';
// Origem: Controle Total `utils/vendas_parcelamento.dart` (b581b87b). O
// WisdomApp não tem Vendas: a parcela ([VendaParcela]), o plano
// ([VendasService.planoDePagamento]) e [somarMesesNoDia] vêm junto, no fim
// deste arquivo, iguais aos do CT.

/// PARCELAMENTO do pedido/venda e do checkout (fiado / a prazo e crédito).
///
/// Não há regra nova de cálculo: o plano sai de
/// [VendasService.planoDePagamento] (aqui, no fim do arquivo) (o MESMO da «Nova venda / pedido» e do
/// bot — divisão em centavos, a última parcela leva o resto, intervalo mensal
/// no mesmo dia), com o acréscimo escolhido convertido para os dois campos
/// que ele já entende (juros % por parcela e acréscimo R$ por parcela).
/// Por cima, só duas coisas opcionais desta tela: o acréscimo «R$ no total»
/// cai EXATO (o centavo que sobra vai na última parcela) e a edição de uma
/// parcela (valor/data) redistribui o resto sem mudar o total.

/// Intervalo entre as parcelas, em dias (0 = todo mês no mesmo dia).
class VendasIntervalo {
  VendasIntervalo._();
  static const mensal = 0;
  static const quinzenal = 15;
  static const semanal = 7;

  static String rotulo(int dias) => switch (dias) {
        mensal => 'Mensal',
        quinzenal => 'Quinzenal',
        semanal => 'Semanal',
        _ => 'A cada $dias dias',
      };
}

/// Como o acréscimo é cobrado.
enum VendasAcrescimoModo {
  /// % sobre o valor parcelado, uma vez.
  pctTotal,

  /// R$ no total (dividido pelas parcelas).
  rsTotal,

  /// % AO MÊS, juros simples: total = parcelado × (1 + taxa × nº de parcelas).
  pctMes,

  /// R$ em cada parcela (por mês).
  rsMes,
}

extension VendasAcrescimoModoRotulo on VendasAcrescimoModo {
  String get rotulo => switch (this) {
        VendasAcrescimoModo.pctTotal => '% no total',
        VendasAcrescimoModo.rsTotal => 'R\$ no total',
        VendasAcrescimoModo.pctMes => '% ao mês',
        VendasAcrescimoModo.rsMes => 'R\$ por parcela',
      };

  bool get emPct => this == VendasAcrescimoModo.pctTotal || this == VendasAcrescimoModo.pctMes;
}

/// O que a pessoa escolheu na tela.
class VendasParcelamentoConfig {
  const VendasParcelamentoConfig({
    this.parcelas = 1,
    required this.primeira,
    this.intervaloDias = VendasIntervalo.mensal,
    this.entrada = 0,
    this.entradaPct = false,
    this.formaEntrada = 'pix',
    this.formaParcelas = 'fiado',
    this.acrescimo = 0,
    this.acrescimoModo = VendasAcrescimoModo.pctTotal,
    this.desconto = 0,
    this.descontoPct = false,
    this.valoresEditados = const {},
    this.datasEditadas = const {},
    this.dataEntrada,
  });

  /// Dia em que a ENTRADA é paga (null = no 1º vencimento, como o «sinal» do
  /// formulário). No checkout é o dia da venda: as parcelas começam em [primeira].
  final DateTime? dataEntrada;

  /// Limite de parcelas da tela (igual ao formulário da venda).
  static const maxParcelas = 48;

  final int parcelas;
  final DateTime primeira;
  final int intervaloDias;
  final double entrada;
  final bool entradaPct;
  final String formaEntrada;
  final String formaParcelas;
  final double acrescimo;
  final VendasAcrescimoModo acrescimoModo;
  final double desconto;
  final bool descontoPct;

  /// Parcela (número no plano) → valor digitado pela pessoa.
  final Map<int, double> valoresEditados;

  /// Parcela (número no plano) → vencimento escolhido pela pessoa.
  final Map<int, DateTime> datasEditadas;

  int get n => parcelas.clamp(1, maxParcelas);

  VendasParcelamentoConfig copyWith({
    int? parcelas,
    DateTime? primeira,
    int? intervaloDias,
    double? entrada,
    bool? entradaPct,
    String? formaEntrada,
    String? formaParcelas,
    double? acrescimo,
    VendasAcrescimoModo? acrescimoModo,
    double? desconto,
    bool? descontoPct,
    Map<int, double>? valoresEditados,
    Map<int, DateTime>? datasEditadas,
    DateTime? dataEntrada,
  }) =>
      VendasParcelamentoConfig(
        parcelas: parcelas ?? this.parcelas,
        primeira: primeira ?? this.primeira,
        intervaloDias: intervaloDias ?? this.intervaloDias,
        entrada: entrada ?? this.entrada,
        entradaPct: entradaPct ?? this.entradaPct,
        formaEntrada: formaEntrada ?? this.formaEntrada,
        formaParcelas: formaParcelas ?? this.formaParcelas,
        acrescimo: acrescimo ?? this.acrescimo,
        acrescimoModo: acrescimoModo ?? this.acrescimoModo,
        desconto: desconto ?? this.desconto,
        descontoPct: descontoPct ?? this.descontoPct,
        valoresEditados: valoresEditados ?? this.valoresEditados,
        datasEditadas: datasEditadas ?? this.datasEditadas,
        dataEntrada: dataEntrada ?? this.dataEntrada,
      );
}

/// Resultado: o plano pronto para gravar e os números da prévia.
class VendasParcelamentoResultado {
  const VendasParcelamentoResultado({
    required this.plano,
    required this.base,
    required this.descontoValor,
    required this.entradaValor,
    required this.parcelado,
    required this.acrescimoValor,
    required this.jurosPct,
    required this.acrescimoParcela,
    required this.arredondou,
    this.erro = '',
  });

  /// Partes (entrada «Sinal» + parcelas), cada uma vira «a receber» ao gravar.
  final List<VendaParcela> plano;

  /// Total dos itens antes do desconto desta tela.
  final double base;
  final double descontoValor;
  final double entradaValor;

  /// Valor parcelado (sem acréscimo) = base − desconto − entrada.
  final double parcelado;
  final double acrescimoValor;

  /// Campos gravados na venda (o formulário reabre com eles).
  final double jurosPct;
  final double acrescimoParcela;

  /// As parcelas não são todas iguais (centavos na última).
  final bool arredondou;
  final String erro;

  /// Total da venda depois do desconto (sem acréscimo) — vai como `total`.
  double get totalSemAcrescimo => _c(base - descontoValor);

  /// O que o cliente paga no fim (com acréscimo).
  double get totalFinal => _c(plano.fold<double>(0, (s, p) => s + p.valor));

  bool get ok => erro.isEmpty;
}

double _c(double v) => (v * 100).roundToDouble() / 100;
int _cent(double v) => (v * 100).round();

/// Acréscimo escolhido → (juros % por parcela, acréscimo R$ por parcela),
/// os campos que [VendasService.planoDePagamento] já usa.
({double jurosPct, double acrescimoParcela}) vendasAcrescimoParaPlano(VendasAcrescimoModo modo, double valor, int n) {
  final v = valor.isFinite && valor > 0 ? valor : 0.0;
  final k = n < 1 ? 1 : n;
  return switch (modo) {
    VendasAcrescimoModo.pctTotal => (jurosPct: v, acrescimoParcela: 0.0),
    VendasAcrescimoModo.pctMes => (jurosPct: v * k, acrescimoParcela: 0.0),
    VendasAcrescimoModo.rsMes => (jurosPct: 0.0, acrescimoParcela: v),
    VendasAcrescimoModo.rsTotal => (jurosPct: 0.0, acrescimoParcela: v / k),
  };
}

DateTime _passo(DateTime base, int k, int intervaloDias) => intervaloDias > 0
    ? DateTime(base.year, base.month, base.day + k * intervaloDias, base.hour, base.minute)
    : somarMesesNoDia(base, k);

/// Monta o plano a partir do total dos itens ([base]).
VendasParcelamentoResultado vendasCalcularParcelamento(double base, VendasParcelamentoConfig c) {
  final n = c.n;
  final baseC = _cent(base < 0 ? 0 : base);
  final descC = c.desconto <= 0
      ? 0
      : (c.descontoPct ? (baseC * c.desconto.clamp(0, 100) / 100).round() : _cent(c.desconto)).clamp(0, baseC);
  final liquidoC = baseC - descC;
  final entradaC = c.entrada <= 0
      ? 0
      : (c.entradaPct ? (liquidoC * c.entrada.clamp(0, 100) / 100).round() : _cent(c.entrada)).clamp(0, liquidoC);
  var erro = '';
  if (liquidoC <= 0) erro = 'O total precisa ser maior que zero.';
  if (erro.isEmpty && entradaC > 0 && entradaC >= liquidoC) erro = 'A entrada precisa ser menor que o total.';
  // Acréscimo só com 2+ parcelas (mesma regra do formulário e do bot).
  final acr = n > 1 ? vendasAcrescimoParaPlano(c.acrescimoModo, c.acrescimo, n) : (jurosPct: 0.0, acrescimoParcela: 0.0);
  var plano = erro.isNotEmpty
      ? <VendaParcela>[]
      : (entradaC > 0 && c.dataEntrada != null
          // Entrada paga no dia da venda e as parcelas a partir do 1º
          // vencimento: a MESMA divisão do plano, só com a entrada na frente.
          ? [
              VendaParcela(
                numero: 1,
                valor: entradaC / 100,
                data: c.dataEntrada!,
                status: 'paid',
                forma: c.formaEntrada,
                rotulo: tr('Sinal'),
              ),
              for (final p in VendasService.planoDePagamento(
                total: (liquidoC - entradaC) / 100,
                primeira: c.primeira,
                parcelas: n,
                formaParcelas: c.formaParcelas,
                intervaloDias: c.intervaloDias,
                jurosPct: acr.jurosPct,
                acrescimoParcela: acr.acrescimoParcela,
              ))
                VendaParcela(
                  numero: p.numero + 1,
                  valor: p.valor,
                  data: p.data,
                  status: p.status,
                  forma: p.forma,
                  rotulo: n == 1 ? 'Restante' : p.rotulo,
                  juros: p.juros,
                ),
            ]
          : VendasService.planoDePagamento(
              total: liquidoC / 100,
              primeira: c.primeira,
              parcelas: n,
              sinal: entradaC / 100,
              formaSinal: c.formaEntrada,
              formaParcelas: c.formaParcelas,
              sinalPago: true,
              intervaloDias: c.intervaloDias,
              jurosPct: acr.jurosPct,
              acrescimoParcela: acr.acrescimoParcela,
            ));
  // «R$ no total»: cai exato (o arredondamento por parcela podia sobrar
  // centavos) — a diferença vai na última parcela.
  if (plano.isNotEmpty && n > 1 && c.acrescimoModo == VendasAcrescimoModo.rsTotal && c.acrescimo > 0) {
    final alvo = _cent(c.acrescimo);
    final atual = plano.fold<int>(0, (s, p) => s + _cent(p.juros));
    final dif = alvo - atual;
    if (dif != 0) {
      final u = plano.last;
      plano = [
        ...plano.take(plano.length - 1),
        _copia(u, valor: (_cent(u.valor) + dif) / 100, juros: (_cent(u.juros) + dif) / 100),
      ];
    }
  }
  if (plano.isNotEmpty && (c.valoresEditados.isNotEmpty || c.datasEditadas.isNotEmpty)) {
    final r = vendasEditarParcelas(plano, c.valoresEditados, c.datasEditadas, intervaloDias: c.intervaloDias);
    if (r.erro.isNotEmpty) erro = r.erro;
    plano = r.plano;
  }
  final acrescimoC = plano.fold<int>(0, (s, p) => s + _cent(p.juros));
  final parcelas = plano.where((p) => p.rotulo != 'Sinal').map((p) => _cent(p.valor)).toSet();
  return VendasParcelamentoResultado(
    plano: plano,
    base: baseC / 100,
    descontoValor: descC / 100,
    entradaValor: entradaC / 100,
    parcelado: (liquidoC - entradaC) / 100,
    acrescimoValor: acrescimoC / 100,
    jurosPct: acr.jurosPct,
    acrescimoParcela: acr.acrescimoParcela,
    arredondou: parcelas.length > 1,
    erro: erro,
  );
}

VendaParcela _copia(VendaParcela p, {double? valor, double? juros, DateTime? data}) => VendaParcela(
      numero: p.numero,
      valor: valor ?? p.valor,
      data: data ?? p.data,
      status: p.status,
      forma: p.forma,
      transactionId: p.transactionId,
      rotulo: p.rotulo,
      juros: juros ?? p.juros,
      restanteDe: p.restanteDe,
    );

/// Edição individual na prévia: as parcelas com valor digitado ficam com ele
/// e as OUTRAS (em aberto, sem ser a entrada) dividem o que falta — o total
/// não muda. Data trocada numa parcela: as seguintes andam junto, no mesmo
/// intervalo. O acréscimo acompanha cada parcela na proporção do valor.
({List<VendaParcela> plano, String erro}) vendasEditarParcelas(
  List<VendaParcela> plano,
  Map<int, double> valores,
  Map<int, DateTime> datas, {
  int intervaloDias = 0,
}) {
  bool editavel(VendaParcela p) => !p.pago && p.rotulo != 'Sinal';
  final alvo = [for (final p in plano) if (editavel(p)) p];
  if (alvo.isEmpty) return (plano: plano, erro: '');
  final totalC = alvo.fold<int>(0, (s, p) => s + _cent(p.valor));
  final jurosC = alvo.fold<int>(0, (s, p) => s + _cent(p.juros));
  final fixos = {
    for (final p in alvo)
      if (valores[p.numero] case final v? when v.isFinite && v > 0) p.numero: _cent(v),
  };
  final livres = alvo.where((p) => !fixos.containsKey(p.numero)).toList();
  final sobraC = totalC - fixos.values.fold<int>(0, (s, v) => s + v);
  var erro = '';
  final novoC = <int, int>{...fixos};
  if (livres.isEmpty) {
    if (sobraC != 0) {
      erro = 'As parcelas somam ${_brl(totalC - sobraC)}, mas o total é ${_brl(totalC)}. '
          'Deixe uma parcela sem valor digitado para fechar a conta.';
    }
  } else if (sobraC < livres.length) {
    erro = 'Os valores digitados passam do total (${_brl(totalC)}).';
  } else {
    final cada = sobraC ~/ livres.length;
    for (var i = 0; i < livres.length; i++) {
      novoC[livres[i].numero] = i == livres.length - 1 ? sobraC - cada * (livres.length - 1) : cada;
    }
  }
  if (erro.isNotEmpty) return (plano: plano, erro: erro);
  // Acréscimo proporcional (a última leva o resto).
  final jurosNovo = <int, int>{};
  var somaJ = 0;
  for (var i = 0; i < alvo.length; i++) {
    final p = alvo[i];
    final j = i == alvo.length - 1 || totalC == 0 ? jurosC - somaJ : (jurosC * novoC[p.numero]! / totalC).round();
    jurosNovo[p.numero] = j;
    somaJ += j;
  }
  // Datas: a editada vale e as seguintes seguem o intervalo a partir dela.
  DateTime? ancora;
  var passos = 0;
  final out = <VendaParcela>[];
  for (final p in plano) {
    if (!editavel(p)) {
      out.add(p);
      continue;
    }
    DateTime data = p.data;
    final d = datas[p.numero];
    if (d != null) {
      data = DateTime(d.year, d.month, d.day, p.data.hour, p.data.minute);
      ancora = data;
      passos = 0;
    } else if (ancora != null) {
      passos++;
      data = _passo(ancora, passos, intervaloDias);
    }
    out.add(_copia(p, valor: novoC[p.numero]! / 100, juros: jurosNovo[p.numero]! / 100, data: data));
  }
  return (plano: out, erro: '');
}

String _brl(int c) {
  final s = (c / 100).toStringAsFixed(2).split('.');
  final inteiro = s[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');
  return 'R\$ $inteiro,${s[1]}';
}

/// Texto do plano (WhatsApp, observação do recibo do cartão).
String vendasTextoPlano(List<VendaParcela> plano, {String titulo = 'Plano de pagamento', bool whatsapp = true}) {
  String d(DateTime x) => '${x.day.toString().padLeft(2, '0')}/${x.month.toString().padLeft(2, '0')}/${x.year}';
  final total = plano.fold<int>(0, (s, p) => s + _cent(p.valor));
  final juros = plano.fold<int>(0, (s, p) => s + _cent(p.juros));
  final b = whatsapp ? '*' : '';
  return [
    '$b$titulo$b',
    for (final p in plano) '• ${p.rotulo}: ${_brl(_cent(p.valor))} — ${p.pago ? 'pago' : 'vence ${d(p.data)}'}',
    if (juros > 0) 'Acréscimo: ${_brl(juros)}',
    '${b}Total: ${_brl(total)}$b',
  ].join('\n');
}

/// Cartão de crédito parcelado: o app registra o cartão À VISTA no
/// Financeiro (a maquininha repassa); as parcelas só aparecem no recibo.
/// Devolve as parcelas do cliente (sem gravar como «a receber»).
List<VendaParcela> vendasParcelasCartao({required double total, required int parcelas, required DateTime dia}) {
  final n = parcelas.clamp(1, VendasParcelamentoConfig.maxParcelas);
  final tC = _cent(total);
  final cada = tC ~/ n;
  return [
    for (var i = 0; i < n; i++)
      VendaParcela(
        numero: i + 1,
        valor: (i == n - 1 ? tC - cada * (n - 1) : cada) / 100,
        data: somarMesesNoDia(dia, i),
        status: 'paid',
        forma: 'cartao_credito',
        rotulo: tr('Parcela {0}/{1}', [i + 1, n]),
      ),
  ];
}


// ───────── Trazido do Controle Total (sem o módulo Vendas) ─────────

/// Uma parte do plano (igual a `VendaParcela` do CT, só o que o cálculo usa).
class VendaParcela {
  VendaParcela({
    required this.numero,
    required this.valor,
    required this.data,
    this.status = 'pending',
    this.forma = 'pix',
    this.transactionId = '',
    this.rotulo = '',
    this.juros = 0,
    this.restanteDe = 0,
  });

  final int numero;
  final int restanteDe;

  /// Valor da parte JÁ com juros/acréscimo.
  final double valor;

  /// Quanto de [valor] é juros ou acréscimo.
  final double juros;
  final DateTime data;
  final String status;
  final String forma;
  final String transactionId;
  final String rotulo; // «Sinal», «Parcela 2/3», «Restante»

  bool get pago => status == 'paid';
}

/// Mesmo mês + [meses], no mesmo dia (meses curtos caem no último dia).
DateTime somarMesesNoDia(DateTime base, int meses) {
  final alvo = DateTime(base.year, base.month + meses, 1);
  final ultimo = DateTime(alvo.year, alvo.month + 1, 0).day;
  final dia = base.day > ultimo ? ultimo : base.day;
  return DateTime(alvo.year, alvo.month, dia, base.hour, base.minute);
}

/// O plano de pagamento do CT (`VendasService.planoDePagamento`), sem mudança.
abstract final class VendasService {
  static int _centavos(double v) => (v * 100).round();

  static int _jurosCentavos(int semJurosC, double jurosPct, double acrescimoParcela) =>
      (semJurosC * (jurosPct < 0 ? 0 : jurosPct) / 100 + _centavos(acrescimoParcela < 0 ? 0 : acrescimoParcela))
          .round();

  static List<VendaParcela> planoDePagamento({
    required double total,
    required DateTime primeira,
    required int parcelas,
    double sinal = 0,
    String formaSinal = 'pix',
    String formaParcelas = 'pix',
    bool sinalPago = true,
    int intervaloDias = 0,
    double jurosPct = 0,
    double acrescimoParcela = 0,
  }) {
    final out = <VendaParcela>[];
    final totalC = _centavos(total);
    final sinalC = _centavos(sinal);
    var restanteC = totalC;
    if (sinalC > 0 && sinalC < totalC) {
      out.add(VendaParcela(
        numero: 1,
        valor: sinalC / 100,
        data: primeira,
        status: sinalPago ? 'paid' : 'pending',
        forma: formaSinal,
        rotulo: tr('Sinal'),
      ));
      restanteC = totalC - sinalC;
    }
    final n = parcelas < 1 ? 1 : parcelas;
    final baseC = restanteC ~/ n;
    final temSinal = out.isNotEmpty;
    for (var i = 0; i < n; i++) {
      final ultima = i == n - 1;
      final semJurosC = ultima ? restanteC - baseC * (n - 1) : baseC;
      final jurosC = n > 1 ? _jurosCentavos(semJurosC, jurosPct, acrescimoParcela) : 0;
      final passos = temSinal ? i + 1 : i;
      final data = intervaloDias > 0
          ? DateTime(primeira.year, primeira.month, primeira.day + passos * intervaloDias, primeira.hour, primeira.minute)
          : somarMesesNoDia(primeira, passos);
      out.add(VendaParcela(
        numero: out.length + 1,
        valor: (semJurosC + jurosC) / 100,
        data: data,
        status: 'pending',
        forma: formaParcelas,
        rotulo: n == 1 ? (out.isEmpty ? 'À vista' : 'Restante') : 'Parcela ${i + 1}/$n',
        juros: jurosC / 100,
      ));
    }
    return out;
  }
}
