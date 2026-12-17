import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../models/finance_account.dart';
import 'raio_modelo.dart';
import 'raio_videos_catalogo.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// Raio ⚡ que FAZ as coisas pelo chat (29/11/2026) — porte das frases do
/// Controle Total (`telegram_financeiro_lancar`, `telegram_compromissos`,
/// `telegram_lexico_categorias`, `telegram_cores`, `telegram_metas`).
///
/// A frase é interpretada AQUI, no aparelho (instantâneo e funciona offline),
/// e vira uma [RaioIntencao]. O chat mostra a PRÉVIA (Confirmar / Editar /
/// Cancelar) e só então grava pelos MESMOS serviços do app
/// (`raio_acoes.dart`) — sem caminho de escrita no servidor.

enum RaioAcao {
  compromisso,
  editarCompromisso,
  duplicarCompromisso,
  corCompromisso,
  excluirCompromisso,
  limparAgenda,
  lancamento,
  duplicarLancamento,
  excluirLancamento,
  depositoMeta,
  semanas52,
  abrir52,
}

/// Uma ação pedida no chat. Mutável: a prévia e o «Editar» mexem nos campos.
class RaioIntencao {
  RaioIntencao(this.acao, this.frase);

  final RaioAcao acao;
  final String frase;

  // ── compromisso / lançamento ──
  String titulo = '';
  double? valor;
  DateTime? data;
  List<DateTime> datas = [];
  TimeOfDay? hora;
  TimeOfDay? horaFim;
  bool anual = false;

  // ── financeiro ──
  bool receita = false;
  bool pendente = false;
  bool fixaMensal = false;
  int? diaDoMes;
  bool anualFinanceiro = false;
  String? categoria;
  String? contaId;
  String contaNome = '';

  // ── cor ──
  String? corHex;
  String corNome = '';

  // ── alvo (duplicar / cor / excluir / editar) ──
  String busca = '';
  bool todos = false;
  DateTime? periodoDe;
  DateTime? periodoAte;
  String periodoRotulo = '';
  List<int> semanas = [];

  // ── resolvidos por `RaioAcoesService.resolver` ──
  List<FinanceAccount> contas = const [];
  List<String> categorias = const [];
  List<QueryDocumentSnapshot<Map<String, dynamic>>> alvos = const [];
  QueryDocumentSnapshot<Map<String, dynamic>>? alvo;
  List<QueryDocumentSnapshot<Map<String, dynamic>>> metas = const [];
  QueryDocumentSnapshot<Map<String, dynamic>>? meta;
  String aviso = '';
  bool resolvido = false;

  bool get ehCompromisso => const {
        RaioAcao.compromisso,
        RaioAcao.editarCompromisso,
        RaioAcao.duplicarCompromisso,
        RaioAcao.corCompromisso,
        RaioAcao.excluirCompromisso,
        RaioAcao.limparAgenda,
      }.contains(acao);

  bool get ehFinanceiro => const {
        RaioAcao.lancamento,
        RaioAcao.duplicarLancamento,
        RaioAcao.excluirLancamento,
      }.contains(acao);

  bool get ehMeta => const {RaioAcao.depositoMeta, RaioAcao.semanas52, RaioAcao.abrir52}.contains(acao);

  /// Todas as datas do compromisso (1 = único).
  List<DateTime> get todasAsDatas {
    if (datas.isNotEmpty) return datas;
    final d = data;
    return d == null ? const [] : [d];
  }
}

// ── hora de Brasília ────────────────────────────────────────────────────────

DateTime _hoje() {
  final a = raioAgoraBrasilia();
  return DateTime(a.year, a.month, a.day);
}

// ── texto paralelo (original × normalizado, mesmo tamanho) ──────────────────

class _Texto {
  _Texto(String frase)
      : o = frase,
        n = _norm(frase);

  String o;
  String n;

  static String _norm(String s) {
    const de = 'áàâãäéèêëíìîïóòôõöúùûüçÁÀÂÃÄÉÈÊËÍÌÎÏÓÒÔÕÖÚÙÛÜÇ';
    const para = 'aaaaaeeeeiiiiooooouuuucaaaaaeeeeiiiiooooouuuuc';
    final b = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      final ch = s[i];
      final k = de.indexOf(ch);
      if (k >= 0) {
        b.write(para[k]);
      } else {
        final l = ch.toLowerCase();
        b.write(l.length == 1 ? l : ch);
      }
    }
    return b.toString();
  }

  void apagar(int s, int e) {
    if (s < 0 || e <= s || e > n.length) return;
    final esp = ' ' * (e - s);
    o = o.replaceRange(s, e, esp);
    n = n.replaceRange(s, e, esp);
  }

  /// Apaga o primeiro casamento e devolve-o.
  RegExpMatch? tirar(RegExp re) {
    final m = re.firstMatch(n);
    if (m != null) apagar(m.start, m.end);
    return m;
  }

  String get limpoO => o.replaceAll(RegExp(r'\s+'), ' ').trim();
}

// ── números e datas ─────────────────────────────────────────────────────────

const _meses = {
  'janeiro': 1, 'fevereiro': 2, 'marco': 3, 'abril': 4, 'maio': 5, 'junho': 6,
  'julho': 7, 'agosto': 8, 'setembro': 9, 'outubro': 10, 'novembro': 11, 'dezembro': 12,
};
const _semanaDias = {
  'segunda': DateTime.monday,
  'terca': DateTime.tuesday,
  'quarta': DateTime.wednesday,
  'quinta': DateTime.thursday,
  'sexta': DateTime.friday,
  'sabado': DateTime.saturday,
  'domingo': DateTime.sunday,
};
const _reDiaSemana = r'(segunda|terca|quarta|quinta|sexta|sabado|domingo)(?:[- ]feira)?';
const _reMes = r'(janeiro|fevereiro|marco|abril|maio|junho|julho|agosto|setembro|outubro|novembro|dezembro)';

int _ano(String? s, int padrao) {
  if (s == null || s.isEmpty) return padrao;
  final v = int.tryParse(s) ?? padrao;
  return v < 100 ? 2000 + v : v;
}

DateTime? _dataValida(int a, int m, int d) {
  if (m < 1 || m > 12 || d < 1 || d > 31) return null;
  final r = DateTime(a, m, d);
  return r.month == m ? r : null;
}

/// «sexta» → próxima sexta (hoje conta se [futuro]); no passado, a última.
DateTime _proximoDiaSemana(DateTime hoje, int wd, {required bool futuro, bool proxima = false}) {
  if (futuro) {
    var dif = (wd - hoje.weekday) % 7;
    if (proxima && dif == 0) dif = 7;
    return hoje.add(Duration(days: dif));
  }
  final dif = (hoje.weekday - wd) % 7;
  return hoje.subtract(Duration(days: dif));
}

