// «Lançamento rápido por texto» da carteira — o MESMO entendimento do bot do
// Telegram (`functions/telegram_investimentos.js`: lerValor, lerBanco,
// lerTipo, lerTaxa, lerData). Port fiel, regra por regra; a paridade é
// conferida pelos dois testes com os mesmos casos:
//   functions/fixtures/investimentos_texto_casos.json
//   - test/investimentos_texto_test.dart      (este arquivo)
//   - functions/teste_investimentos_texto.js  (o do bot)
// Mudou a regra lá, muda aqui (e o caso no JSON).
//
// Diferença só de ENTRADA: no app o campo já é da carteira, então não exige
// verbo («5000 CDB 110% CDI Inter» basta); verbo de resgate vira resgate.

import 'investimentos_calculo.dart';

/// Minúsculas, sem acento, sem espaço nas pontas (= `semAcento` do bot).
String semAcentoTexto(String s) {
  const de = 'áàâãäåéèêëíìîïóòôõöúùûüçñÁÀÂÃÄÅÉÈÊËÍÌÎÏÓÒÔÕÖÚÙÛÜÇÑ';
  const para = 'aaaaaaeeeeiiiiooooouuuucnaaaaaaeeeeiiiiooooouuuucn';
  final b = StringBuffer();
  for (final r in s.runes) {
    final c = String.fromCharCode(r);
    final i = de.indexOf(c);
    b.write(i >= 0 ? para[i] : c);
  }
  return b.toString().toLowerCase().trim();
}

double _n(String s) => double.tryParse(s.replaceFirst(',', '.')) ?? 0;

/// «5 mil», «1,5 mil», «2k», «R$ 2.000,50», «300».
double lerValorTexto(String t) {
  final mil = RegExp(r'(\d+(?:[.,]\d+)?)\s*(?:mil\b|k\b)').firstMatch(t);
  if (mil != null) return _n(mil.group(1)!) * 1000;
  final limpo = t
      .replaceAll(RegExp(r'\b\d{1,2}/\d{1,2}(?:/\d{2,4})?\b'), ' ')
      .replaceAll(RegExp(r'\d+(?:[.,]\d+)?\s*%'), ' ')
      .replaceAll(RegExp(r'\b(?:ipca|selic)\s*(?:\+|mais)\s*\d+(?:[.,]\d+)?'), ' ');
  final m = RegExp(
          r'(?:r\$\s*)?(\d{1,3}(?:\.\d{3})+(?:,\d{1,2})?|\d+(?:,\d{1,2})?|\d+(?:\.\d{1,2})?)(?!\s*%)(?!\s*(?:do|de)\s*cdi)')
      .firstMatch(limpo);
  if (m == null) return 0;
  final s = m.group(1)!;
  if (RegExp(r'^\d{1,3}(\.\d{3})+(,\d{1,2})?$').hasMatch(s)) {
    return double.tryParse(s.replaceAll('.', '').replaceFirst(',', '.')) ?? 0;
  }
  return _n(s);
}

final List<(RegExp, String)> _bancos = [
  (RegExp(r'\b(nubank|nu)\b'), 'Nubank'),
  (RegExp(r'\binter\b'), 'Inter'),
  (RegExp(r'\bpicpay\b'), 'PicPay'),
  (RegExp(r'\bitau\b'), 'Itaú'),
  (RegExp(r'\bbradesco\b'), 'Bradesco'),
  (RegExp(r'\bsantander\b'), 'Santander'),
  (RegExp(r'\bcaixa\b'), 'Caixa'),
  (RegExp(r'\b(bb|banco do brasil)\b'), 'Banco do Brasil'),
  (RegExp(r'\bc6\b'), 'C6 Bank'),
  (RegExp(r'\bmercado ?pago\b'), 'Mercado Pago'),
  (RegExp(r'\bxp\b'), 'XP'),
  (RegExp(r'\brico\b'), 'Rico'),
  (RegExp(r'\bbtg\b'), 'BTG'),
  (RegExp(r'\bsicredi\b'), 'Sicredi'),
  (RegExp(r'\bsicoob\b'), 'Sicoob'),
  (RegExp(r'\b(pagbank|pagseguro)\b'), 'PagBank'),
  (RegExp(r'\bneon\b'), 'Neon'),
  (RegExp(r'\bnomad\b'), 'Nomad'),
  (RegExp(r'\b99 ?pay\b'), '99Pay'),
  (RegExp(r'\bclear\b'), 'Clear'),
  (RegExp(r'\bbanrisul\b'), 'Banrisul'),
];

String lerBancoTexto(String t) {
  for (final (re, nome) in _bancos) {
    if (re.hasMatch(t)) return nome;
  }
  return '';
}

