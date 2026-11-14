/// O que foi lido: boleto, conta de consumo ou nota/cupom fiscal.
/// ============================================================================
/// Os três chegam pela mesma câmera e os três têm **44 dígitos** — e é aí que
/// mora a armadilha. O leitor de boleto, sozinho, olharia para a chave de uma
/// NF-e e tentaria ler dali um fator de vencimento e um valor, inventando uma
/// conta a pagar que não existe.
///
/// Distinguir é determinístico, não adivinhação:
/// * começa com `8` → arrecadação (conta de consumo, tributo);
/// * passa o dígito verificador FEBRABAN → boleto bancário;
/// * passa o dígito verificador da chave fiscal → NF-e / NFC-e.
///
/// E a chave fiscal vale ouro aqui: ela **carrega o CNPJ do emitente** nas
/// posições 6 a 19. É o fornecedor, sem OCR e sem erro de leitura — melhor do
/// que qualquer texto arrancado da imagem.
///
/// Porte do que foi feito no Gestão Yahweh (commit `e5949833`), adaptado ao
/// Controle Total: lá o dono do dado é a igreja, aqui é o usuário.
library;

import 'boleto_codigo_barras.dart';

enum TipoDocumentoFiscal {
  /// Boleto bancário: traz valor e vencimento.
  boleto,

  /// Conta de consumo ou tributo (código começa com 8).
  arrecadacao,

  /// NF-e ou NFC-e: traz CNPJ do emitente e mês de emissão.
  notaFiscal,
}

class DocumentoFiscalLido {
  const DocumentoFiscalLido({
    required this.tipo,
    required this.digitos,
    this.valor,
    this.vencimento,
    this.cnpjEmitente = '',
    this.emissao,
  });

  final TipoDocumentoFiscal tipo;

  /// Os 44 dígitos: código de barras do boleto ou chave de acesso.
  final String digitos;

  final double? valor;
  final DateTime? vencimento;

  /// Só na nota fiscal — 14 dígitos, o fornecedor.
  final String cnpjEmitente;

  /// Mês de emissão da nota (a chave só traz ano e mês).
  final DateTime? emissao;

  bool get ehNota => tipo == TipoDocumentoFiscal.notaFiscal;

  /// Boleto a vencer vira conta a pagar; nota e cupom são compra já feita.
  bool get nasceePendente => tipo == TipoDocumentoFiscal.boleto;

  String get rotuloTipo => switch (tipo) {
        TipoDocumentoFiscal.boleto => 'Boleto',
        TipoDocumentoFiscal.arrecadacao => 'Conta de consumo',
        TipoDocumentoFiscal.notaFiscal => 'Nota fiscal',
      };
}

abstract final class DocumentoFiscal {
  DocumentoFiscal._();

  /// Lê o que vier: código de barras, linha digitável, chave ou o URL do QR
  /// da NFC-e (o QR traz a chave dentro, no parâmetro `p=`).
  static DocumentoFiscalLido? interpretar(String bruto, {DateTime? hoje}) {
    final texto = bruto.trim();
    if (texto.isEmpty) return null;

    // QR da NFC-e: `...?p=<chave>|<versao>|<ambiente>|...`. A chave é o
    // primeiro campo, e é só dela que precisamos.
    final chaveNoQr = _chaveNoUrl(texto);
    if (chaveNoQr != null) return _comoNota(chaveNoQr);

    final d = texto.replaceAll(RegExp(r'\D'), '');

    // 44 dígitos: pode ser boleto OU chave fiscal. A ORDEM importa — o boleto
    // tem o seu próprio DV e a chave tem o dela; testar as duas evita ler uma
    // nota como se fosse conta a pagar.
    if (d.length == 44 && !d.startsWith('8') && _dvChaveOk(d)) {
      return _comoNota(d);
    }

    final boleto = BoletoCodigoBarras.interpretar(d, hoje: hoje);
    if (boleto != null) {
      return DocumentoFiscalLido(
        tipo: boleto.arrecadacao
            ? TipoDocumentoFiscal.arrecadacao
            : TipoDocumentoFiscal.boleto,
        digitos: boleto.codigoBarras,
        valor: boleto.valor,
        vencimento: boleto.vencimento,
      );
    }

    // Chave solta (44 dígitos) que não passou como boleto.
    if (d.length == 44 && _dvChaveOk(d)) return _comoNota(d);
    return null;
  }

