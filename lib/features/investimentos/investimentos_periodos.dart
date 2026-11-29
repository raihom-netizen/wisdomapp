// Carteira de Investimentos — AGRUPAMENTO por período (dia · semana · mês ·
// ano) e por banco. Puro (sem Firestore/Flutter de tela) e testável.
//
// Nenhuma fórmula nova: cada número sai das funções de `investimentos_calculo.dart`
// — rendimento de uma faixa = `rendimentoEntre(início, fim)`; patrimônio no fim
// da faixa = `posicao(fim).bruto`; comparação = os mesmos movimentos em
// `comoSeFosse(…, 'cdi', 100)` e `comoSeFosse(…, 'poupanca', 0)` (como o
// gráfico mês a mês que já existia). Aqui só se escolhem as datas e se SOMA.
//
// Faixas contíguas [início, fim): a posição na data X soma os juros dos dias
// úteis antes de X, então o rendimento da faixa são os juros dos dias dentro
// dela. A última faixa termina HOJE — o rendimento de «hoje» só entra amanhã.
// Por isso a última faixa do mês é exatamente o `rendMes` do resumo e a
// última do dia é o `rendDia` («último dia útil»).

import '../../constants/finance_bank_presets.dart';
import 'investimentos_calculo.dart';

enum PeriodoCarteira { dia, semana, mes, ano }

extension PeriodoCarteiraTexto on PeriodoCarteira {
  String get rotulo => const ['Dia', 'Semana', 'Mês', 'Ano'][index];

  /// «Rendeu no …» do KPI do período.
  String get rendeuNo => const [
        'Rendeu no último dia útil',
        'Rendeu na semana',
        'Rendeu no mês',
        'Rendeu no ano',
      ][index];

  /// Subtítulo dos gráficos.
  String get descricao => const [
        'dia a dia (dias úteis)',
        'semana a semana',
        'mês a mês',
        'ano a ano',
      ][index];
}

/// Uma faixa do gráfico: [inicio, fim). `chave` = `aaaa-mm-dd` (dia/semana),
/// `aaaa-mm` (mês, o corrente sai em destaque no FinanceBarrasDuplas) ou `aaaa`.
class FaixaPeriodo {
  const FaixaPeriodo(this.chave, this.rotulo, this.inicio, this.fim);
  final String chave, rotulo, inicio, fim;

  @override
  String toString() => '$chave[$inicio,$fim)';
}

String _ddmm(String iso) => '${iso.substring(8, 10)}/${iso.substring(5, 7)}';

/// Faixas do período terminando em `hoje`. `desde` = primeira movimentação da
/// carteira (só limita os anos; os outros períodos têm tamanho fixo).
List<FaixaPeriodo> faixasDoPeriodo(PeriodoCarteira p, String hoje, IndicesBcb? idx, {String desde = ''}) {
  final inicios = <String>[];
  switch (p) {
    case PeriodoCarteira.dia:
      // 22 dias úteis (~1 mês). Fins de semana/feriados ficam dentro da faixa
      // do dia útil anterior (a poupança pode creditar num sábado).
      var d = hoje;
      for (var i = 0; i < 22; i++) {
        d = diaUtilAnterior(d, idx);
        inicios.add(d);
      }
      break;
    case PeriodoCarteira.semana:
      final h = parseIso(hoje)!;
      final segunda = addDias(hoje, -(h.weekday - DateTime.monday));
      for (var i = 0; i < 13; i++) {
        inicios.add(addDias(segunda, -7 * i));
      }
      break;
    case PeriodoCarteira.mes:
      final m = primeiroDoMes(hoje);
      for (var i = 0; i < 13; i++) {
        inicios.add(addMeses(m, -i));
      }
      break;
    case PeriodoCarteira.ano:
      final anoHoje = parseIso(hoje)!.year;
      final d = parseIso(desde);
      var primeiro = d == null ? anoHoje : d.year;
      if (primeiro > anoHoje) primeiro = anoHoje;
      if (anoHoje - primeiro > 5) primeiro = anoHoje - 5;
      if (anoHoje - primeiro < 1) primeiro = anoHoje - 1;
      for (var a = anoHoje; a >= primeiro; a--) {
        inicios.add('${a.toString().padLeft(4, '0')}-01-01');
      }
      break;
  }
  inicios.sort();
  final out = <FaixaPeriodo>[];
  for (var k = 0; k < inicios.length; k++) {
    final ini = inicios[k];
    var fim = k + 1 < inicios.length ? inicios[k + 1] : hoje;
    if (fim.compareTo(hoje) > 0) fim = hoje;
    if (fim.compareTo(ini) < 0) fim = ini;
    switch (p) {
      case PeriodoCarteira.dia:
      case PeriodoCarteira.semana:
        out.add(FaixaPeriodo(ini, _ddmm(ini), ini, fim));
        break;
      case PeriodoCarteira.mes:
        final ch = mesDe(ini);
        out.add(FaixaPeriodo(ch, '${ch.substring(5, 7)}/${ch.substring(2, 4)}', ini, fim));
        break;
      case PeriodoCarteira.ano:
        final ch = ini.substring(0, 4);
        out.add(FaixaPeriodo(ch, ch, ini, fim));
        break;
    }
  }
  // Semana/mês/ano que começa HOJE ainda não rendeu nada (os juros de hoje só
  // entram amanhã): sai a faixa vazia e a última passa a ser a anterior,
  // inteira. Semana e mês vêm com uma faixa a mais para ficar sempre em 12.
  if (out.length > 1 && out.last.inicio == out.last.fim) {
    out.removeLast();
  } else if (p == PeriodoCarteira.semana || p == PeriodoCarteira.mes) {
    out.removeAt(0);
  }
  return out;
}