/// Data citada na frase (tira o trecho do texto). [futuro]: data sem ano que
/// já passou vai para o ano/mês seguinte (agenda); lançamento aceita passado.
DateTime? _extrairData(_Texto t, DateTime hoje, {required bool futuro}) {
  RegExpMatch? m;
  m = t.tirar(RegExp(r'\b(\d{1,2})[/.-](\d{1,2})(?:[/.-](\d{2,4}))?\b'));
  if (m != null) {
    final temAno = (m.group(3) ?? '').isNotEmpty;
    var d = _dataValida(_ano(m.group(3), hoje.year), int.parse(m.group(2)!), int.parse(m.group(1)!));
    if (d != null && !temAno && futuro && d.isBefore(hoje)) {
      d = _dataValida(hoje.year + 1, d.month, d.day);
    }
    if (d != null) return d;
  }
  m = t.tirar(RegExp('\\b(?:dia )?(\\d{1,2}) de $_reMes(?: de (\\d{4}))?\\b'));
  if (m != null) {
    final temAno = (m.group(3) ?? '').isNotEmpty;
    var d = _dataValida(_ano(m.group(3), hoje.year), _meses[m.group(2)]!, int.parse(m.group(1)!));
    if (d != null && !temAno && futuro && d.isBefore(hoje)) {
      d = _dataValida(hoje.year + 1, d.month, d.day);
    }
    if (d != null) return d;
  }
  if (t.tirar(RegExp(r'\bdepois de amanha\b')) != null) return hoje.add(const Duration(days: 2));
  if (t.tirar(RegExp(r'\bamanha\b')) != null) return hoje.add(const Duration(days: 1));
  if (t.tirar(RegExp(r'\banteontem\b')) != null) return hoje.subtract(const Duration(days: 2));
  if (t.tirar(RegExp(r'\bontem\b')) != null) return hoje.subtract(const Duration(days: 1));
  if (t.tirar(RegExp(r'\b(?:hoje|hj)\b')) != null) return hoje;
  m = t.tirar(RegExp('\\b(proxima |proximo |nesta |neste |nessa |esta |essa |na |no |de |)$_reDiaSemana(?: que vem)?\\b'));
  if (m != null) {
    final prox = (m.group(1) ?? '').startsWith('prox') || m.group(0)!.contains('que vem');
    return _proximoDiaSemana(hoje, _semanaDias[m.group(2)]!, futuro: futuro, proxima: prox);
  }
  m = t.tirar(RegExp(r'\bdia (\d{1,2})\b'));
  if (m != null) {
    final dia = int.parse(m.group(1)!);
    var d = _dataValida(hoje.year, hoje.month, dia);
    if (d != null && futuro && d.isBefore(hoje)) {
      final nm = DateTime(hoje.year, hoje.month + 1, 1);
      d = _dataValida(nm.year, nm.month, dia);
    }
    if (d != null) return d;
  }
  if (t.tirar(RegExp(r'\bsemana que vem\b|\bproxima semana\b')) != null) {
    return _proximoDiaSemana(hoje, DateTime.monday, futuro: true, proxima: true);
  }
  return null;
}

/// Horário: «15h», «15:30», «9h30», «às 9», «3 da tarde», «meio-dia».
({TimeOfDay? ini, TimeOfDay? fim}) _extrairHora(_Texto t) {
  TimeOfDay? conv(String h, String? mi, String? periodo) {
    var hh = int.tryParse(h) ?? -1;
    final mm = int.tryParse(mi ?? '') ?? 0;
    final p = periodo ?? '';
    if ((p.contains('tarde') || p.contains('noite')) && hh < 12) hh += 12;
    if (hh < 0 || hh > 23 || mm < 0 || mm > 59) return null;
    return TimeOfDay(hour: hh, minute: mm);
  }

  const per = r'(?:\s*(da manha|de manha|da tarde|a tarde|da noite|a noite))?';
  final faixa = t.tirar(RegExp(
      '\\b(?:das?|de)\\s+(\\d{1,2})(?:[:h](\\d{2}))?\\s*h?s?$per\\s+(?:as|a|ate)\\s+(\\d{1,2})(?:[:h](\\d{2}))?\\s*h?s?$per\\b'));
  if (faixa != null) {
    final a = conv(faixa.group(1)!, faixa.group(2), faixa.group(3) ?? faixa.group(6));
    final b = conv(faixa.group(4)!, faixa.group(5), faixa.group(6));
    if (a != null) return (ini: a, fim: b);
  }
  if (t.tirar(RegExp(r'\b(?:ao |as |a )?meio[- ]dia\b')) != null) return (ini: const TimeOfDay(hour: 12, minute: 0), fim: null);
  if (t.tirar(RegExp(r'\b(?:a |as )?meia[- ]noite\b')) != null) return (ini: const TimeOfDay(hour: 0, minute: 0), fim: null);
  var m = t.tirar(RegExp('\\b(?:as |a partir das |pelas )?(\\d{1,2})[:h](\\d{2})\\b$per'));
  m ??= t.tirar(RegExp('\\b(?:as |a partir das |pelas )?(\\d{1,2})\\s*(?:h|hs|hrs?|horas?)\\b()$per'));
  m ??= t.tirar(RegExp('\\b(?:as|pelas)\\s+(\\d{1,2})\\b()$per'));
  m ??= t.tirar(RegExp(r'\b(\d{1,2})()\s*(da manha|de manha|da tarde|da noite)\b'));
  if (m != null) {
    final r = conv(m.group(1)!, m.group(2), m.groupCount >= 3 ? m.group(3) : null);
    if (r != null) return (ini: r, fim: null);
  }
  return (ini: null, fim: null);
}

/// Valor em reais: «80», «R$ 1.234,56», «2 mil», «1,5 mil», «80 reais».
double? _extrairValor(_Texto t) {
  final mil = t.tirar(RegExp(r'\b(\d+(?:[.,]\d+)?)\s*mil\b(?:\s*reais)?'));
  if (mil != null) {
    final v = double.tryParse(mil.group(1)!.replaceAll(',', '.'));
    return v == null ? null : v * 1000;
  }
  final re = RegExp(
      r'(?:r\$\s*)?(?<![/:\d])\b(\d{1,3}(?:\.\d{3})+(?:,\d{1,2})?|\d+(?:[.,]\d{1,2})?)\b(?![/:])(?!\s*(?:x|vezes|parcelas?|semanas?|meses|anos?|dias?|%))(?:\s*(?:reais|real|conto|pila))?');
  for (final m in re.allMatches(t.n)) {
    final bruto = m.group(1)!;
    double? v;
    if (bruto.contains(',')) {
      v = double.tryParse(bruto.replaceAll('.', '').replaceAll(',', '.'));
    } else if (RegExp(r'^\d{1,3}(\.\d{3})+$').hasMatch(bruto)) {
      v = double.tryParse(bruto.replaceAll('.', ''));
    } else {
      v = double.tryParse(bruto);
    }
    if (v == null || v <= 0) continue;
    t.apagar(m.start, m.end);
    return v;
  }
  return null;
}

// ── léxico de categorias (porte do CT `telegram_lexico_categorias.js`) ──────