  /// Procura o código DENTRO do texto de uma foto ou PDF inteiro.
  ///
  /// [interpretar] junta todos os dígitos do que recebe — serve para o que a
  /// câmera lê (só o código), mas numa página inteira juntava CNPJ, datas e
  /// valores num número sem sentido, e o boleto da foto nunca era achado.
  /// Mesma regra do bot (`functions/telegram_captura.js#lerLinhaDigitavel`):
  /// trechos de 40–64 dígitos separados por espaço, ponto ou hífen, testando
  /// as janelas de 48/47/44 do começo e do fim (o OCR gruda dígito vizinho).
  /// Só passa o que confere pelo dígito verificador.
  static DocumentoFiscalLido? procurarNoTexto(String texto, {DateTime? hoje}) {
    final direto = interpretar(texto, hoje: hoje);
    if (direto != null) return direto;
    for (final m in RegExp(r'(?:\d[\s.\-]*){40,64}').allMatches(texto)) {
      final d = m.group(0)!.replaceAll(RegExp(r'\D'), '');
      for (final n in const [48, 47, 44]) {
        if (d.length < n) continue;
        for (final janela in {d.substring(0, n), d.substring(d.length - n)}) {
          // Arrecadação (48, começa com 8) não tem DV conferido aqui: exige
          // valor, como o bot, para não aceitar um amontoado qualquer.
          final lido = interpretar(janela, hoje: hoje);
          if (lido == null) continue;
          if (lido.tipo == TipoDocumentoFiscal.arrecadacao &&
              (lido.valor == null || lido.valor! <= 0)) {
            continue;
          }
          return lido;
        }
      }
    }
    return null;
  }

  static DocumentoFiscalLido _comoNota(String chave) {
    // Chave: cUF(2) AAMM(4) CNPJ(14) mod(2) serie(3) nNF(9) tpEmis(1)
    //        cNF(8) cDV(1).
    final aa = int.tryParse(chave.substring(2, 4));
    final mm = int.tryParse(chave.substring(4, 6));
    final cnpj = chave.substring(6, 20);
    return DocumentoFiscalLido(
      tipo: TipoDocumentoFiscal.notaFiscal,
      digitos: chave,
      cnpjEmitente: cnpj,
      emissao: (aa == null || mm == null || mm < 1 || mm > 12)
          ? null
          : DateTime(2000 + aa, mm, 1),
    );
  }

  /// A chave vem no QR da NFC-e dentro do parâmetro `p`, antes do primeiro
  /// `|`. Alguns estados mandam a chave crua no `chNFe`.
  static String? _chaveNoUrl(String texto) {
    if (!texto.contains('?') && !texto.contains('|')) return null;
    final uri = Uri.tryParse(texto);
    final p = uri?.queryParameters['p'] ?? uri?.queryParameters['chNFe'];
    final candidato =
        (p ?? texto).split('|').first.replaceAll(RegExp(r'\D'), '');
    if (candidato.length == 44 && _dvChaveOk(candidato)) return candidato;
    return null;
  }

  /// DV da chave de acesso (44.º dígito) — módulo 11, pesos 2..9.
  ///
  /// É o que separa uma chave de verdade de 44 dígitos quaisquer. Resto 0 ou 1
  /// dá DV 0, como manda a nota técnica.
  static bool _dvChaveOk(String chave) {
    if (chave.length != 44) return false;
    var soma = 0;
    var peso = 2;
    for (var i = 42; i >= 0; i--) {
      final n = int.tryParse(chave[i]);
      if (n == null) return false;
      soma += n * peso;
      peso = peso == 9 ? 2 : peso + 1;
    }
    final resto = soma % 11;
    final dv = (resto == 0 || resto == 1) ? 0 : 11 - resto;
    return dv == int.tryParse(chave[43]);
  }

  /// CNPJ formatado para mostrar na tela.
  static String cnpjBonito(String d) {
    final x = d.replaceAll(RegExp(r'\D'), '');
    if (x.length != 14) return d;
    return '${x.substring(0, 2)}.${x.substring(2, 5)}.${x.substring(5, 8)}'
        '/${x.substring(8, 12)}-${x.substring(12)}';
  }

  /// Linha digitável bonita para copiar/colar no app do banco.
  static String digitavelBonito(String digitos) {
    final d = digitos.replaceAll(RegExp(r'\D'), '');
    if (d.length != 44) return d;
    // Mostra em blocos de 11, que é como o banco pede e como o olho confere.
    final b = <String>[];
    for (var i = 0; i < 44; i += 11) {
      b.add(d.substring(i, i + 11));
    }
    return b.join(' ');
  }