/// «Rendeu na semana de 28/09», «Rendeu em 10/26», «Rendeu em 2026»,
/// «Rendeu no dia 02/10» — o rótulo da última faixa (a do KPI).
String rendeuNaFaixa(PeriodoCarteira p, FaixaPeriodo f) => switch (p) {
      PeriodoCarteira.dia => 'Rendeu no dia ${f.rotulo}',
      PeriodoCarteira.semana => 'Rendeu na semana de ${f.rotulo}',
      PeriodoCarteira.mes => 'Rendeu em ${f.rotulo}',
      PeriodoCarteira.ano => 'Rendeu em ${f.rotulo}',
    };

/// Primeira movimentação válida da lista (para limitar os anos).
String primeiraMovimentacao(Iterable<Investimento> lista) {
  var menor = '';
  for (final i in lista) {
    for (final m in movimentosOrdenados(i).take(1)) {
      if (menor.isEmpty || m.data.compareTo(menor) < 0) menor = m.data;
    }
  }
  return menor;
}

/// Série de UMA aplicação nas faixas. Aplicação com valor informado à mão
/// (ações/FII/fundo…) não tem rendimento calculado: fica tudo zero e
/// `calculada = false` (como no gráfico mês a mês, ela fica de fora).
class SerieInvestimento {
  SerieInvestimento(this.id, int n, {this.calculada = true})
      : rend = List<double>.filled(n, 0),
        rendCdi = List<double>.filled(n, 0),
        bruto = List<double>.filled(n, 0),
        investido = List<double>.filled(n, 0),
        cdi = List<double>.filled(n, 0),
        poupanca = List<double>.filled(n, 0);

  final String id;
  final bool calculada;

  /// Rendimento bruto de cada faixa (`rendimentoEntre`).
  final List<double> rend;

  /// Mesmos movimentos no CDI 100% — rendimento da faixa.
  final List<double> rendCdi;

  /// Patrimônio bruto no fim da faixa (carteira, CDI 100%, poupança) e o
  /// principal ainda aplicado (`posicao(fim).investido`).
  final List<double> bruto, investido, cdi, poupanca;

  /// Patrimônio no início da 1ª faixa (ponto de partida da linha).
  double brutoInicio = 0, cdiInicio = 0, poupancaInicio = 0;
}

/// `rendimentoEntre(inv, idx, a, b)` reaproveitando as posições já
/// calculadas nas bordas da faixa (`pa` = posicao(a), `pb` = posicao(b)).
///
/// É a MESMA conta, na mesma ordem, de `rendimentoEntre` em
/// investimentos_calculo.dart — só não recalcula `posicao` duas vezes por
/// faixa (é o que anda dia a dia e pesa). O teste
/// `investimentos_periodos_test.dart` confere faixa a faixa contra
/// `rendimentoEntre`: se a fórmula de lá mudar, o teste acusa.
double _rendimentoEntrePosicoes(Investimento inv, PosicaoInvestimento pa, PosicaoInvestimento pb, String a, String b) {
  final f = fluxoEntre(inv, a, b);
  final retidos = pb.resgates
      .where((r) => r.data.compareTo(a) > 0 && r.data.compareTo(b) <= 0)
      .fold(0.0, (s, r) => s + r.iof + r.ir);
  return pb.bruto - pa.bruto - f.aportes + f.resgates + retidos;
}

