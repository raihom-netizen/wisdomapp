import 'dart:convert';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:controle_total_premium/l10n/idioma_service.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';
import 'raio_glossario.dart';
import 'raio_resiliencia.dart';

/// Raio ⚡ Assessor Digital do WISDOMAPP (29/11/2026) — mesmo padrão do
/// Controle Total / MOOVAUP: primeiro as ROTAS DE DADOS (tempo, resumo,
/// contas, gastos, agenda, objetivos) e o resto vai para a IA grátis
/// (rodízio Groq/Gemini/Gemma do doc `app_config_private/ia_telegram`).
///
/// Callables (região `us-central1`):
/// - `wisdomAssessorDados` {acao, texto} → {ok, card | mensagem}
/// - `wisdomAssessorIa` {pergunta, historico, nome, modulo} → {ok, texto}

/// Relógio do Raio SEMPRE no fuso de Brasília (America/Sao_Paulo, UTC−3 —
/// sem horário de verão desde 2019), seja qual for o fuso do aparelho/web.
/// Antes a saudação dizia «Boa noite» às 17h50 (29/11/2026).
DateTime raioAgoraBrasilia() {
  final u = DateTime.now().toUtc().subtract(const Duration(hours: 3));
  return DateTime(u.year, u.month, u.day, u.hour, u.minute, u.second);
}

/// «Bom dia» (até 11h59) · «Boa tarde» (12h–17h59) · «Boa noite».
String raioSaudacaoBrasilia() {
  final h = raioAgoraBrasilia().hour;
  return h < 12 ? 'Bom dia' : (h < 18 ? 'Boa tarde' : 'Boa noite');
}

String raioSemAcento(String s) {
  const de = 'áàâãäéèêëíìîïóòôõöúùûüçÁÀÂÃÄÉÈÊËÍÌÎÏÓÒÔÕÖÚÙÛÜÇ';
  const para = 'aaaaaeeeeiiiiooooouuuucAAAAAEEEEIIIIOOOOOUUUUC';
  final b = StringBuffer();
  for (final ch in s.characters) {
    final i = de.indexOf(ch);
    b.write(i >= 0 ? para[i] : ch);
  }
  return b.toString().toLowerCase().trim();
}

/// Pergunta de RECEBIDO (espelho do `RE_RECEBIDO` do servidor). Recebe a
/// frase já sem acento e em minúsculas.
final raioReRecebido = RegExp(
  r'\bquanto (?:eu |nos |a gente )?(?:ja )?(?:recebi|recebemos|recebeu|recebido|entrou|entraram|caiu|cairam|faturei|faturamos|vendi|vendemos)\b'
  r'|\bquanto (?:eu |nos )?(?:ganhei|ganhamos) (?:de|com|no|na|do|da|em|pelo|pela)\b'
  r'|\brecebimentos?\b'
  r'|\b(?:total|soma|valor) (?:de |dos |das |do |da )?(?:receitas?|recebimentos?|recebidos?|entradas?)\b'
  r'|\breceitas? recebidas?\b'
  r'|\brecebidos? (?:de|com|no|na|em|do|da)\b',
);

