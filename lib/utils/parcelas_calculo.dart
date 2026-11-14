/// Parcelas: valores, vencimentos e acréscimos — contas em CENTAVOS.
/// ============================================================================
/// O erro clássico do parcelamento é o centavo que some: R$ 100 em 3 vezes dá
/// 33,33 três vezes, que somam 99,99. Uma parcela a menos de um centavo não
/// parece nada — até o cliente pagar tudo e o sistema dizer que ainda falta.
///
/// Por isso tudo aqui é inteiro de centavos e a SOBRA vai para a PRIMEIRA
/// parcela, não para a última: quem paga a primeira hoje aceita um centavo a
/// mais sem reclamar; descobrir na última que a conta não fecha é pior.
///
/// Acréscimo (pedido do dono, 24/10/2026): pode ser em VALOR ou em
/// PERCENTUAL, e aplicado ao TOTAL ou a CADA parcela. São coisas diferentes —
/// 10% no total de 300 é R$ 30; 10% em cada uma de 3 parcelas de 100 também
/// dá 30, mas R$ 10 por parcela em 3 parcelas dá 30, enquanto R$ 10 no total
/// dá 10. A tela tem de deixar isso explícito, e o cálculo tem de obedecer.
library;

/// Como o acréscimo é expresso.
enum TipoAcrescimo { valor, percentual }

/// Onde o acréscimo incide.
enum BaseAcrescimo {
  /// Uma vez sobre o total, depois dividido entre as parcelas.
  total,

  /// Sobre CADA parcela.
  porParcela,
}

class Parcela {
  const Parcela({
    required this.numero,
    required this.total,
    required this.valor,
    required this.vencimento,
  });

  final int numero;
  final int total;

  /// Já com o acréscimo embutido.
  final double valor;
  final DateTime vencimento;

  String get rotulo => '$numero/$total';
}

class PlanoParcelas {
  const PlanoParcelas({
    required this.parcelas,
    required this.somaParcelas,
    required this.acrescimoTotal,
    required this.valorBase,
  });

  final List<Parcela> parcelas;

  /// Soma exata das parcelas — é o que o cliente vai pagar.
  final double somaParcelas;

  /// Quanto do total é acréscimo.
  final double acrescimoTotal;

  /// O valor antes do acréscimo.
  final double valorBase;

  bool get temAcrescimo => acrescimoTotal > 0;

  /// As parcelas que serão realmente criadas quando o plano começa no meio.
  ///
  /// «Começar na parcela nº 3 de 12» não muda o valor de cada parcela — muda só
  /// quantas nascem. O valor continua sendo o do plano inteiro, como já fazia a
  /// gravação antes desta prévia existir.
  List<Parcela> aPartirDe(int inicio) {
    if (inicio <= 1) return parcelas;
    return parcelas.where((p) => p.numero >= inicio).toList();
  }

  /// Soma só do que será criado — é o que vai entrar no caixa.
  double somaDe(int inicio) {
    final cents = aPartirDe(inicio)
        .fold<int>(0, (s, p) => s + (p.valor * 100).round());
    return cents / 100;
  }
}

int _cent(double v) => (v * 100).round();

/// Mês a mês a partir de [primeiro], segurando o dia quando o mês é curto.
///
/// Dia 31 em fevereiro vira o último dia de fevereiro — e NÃO 3 de março, que
/// é o que acontece quando se soma 30 dias.
///
/// [indice] pode ser negativo (para recuar até a 1ª parcela quando o plano
/// começa no meio). Por isso a conta é feita num contador absoluto de meses:
/// com `~/` sobre um número negativo o Dart trunca para zero e a virada de ano
/// para trás sai um ano errada, calada.
DateTime vencimentoDaParcela(DateTime primeiro, int indice) {
  final mesesAbsolutos = primeiro.year * 12 + (primeiro.month - 1) + indice;
  final ano = mesesAbsolutos ~/ 12;
  final mesFinal = (mesesAbsolutos % 12) + 1;
  final ultimoDia = DateTime(ano, mesFinal + 1, 0).day;
  final dia = primeiro.day > ultimoDia ? ultimoDia : primeiro.day;
  return DateTime(ano, mesFinal, dia, primeiro.hour, primeiro.minute);
}

/// Monta o plano.
///
/// [valor] é o total quando [valorPorParcela] é falso; senão é o valor de cada
/// parcela. [acrescimo] é 0 quando não há.
/// [numeroDaAncora] diz de QUAL parcela é [primeiroVencimento]. Quando o plano
/// começa no meio («parcela 5 de 12»), a data escolhida na tela é a da parcela
/// 5, não a da 1ª — e as demais contam a partir dela. Ancorar aqui, em vez de
/// recuar a data e avançar de novo, evita o dia ser arredondado na ida e na
/// volta: 31/03 recuado um mês vira 28/02, e avançado de novo vira 28/03.
PlanoParcelas calcularParcelas({
  required double valor,
  required int quantidade,
  required DateTime primeiroVencimento,
  bool valorPorParcela = false,
  double acrescimo = 0,
  TipoAcrescimo tipo = TipoAcrescimo.valor,
  BaseAcrescimo base = BaseAcrescimo.total,
  int numeroDaAncora = 1,
}) {
  final n = quantidade < 1 ? 1 : quantidade;
  final baseCent = valorPorParcela ? _cent(valor) * n : _cent(valor);

  // Acréscimo total, em centavos.
  int acrescCent;
  if (acrescimo <= 0) {
    acrescCent = 0;
  } else if (tipo == TipoAcrescimo.percentual) {
    // Percentual não depende da base: 10% em cada uma das 3 parcelas de 100
    // soma os mesmos R$ 30 que 10% sobre o total de 300. Só o acréscimo em
    // VALOR muda (R$ 10 no total ≠ R$ 10 por parcela).
    acrescCent = (baseCent * (acrescimo / 100.0)).round();
  } else {
    acrescCent =
        base == BaseAcrescimo.total ? _cent(acrescimo) : _cent(acrescimo) * n;
  }

  final totalCent = baseCent + acrescCent;
  final porParcela = totalCent ~/ n;
  final sobra = totalCent - porParcela * n;

  final parcelas = <Parcela>[
    for (var i = 0; i < n; i++)
      Parcela(
        numero: i + 1,
        total: n,
        // A sobra vai na PRIMEIRA: a última tem de fechar exatamente.
        valor: (porParcela + (i == 0 ? sobra : 0)) / 100,
        vencimento: vencimentoDaParcela(
            primeiroVencimento, i + 1 - numeroDaAncora),
      ),
  ];

  return PlanoParcelas(
    parcelas: parcelas,
    somaParcelas: totalCent / 100,
    acrescimoTotal: acrescCent / 100,
    valorBase: baseCent / 100,
  );
}