final List<(RegExp, String)> _lexDespesa = [
  (RegExp(r'gasolin|combustivel|etanol|\balcool\b|diesel|\bgnv\b|abastec|\bposto\b|ipiranga|\bshell\b|petrobras|enchi o tanque'), 'Combustível'),
  (RegExp(r'amazon prime|prime video|youtube premium|disney ?\+|disney plus'), 'TV / Streaming'),
  (RegExp(r'padaria|padoca|\bpao\b(?! de acucar)|panific|confeitaria|\bbolo\b|sorvete|\bacai\b'), 'Alimentação'),
  (RegExp(r'lanchonete|lanche|salgad|coxinha|pastel|hamburg|burger|sanduich|hot ?dog|pizza|restaurante|sushi|churrasc|marmit|almoc|\bjanta|comida|ifood|i ?food|rappi|delivery|\bcafe\b|refrigerante|\bmc ?donalds\b'), 'Alimentação'),
  (RegExp(r'mercado ?livre|shopee|amazon|aliexpress|\bshein\b|\btemu\b|magalu|americanas|compra online'), 'Compras online'),
  (RegExp(r'barbearia|barbeiro|\bsalao\b|cabeleireir|\bcabelo\b|manicure|\bunhas?\b|sobrancelha|depilacao|estetica|perfume|maquiagem|boticario'), 'Cuidados pessoais'),
  (RegExp(r'\bipva\b|licenciamento|detran|multa de transito'), 'IPVA / Licenciamento'),
  (RegExp(r'supermercad|super mercado|hipermercad|mercadinho|mercearia|atacad|atacarejo|assai|carrefour|\bmercado\b|hortifrut|sacolao|\bfeira\b|acougue|compras do mes|cesta basica'), 'Supermercado'),
  (RegExp(r'racao|veterinar|pet ?shop|banho e tosa'), 'Pet'),
  (RegExp(r'farmacia|drogaria|drogasil|droga ?raia|pague menos|remedio|medicamento'), 'Farmácia'),
  (RegExp(r'plano de saude|unimed|hapvida|amil|consulta|\bmedic[oa]\b|dentista|\bexames?\b|laboratorio|clinica|hospital|fisioterap|psicolog|terapia'), 'Plano de saúde'),
  (RegExp(r'\benergia\b|conta de luz|\bluz\b|enel|cemig|equatorial|energisa|cpfl|copel|neoenergia'), 'Energia'),
  (RegExp(r'\bagua\b|saneago|sabesp|caesb|copasa|sanepar|embasa|saneamento'), 'Água'),
  (RegExp(r'\bgas\b|botij|gas de cozinha|ultragaz|liquigas'), 'Gás'),
  (RegExp(r'internet|wi-?fi|\bwifi\b|fibra|banda larga|provedor|starlink'), 'Internet'),
  (RegExp(r'telefone|celular|recarga|\bchip\b|\b(?:tim|vivo|claro)\b'), 'Telefone'),
  (RegExp(r'netflix|spotify|streaming|\bdisney\b|\bhbo\b|globoplay|deezer|youtube|\bsky\b'), 'TV / Streaming'),
  (RegExp(r'\buber\b|\b99\s?(?:pop|taxi|app)\b|taxi|onibus|passagem|metro\b|estacionament|pedagio|transporte|\bfrete\b'), 'Transporte'),
  (RegExp(r'academia|crossfit|pilates|musculacao|natacao|smart ?fit'), 'Academia'),
  (RegExp(r'escola|colegio|creche|faculdade|universidade|mensalidade|material escolar|matricula'), 'Escola'),
  (RegExp(r'\bcurso|treinamento|udemy|hotmart|auto ?escola|\bingles\b'), 'Cursos'),
  (RegExp(r'dizimo|igreja'), 'Dízimos'),
  (RegExp(r'oferta'), 'Ofertas'),
  (RegExp(r'doacao|doacoes|\bdoei\b|caridade'), 'Doações'),
  (RegExp(r'contribui'), 'Contribuições'),
  (RegExp(r'juros|multa|\biof\b|tarifa|anuidade'), 'Juros'),
  (RegExp(r'emprestimo|financiamento|prestacao|consignado'), 'Empréstimo'),
  (RegExp(r'consorcio'), 'Consórcio'),
  (RegExp(r'cinema|teatro|\bshow\b|\bfesta\b|\bbar\b|cerveja|viagem|\bhotel\b|pousada|passeio|ingresso|lazer|presente'), 'Lazer'),
  (RegExp(r'seguro'), 'Seguros'),
  (RegExp(r'roupa|vestuario|calcado|\btenis\b|sapato|camisa|camiseta|\bcalca\b|vestido|blusa'), 'Vestuário'),
  (RegExp(r'oficina|mecanic|auto ?pecas|borrachar|lava ?jato|\bpneu|troca de oleo|manutencao|conserto|reforma|material de constr|eletricista|encanador|pedreiro'), 'Manutenção'),
  (RegExp(r'iptu|condominio|aluguel'), 'IPTU / Condomínio'),
  (RegExp(r'fatura|cartao de credito'), 'Cartão'),
];

final List<(RegExp, String)> _lexReceita = [
  (RegExp(r'salario|contracheque|holerite|adiantamento|decimo terceiro|\bferias\b|pro.?labore|aposentadoria'), 'Salários'),
  (RegExp(r'hora extra|horas extras|plantao extra'), 'Horas extras'),
  (RegExp(r'bonus|bonificacao|gratifica|\bplr\b'), 'Bônus'),
  (RegExp(r'aluguel'), 'Aluguel recebido'),
  (RegExp(r'freela|freelance|\bbico\b|servico prestado|gorjeta'), 'Freelance'),
  (RegExp(r'vendi|venda|vendas'), 'Venda'),
  (RegExp(r'rendimento|\brendeu\b|dividendo|cashback|restituicao'), 'Rendimentos'),
  (RegExp(r'investimento|tesouro|\bcdb\b|poupanca'), 'Investimentos'),
  (RegExp(r'comissao'), 'Comissão'),
];

String? raioCategoriaDoTexto(String frase, {required bool receita}) {
  final t = raioSemAcento(frase);
  for (final (re, cat) in receita ? _lexReceita : _lexDespesa) {
    if (re.hasMatch(t)) return cat;
  }
  return null;
}

final _reEntradaForte = RegExp(
    r'(?:^|\s)(recebi|recebemos|ganhei|ganhamos|entrou|entraram|caiu|vendi|vendemos|faturei|me pagou|me pagaram|depositaram|vou receber|a receber|receber)(?=\s|$)');
final _reSaidaForte = RegExp(
    r'(?:^|\s)(gastei|gastamos|paguei|pagamos|comprei|compramos|torrei|botei|coloquei|abasteci|transferi|saiu|debitou|vou pagar|pagar|a pagar)(?=\s|$)');
final _reEntradaFraca = RegExp(r'(?:^|\s)(receita|recebimento|entrada|salario|rendimentos?|cashback|reembolso|venda)(?=\s|$)');
final _reSaidaFraca = RegExp(r'(?:^|\s)(despesa|gasto|gastos|pagamento|compra|conta de|conta da|conta do|boleto)(?=\s|$)');

// ── cores (nomes da fala → hex da paleta da Agenda) ────────────────────────

