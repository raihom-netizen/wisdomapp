/// Lê valor e vencimento do código de barras de um boleto (FEBRABAN).
///
/// Aceita o código de barras (44 dígitos, o que a câmera lê no ITF) e a linha
/// digitável (47 bancário / 48 arrecadação). Quando o código não traz valor
/// (zeros) ou vencimento (fator 0, ou conta de consumo), o campo vem `null` e
/// a tela deixa a pessoa preencher.
///
/// Porte fiel do leitor que já roda no servidor
/// (`functions/telegram_captura.js`, `lerLinhaDigitavel`). Aqui em Dart porque
/// a câmera entrega os dígitos prontos: não há OCR para fazer, e ir ao
/// servidor para uma conta de módulo 11 seria uma espera à toa — e deixaria o
/// recurso de pé só com internet.
///
/// O dígito verificador é o que separa um boleto real de 44 dígitos quaisquer.
/// Sem ele, um valor inventado entraria como despesa sem ninguém notar.
library;

class BoletoLido {
  const BoletoLido({
    required this.codigoBarras,
    required this.arrecadacao,
    this.valor,
    this.vencimento,
  });

  /// Sempre os 44 dígitos do código de barras.
  final String codigoBarras;

  /// `true` = conta de consumo/tributo (começa com 8); `false` = bancário.
  final bool arrecadacao;
  final double? valor;
  final DateTime? vencimento;
}

abstract final class BoletoCodigoBarras {
  BoletoCodigoBarras._();

  static BoletoLido? interpretar(String bruto, {DateTime? hoje}) {
    final d = bruto.replaceAll(RegExp(r'\D'), '');
    String? barras;
    if (d.length == 44) {
      barras = d;
    } else if (d.length == 47) {
      barras = _linhaBancariaParaBarras(d);
    } else if (d.length == 48 && d.startsWith('8')) {
      // Arrecadação: quatro blocos de 11 dígitos, cada um seguido do seu DV.
      barras = [0, 12, 24, 36].map((i) => d.substring(i, i + 11)).join();
    }
    if (barras == null || barras.length != 44) return null;

    if (barras.startsWith('8')) {
      // Arrecadação: 3.º dígito 6/8 = valor efetivo (reais), 7/9 = referência.
      final idValor = barras[2];
      double? valor;
      if (idValor == '6' || idValor == '8') {
        final c = int.tryParse(barras.substring(4, 15));
        if (c != null && c > 0) valor = c / 100;
      }
      return BoletoLido(codigoBarras: barras, arrecadacao: true, valor: valor);
    }

    if (!_dvBancarioOk(barras)) return null;
    final fator = int.parse(barras.substring(5, 9));
    final centavos = int.parse(barras.substring(9, 19));
    return BoletoLido(
      codigoBarras: barras,
      arrecadacao: false,
      valor: centavos > 0 ? centavos / 100 : null,
      vencimento:
          fator == 0 ? null : _vencimentoDoFator(fator, hoje ?? DateTime.now()),
    );
  }

  /// Linha digitável de 47 → código de barras de 44.
  static String _linhaBancariaParaBarras(String l) =>
      l.substring(0, 4) + // banco + moeda
      l.substring(32, 33) + // DV geral
      l.substring(33, 47) + // fator + valor
      l.substring(4, 9) + // campo livre 1
      l.substring(10, 20) + // campo livre 2
      l.substring(21, 31); // campo livre 3

  /// DV (posição 5) do código de barras bancário — módulo 11.
  static bool _dvBancarioOk(String b) {
    final semDv = b.substring(0, 4) + b.substring(5);
    var soma = 0;
    var peso = 2;
    for (var i = semDv.length - 1; i >= 0; i--) {
      final n = int.tryParse(semDv[i]);
      if (n == null) return false;
      soma += n * peso;
      peso = peso == 9 ? 2 : peso + 1;
    }
    var dv = 11 - (soma % 11);
    if (dv == 0 || dv == 10 || dv == 11) dv = 1;
    return dv == int.tryParse(b[4]);
  }

  /// Fator de vencimento: dias desde 07/10/1997; em 22/02/2025 o fator voltou
  /// a 1000 (regra FEBRABAN). Fica com o ciclo mais próximo de hoje, porque os
  /// dois cálculos dão datas válidas e só a distância desempata.
  static DateTime _vencimentoDoFator(int fator, DateTime hoje) {
    final antigo = DateTime.utc(1997, 10, 7).add(Duration(days: fator));
    final novo = DateTime.utc(2025, 2, 22).add(Duration(days: fator - 1000));
    final h = DateTime.utc(hoje.year, hoje.month, hoje.day);
    final r =
        (antigo.difference(h).inDays.abs() <= novo.difference(h).inDays.abs())
            ? antigo
            : novo;
    return DateTime(r.year, r.month, r.day);
  }
}