/// Rota de dados da frase (espelho do `detectarAcao` do servidor).
String? raioDetectarAcao(String frase) {
  final t = raioSemAcento(frase);
  if (t.isEmpty) return null;
  bool tem(String re) => RegExp(re).hasMatch(t);
  if (tem(r'^(como|onde|aonde)\b') && !tem(r'previsao|vai chover')) return null;
  if (tem(r'previsao|\bclima\b|\btempo\b.*(hoje|amanha|semana|vai|esta|fazer|em |de )|vai chover|\bchuva\b|temperatura|\bcalor\b|\bfrio\b') &&
      !tem(r'\btempo de\b|quanto tempo')) {
    return 'clima';
  }
  if (tem(r'(contas?|boletos?|despesas?).*(pagar|vencer|vencendo|vence|pendente)|o que (tenho|eu tenho) (a|pra|para) pagar')) {
    return 'contas';
  }
  if (tem(r'(receber|recebimentos?|receitas? pendentes?)') && tem(r'receber|pendente')) return 'receber';
  // Recebido no período: «quanto recebi de licença esse ano», «quanto entrou
  // no Mercado Pago esse mês» (servidor `cardRecebido`, regra do Financeiro).
  if (raioReRecebido.hasMatch(t)) return 'recebido';
  if (tem(r'quanto (eu )?(gastei|paguei)|total (de )?(gastos?|despesas?) (com|de|em)|gastos? (com|de|em) ')) return 'gasto';
  if (tem(r'objetivos?|\bmetas?\b|52 semanas|quanto (ja )?guardei')) return 'objetivos';
  if (tem(r'resumo|\bsaldo\b|como (estao|esta) (as |minhas |meu )?(financas|financeiro|contas|dinheiro)|balanco|quanto (eu )?(ganhei|recebi|sobrou)')) {
    return 'resumo';
  }
  if (tem(r'o que (eu )?tenho|agenda|compromissos?|programad') &&
      tem(r'hoje|amanha|semana|mes|agenda|compromissos?')) {
    return 'agenda';
  }
  return null;
}

Color raioCorHex(String hex, [Color padrao = const Color(0xFF2563EB)]) {
  final h = hex.replaceAll('#', '').trim();
  if (h.length != 6) return padrao;
  final v = int.tryParse(h, radix: 16);
  return v == null ? padrao : Color(0xFF000000 | v);
}

String _txt(Object? v) => (v ?? '').toString().trim();

@immutable
class RaioCardLinha {
  const RaioCardLinha({
    required this.texto,
    this.emoji = '',
    this.detalhe = '',
    this.valor = '',
    this.secao = '',
    this.destaque = false,
  });

  factory RaioCardLinha.fromMap(Map<String, dynamic> m) => RaioCardLinha(
        texto: _txt(m['texto']),
        emoji: _txt(m['emoji']),
        detalhe: _txt(m['detalhe']),
        valor: _txt(m['valor']),
        secao: _txt(m['secao']),
        destaque: m['destaque'] == true,
      );

  Map<String, dynamic> toMap() => {
        'texto': texto,
        'emoji': emoji,
        'detalhe': detalhe,
        'valor': valor,
        'secao': secao,
        'destaque': destaque,
      };

  final String texto;
  final String emoji;
  final String detalhe;
  final String valor;
  final String secao;
  final bool destaque;
}

/// Botão colorido no pé do cartão (Editar, Trocar cor, Duplicar, Excluir,
/// Ver vídeo…). [comando] é tratado pelo chat (`modulo`, `tema:<chave>`,
/// `editar:<id>`, `cor:<id>`, `duplicar:<id>`, `excluir:<id>`,
/// `semanas52:<goalId>`).
@immutable
class RaioBotao {
  const RaioBotao({required this.rotulo, required this.comando, this.emoji = '', this.cor = const Color(0xFF2563EB)});

  factory RaioBotao.fromMap(Map<String, dynamic> m) => RaioBotao(
        rotulo: _txt(m['rotulo']),
        comando: _txt(m['comando']),
        emoji: _txt(m['emoji']),
        cor: raioCorHex(_txt(m['cor'])),
      );

  Map<String, dynamic> toMap() => {
        'rotulo': rotulo,
        'comando': comando,
        'emoji': emoji,
        'cor': '#${(cor.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}',
      };

  final String rotulo;
  final String comando;
  final String emoji;
  final Color cor;
}

/// Cartão colorido do Raio (tempo, resumo, contas, gastos, agenda…) e também
/// as respostas de texto da IA (`tipo: 'texto'`).
@immutable
class RaioCard {
  const RaioCard({
    required this.tipo,
    required this.titulo,
    this.emoji = '⚡',
    this.cor = const Color(0xFF2563EB),
    this.subtitulo = '',
    this.mensagem = '',
    this.linhas = const [],
    this.dicas = const [],
    this.rodape = '',
    this.topoGrande = '',
    this.topoEmoji = '',
    this.topoTexto = '',
    this.topoDetalhe = '',
    this.acaoRotulo = '',
    this.acaoModulo = '',
    this.botoes = const [],
  });