/// Calcula a série de uma aplicação. Pesado (anda dia a dia): chamar fora do
/// build e memorizar. `comparar = false` pula CDI/poupança.
SerieInvestimento serieDoInvestimento(Investimento inv, IndicesBcb? idx, List<FaixaPeriodo> faixas,
    {bool comparar = true}) {
  if (inv.manual) return SerieInvestimento(inv.id, faixas.length, calculada: false);
  final s = SerieInvestimento(inv.id, faixas.length);
  if (faixas.isEmpty) return s;
  final emCdi = comoSeFosse(inv, 'cdi', 100);
  final naPoup = comoSeFosse(inv, 'poupanca', 0);
  final ini = faixas.first.inicio;
  var pReal = posicao(inv, idx, ini);
  var pCdi = comparar ? posicao(emCdi, idx, ini) : null;
  s.brutoInicio = pReal.bruto;
  if (comparar) {
    s.cdiInicio = pCdi!.bruto;
    s.poupancaInicio = posicao(naPoup, idx, ini).bruto;
  }
  for (var k = 0; k < faixas.length; k++) {
    final f = faixas[k];
    // Faixas contíguas: a posição do fim de uma é a do início da próxima.
    final pa = f.inicio == pReal.data ? pReal : posicao(inv, idx, f.inicio);
    final pb = posicao(inv, idx, f.fim);
    s.rend[k] = _rendimentoEntrePosicoes(inv, pa, pb, f.inicio, f.fim);
    s.bruto[k] = pb.bruto;
    s.investido[k] = pb.investido;
    pReal = pb;
    if (comparar) {
      final ca = f.inicio == pCdi!.data ? pCdi : posicao(emCdi, idx, f.inicio);
      final cb = posicao(emCdi, idx, f.fim);
      s.rendCdi[k] = _rendimentoEntrePosicoes(emCdi, ca, cb, f.inicio, f.fim);
      s.cdi[k] = cb.bruto;
      s.poupanca[k] = posicao(naPoup, idx, f.fim).bruto;
      pCdi = cb;
    }
  }
  return s;
}

/// Soma de várias séries (a carteira inteira ou um banco).
class SerieCarteira {
  SerieCarteira(this.faixas)
      : rend = List<double>.filled(faixas.length, 0),
        rendCdi = List<double>.filled(faixas.length, 0),
        bruto = List<double>.filled(faixas.length, 0),
        investido = List<double>.filled(faixas.length, 0),
        cdi = List<double>.filled(faixas.length, 0),
        poupanca = List<double>.filled(faixas.length, 0);

  final List<FaixaPeriodo> faixas;
  final List<double> rend, rendCdi, bruto, investido, cdi, poupanca;
  double brutoInicio = 0, cdiInicio = 0, poupancaInicio = 0;
  int calculadas = 0;

  /// Rendimento da faixa corrente (a última: dia útil / semana / mês / ano).
  double get rendAtual => rend.isEmpty ? 0 : rend.last;

  /// Soma do rendimento de todas as faixas mostradas.
  double get rendTotal => rend.fold(0.0, (a, b) => a + b);

  bool get temDados => calculadas > 0;
}

SerieCarteira somarSeries(List<FaixaPeriodo> faixas, Iterable<SerieInvestimento> series) {
  final out = SerieCarteira(faixas);
  for (final s in series) {
    if (!s.calculada) continue;
    out.calculadas++;
    out.brutoInicio += s.brutoInicio;
    out.cdiInicio += s.cdiInicio;
    out.poupancaInicio += s.poupancaInicio;
    for (var k = 0; k < faixas.length && k < s.rend.length; k++) {
      out.rend[k] += s.rend[k];
      out.rendCdi[k] += s.rendCdi[k];
      out.bruto[k] += s.bruto[k];
      out.investido[k] += s.investido[k];
      out.cdi[k] += s.cdi[k];
      out.poupanca[k] += s.poupanca[k];
    }
  }
  return out;
}

// ── Bancos ─────────────────────────────────────────────────────────────────

String _semAcento(String s) {
  const de = 'áàâãäéèêëíìîïóòôõöúùûüçñ';
  const para = 'aaaaaeeeeiiiiooooouuuucn';
  final b = StringBuffer();
  for (final r in s.toLowerCase().runes) {
    final c = String.fromCharCode(r);
    final i = de.indexOf(c);
    b.write(i >= 0 ? para[i] : c);
  }
  return b.toString();
}