String lerTipoTexto(String t) {
  bool tem(String re) => RegExp(re).hasMatch(t);
  if (tem(r'\btesouro\b')) {
    if (tem(r'\bipca\b')) return 'tesouro_ipca';
    if (tem(r'\bpre ?fixado\b|\bprefix')) return 'tesouro_prefixado';
    return 'tesouro_selic';
  }
  if (tem(r'\b(caixinhas?|cofrinhos?|porquinho|rdb)\b')) return 'caixinha';
  if (tem(r'\bpoupanca\b')) return 'poupanca';
  if (tem(r'\blci\b')) return 'lci';
  if (tem(r'\blca\b')) return 'lca';
  if (tem(r'\blc\b')) return 'lc';
  if (tem(r'\bcdb\b')) return 'cdb';
  if (tem(r'\b(previdencia|pgbl|vgbl)\b')) return 'previdencia';
  if (tem(r'\bfiis?\b')) return 'fii';
  if (tem(r'\bacoes\b')) return 'acoes';
  if (tem(r'\bfundos?\b')) return 'fundo';
  return '';
}

/// «110% do CDI», «IPCA + 6», «prefixado 12%», «12% ao ano».
({String indexador, double taxa})? lerTaxaTexto(String t, String tipo) {
  final cdi = RegExp(r'(\d+(?:[.,]\d+)?)\s*%?\s*(?:do\s+|de\s+)?cdi\b').firstMatch(t);
  if (cdi != null) return (indexador: 'cdi', taxa: _n(cdi.group(1)!));
  final ipca = RegExp(r'\bipca\s*(?:\+|mais)\s*(\d+(?:[.,]\d+)?)').firstMatch(t);
  if (ipca != null) return (indexador: 'ipca', taxa: _n(ipca.group(1)!));
  final pre = RegExp(r'(\d+(?:[.,]\d+)?)\s*%\s*(?:ao ano|a\.?a\.?|aa)\b').firstMatch(t) ??
      (RegExp(r'\bpre ?fixad').hasMatch(t) ? RegExp(r'(\d+(?:[.,]\d+)?)\s*%').firstMatch(t) : null);
  if (pre != null) return (indexador: 'pre', taxa: _n(pre.group(1)!));
  if (tipo == 'tesouro_ipca') return (indexador: 'ipca', taxa: 0);
  if (tipo == 'tesouro_prefixado') return (indexador: 'pre', taxa: 0);
  return null;
}

/// «ontem», «anteontem», «dia 15», «15/09», «15/09/2026» → aaaa-mm-dd.
String lerDataTexto(String t, String hoje) {
  if (RegExp(r'\banteontem\b').hasMatch(t)) return addDias(hoje, -2);
  if (RegExp(r'\bontem\b').hasMatch(t)) return addDias(hoje, -1);
  final dm = RegExp(r'\b(\d{1,2})/(\d{1,2})(?:/(\d{2,4}))?\b').firstMatch(t);
  if (dm != null) {
    var ano = dm.group(3) != null ? int.parse(dm.group(3)!) : int.parse(hoje.substring(0, 4));
    if (ano < 100) ano += 2000;
    final mes = int.parse(dm.group(2)!);
    final dia = int.parse(dm.group(1)!);
    if (mes >= 1 && mes <= 12 && dia >= 1 && dia <= 31) {
      final s = '$ano-${mes.toString().padLeft(2, '0')}-${dia.toString().padLeft(2, '0')}';
      return s.compareTo(hoje) > 0 && dm.group(3) == null ? '${ano - 1}${s.substring(4)}' : s;
    }
  }
  final d = RegExp(r'\bdia\s+(\d{1,2})\b').firstMatch(t);
  if (d != null) {
    final s = '${hoje.substring(0, 7)}-${d.group(1)!.padLeft(2, '0')}';
    return s.compareTo(hoje) > 0 ? addMeses(s, -1) : s;
  }
  return hoje;
}

final _reResgatar = RegExp(r'\b(resgatei|resgatar|resgata|resgate|saquei|sacar|tirei|tirar|retirei|retirar)\b');

/// O que a pessoa digitou no campo rápido.
class LancamentoRapido {
  const LancamentoRapido({
    required this.resgate,
    required this.valor,
    required this.tudo,
    required this.tipo,
    required this.taxa,
    required this.banco,
    required this.data,
  });
  final bool resgate, tudo;
  final double valor;

  /// '' = não disse (o app usa CDB, como o bot).
  final String tipo;
  final ({String indexador, double taxa})? taxa;
  final String banco;
  final String data;

  /// Tipo final (mesma regra do bot: IPCA sem tipo = Tesouro IPCA+; senão CDB).
  String get tipoFinal => tipo.isNotEmpty ? tipo : (taxa?.indexador == 'ipca' ? 'tesouro_ipca' : 'cdb');