  factory RaioCard.fromMap(Map<String, dynamic> m) {
    final topo = m['topo'] is Map ? Map<String, dynamic>.from(m['topo'] as Map) : const <String, dynamic>{};
    final acao = m['acao'] is Map ? Map<String, dynamic>.from(m['acao'] as Map) : const <String, dynamic>{};
    return RaioCard(
      tipo: _txt(m['tipo']),
      titulo: _txt(m['titulo']),
      emoji: _txt(m['emoji']).isEmpty ? '⚡' : _txt(m['emoji']),
      cor: raioCorHex(_txt(m['cor'])),
      subtitulo: _txt(m['subtitulo']),
      mensagem: _txt(m['mensagem']),
      linhas: [
        for (final l in (m['linhas'] as List?) ?? const [])
          if (l is Map) RaioCardLinha.fromMap(Map<String, dynamic>.from(l)),
      ],
      dicas: [
        for (final d in (m['dicas'] as List?) ?? const [])
          if (_txt(d).isNotEmpty) _txt(d),
      ],
      rodape: _txt(m['rodape']),
      topoGrande: _txt(topo['grande']),
      topoEmoji: _txt(topo['emoji']),
      topoTexto: _txt(topo['texto']),
      topoDetalhe: _txt(topo['detalhe']),
      acaoRotulo: _txt(acao['rotulo']),
      acaoModulo: _txt(acao['modulo']),
      botoes: [
        for (final b in (m['botoes'] as List?) ?? const [])
          if (b is Map) RaioBotao.fromMap(Map<String, dynamic>.from(b)),
      ],
    );
  }

  /// Resposta em texto (IA ou base local) no mesmo cartão colorido.
  factory RaioCard.texto(String texto, {String titulo = 'Raio responde', String emoji = '⚡', Color? cor}) {
    return RaioCard(
      tipo: 'texto',
      titulo: trv(titulo),
      emoji: emoji,
      cor: cor ?? raioCorDoAssunto(texto),
      mensagem: trv(texto),
    );
  }

  Map<String, dynamic> toMap() => {
        'tipo': tipo,
        'titulo': titulo,
        'emoji': emoji,
        'cor': '#${(cor.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}',
        'subtitulo': subtitulo,
        'mensagem': mensagem,
        'linhas': [for (final l in linhas) l.toMap()],
        'dicas': dicas,
        'rodape': rodape,
        'topo': {'grande': topoGrande, 'emoji': topoEmoji, 'texto': topoTexto, 'detalhe': topoDetalhe},
        'acao': {'rotulo': acaoRotulo, 'modulo': acaoModulo},
        if (botoes.isNotEmpty) 'botoes': [for (final b in botoes) b.toMap()],
      };

  /// Texto para copiar / WhatsApp.
  String get textoCompartilhar {
    final b = StringBuffer('$emoji *$titulo*\n');
    if (topoGrande.isNotEmpty || topoTexto.isNotEmpty) {
      b.writeln([topoEmoji, topoGrande, topoTexto].where((x) => x.isNotEmpty).join(' '));
      if (topoDetalhe.isNotEmpty) b.writeln(topoDetalhe);
    }
    if (subtitulo.isNotEmpty) b.writeln(subtitulo);
    if (mensagem.isNotEmpty) b.writeln(mensagem);
    var secao = '';
    for (final l in linhas) {
      if (l.secao.isNotEmpty && l.secao != secao) {
        secao = l.secao;
        b.writeln('\n*$secao*');
      }
      final partes = [
        [l.emoji, l.texto].where((x) => x.isNotEmpty).join(' '),
        if (l.detalhe.isNotEmpty) l.detalhe,
        if (l.valor.isNotEmpty) l.valor,
      ];
      b.writeln(partes.join(' · '));
    }
    for (final d in dicas) {
      b.writeln('\n$d');
    }
    b.write('\n⚡ Raio · Assessor Digital do WisdomApp — wisdomapp.com.br');
    return b.toString().trim();
  }