String normalizarBanco(String s) =>
    _semAcento(s).replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim().replaceAll(RegExp(r'\s+'), ' ');

const _kPalavrasVazias = {'banco', 'bank', 'cartao', 'investimentos', 'conta', 'do', 'da', 'de', 's', 'a'};

/// Preset do Financeiro pelo nome digitado («nubank», «Itau», «Caixa», «XP»…).
FinanceBankPreset? presetDoBancoPorNome(String nome) {
  final n = normalizarBanco(nome);
  if (n.isEmpty) return null;
  final palavras = n.split(' ').where((p) => !_kPalavrasVazias.contains(p)).toSet();
  if (palavras.isEmpty) return null;
  FinanceBankPreset? achou;
  var melhor = 0;
  for (final p in kFinanceBankPresets) {
    if (p.id.startsWith('outro_') || p.id == 'cofre_pessoal') continue;
    if (p.name.startsWith('Cartão ')) continue;
    final pn = normalizarBanco(p.name);
    final pPal = pn.split(' ').where((x) => !_kPalavrasVazias.contains(x)).toSet();
    var nota = 0;
    if (pn == n || p.id == n.replaceAll(' ', '')) {
      nota = 100;
    } else {
      final comuns = palavras.intersection(pPal).length;
      if (comuns > 0) nota = comuns * 10 - (pPal.length - comuns);
    }
    if (nota > melhor) {
      melhor = nota;
      achou = p;
    }
  }
  return achou;
}

/// Banco de uma aplicação: chave de agrupamento, nome para mostrar e o preset
/// (logo/cores). Ordem: o banco digitado → o banco da conta de origem → o nome
/// da conta → «Sem banco».
class BancoDaAplicacao {
  const BancoDaAplicacao(this.chave, this.nome, this.preset);
  final String chave, nome;
  final FinanceBankPreset? preset;
}

const String kChaveSemBanco = '__sem_banco__';

BancoDaAplicacao bancoDaAplicacao(Investimento inv, {FinanceBankPreset? Function(String contaId)? presetDaConta}) {
  final digitado = inv.banco.trim();
  if (digitado.isNotEmpty) {
    final p = presetDoBancoPorNome(digitado);
    if (p != null) return BancoDaAplicacao(p.id, p.name, p);
    return BancoDaAplicacao('n:${normalizarBanco(digitado)}', digitado, null);
  }
  final pc = inv.contaId.isEmpty ? null : presetDaConta?.call(inv.contaId);
  if (pc != null && !pc.id.startsWith('outro_')) return BancoDaAplicacao(pc.id, pc.name, pc);
  final conta = inv.contaNome.trim();
  if (conta.isNotEmpty) {
    final p = presetDoBancoPorNome(conta);
    if (p != null) return BancoDaAplicacao(p.id, p.name, p);
    return BancoDaAplicacao('n:${normalizarBanco(conta)}', conta, null);
  }
  return const BancoDaAplicacao(kChaveSemBanco, 'Sem banco', null);
}

class GrupoBanco {
  GrupoBanco(this.banco);
  final BancoDaAplicacao banco;
  final List<Investimento> itens = [];
  String get chave => banco.chave;
}

/// Agrupa por banco. A ordem é a do maior patrimônio (`brutoDe`) para o menor;
/// «Sem banco» sempre por último.
List<GrupoBanco> agruparPorBanco(Iterable<Investimento> lista,
    {FinanceBankPreset? Function(String contaId)? presetDaConta, double Function(Investimento)? brutoDe}) {
  final grupos = <String, GrupoBanco>{};
  for (final i in lista) {
    final b = bancoDaAplicacao(i, presetDaConta: presetDaConta);
    grupos.putIfAbsent(b.chave, () => GrupoBanco(b)).itens.add(i);
  }
  final out = grupos.values.toList();
  double total(GrupoBanco g) => brutoDe == null ? 0 : g.itens.fold(0.0, (a, i) => a + brutoDe(i));
  final totais = {for (final g in out) g.chave: total(g)};
  out.sort((a, b) {
    if (a.chave == kChaveSemBanco) return 1;
    if (b.chave == kChaveSemBanco) return -1;
    final c = totais[b.chave]!.compareTo(totais[a.chave]!);
    return c != 0 ? c : a.banco.nome.compareTo(b.banco.nome);
  });
  return out;
}