const List<(String, String, String)> kRaioCoresPorNome = [
  // (regex sem acento, nome, hex)
  (r'verde[ -]agua|turquesa|\bteal\b', 'Verde-água', '#12B5A5'),
  (r'azul[ -]claro|celeste', 'Azul-claro', '#42A5F5'),
  (r'azul[ -]escuro|marinho', 'Azul-marinho', '#1A237E'),
  (r'\bazul\b', 'Azul', '#2D5BFF'),
  (r'verde[ -]claro|\blima\b', 'Verde-claro', '#7CB342'),
  (r'verde[ -]escuro', 'Verde-escuro', '#1B5E20'),
  (r'\bverde\b', 'Verde', '#43A047'),
  (r'vermelh', 'Vermelho', '#E53935'),
  (r'amarel', 'Amarelo', '#FDD835'),
  (r'dourad|\bouro\b', 'Dourado', '#D4AF37'),
  (r'laranja', 'Laranja', '#FB8C00'),
  (r'\broxo\b|roxa\b|violeta|lilas', 'Roxo', '#8E24AA'),
  (r'\brosa\b|pink|magenta', 'Rosa', '#EC407A'),
  (r'marrom|caramelo', 'Marrom', '#6D4C41'),
  (r'cinza', 'Cinza', '#757575'),
  (r'\bpreto\b|preta\b', 'Preto', '#212121'),
];

({String nome, String hex})? _corDaFrase(_Texto t) {
  for (final (re, nome, hex) in kRaioCoresPorNome) {
    final m = t.tirar(RegExp(re));
    if (m != null) return (nome: nome, hex: hex);
  }
  return null;
}

// ── período (limpar agenda) ────────────────────────────────────────────────

({DateTime de, DateTime ate, String rotulo})? _periodo(_Texto t, DateTime hoje) {
  DateTime fimMes(DateTime d) => DateTime(d.year, d.month + 1, 0);
  final seg = hoje.subtract(Duration(days: hoje.weekday - DateTime.monday));
  if (t.tirar(RegExp(r'\b(?:da |na )?(?:semana que vem|proxima semana)\b')) != null) {
    final s = seg.add(const Duration(days: 7));
    return (de: s, ate: s.add(const Duration(days: 6)), rotulo: tr('da próxima semana'));
  }
  if (t.tirar(RegExp(r'\b(?:d?(?:ess|est|ness|nest)a |da |na |toda a )?semana\b')) != null) {
    return (de: seg, ate: seg.add(const Duration(days: 6)), rotulo: tr('desta semana'));
  }
  if (t.tirar(RegExp(r'\b(?:do |no )?(?:mes que vem|proximo mes)\b')) != null) {
    final m = DateTime(hoje.year, hoje.month + 1, 1);
    return (de: m, ate: fimMes(m), rotulo: tr('do próximo mês'));
  }
  final mm = t.tirar(RegExp('\\b(?:de |do mes de |em )?$_reMes(?: de (\\d{4}))?\\b'));
  if (mm != null) {
    final mes = _meses[mm.group(1)]!;
    var ano = _ano(mm.group(2), hoje.year);
    if ((mm.group(2) ?? '').isEmpty && mes < hoje.month) ano++;
    final d = DateTime(ano, mes, 1);
    return (de: d, ate: fimMes(d), rotulo: 'de ${raioNomeMes(mes)}${ano == hoje.year ? '' : ' de $ano'}');
  }
  if (t.tirar(RegExp(r'\b(?:d?(?:ess|est|ness|nest)e |do |no |o )?mes(?: inteiro)?\b')) != null) {
    return (de: DateTime(hoje.year, hoje.month, 1), ate: fimMes(hoje), rotulo: tr('deste mês'));
  }
  if (t.tirar(RegExp(r'\b(?:d?(?:ess|est|ness|nest)e |do |no |o )?ano(?: inteiro)?\b')) != null) {
    return (de: DateTime(hoje.year, 1, 1), ate: DateTime(hoje.year, 12, 31), rotulo: 'de ${hoje.year}');
  }
  return null;
}

String raioNomeMes(int m) => const [
      'janeiro', 'fevereiro', 'março', 'abril', 'maio', 'junho',
      'julho', 'agosto', 'setembro', 'outubro', 'novembro', 'dezembro',
    ][(m - 1).clamp(0, 11)];

// ── título / descrição ─────────────────────────────────────────────────────

final _reConectivos = RegExp(
    r'^(?:e|a|o|os|as|um|uma|de|do|da|dos|das|no|na|nos|nas|em|para|pra|pro|com|as|ate|dia|todo|toda|todos|todas|que|eu|me|por|pelo|pela|hora|horas|h)$');

String _limparBordas(String s, Set<String> comandos) {
  var p = s.split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toList();
  bool ruim(String w, {bool inicio = false}) {
    final n = raioSemAcento(w.replaceAll(RegExp(r'[,.;:!?]'), ''));
    if (n.isEmpty) return true;
    if (inicio && comandos.contains(n)) return true;
    return _reConectivos.hasMatch(n);
  }

  var mudou = true;
  while (mudou && p.isNotEmpty) {
    mudou = false;
    if (ruim(p.first, inicio: true)) {
      p = p.sublist(1);
      mudou = true;
    } else if (p.isNotEmpty && ruim(p.last)) {
      p = p.sublist(0, p.length - 1);
      mudou = true;
    }
  }
  return p.join(' ').replaceAll(RegExp(r'[,.;:!?]+$'), '').trim();
}

const _comandosAgenda = {
  'marca', 'marcar', 'marque', 'marcou', 'agenda', 'agendar', 'agende', 'anota', 'anotar', 'anote',
  'adiciona', 'adicionar', 'adicione', 'cria', 'criar', 'crie', 'coloca', 'colocar', 'coloque',
  'lembra', 'lembrar', 'lembre', 'lembrete', 'compromisso', 'novo', 'nova', 'inclui', 'incluir',
  'inclua', 'salva', 'salvar', 'registra', 'registrar', 'tenho', 'vou', 'ter', 'evento', 'editar',
  'edita', 'edite', 'alterar', 'altera', 'abre', 'abrir',
};

const _comandosFinanceiro = {
  'gastei', 'gastamos', 'paguei', 'pagamos', 'comprei', 'compramos', 'recebi', 'recebemos', 'ganhei',
  'entrou', 'caiu', 'vendi', 'lanca', 'lancar', 'lance', 'lançar', 'despesa', 'receita', 'gasto',
  'botei', 'coloquei', 'abasteci', 'torrei', 'pagar', 'receber', 'vou', 'tenho', 'nova', 'novo',
  'fixa', 'fixo', 'registra', 'registrar', 'anota', 'anotar', 'adiciona', 'adicionar', 'cadastra',
  'cadastrar', 'reais', 'real',
};