  final String tipo;
  final String titulo;
  final String emoji;
  final Color cor;
  final String subtitulo;
  final String mensagem;
  final List<RaioCardLinha> linhas;
  final List<String> dicas;
  final String rodape;
  final String topoGrande;
  final String topoEmoji;
  final String topoTexto;
  final String topoDetalhe;
  final String acaoRotulo;
  final String acaoModulo;
  final List<RaioBotao> botoes;
}

/// Cor da faixa pelo assunto (padrão de todos os projetos): verde dinheiro/ok,
/// vermelho erro/despesa, âmbar aviso, azul agenda, roxo consultas, azul-claro clima.
Color raioCorDoAssunto(String texto) {
  final t = raioSemAcento(texto);
  if (RegExp(r'chuva|clima|tempo|temperatura|sol\b').hasMatch(t)) return const Color(0xFF0284C7);
  if (RegExp(r'erro|nao consegui|falhou|atencao|cuidado|divida|juros').hasMatch(t)) return const Color(0xFFDC2626);
  if (RegExp(r'agenda|compromisso|lembrete|horario').hasMatch(t)) return const Color(0xFF2563EB);
  if (RegExp(r'guardar|investi|economi|reserva|receita|lucro|sobr').hasMatch(t)) return const Color(0xFF16A34A);
  if (RegExp(r'dica|aviso|lembre').hasMatch(t)) return const Color(0xFFD97706);
  return const Color(0xFF7C3AED);
}

/// Uma troca da conversa (guardada no aparelho).
@immutable
class RaioMensagem {
  const RaioMensagem({required this.deMim, this.texto = '', this.card, required this.em});

  factory RaioMensagem.fromMap(Map<String, dynamic> m) => RaioMensagem(
        deMim: m['deMim'] == true,
        texto: _txt(m['texto']),
        card: m['card'] is Map ? RaioCard.fromMap(Map<String, dynamic>.from(m['card'] as Map)) : null,
        em: DateTime.tryParse(_txt(m['em'])) ?? DateTime.now(),
      );

  Map<String, dynamic> toMap() => {
        'deMim': deMim,
        'texto': texto,
        if (card != null) 'card': card!.toMap(),
        'em': em.toIso8601String(),
      };

  final bool deMim;
  final String texto;
  final RaioCard? card;
  final DateTime em;
}

class RaioService {
  RaioService._();
  static final RaioService instance = RaioService._();

  HttpsCallable _fn(String nome, int seg) => FirebaseFunctions.instanceFor(region: 'us-central1')
      .httpsCallable(nome, options: HttpsCallableOptions(timeout: Duration(seconds: seg)));

  /// 🌐 Frase em inglês/espanhol → português, para o entendimento local do
  /// Raio (intenções, lançamentos). Em pt (ou sem rede) devolve a própria frase.
  Future<String> paraPortugues(String texto) async {
    final cod = IdiomaService.instance.codigo;
    if (cod != 'en' && cod != 'es') return texto;
    try {
      final res = await _fn('wisdomAssessorDados', 20).call({
        'acao': 'traduzir',
        'idioma': cod,
        'texto': texto.length > 300 ? texto.substring(0, 300) : texto,
      });
      final raw = res.data;
      if (raw is Map && raw['ok'] == true) {
        final t = _txt(raw['texto']).trim();
        if (t.isNotEmpty) return t;
      }
    } catch (_) {}
    // Sem rede/IA: o glossário local troca as palavras-chave en/es por pt.
    return raioGlossarioParaPt(texto);
  }