  /// Quem RECEBE o boleto (beneficiário/cedente): nome e CNPJ achados no
  /// texto da foto ou do PDF.
  ///
  /// O código de barras do boleto não traz o fornecedor — só o banco. Sem
  /// isto, a conta da Equatorial entrava sem fornecedor nenhum (relato do
  /// dono, 29/10/2026). Ordem de confiança:
  ///  1. linha do rótulo «Beneficiário»/«Cedente» (e a seguinte, quando o
  ///     rótulo vem sozinho na linha);
  ///  2. linha com cara de razão social (S.A., S/A, LTDA, EIRELI…) que não
  ///     seja do pagador.
  /// CNPJ só entra com dígito verificador certo, e nunca o da linha do
  /// pagador — esse é quem paga, não o fornecedor.
  static ({String nome, String cnpj}) beneficiarioNoTexto(String texto) {
    final linhas = texto
        .split(RegExp(r'[\r\n]+'))
        .map((l) => l.replaceAll(RegExp(r'\s+'), ' ').trim())
        .where((l) => l.isNotEmpty)
        .toList();
    bool doPagador(String l) =>
        RegExp(r'pagador|sacado', caseSensitive: false).hasMatch(l);
    final reRotulo = RegExp(
      r'benefici[aá]rio(?:\s+final)?|cedente',
      caseSensitive: false,
    );

    var nome = '';
    var cnpj = '';
    for (var i = 0; i < linhas.length && nome.isEmpty; i++) {
      final l = linhas[i];
      final m = reRotulo.firstMatch(l);
      if (m == null || doPagador(l)) continue;
      final depois = _limparNome(l.substring(m.end));
      final candidato = depois.isNotEmpty
          ? depois
          : (i + 1 < linhas.length && !doPagador(linhas[i + 1])
              ? _limparNome(linhas[i + 1])
              : '');
      if (_pareceNome(candidato)) {
        nome = candidato;
        cnpj = _cnpjNa(l);
        if (cnpj.isEmpty && i + 1 < linhas.length) {
          cnpj = _cnpjNa(linhas[i + 1]);
        }
      }
    }
    if (nome.isEmpty) {
      final reEmpresa = RegExp(
        r'\b(S\.?\s?A\.?|S/A|LTDA|EIRELI|EPP|MEI?)\b',
        caseSensitive: false,
      );
      for (final l in linhas) {
        if (doPagador(l) || !reEmpresa.hasMatch(l)) continue;
        final candidato = _limparNome(l);
        if (_pareceNome(candidato)) {
          nome = candidato;
          break;
        }
      }
    }
    if (cnpj.isEmpty) {
      for (final l in linhas) {
        if (doPagador(l)) continue;
        cnpj = _cnpjNa(l);
        if (cnpj.isNotEmpty) break;
      }
    }
    return (nome: nome, cnpj: cnpj);
  }

  static final RegExp _reCnpj = RegExp(
      r'(?<!\d)\d{2}\.?\s?\d{3}\.?\s?\d{3}\s?/?\s?\d{4}\s?-?\s?\d{2}(?!\d)');

  static String _cnpjNa(String linha) {
    for (final m in _reCnpj.allMatches(linha)) {
      final d = m.group(0)!.replaceAll(RegExp(r'\D'), '');
      if (_cnpjValido(d)) return d;
    }
    return '';
  }

  /// Tira o CNPJ, rótulos e pontuação solta, deixando só a razão social.
  static String _limparNome(String s) {
    var t = s
        .replaceAll(_reCnpj, ' ')
        .replaceAll(
            RegExp(r'\b(CPF\s*/\s*CNPJ|CNPJ\s*/\s*CPF|CNPJ|CPF)\b\s*:?',
                caseSensitive: false),
            ' ')
        .replaceAll(RegExp(r'^[\s:\-–|/]+'), '')
        .replaceAll(RegExp(r'[\s:\-–|/]+$'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    // «Endereço»/«Agência» costumam vir colados na mesma linha do nome.
    final corte = RegExp(
      r'\s(ag[eê]ncia|c[oó]digo|endere[cç]o|vencimento|data)\b',
      caseSensitive: false,
    ).firstMatch(t);
    if (corte != null) t = t.substring(0, corte.start).trim();
    return t;
  }

  static bool _pareceNome(String s) =>
      RegExp(r'[A-Za-zÀ-ÿ]').allMatches(s).length >= 3 &&
      !RegExp(r'^\d').hasMatch(s);

  static bool _cnpjValido(String d) {
    if (d.length != 14 || RegExp(r'^(\d)\1{13}$').hasMatch(d)) return false;
    int dv(int n) {
      final pesos = n == 12
          ? const [5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2]
          : const [6, 5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2];
      var soma = 0;
      for (var i = 0; i < n; i++) {
        soma += int.parse(d[i]) * pesos[i];
      }
      final r = soma % 11;
      return r < 2 ? 0 : 11 - r;
    }

    return dv(12) == int.parse(d[12]) && dv(13) == int.parse(d[13]);
  }
}