  /// Indexador/taxa finais (tipo sem taxa citada = o padrão do tipo; CDI 100%).
  ({String indexador, double taxa}) get rendimento {
    final t = taxa;
    if (t != null) return t;
    final ix = infoTipo(tipoFinal).indexador;
    return (indexador: ix, taxa: ix == 'cdi' ? 100 : 0);
  }

  bool get taxaPadrao => taxa == null && rendimento.indexador == 'cdi';
}

/// Entende o texto livre; `null` quando não há valor (nem «tudo» no resgate).
LancamentoRapido? lerLancamentoRapido(String texto, {String? hoje}) {
  final t = semAcentoTexto(texto);
  if (t.isEmpty) return null;
  final h = hoje ?? hojeBrasilia();
  final resgate = _reResgatar.hasMatch(t);
  final tudo = resgate && RegExp(r'\b(tudo|todo o valor|total|inteiro)\b').hasMatch(t);
  final valor = lerValorTexto(t);
  if (!tudo && !(valor > 0)) return null;
  final tipo = lerTipoTexto(t);
  return LancamentoRapido(
    resgate: resgate,
    valor: tudo ? 0 : (valor * 100).round() / 100,
    tudo: tudo,
    tipo: tipo,
    taxa: lerTaxaTexto(t, tipo),
    banco: lerBancoTexto(t),
    data: lerDataTexto(t, h),
  );
}

// ── Importar de print/PDF do extrato de investimentos ──────────────────────

/// Uma posição achada no texto do extrato (OCR/PDF) — sempre revisada pela
/// pessoa antes de virar aplicação.
class ItemExtratoInvestimento {
  const ItemExtratoInvestimento({
    required this.tipo,
    required this.valor,
    required this.descricao,
    this.taxa,
    this.vencimento = '',
    this.banco = '',
  });
  final String tipo, descricao, vencimento, banco;
  final double valor;
  final ({String indexador, double taxa})? taxa;
}

final _reDinheiro = RegExp(r'(?:r\$\s*)?(\d{1,3}(?:\.\d{3})*,\d{2})(?!\d)');
final _reData = RegExp(r'\b(\d{2})/(\d{2})/(\d{4})\b');

double _dinheiro(String s) => double.tryParse(s.replaceAll('.', '').replaceFirst(',', '.')) ?? 0;

/// Linha a linha: uma linha com o TIPO (CDB, LCI, Tesouro, caixinha…) e, nela
/// ou nas 3 seguintes, o valor (o da linha «bruto/saldo/atual» vence; senão o
/// maior). Mesmas regras de tipo/taxa/banco do texto rápido.
List<ItemExtratoInvestimento> lerExtratoInvestimentos(String texto) {
  final linhas = texto.split(RegExp(r'\r?\n')).map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
  final bancoGeral = lerBancoTexto(semAcentoTexto(texto));
  final out = <ItemExtratoInvestimento>[];
  final vistos = <String>{};
  for (var i = 0; i < linhas.length; i++) {
    final t = semAcentoTexto(linhas[i]);
    final tipo = lerTipoTexto(t);
    if (tipo.isEmpty) continue;
    final fim = (i + 4).clamp(0, linhas.length);
    double? preferido;
    var maior = 0.0;
    for (var k = i; k < fim; k++) {
      final lk = semAcentoTexto(linhas[k]);
      // Outra aplicação ou a linha de TOTAL da carteira: a janela acaba ali.
      if (k > i && (lerTipoTexto(lk).isNotEmpty || RegExp(r'\btota(l|is)\b').hasMatch(lk))) break;
      for (final m in _reDinheiro.allMatches(lk)) {
        final v = _dinheiro(m.group(1)!);
        if (v <= 0) continue;
        if (v > maior) maior = v;
        if (preferido == null && RegExp(r'\b(bruto|saldo|atual|posicao)\b').hasMatch(lk)) preferido = v;
      }
    }
    final valor = preferido ?? maior;
    if (valor <= 0) continue;
    final janela = semAcentoTexto(linhas.sublist(i, fim).join(' '));
    String venc = '';
    final mv = RegExp(r'venc\w*\D{0,12}(\d{2})/(\d{2})/(\d{4})').firstMatch(janela) ?? _reData.firstMatch(janela);
    if (mv != null) venc = '${mv.group(3)}-${mv.group(2)}-${mv.group(1)}';
    final chave = '$tipo|${valor.toStringAsFixed(2)}';
    if (!vistos.add(chave)) continue;
    out.add(ItemExtratoInvestimento(
      tipo: tipo,
      valor: valor,
      descricao: linhas[i].length > 80 ? linhas[i].substring(0, 80) : linhas[i],
      taxa: lerTaxaTexto(janela, tipo),
      vencimento: venc,
      banco: lerBancoTexto(janela).isNotEmpty ? lerBancoTexto(janela) : bancoGeral,
    ));
  }
  return out;
}