  /// Card de dados. `null` = sem rede/indisponível (cai na IA).
  /// [jaEmPt]: a frase já foi passada para português ([paraPortugues]).
  Future<RaioCard?> dados(String acao, String texto, {bool jaEmPt = false}) async {
    try {
      // Raio inteligente (18/12/2026): chamada que se corrige sozinha (tenta
      // de novo o passageiro) — `raio_resiliencia.dart`.
      final d = await raioChamar(
        'wisdomAssessorDados',
        {
          'acao': acao,
          // 🌐 O servidor devolve o cartão no idioma do app.
          'idioma': IdiomaService.instance.codigo,
          if (jaEmPt) 'textoEmPt': true,
          'texto': texto.length > 300 ? texto.substring(0, 300) : texto,
        },
        timeout: const Duration(seconds: 30),
        origem: 'dados_$acao',
      );
      if (d['ok'] == true && d['card'] is Map) {
        return RaioCard.fromMap(Map<String, dynamic>.from(d['card'] as Map));
      }
      final msg = _txt(d['mensagem']);
      return msg.isEmpty ? null : RaioCard.texto(msg);
    } catch (_) {
      return null;
    }
  }

  /// Resposta da IA. `null` = nenhuma IA respondeu.
  Future<String?> perguntar(String pergunta, List<RaioMensagem> historico, {String nome = '', String modulo = ''}) async {
    final trocas = <Map<String, String>>[];
    for (final m in historico.reversed.take(8).toList().reversed) {
      final c = m.deMim ? m.texto : (m.card?.mensagem.isNotEmpty == true ? m.card!.mensagem : m.card?.titulo ?? m.texto);
      if (c.trim().isEmpty) continue;
      trocas.add({'role': m.deMim ? 'user' : 'assistant', 'content': c.length > 1200 ? c.substring(0, 1200) : c});
    }
    try {
      // Raio inteligente: chamada resiliente; o servidor usa a memória e a
      // rotina do usuário e dá mais uma volta no rodízio das IAs.
      final d = await raioChamar(
        'wisdomAssessorIa',
        {
          'pergunta': pergunta,
          'idioma': IdiomaService.instance.codigo,
          'historico': trocas,
          if (nome.isNotEmpty) 'nome': nome,
          if (modulo.isNotEmpty) 'modulo': modulo,
        },
        timeout: const Duration(seconds: 60),
        tentativas: 2,
        origem: 'ia',
      );
      if (d['ok'] == true) {
        final t = _txt(d['texto']);
        return t.isEmpty ? null : t;
      }
      if (d['motivo'] == 'limite') {
        return 'Você fez muitas perguntas seguidas. Espere um pouquinho e pergunte de novo. 🙏';
      }
      return null;
    } on RaioFalha catch (f) {
      // Sem rede/IA fora: só a mensagem simples, nunca o erro técnico.
      return f.codigo == 'desconhecido' ? null : f.mensagem;
    } catch (_) {
      return null;
    }
  }

  // ── conversa guardada no aparelho ──
  static const _chave = 'raio_conversa_v1';

  Future<List<RaioMensagem>> carregar() async {
    try {
      final p = await SharedPreferences.getInstance();
      final s = p.getString(_chave);
      if (s == null || s.isEmpty) return [];
      final l = jsonDecode(s);
      if (l is! List) return [];
      return [for (final m in l) if (m is Map) RaioMensagem.fromMap(Map<String, dynamic>.from(m))];
    } catch (_) {
      return [];
    }
  }

  Future<void> salvar(List<RaioMensagem> msgs) async {
    try {
      final p = await SharedPreferences.getInstance();
      final ult = msgs.length > 60 ? msgs.sublist(msgs.length - 60) : msgs;
      await p.setString(_chave, jsonEncode([for (final m in ult) m.toMap()]));
    } catch (_) {}
  }
}

/// ⚡ Fecho (padrão Controle Total `functions/raio_fecho.js`): a resposta
/// confirma uma ação CONCLUÍDA (cartão «feito»: lançado, excluído, alterado,
/// anexado…) e ainda não pergunta nada → o chat acrescenta «❓ Deseja realizar
/// mais alguma coisa?» e o botão «✨ Sim, mais uma coisa». Prévia que espera
/// Confirmar/Salvar não é «feito», então não ganha o fecho.
bool raioEhAcaoConcluida(RaioCard? card) {
  if (card == null || card.tipo != 'feito') return false;
  final fim = [card.mensagem, ...card.dicas, card.rodape].where((t) => t.trim().isNotEmpty);
  if (fim.isNotEmpty && fim.last.trim().endsWith('?')) return false;
  return true;
}