String _maiusculaInicial(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

// ── interpretação ──────────────────────────────────────────────────────────

final _rePergunta = RegExp(
    r'^(quanto|quantos|quantas|qual|quais|como|onde|aonde|quando|o que|oque|oq|mostra|mostre|me mostra|ver|veja|lista|listar|liste|tem|existe|cade|por que|porque)\b');
final _reClima = RegExp(r'previsao|\bclima\b|\btempo\b|chuva|chover|temperatura');
final _reAgendaVerbo = RegExp(
    r'^(?:me )?(marca|marcar|marque|agenda|agendar|agende|anota|anotar|anote|adiciona|adicionar|adicione|cria|criar|crie|lembra|lembrar|lembre|lembrete|compromisso|novo compromisso|inclui|incluir|inclua|registra|registrar)\b');
final _reApagar = RegExp(
    r'^(?:por favor )?(apaga|apagar|apague|exclui|excluir|exclua|remove|remover|remova|deleta|deletar|delete|cancela|cancelar|cancele|desmarca|desmarcar|desmarque|tira|tirar|tire|limpa|limpar|limpe)\b');
final _reDuplicar = RegExp(r'^(?:por favor )?(duplica|duplicar|duplique|copia|copiar|copie|repete|repetir|repita|clona|clonar)\b');
final _reEditar = RegExp(r'^(?:por favor )?(edita|editar|edite|altera|alterar|altere|abre|abrir|abra)\b');
final _rePalavraLancamento = RegExp(r'\b(lancamentos?|despesas?|receitas?|gastos?|pagamentos?|recebimentos?|financeiro)\b');

/// `null` = não é pedido de ação (segue para consulta / IA).
RaioIntencao? raioInterpretarAcao(String frase, {DateTime? hoje}) {
  final h = hoje ?? _hoje();
  final n0 = raioSemAcento(frase);
  if (n0.length < 3) return null;
  if (_reClima.hasMatch(n0) && !_reAgendaVerbo.hasMatch(n0)) return null;

  // 52 semanas: «marca a semana 5 do 52 semanas», «abrir 52 semanas».
  if (RegExp(r'52 semanas|projeto 52|\b52\b.*semana').hasMatch(n0)) {
    final r = _semanas52(frase, n0);
    if (r != null) return r;
  }
  if (_rePergunta.hasMatch(n0)) return null;
  // Consulta de recebidos sem palavra de pergunta («recebimentos de licença
  // anual de 01/10 a 30/11», «total recebido de salário esse ano») — não é
  // lançamento: segue para o cartão do servidor.
  if (RegExp(r'^(?:(?:me )?(?:mostra|mostre|ver) )?(?:o |os |as |meus |minhas )?(?:recebimentos?|receitas? recebidas?|recebidos?|'
          r'(?:total|soma|valor) (?:de |dos |das |do |da )?(?:receitas?|recebimentos?|recebidos?|entradas?))\b')
      .hasMatch(n0)) {
    return null;
  }

  // Depósito em meta.
  if (RegExp(r'\b(meta|metas|objetivo|objetivos|cofrinho)\b').hasMatch(n0) &&
      RegExp(r'\b(deposit\w*|guard\w*|aport\w*|poe|por|ponha|coloc\w*|junt\w*|reserv\w*|separ\w*|adicion\w*|bota|botar|mete)\b').hasMatch(n0)) {
    final t = _Texto(frase);
    final valor = _extrairValor(t);
    if (valor != null) {
      final i = RaioIntencao(RaioAcao.depositoMeta, frase)..valor = valor;
      i.data = _extrairData(t, h, futuro: false) ?? h;
      final m = RegExp(r'\b(?:meta|objetivo|cofrinho)\b\s*(?:de |da |do |para |pra )?(.*)$').firstMatch(t.n);
      i.busca = _limparBordas((m?.group(1) ?? '').trim(), const {});
      return i;
    }
  }

  // Limpar / excluir.
  final ap = _reApagar.firstMatch(n0);
  if (ap != null) return _apagar(frase, h);

  // Duplicar.
  if (_reDuplicar.hasMatch(n0)) return _duplicar(frase, h);

  // Trocar cor.
  if (RegExp(r'\bcor\b|\bcores\b').hasMatch(n0) &&
          RegExp(r'\b(muda|mudar|mude|troca|trocar|troque|altera|alterar|altere|coloca|colocar|coloque|poe|por|deixa|deixar|deixe|pinta|pintar|pinte)\b').hasMatch(n0) ||
      RegExp(r'^(pinta|pintar|pinte)\b').hasMatch(n0)) {
    return _cor(frase, h);
  }

  // Editar compromisso.
  if (_reEditar.hasMatch(n0) && !_rePalavraLancamento.hasMatch(n0)) {
    final t = _Texto(frase);
    t.tirar(_reEditar);
    final d = _extrairData(t, h, futuro: true);
    final i = RaioIntencao(RaioAcao.editarCompromisso, frase)
      ..data = d
      ..busca = _limparBordas(t.limpoO, _comandosAgenda);
    if (i.busca.isEmpty && d == null) return null;
    if (RegExp(r'^(agenda|financeiro|objetivos?|metas?|investimentos?|configurac)').hasMatch(raioSemAcento(i.busca))) return null;
    return i;
  }

  return _lancamento(frase, h) ?? _compromisso(frase, h);
}

RaioIntencao? _semanas52(String frase, String n0) {
  final semanas = <int>{};
  final faixa = RegExp(r'semanas? (\d{1,2}) (?:a|ate) (\d{1,2})').firstMatch(n0);
  if (faixa != null) {
    final a = int.parse(faixa.group(1)!), b = int.parse(faixa.group(2)!);
    for (var w = math.min(a, b); w <= math.max(a, b); w++) {
      if (w >= 1 && w <= 52) semanas.add(w);
    }
  } else {
    final m = RegExp(r'semanas? ((?:\d{1,2}(?:\s*,\s*|\s+e\s+|\s+)?)+)').firstMatch(n0.replaceAll(RegExp(r'52 semanas|projeto 52'), ' '));
    if (m != null) {
      for (final x in RegExp(r'\d{1,2}').allMatches(m.group(1)!)) {
        final w = int.parse(x.group(0)!);
        if (w >= 1 && w <= 52) semanas.add(w);
      }
    }
  }
  if (semanas.isNotEmpty) {
    return RaioIntencao(RaioAcao.semanas52, frase)
      ..semanas = (semanas.toList()..sort())
      ..busca = '52';
  }
  if (RegExp(r'\b(abre|abrir|abra|edita|editar|edite|ver|veja|mostra|mostrar|altera|alterar|marcar|desmarcar|cronograma)\b').hasMatch(n0)) {
    return RaioIntencao(RaioAcao.abrir52, frase)..busca = '52';
  }
  if (RegExp(r'\b(deposit\w*|guard\w*|aport\w*|poe|coloc\w*|junt\w*)\b').hasMatch(n0)) {
    final t = _Texto(frase.replaceAll(RegExp(r'52'), '  '));
    final v = _extrairValor(t);
    if (v != null) {
      return RaioIntencao(RaioAcao.depositoMeta, frase)
        ..valor = v
        ..busca = '52'
        ..data = _hoje();
    }
  }
  return null;
}

RaioIntencao _apagar(String frase, DateTime h) {
  final t = _Texto(frase);
  t.tirar(_reApagar);
  final n = t.n;
  if (_rePalavraLancamento.hasMatch(n) && !RegExp(r'\bcompromiss').hasMatch(n)) {
    t.tirar(RegExp(r'\b(?:o |a |os |as )?(?:ultim[oa] |ultimos )?(lancamentos?|despesas?|receitas?|gastos?|pagamentos?)\b(?: (?:de|do|da|com))?'));
    final d = _extrairData(t, h, futuro: false);
    return RaioIntencao(RaioAcao.excluirLancamento, frase)
      ..data = d
      ..busca = _limparBordas(t.limpoO, _comandosFinanceiro);
  }
  // «limpa a agenda dessa semana», «apaga os compromissos de dezembro».
  final todosAgenda = RegExp(r'\b(agenda|compromissos|todos|tudo|todas)\b').hasMatch(n);
  t.tirar(RegExp(r'\b(?:minha |a |toda a |toda minha )?agenda\b'));
  t.tirar(RegExp(r'\b(?:todos )?(?:os |o |meus |meu )?compromissos?\b'));
  t.tirar(RegExp(r'\b(?:tudo|todos|todas)\b'));
  final per = _periodo(t, h);
  if (per != null) {
    return RaioIntencao(RaioAcao.limparAgenda, frase)
      ..periodoDe = per.de
      ..periodoAte = per.ate
      ..periodoRotulo = per.rotulo
      ..busca = _limparBordas(t.limpoO, _comandosAgenda);
  }
  final d = _extrairData(t, h, futuro: true);
  final busca = _limparBordas(t.limpoO, _comandosAgenda);
  if (busca.isEmpty && (d != null || todosAgenda)) {
    final dia = d ?? h;
    return RaioIntencao(RaioAcao.limparAgenda, frase)
      ..periodoDe = dia
      ..periodoAte = dia
      ..periodoRotulo = 'de ${raioRotuloDia(dia)}';
  }
  return RaioIntencao(RaioAcao.excluirCompromisso, frase)
    ..data = d
    ..busca = busca;
}

RaioIntencao _duplicar(String frase, DateTime h) {
  final t = _Texto(frase);
  t.tirar(_reDuplicar);
  // Destino: «para sexta», «pra 12/12», «amanhã».
  DateTime? destino;
  final para = RegExp(r'\b(?:para|pra|pro|no dia|em)\b').firstMatch(t.n);
  if (para != null) {
    destino = _extrairData(_Texto(t.o.substring(para.end)), h, futuro: true);
    if (destino != null) {
      t.o = t.o.substring(0, para.start);
      t.n = t.n.substring(0, para.start);
    }
  }
  final hora = _extrairHora(t);
  if (_rePalavraLancamento.hasMatch(t.n)) {
    t.tirar(RegExp(r'\b(?:o |a )?(?:ultim[oa] )?(lancamentos?|despesas?|receitas?|gastos?|pagamentos?)\b(?: (?:de|do|da|com))?'));
    return RaioIntencao(RaioAcao.duplicarLancamento, frase)
      ..data = destino ?? h
      ..busca = _limparBordas(t.limpoO, _comandosFinanceiro);
  }
  t.tirar(RegExp(r'\b(?:o |a )?compromissos?\b'));
  return RaioIntencao(RaioAcao.duplicarCompromisso, frase)
    ..data = destino
    ..hora = hora.ini
    ..horaFim = hora.fim
    ..busca = _limparBordas(t.limpoO, _comandosAgenda);
}

RaioIntencao _cor(String frase, DateTime h) {
  final t = _Texto(frase);
  final cor = _corDaFrase(t);
  t.tirar(RegExp(r'^(?:muda|mudar|mude|troca|trocar|troque|altera|alterar|altere|coloca|colocar|coloque|poe|por|deixa|deixar|deixe|pinta|pintar|pinte)\b'));
  t.tirar(RegExp(r'\b(?:a )?cor(?:es)?\b'));
  final todos = t.tirar(RegExp(r'\b(?:de )?(?:todos|todas|toda a serie|da serie|serie inteira)\b')) != null;
  final d = _extrairData(t, h, futuro: true);
  t.tirar(RegExp(r'\b(?:do |o |da |a )?compromissos?\b'));
  final i = RaioIntencao(RaioAcao.corCompromisso, frase)
    ..data = d
    ..todos = todos
    ..busca = _limparBordas(t.limpoO.replaceAll(RegExp(r'\b(para|pra|de|em)\s*$', caseSensitive: false), ''), _comandosAgenda);
  if (cor != null) {
    i.corHex = cor.hex;
    i.corNome = cor.nome;
  }
  return i;
}

RaioIntencao? _lancamento(String frase, DateTime h) {
  final n0 = raioSemAcento(frase);
  // «curso de 01/12 a 05/12» é série da agenda, não dinheiro.
  if (RegExp(r'\d{1,2}/\d{1,2}(?:/\d{2,4})?\s+(?:a|ate|e|ao dia)\s+\d{1,2}/\d{1,2}').hasMatch(n0)) return null;
  final t = _Texto(frase);
  // Recorrência antes da data («todo mês dia 10», «todo ano 10/01»).
  final mensal = t.tirar(RegExp(r'\b(?:todo mes|todos os meses|mensal(?:mente)?|por mes|ao mes|despesa fixa|receita fixa|fixa|fixo)\b')) != null;
  final anual = !mensal && t.tirar(RegExp(r'\b(?:todo ano|todos os anos|anual(?:mente)?|por ano|ao ano|uma vez por ano)\b')) != null;
  // «dia 10» de uma fixa é o dia do mês.
  int? diaDoMes;
  if (mensal) {
    final dm = t.tirar(RegExp(r'\b(?:todo )?dia (\d{1,2})\b'));
    if (dm != null) diaDoMes = int.parse(dm.group(1)!).clamp(1, 31);
  }
  final data = _extrairData(t, h, futuro: anual || mensal);
  _extrairHora(t);
  final valor = _extrairValor(t);
  if (valor == null) return null;

  final entF = _reEntradaForte.firstMatch(n0);
  final saiF = _reSaidaForte.firstMatch(n0);
  bool? receita;
  if (entF != null && saiF != null) {
    receita = entF.start <= saiF.start;
  } else if (entF != null) {
    receita = true;
  } else if (saiF != null) {
    receita = false;
  } else if (_reEntradaFraca.hasMatch(n0) && !_reSaidaFraca.hasMatch(n0)) {
    receita = true;
  } else if (_reSaidaFraca.hasMatch(n0)) {
    receita = false;
  }
  final catDesp = raioCategoriaDoTexto(n0, receita: false);
  final catRec = raioCategoriaDoTexto(n0, receita: true);
  if (receita == null) {
    if (catDesp != null) {
      receita = false;
    } else if (catRec != null && RegExp(r'salario').hasMatch(n0)) {
      receita = true;
    } else if (!mensal && !anual && !RegExp(r'\b(lanca|lancar|lance|registra|anota)\b').hasMatch(n0)) {
      return null;
    } else {
      receita = false;
    }
  }

  final i = RaioIntencao(RaioAcao.lancamento, frase)
    ..valor = valor
    ..receita = receita
    ..fixaMensal = mensal
    ..anualFinanceiro = anual
    ..diaDoMes = diaDoMes
    ..data = data ?? h
    ..categoria = receita ? catRec : catDesp;

  final futuro = (data ?? h).isAfter(h);
  i.pendente = receita
      ? RegExp(r'\b(vou receber|a receber|receber|pendente)\b').hasMatch(n0) || futuro
      : (RegExp(r'\b(a pagar|pagar|vence|vencimento|boleto|pendente|vou pagar|tenho que pagar|devo)\b').hasMatch(n0) &&
              !RegExp(r'\b(paguei|gastei|comprei|pagamos)\b').hasMatch(n0)) ||
          futuro;

  // Descrição: o que sobra («gastei 80 de combustível» → «Combustível»).
  var desc = t.limpoO;
  desc = desc.replaceAll(RegExp(r'r\$', caseSensitive: false), ' ');
  desc = _limparBordas(desc, _comandosFinanceiro);
  desc = desc.replaceAll(RegExp(r'^(?:com|de|no|na|em)\s+', caseSensitive: false), '');
  if (raioSemAcento(desc).isEmpty || RegExp(r'^\W*$').hasMatch(desc)) desc = i.categoria ?? '';
  i.titulo = _maiusculaInicial(desc);
  // Banco citado («no nubank») — conferido na resolução contra as contas.
  i.contaNome = '';
  return i;
}

RaioIntencao? _compromisso(String frase, DateTime h) {
  final n0 = raioSemAcento(frase);
  final temVerbo = _reAgendaVerbo.hasMatch(n0);
  final t = _Texto(frase);
  final anual = t.tirar(RegExp(r'\b(?:todo ano|todos os anos|anual(?:mente)?|uma vez por ano)\b')) != null;

  // Série: «toda segunda e quarta», «todo dia até 20/12», «de 01/12 a 05/12».
  final datas = <DateTime>[];
  DateTime? ate;
  final mAte = RegExp(r'\b(?:ate|até o dia|ate o dia) (\d{1,2}/\d{1,2}(?:/\d{2,4})?|dia \d{1,2}|\d{1,2} de [a-z]+)').firstMatch(t.n);
  if (mAte != null) {
    ate = _extrairData(_Texto(mAte.group(1)!), h, futuro: true);
    if (ate != null) t.apagar(mAte.start, mAte.end);
  }
  int? porN;
  String porUnid = '';
  final mPor = t.tirar(RegExp(r'\bpor (\d{1,3}) (dias|semanas|meses)\b'));
  if (mPor != null) {
    porN = int.parse(mPor.group(1)!);
    porUnid = mPor.group(2)!;
  }

  final faixa = t.tirar(RegExp(r'\b(?:de|do dia|entre) (\d{1,2}/\d{1,2}(?:/\d{2,4})?) (?:a|ate|e|ao dia) (\d{1,2}/\d{1,2}(?:/\d{2,4})?)\b'));
  final semanal = t.tirar(RegExp('\\b(?:tod[oa]s? (?:as |os )?|cada )((?:$_reDiaSemana)(?:s)?(?:\\s*(?:,|e)\\s*$_reDiaSemana(?:s)?)*)\\b'));
  final diario = t.tirar(RegExp(r'\b(?:todo dia|todos os dias|diariamente|dia sim e outro tambem)\b'));
  final uteis = t.tirar(RegExp('\\bde segunda a sexta(?:[- ]feira)?\\b|\\bdias uteis\\b'));

  DateTime limite(DateTime ini, int semanasPadrao) {
    if (ate != null) return ate;
    if (porN != null) {
      if (porUnid == 'dias') return ini.add(Duration(days: porN - 1));
      if (porUnid == 'semanas') return ini.add(Duration(days: porN * 7 - 1));
      return DateTime(ini.year, ini.month + porN, ini.day - 1);
    }
    return ini.add(Duration(days: semanasPadrao * 7 - 1));
  }

  if (faixa != null) {
    final a = _extrairData(_Texto(faixa.group(1)!), h, futuro: true);
    final b = _extrairData(_Texto(faixa.group(2)!), h, futuro: true);
    if (a != null && b != null && !b.isBefore(a)) {
      for (var d = a; !d.isAfter(b) && datas.length < 366; d = d.add(const Duration(days: 1))) {
        datas.add(d);
      }
    }
  } else if (semanal != null) {
    final wds = {
      for (final x in RegExp(_reDiaSemana).allMatches(semanal.group(1)!)) _semanaDias[x.group(1)]!,
    };
    final fim = limite(h, 12);
    for (var d = h; !d.isAfter(fim) && datas.length < 366; d = d.add(const Duration(days: 1))) {
      if (wds.contains(d.weekday)) datas.add(d);
    }
  } else if (diario != null || uteis != null) {
    final fim = limite(h, uteis != null ? 1 : 4);
    for (var d = h; !d.isAfter(fim) && datas.length < 366; d = d.add(const Duration(days: 1))) {
      if (uteis == null || d.weekday <= DateTime.friday) datas.add(d);
    }
    if (uteis != null && ate == null && porN == null && datas.isNotEmpty) {
      // «de segunda a sexta» sem prazo: a próxima semana útil inteira.
      final seg = _proximoDiaSemana(h, DateTime.monday, futuro: true);
      datas
        ..clear()
        ..addAll([for (var k = 0; k < 5; k++) seg.add(Duration(days: k))]);
    }
  }

  final data = _extrairData(t, h, futuro: true);
  final hora = _extrairHora(t);
  final cor = _corDaFrase(t);

  // Sem verbo, sem hora e sem data → não é compromisso.
  final forte = temVerbo || hora.ini != null || datas.isNotEmpty || (anual && data != null);
  final fraco = data != null;
  if (!forte && !fraco) return null;
  // Sobra de dinheiro → é lançamento, não compromisso.
  final sobraNum = RegExp(r'\d').hasMatch(t.n);
  final titulo = _limparBordas(t.limpoO, _comandosAgenda);
  final nt = raioSemAcento(titulo);
  if (titulo.isEmpty) return null;
  if (!forte && (sobraNum || titulo.split(' ').length > 6)) return null;
  if (RegExp(r'^(agenda|compromissos?|resumo|saldo|contas?|objetivos?|metas?|tempo|previsao|gastos?)$').hasMatch(nt)) return null;

  final i = RaioIntencao(RaioAcao.compromisso, frase)
    ..titulo = titulo.toUpperCase()
    ..anual = anual
    ..hora = hora.ini
    ..horaFim = hora.fim;
  if (datas.length > 1 && !anual) {
    i.datas = datas;
    i.data = datas.first;
  } else {
    i.data = data ?? (datas.isNotEmpty ? datas.first : h);
  }
  if (cor != null) {
    i.corHex = cor.hex;
    i.corNome = cor.nome;
  }
  return i;
}

// ── «Como faço…?» → tema do catálogo de vídeos, na hora ────────────────────

final _reAjuda = RegExp(
    r'^(como|onde|aonde|de que jeito|qual o jeito|qual a forma)\b|passo a passo|me ensin|\bensina\b|tutorial|\bvideo\b.*\b(como|de)\b');

const _paradas = {
  'como', 'onde', 'aonde', 'que', 'qual', 'jeito', 'forma', 'faco', 'faz', 'fazer', 'para', 'pra',
  'uma', 'um', 'uns', 'umas', 'meu', 'minha', 'meus', 'minhas', 'no', 'na', 'nos', 'nas', 'do', 'da',
  'dos', 'das', 'de', 'em', 'eu', 'posso', 'consigo', 'tem', 'ter', 'app', 'aplicativo', 'wisdom',
  'wisdomapp', 'passo', 'ensina', 'ensinar', 'me', 'video', 'tutorial', 'sobre', 'isso', 'esse', 'essa',
  'com', 'por', 'favor', 'gostaria', 'quero', 'saber', 'fica', 'ficam', 'vejo', 'ver', 'usar', 'uso',
};

/// Sinônimos da fala → palavra do catálogo.
const _sinonimos = {
  'lanco': 'lancar', 'lancamento': 'lancar', 'lanca': 'lancar', 'registro': 'lancar', 'anoto': 'lancar',
  'gasto': 'despesa', 'gastos': 'despesa', 'conta': 'despesa', 'boleto': 'boleto',
  'marco': 'compromisso', 'agendo': 'compromisso', 'agendar': 'compromisso', 'marcar': 'compromisso',
  'evento': 'compromisso', 'compromissos': 'compromisso', 'consulta': 'compromisso',
  'guardo': 'depositar', 'guardar': 'depositar', 'deposito': 'depositar', 'deposita': 'depositar',
  'meta': 'objetivo', 'metas': 'objetivo', 'objetivos': 'objetivo',
  'recorrente': 'fixa', 'mensal': 'fixa', 'repetir': 'serie', 'repete': 'serie', 'semanal': 'serie',
  'banco': 'bancos', 'conta-bancaria': 'bancos', 'apago': 'excluir', 'apagar': 'excluir', 'deleto': 'excluir',
  'excluo': 'excluir', 'edito': 'alterar', 'editar': 'alterar', 'mudo': 'alterar', 'pago': 'baixa',
  'quitar': 'baixa', 'quito': 'baixa', 'salario': 'receita', 'ganho': 'receita', 'recebimento': 'receita',
  'restauro': 'restaurar', 'recupero': 'restaurar', 'lixeira': 'lixeira', 'escuro': 'escuro',
  'investimento': 'investimento', 'invisto': 'investimento', 'aplicacao': 'investimento',
  'assino': 'assinar', 'premium': 'assinar', 'plano': 'assinar', 'categoria': 'categorias',
  'extrato': 'importar', 'fatura': 'fatura', 'cartao': 'cartao', 'relatorio': 'relatorios',
  'grafico': 'relatorios', 'graficos': 'relatorios', 'alarme': 'lembrete', 'despertador': 'lembrete',
  'aviso': 'lembrete', 'notificacao': 'lembrete',
};

String _raiz(String w) {
  final s = _sinonimos[w] ?? w;
  return s.length > 5 ? s.substring(0, 5) : s;
}

Set<String> _raizes(String texto) => {
      for (final w in raioSemAcento(texto).split(RegExp(r'[^a-z0-9]+')))
        if (w.length >= 3 && !_paradas.contains(w)) _raiz(w),
    };

bool raioEhPerguntaDeAjuda(String frase) {
  final t = raioSemAcento(frase);
  return _reAjuda.hasMatch(t) && !_reClima.hasMatch(t);
}

/// Melhor tema para «como lanço uma despesa fixa?» (peso pela raridade).
RaioVideoTema? raioTemaDaPergunta(String frase, List<RaioVideoTema> temas) {
  if (!raioEhPerguntaDeAjuda(frase) || temas.isEmpty) return null;
  final q = _raizes(frase);
  if (q.isEmpty) return null;
  // Assunto → módulo (desempata «como lanço compromisso» para a Agenda).
  if (q.contains('compr') || q.contains('lembr')) q.add('agend');
  if (q.contains('despe') || q.contains('recei') || q.contains('fixa')) q.add('finan');
  if (q.contains('objet') || q.contains('depos')) q.add('objet');
  final docs = <RaioVideoTema, Set<String>>{
    for (final t in temas)
      t: {
        ..._raizes(t.titulo),
        ..._raizes(t.chave.replaceAll('_', ' ').replaceFirst(RegExp(r'^[a-z]+ '), '')),
        ..._raizes(t.moduloInfo.titulo),
      },
  };
  final df = <String, int>{};
  for (final s in docs.values) {
    for (final w in s) {
      df[w] = (df[w] ?? 0) + 1;
    }
  }
  final total = temas.length;
  RaioVideoTema? melhor;
  var melhorNota = 0.0;
  for (final e in docs.entries) {
    var nota = 0.0;
    for (final w in q) {
      if (e.value.contains(w)) nota += math.log((total + 1) / (df[w] ?? 1));
    }
    if (nota > melhorNota) {
      melhorNota = nota;
      melhor = e.key;
    }
  }
  return melhorNota >= 1.2 ? melhor : null;
}

// ── consultas que o app responde sozinho ───────────────────────────────────

bool raioPedeBancos(String frase) {
  final t = raioSemAcento(frase);
  return RegExp(
          r'\b(meus bancos|bancos|contas bancarias|saldos|saldo (?:de cada|por|das|dos|em cada) (?:conta|banco)s?|saldo (?:do|da|no|na) (?!mes)\w+|quanto tenho (?:no|na|em cada)|minhas contas e saldos)\b')
      .hasMatch(t);
}

/// «O Tarley conectou?», «a divisão está ativa?», «posso começar a vender?»
/// → cartão de status da divisão do Mercado Pago (só dono/sócio).
bool raioPedeDivisaoMp(String frase) {
  final t = raioSemAcento(frase);
  return RegExp(
    r'\b(tarley|socio)\b.*\b(conect|autoriz|ligou|vincul|mercado ?pago|divis)'
    r'|\bdivisao\b.*\b(ativa|ativada|ligada|automatica|funcionando|mercado ?pago|vendas?|50)'
    r'|\b(split|repasse automatico)\b'
    r'|\b(posso|ja posso|podemos|ja podemos|da pra|pode) (comecar a |ja )?vender\b'
    r'|\bpront[oa]s? (pra|para) vender\b',
  ).hasMatch(t);
}

// ── formatação ─────────────────────────────────────────────────────────────

String raioDataCurta(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

String raioRotuloDia(DateTime d) {
  final h = _hoje();
  final x = DateTime(d.year, d.month, d.day);
  final dif = x.difference(h).inDays;
  const sem = ['Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb', 'Dom'];
  final base = '${sem[x.weekday - 1]} ${x.day.toString().padLeft(2, '0')}/${x.month.toString().padLeft(2, '0')}';
  if (dif == 0) return 'Hoje ($base)';
  if (dif == 1) return 'Amanhã ($base)';
  if (dif == -1) return 'Ontem ($base)';
  return x.year == h.year ? base : '$base/${x.year}';
}

String raioHora(TimeOfDay t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

TimeOfDay raioMaisUmaHora(TimeOfDay t) {
  final m = (t.hour * 60 + t.minute + 60) % (24 * 60);
  return TimeOfDay(hour: m ~/ 60, minute: m % 60);
}

String raioBrl(double v) {
  final neg = v < 0;
  final s = v.abs().toStringAsFixed(2).split('.');
  final i = s[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');
  return '${neg ? '-' : ''}R\$ $i,${s[1]}';
}
