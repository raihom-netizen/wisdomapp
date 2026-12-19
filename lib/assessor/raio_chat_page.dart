import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

import '../constants/admin_master_config.dart';
import '../models/user_profile.dart';
import '../screens/compromisso_form_page.dart';
import '../services/compromisso_reminder_service.dart';
import '../utils/finance_shell_navigation.dart';
import '../utils/premium_upgrade.dart';
import '../widgets/fifty_two_weeks_schedule_sheet.dart';
import 'raio_acoes.dart';
import 'raio_avisos.dart';
import 'raio_cartao.dart';
import 'raio_conta.dart';
import 'raio_aprendizado.dart';
import 'raio_intencao.dart';
import 'raio_inteligente_service.dart';
import 'raio_memoria_page.dart';
import 'raio_menu_ordem.dart';
import 'raio_modelo.dart';
import 'raio_previa.dart';
import 'raio_resiliencia.dart';
import 'raio_sugestoes_cartao.dart';
import 'raio_videos_catalogo.dart';
import 'raio_videos_ui.dart';
import 'package:controle_total_premium/l10n/erro_amigavel.dart';
import '../services/ios_payments_gate.dart';
import 'raio_licenca_cartao.dart';

/// Abre a conversa com o Raio ⚡ em tela cheia.
Future<void> abrirRaio(
  BuildContext context, {
  String nome = '',
  UserProfile? profile,
  void Function(String modulo)? onAbrirModulo,
  String? mensagemId,
}) {
  return Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => RaioChatPage(nome: nome, profile: profile, onAbrirModulo: onAbrirModulo, mensagemId: mensagemId),
  ));
}

/// Conversa do Raio ⚡ Assessor Digital (padrão de todos os projetos):
/// Raio SOLTO no topo (sem bolinha), boas-vindas «👋 Bom dia, Fulano! Eu sou o
/// Raio ⚡, seu Assessor Digital.», respostas em CARTÃO colorido com Copiar ·
/// WhatsApp · Compartilhar e, no fim de TODA resposta, ✔️ Finalizar conversa ·
/// 🧹 Limpar conversa · ✨ Nova conversa (voltam ao topo, nas boas-vindas).
///
/// Desde 29/11/2026 o Raio também FAZ (igual ao Controle Total): agenda,
/// lançamentos, fixas, duplicar, cor, Lixeira, metas e 52 semanas — sempre com
/// PRÉVIA (Confirmar · Editar · Cancelar) antes de gravar.
class RaioChatPage extends StatefulWidget {
  const RaioChatPage({super.key, this.nome = '', this.profile, this.onAbrirModulo, this.mensagemId});

  final String nome;

  /// Mensagem da caixa de entrada a mostrar (push / link `/raio?msg=`): o chat
  /// abre rolado nela, destacada.
  final String? mensagemId;

  /// Perfil logado: licença (gravar) e formulário do compromisso / 52 semanas.
  final UserProfile? profile;
  final void Function(String modulo)? onAbrirModulo;

  @override
  State<RaioChatPage> createState() => _RaioChatPageState();
}

class _RaioChatPageState extends State<RaioChatPage> {
  static const _azul = Color(0xFF0C2D6B);
  static const _azulEscuro = Color(0xFF08214F);
  static const _ouro = Color(0xFFF5B301);

  final _ctrl = TextEditingController();
  final _foco = FocusNode();
  final _scroll = ScrollController();
  final _msgs = <RaioMensagem>[];
  bool _pensando = false;

  /// Prévias de ação ainda não confirmadas (não vão para o histórico salvo).
  final _previas = Map<RaioMensagem, RaioIntencao>.identity();
  final _estados = Map<RaioMensagem, RaioPreviaEstado>.identity();
  final _svc = RaioAcoesService.instance;

  /// Destaque da divisão do Mercado Pago no topo (dono/Isabelle): sócio
  /// conectou nas últimas 48 h, divisão pausada ou vendas sem divisão.
  RaioCard? _destaqueMp;

  /// Caixa de entrada do Raio («o Raio avisa»): mensagens do servidor no TOPO
  /// da conversa; as que chegaram sem ler ficam DESTACADAS nesta visita e
  /// são marcadas como lidas.
  List<RaioAviso> _avisos = const [];
  final _destacadas = <String>{};
  final _chavesAvisos = <String, GlobalKey>{};
  StreamSubscription<List<RaioAviso>>? _subAvisos;
  bool _verAnteriores = false;
  bool _rolouParaAlvo = false;

  /// 🎯 Dono (08/12/2026, padrão Controle Total): entrou num assunto/módulo →
  /// o card de dicas e os botões das respostas antigas recolhem; fica aberto só
  /// o assunto atual. Finalizar/Limpar/Nova conversa/Menu principal saem do modo.
  bool _emModulo = false;

  /// Onde o módulo começou (índice em [_msgs]): em módulo, a tela mostra só
  /// dali para baixo; o resto fica em «Ver conversa anterior».
  int _inicioModulo = 0;

  /// Raio inteligente (18/12/2026): «⚡ Sugestões para você» pela rotina, pelo
  /// calendário (início/fim do mês, domingo) e pelos dados (salário, contas,
  /// 52 semanas, metas, cursos). Fica logo abaixo das boas-vindas.
  RaioSugestoesCard? _sugestoesIntel;

  static const _palavrasMenu = {'menu', 'menu principal', '/start', 'inicio', 'início'};

  /// Primeira mensagem à vista: em módulo, só o assunto atual.
  int get _ini => _emModulo ? _inicioModulo.clamp(0, _msgs.length) : 0;

  void _entrarNoModulo(int inicio) {
    if (_emModulo) return;
    _emModulo = true;
    _inicioModulo = inicio;
  }

  /// 🏠 Menu principal = boas-vindas com as sugestões, no topo da conversa.
  void _irMenuPrincipal() {
    if (mounted) setState(() => _emModulo = false);
    _voltarAoTopo();
  }

  RaioMensagem? _ultimaDoRaio() {
    for (var i = _msgs.length - 1; i >= 0; i--) {
      if (!_msgs[i].deMim) return _msgs[i];
    }
    return null;
  }

  String get _primeiroNome {
    final n = widget.nome.trim();
    if (n.isEmpty || n.contains('@')) return '';
    return n.split(RegExp(r'\s+')).first;
  }

  /// Saudação pelo relógio de Brasília (nunca pelo fuso do aparelho/web).
  String get _saudacao {
    final s = tr(raioSaudacaoBrasilia());
    return _primeiroNome.isEmpty ? s : '$s, $_primeiroNome';
  }

  /// Sugestões do menu de boas-vindas — cada uma com a SUA cor (dono,
  /// 08/12/2026, padrão CT). Exibidas em A→Z ou na ordem que o usuário arrumou.
  static const _sugestoes = <RaioItemMenu>[
    RaioItemMenu('🌤️', 'Previsão do tempo em Goiânia', Color(0xFF0EA5E9)),
    RaioItemMenu('📊', 'Meu resumo do mês', Color(0xFF7C3AED)),
    RaioItemMenu('🧾', 'Contas a pagar', Color(0xFFDC2626)),
    RaioItemMenu('💸', 'Quanto gastei essa semana com combustível?', Color(0xFFEA580C)),
    RaioItemMenu('💰', 'Quanto recebi de licença esse ano?', Color(0xFF059669)),
    RaioItemMenu('📌', 'Marca dentista sexta 15h', Color(0xFF0052CC)),
    RaioItemMenu('⛽', 'Gastei 80 de combustível hoje', Color(0xFFB45309)),
    RaioItemMenu('🏦', 'Meus bancos e saldos', Color(0xFF0F766E)),
    RaioItemMenu('🐷', 'Depositar 100 na meta viagem', Color(0xFFDB2777)),
    RaioItemMenu('🎯', 'Como estão meus objetivos?', Color(0xFF16A34A)),
    RaioItemMenu('📅', 'O que tenho na agenda essa semana?', Color(0xFF2563EB)),
    RaioItemMenu('🙏', 'Me dê uma dica financeira com versículo', Color(0xFFD97706)),
    RaioItemMenu('❓', 'Como lanço uma despesa fixa?', Color(0xFF475569)),
  ];

  /// Ordem própria do menu (SharedPreferences); vazia = A→Z.
  List<String> _ordemMenu = const [];

  List<RaioItemMenu> get _sugestoesOrdenadas => RaioMenuOrdem.ordenar(_sugestoes, _ordemMenu);

  /// ✋ Organizar a ordem dos botões do menu (tela cheia, arrastar, A→Z).
  Future<void> _organizarMenu() async {
    final nova = await Navigator.of(context).push<List<String>>(
      MaterialPageRoute(builder: (_) => RaioOrganizarMenuPage(itens: _sugestoesOrdenadas)),
    );
    if (nova == null || !mounted) return;
    setState(() => _ordemMenu = nova);
    await RaioMenuOrdem.gravar(nova);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(tr('✋ Ordem gravada!')), duration: Duration(seconds: 2)));
  }

  @override
  void initState() {
    super.initState();
    // Catálogo «como fazer» já em memória: resposta na hora, sem IA.
    unawaited(RaioVideosService.instance.carregar());
    unawaited(_carregarDestaqueMp());
    _ouvirAvisos();
    RaioMenuOrdem.ler().then((o) {
      if (mounted && o.isNotEmpty) setState(() => _ordemMenu = o);
    });
    // Raio inteligente: sugestões no momento certo + a fila offline da rotina
    // (o que ficou sem rede sai agora).
    unawaited(_carregarSugestoesIntel());
    unawaited(RaioInteligenteService.instance.descarregarFila());
    RaioService.instance.carregar().then((l) {
      if (!mounted || l.isEmpty) return;
      setState(() => _msgs.addAll(l));
      _rolarParaFim();
    });
  }

  Future<void> _carregarSugestoesIntel() async {
    final card = await RaioInteligenteService.instance.sugestoes();
    if (!mounted) return;
    setState(() => _sugestoesIntel = (card == null || card.itens.isEmpty) ? null : card);
  }

  /// Toque numa sugestão: módulo do app (ex.: Cursos) ou a frase do servidor
  /// (já em português — vai direto ao entendimento local, sem tradução).
  void _usarSugestao(RaioSugestao s) {
    if (_pensando) return;
    if (s.modulo.isNotEmpty) {
      _abrirModuloDoApp(s.modulo);
      return;
    }
    final historico = [for (final m in _msgs) if (!_previas.containsKey(m)) m];
    setState(() {
      _msgs.add(RaioMensagem(deMim: true, texto: trv('${s.emoji} ${s.rotulo}'), em: DateTime.now()));
      _entrarNoModulo(_msgs.length - 1);
      _pensando = true;
    });
    _rolarParaFim();
    unawaited(_responderPara(s.frase, s.frase, historico));
  }

  /// Ensina a rotina (assunto do mapa do servidor; vai pela fila do aparelho).
  /// As consultas de dados o servidor aprende sozinho (`wisdomAssessorDados`).
  void _aprender(String chave) => unawaited(RaioInteligenteService.instance.registrar(chave));

  String? _assuntoDaIntencao(RaioAcao a) => switch (a) {
        RaioAcao.lancamento || RaioAcao.duplicarLancamento => 'lancar',
        RaioAcao.compromisso || RaioAcao.editarCompromisso || RaioAcao.duplicarCompromisso => 'compromisso',
        RaioAcao.depositoMeta || RaioAcao.semanas52 || RaioAcao.abrir52 => 'deposito_meta',
        _ => null,
      };

  /// «lembre que…», «o que você lembra de mim?», «esqueça…» → cartão do
  /// servidor. `true` = tratado aqui.
  Future<bool> _tratarMemoria(String frase) async {
    if (!raioPareceComandoMemoria(frase)) return false;
    try {
      final card = await RaioInteligenteService.instance.mensagem(frase);
      if (card == null) return false;
      _responder(RaioCard.fromMap(card));
    } catch (e) {
      _responder(RaioCard.texto(raioMensagemAmigavel(raioClassificarErro(e)),
          titulo: tr('Raio ⚡'), cor: const Color(0xFFD97706)));
    }
    return true;
  }

  Future<void> _carregarDestaqueMp() async {
    // Só o dono/Isabelle (master): os demais nem chamam o servidor.
    if (!AdminMasterConfig.currentUserIsMaster()) return;
    try {
      final d = await _svc.statusDivisaoMp();
      if (d == null || !mounted) return;
      final c = _svc.cardDestaqueDivisaoMp(d);
      if (c != null) setState(() => _destaqueMp = c);
    } catch (_) {}
  }

  void _ouvirAvisos() {
    RaioAvisosService.instance.ligar();
    final alvo = (widget.mensagemId ?? '').trim();
    if (alvo.isNotEmpty) _destacadas.add(alvo);
    _subAvisos = RaioAvisosService.instance.mensagens().listen((lista) {
      if (!mounted) return;
      final novas = [for (final a in lista) if (!a.lida) a.id];
      setState(() {
        _avisos = lista;
        _destacadas.addAll(novas);
      });
      // Abriu o chat = viu: marca como lidas (só `lida`/`lidaEm`).
      if (novas.isNotEmpty) unawaited(RaioAvisosService.instance.marcarLidas(novas));
      _rolarParaAlvo();
    }, onError: (_) {});
  }

  /// Rola até a mensagem do push (uma vez), depois que ela foi desenhada.
  void _rolarParaAlvo() {
    if (_rolouParaAlvo) return;
    final alvo = (widget.mensagemId ?? '').trim();
    if (alvo.isEmpty) return;
    if (!_avisos.any((a) => a.id == alvo)) return;
    _rolouParaAlvo = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _chavesAvisos[alvo]?.currentContext;
      if (ctx == null || !ctx.mounted) return;
      Scrollable.ensureVisible(ctx,
          duration: const Duration(milliseconds: 350), curve: Curves.easeOut, alignment: 0.05);
    });
  }

  @override
  void dispose() {
    _subAvisos?.cancel();
    _ctrl.dispose();
    _foco.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _rolarParaFim() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(_scroll.position.maxScrollExtent + 400,
          duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
    });
  }

  void _voltarAoTopo() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(0, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
      }
    });
  }

  Future<void> _enviar([String? pronto]) async {
    final texto = (pronto ?? _ctrl.text).trim();
    if (texto.isEmpty || _pensando) return;
    _ctrl.clear();
    // «menu» digitado: volta ao menu principal (boas-vindas com as sugestões).
    if (_palavrasMenu.contains(texto.toLowerCase())) {
      _irMenuPrincipal();
      return;
    }
    final historico = [for (final m in _msgs) if (!_previas.containsKey(m)) m];
    setState(() {
      _msgs.add(RaioMensagem(deMim: true, texto: trv(texto), em: DateTime.now()));
      _entrarNoModulo(_msgs.length - 1);
      _pensando = true;
    });
    _rolarParaFim();

    // 🌐 Em English/Español a frase vira português para o entendimento local
    // (intenções, valores, datas); a IA recebe a frase original.
    final original = texto;
    final emPt = await RaioService.instance.paraPortugues(original);
    if (!mounted) return;
    return _responderPara(emPt, original, historico);
  }

  Future<void> _responderPara(String texto, String original, List<RaioMensagem> historico) async {
    // Raio inteligente: memória própria (a frase original — o servidor
    // entende pt, en e es).
    if (await _tratarMemoria(original)) return;
    if (!mounted) return;
    final traduzida = texto != original;
    RaioCard? resposta = _local(texto) ?? _ajuda(texto);
    if (resposta == null) {
      // Conta: nome, senha (tela oficial) e compartilhamento — prévia em tela cheia.
      final conta = raioInterpretarConta(texto);
      if (conta != null) {
        final card = await raioExecutarConta(context, conta, profile: widget.profile);
        _responder(card);
        return;
      }
    }
    if (resposta == null && raioPedeDivisaoMp(texto)) {
      resposta = await _svc.cardDivisaoMp();
    }
    if (resposta == null) {
      final intencao = raioInterpretarAcao(texto);
      if (intencao != null) {
        final assunto = _assuntoDaIntencao(intencao.acao);
        if (assunto != null) _aprender(assunto);
        await _tratarIntencao(intencao);
        return;
      }
    }
    if (resposta == null && raioPedeBancos(texto)) {
      _aprender('bancos');
      try {
        resposta = await _svc.cardBancos();
      } catch (_) {
        resposta = null;
      }
    }
    if (resposta == null) {
      final acao = raioDetectarAcao(texto);
      if (acao != null) resposta = await RaioService.instance.dados(acao, texto, jaEmPt: traduzida);
    }
    if (resposta == null) {
      final t = await RaioService.instance.perguntar(original, historico, nome: _primeiroNome);
      resposta = t == null
          ? RaioCard.texto(
              'Não consegui falar com a inteligência agora 😕. Confira a internet e pergunte de novo em instantes.\n\n'
              'Enquanto isso, posso buscar: previsão do tempo, resumo do mês, contas a pagar, gastos, agenda e objetivos.',
              titulo: tr('Raio ⚡'),
              cor: const Color(0xFFD97706),
            )
          : RaioCard.texto(t);
    }
    _responder(resposta);
  }

  /// Põe a resposta no chat (no lugar da prévia, quando [noLugarDe]).
  void _responder(RaioCard card, {RaioMensagem? noLugarDe}) {
    if (!mounted) return;
    setState(() {
      final m = RaioMensagem(deMim: false, card: card, em: DateTime.now());
      final k = noLugarDe == null ? -1 : _msgs.indexOf(noLugarDe);
      if (k >= 0) {
        _msgs[k] = m;
        _previas.remove(noLugarDe);
        _estados.remove(noLugarDe);
      } else {
        _msgs.add(m);
      }
      _pensando = false;
    });
    _salvar();
    _rolarParaFim();
  }

  void _salvar() {
    unawaited(RaioService.instance.salvar([for (final m in _msgs) if (!_previas.containsKey(m)) m]));
  }

  /// Respostas instantâneas (sem rede).
  RaioCard? _local(String texto) {
    final t = raioSemAcento(texto);
    if (RegExp(r'^(oi|ola|bom dia|boa tarde|boa noite|e ai|opa)[!. ]*$').hasMatch(t)) {
      return RaioCard.texto(
        tr(
            '👋 {0}! Eu sou o Raio ⚡, seu Assessor Digital.\n\n'
            'Pergunte ou peça o que quiser: previsão do tempo, resumo do mês, contas a pagar, quanto gastou com algo, '
            'sua agenda, seus objetivos — e eu também lanço despesas, receitas e compromissos para você.',
            [_saudacao]),
        titulo: tr('Olá!'),
        emoji: '👋',
        cor: const Color(0xFF16A34A),
      );
    }
    if (RegExp(r'(quem e voce|seu nome|o que voce faz|o que voce sabe)').hasMatch(t)) {
      return RaioCard.texto(
        tr('Eu sou o Raio ⚡, o Assessor Digital do WisdomApp. 🤖\n\n'
        '• Busco a previsão do tempo da sua cidade\n'
        '• Mostro seu resumo do mês, contas a pagar e a receber, bancos e saldos\n'
        '• Digo quanto você gastou com cada coisa, no período que quiser\n'
        '• E quanto você recebeu, por categoria, descrição ou banco: «quanto entrou no Mercado Pago esse mês?»\n'
        '• Lanço despesas, receitas e fixas: «gastei 80 de combustível hoje»\n'
        '• Marco compromissos: «marca dentista sexta 15h», «aniversário da Ana todo ano 12/03»\n'
        '• Duplico, troco a cor e limpo a agenda (vai para a Lixeira)\n'
        '• Guardo dinheiro nos objetivos e no Projeto 52 semanas\n'
        '• E respondo qualquer pergunta, com sabedoria bíblica quando couber 🙏'),
        titulo: tr('Raio ⚡ Assessor Digital'),
        emoji: '⚡',
        cor: _azul,
      );
    }
    if (RegExp(r'^(obrigad[oa]|valeu|vlw|show|top|perfeito|ok|beleza)[!. ]*$').hasMatch(t)) {
      return RaioCard.texto('Por nada! 😊 Estou aqui quando precisar.', titulo: tr('Raio ⚡'), emoji: '🙌', cor: const Color(0xFF16A34A));
    }
    return null;
  }

  // ── «Como faço…?» na hora (catálogo de vídeos, sem IA) ──

  RaioCard? _ajuda(String texto) {
    if (!raioEhPerguntaDeAjuda(texto)) return null;
    final temas = RaioVideosService.instance.temasAtuais.map(raioTemaParaPlataforma).toList();
    final tema = raioTemaDaPergunta(texto, temas);
    if (tema == null) return null;
    const numeros = ['1️⃣', '2️⃣', '3️⃣', '4️⃣', '5️⃣', '6️⃣', '7️⃣', '8️⃣', '9️⃣', '🔟'];
    return RaioCard(
      tipo: 'ajuda',
      titulo: trv(tema.titulo),
      emoji: tema.emoji,
      cor: tema.moduloInfo.cor,
      subtitulo: tr('{0} {1} · passo a passo', [tema.moduloInfo.emoji, tema.moduloInfo.titulo]),
      linhas: [
        for (var k = 0; k < tema.passos.length; k++)
          RaioCardLinha(emoji: k < numeros.length ? numeros[k] : '•', texto: trv(tema.passos[k])),
      ],
      dicas: [if (tema.dica.isNotEmpty) '💡 ${tema.dica}'],
      botoes: [
        RaioBotao(
          rotulo: trv(tema.temVideo ? tr('Ver vídeo e prints') : tr('Abrir o tema')),
          emoji: tema.temVideo ? '▶️' : '📖',
          comando: 'tema:${tema.chave}',
          cor: tema.moduloInfo.cor,
        ),
        if (tema.modulo != 'raio' && tema.modulo != 'planos')
          RaioBotao(rotulo: tr('Abrir {0}', [tema.moduloInfo.titulo]), emoji: '⚡', comando: tema.modulo, cor: _azul),
      ],
    );
  }

  // ── ações (prévia → confirmar → gravar) ──

  Future<void> _tratarIntencao(RaioIntencao i) async {
    await _svc.resolver(i);
    if (!mounted) return;
    // 🧠 Lançamento: a categoria que VOCÊ já usou para algo parecido vence o
    // léxico geral (padrão CT `telegram_aprendizado.js`).
    if (i.acao == RaioAcao.lancamento) {
      final aprendida = await RaioAprendizado.instance.lembrado(i.titulo ?? i.frase, receita: i.receita);
      if (!mounted) return;
      if (aprendida != null) i.categoria = aprendida;
    }
    // «editar o dentista»: cartão com os botões + formulário já preenchido.
    if (i.acao == RaioAcao.editarCompromisso) {
      final a = i.alvo;
      if (a == null) {
        _responder(RaioCard.texto(i.aviso.isEmpty ? 'Não achei esse compromisso.' : i.aviso,
            titulo: tr('Agenda'), emoji: '📅', cor: const Color(0xFFD97706)));
        return;
      }
      _responder(_svc.cardCompromisso(a,
          titulo: trv(i.alvos.length > 1 ? tr('Achei {0} — este é o mais próximo', [i.alvos.length]) : tr('Achei este compromisso'))));
      await _editarCompromisso(a);
      return;
    }
    // «muda a cor do dentista» sem dizer a cor: paleta em tela cheia já.
    if (i.acao == RaioAcao.corCompromisso && i.alvo != null && (i.corHex ?? '').isEmpty) {
      setState(() => _pensando = false);
      final hex = await abrirRaioPaleta(context, titulo: '${i.alvo!.data()['title'] ?? ''}');
      if (!mounted) return;
      if (hex == null) {
        _responder(RaioCard.texto('Tudo bem, a cor continua a mesma.', titulo: tr('Cancelado'), emoji: '🎨', cor: const Color(0xFF64748B)));
        return;
      }
      i.corHex = hex;
      setState(() => _pensando = true);
      await _gravar(i, null);
      return;
    }
    _mostrarPrevia(i);
  }

  void _mostrarPrevia(RaioIntencao i) {
    final m = RaioMensagem(deMim: false, em: DateTime.now());
    setState(() {
      _msgs.add(m);
      _previas[m] = i;
      _estados[m] = RaioPreviaEstado.pendente;
      _pensando = false;
    });
    _rolarParaFim();
  }

  bool _licencaOk() {
    final p = widget.profile;
    if (p == null || p.hasActiveLicense) return true;
    mostrarAvisoSeLicencaInativa(context, p);
    return false;
  }

  Future<void> _confirmar(RaioMensagem m) async {
    final i = _previas[m];
    if (i == null || _estados[m] != RaioPreviaEstado.pendente) return;
    if (i.acao == RaioAcao.abrir52) {
      await _abrir52(i.meta!.id);
      return;
    }
    if (!_licencaOk()) return;
    if (i.acao == RaioAcao.limparAgenda && i.alvos.length > 1) {
      final ok = await abrirRaioListaLimpar(context, i);
      if (!ok || !mounted) return;
    }
    await _gravar(i, m);
  }

  Future<void> _gravar(RaioIntencao i, RaioMensagem? m) async {
    if (!_licencaOk()) {
      setState(() => _pensando = false);
      return;
    }
    if (m != null) setState(() => _estados[m] = RaioPreviaEstado.gravando);
    RaioCard card;
    try {
      card = await _svc.executar(context, i);
      // 🧠 Aprende com o que foi gravado: descrição → categoria e a rotina
      // (categoria/fornecedor) no perfil do Raio inteligente.
      if (i.acao == RaioAcao.lancamento && card.tipo == 'feito') {
        final desc = i.titulo ?? i.frase;
        unawaited(RaioAprendizado.instance.lembrar(desc, i.categoria, receita: i.receita));
        if ((i.categoria ?? '').isNotEmpty) {
          unawaited(RaioInteligenteService.instance.registrar(i.categoria!, tipo: 'categoria'));
        }
        final forn = RaioAprendizado.chave(desc);
        if (forn.isNotEmpty) unawaited(RaioInteligenteService.instance.registrar(forn, tipo: 'fornecedor'));
      }
    } catch (e) {
      card = RaioCard.texto('Não consegui gravar: ${erroAmigavel(e)}\n\nConfira a internet e tente de novo.',
          titulo: tr('Não gravou'), emoji: '⚠️', cor: const Color(0xFFDC2626));
    }
    _responder(card, noLugarDe: m);
  }

  Future<void> _editarPrevia(RaioMensagem m) async {
    final i = _previas[m];
    if (i == null) return;
    final receitaAntes = i.receita;
    final diaAntes = i.periodoDe;
    final mudou = await editarRaioIntencao(context, i);
    if (!mudou || !mounted) return;
    // Trocou receita/despesa ou o dia a limpar: refaz categorias / lista.
    if ((i.acao == RaioAcao.lancamento && i.receita != receitaAntes) ||
        (i.acao == RaioAcao.limparAgenda && i.periodoDe != diaAntes)) {
      final novo = RaioIntencao(i.acao, i.frase)
        ..titulo = i.titulo
        ..valor = i.valor
        ..data = i.data
        ..receita = i.receita
        ..pendente = i.pendente
        ..fixaMensal = i.fixaMensal
        ..diaDoMes = i.diaDoMes
        ..anualFinanceiro = i.anualFinanceiro
        ..categoria = raioCategoriaDoTexto(i.frase, receita: i.receita)
        ..periodoDe = i.periodoDe
        ..periodoAte = i.periodoAte
        ..periodoRotulo = i.periodoRotulo
        ..busca = i.busca;
      await _svc.resolver(novo);
      if (!mounted) return;
      setState(() => _previas[m] = novo);
      return;
    }
    setState(() {});
  }

  void _cancelar(RaioMensagem m) {
    _responder(
      RaioCard.texto('Tudo bem, não gravei nada. 👍', titulo: tr('Cancelado'), emoji: '✋', cor: const Color(0xFF64748B)),
      noLugarDe: m,
    );
  }

  Future<void> _corDaPrevia(RaioMensagem m) async {
    final i = _previas[m];
    if (i == null) return;
    final hex = await abrirRaioPaleta(context, selecionada: i.corHex, titulo: i.titulo);
    if (hex == null || !mounted) return;
    setState(() {
      i.corHex = hex;
      i.corNome = '';
    });
  }

  // ── comandos dos botões dos cartões ──

  Future<void> _comando(String c) async {
    final k = c.indexOf(':');
    final tipo = k < 0 ? c : c.substring(0, k);
    final arg = k < 0 ? '' : c.substring(k + 1);
    switch (tipo) {
      case 'tema':
        final temas = await RaioVideosService.instance.carregar();
        final t = temas.where((x) => x.chave == arg).firstOrNull;
        if (t != null && mounted) await abrirRaioVideoTema(context, raioTemaParaPlataforma(t));
      case 'editar':
      case 'cor':
      case 'duplicar':
      case 'excluir':
        QueryDocumentSnapshot<Map<String, dynamic>>? d;
        try {
          d = await _svc.compromissoPorId(arg);
        } catch (_) {
          d = null;
        }
        if (!mounted) return;
        if (d == null) {
          _responder(RaioCard.texto('Esse compromisso não existe mais (pode ter ido para a Lixeira).',
              titulo: tr('Agenda'), emoji: '📅', cor: const Color(0xFFD97706)));
          return;
        }
        if (tipo == 'editar') {
          await _editarCompromisso(d);
        } else if (tipo == 'cor') {
          final hex = await abrirRaioPaleta(context, selecionada: '${d.data()['colorHex'] ?? ''}', titulo: '${d.data()['title'] ?? ''}');
          if (hex == null || !mounted) return;
          final i = RaioIntencao(RaioAcao.corCompromisso, '')
            ..alvo = d
            ..alvos = [d]
            ..corHex = hex
            ..resolvido = true;
          setState(() => _pensando = true);
          await _gravar(i, null);
        } else {
          final dia = CompromissoReminderService.dateFromDoc(d.data()) ?? DateTime.now();
          final i = RaioIntencao(tipo == 'duplicar' ? RaioAcao.duplicarCompromisso : RaioAcao.excluirCompromisso, '')
            ..alvo = d
            ..alvos = [d]
            ..titulo = '${d.data()['title'] ?? ''}'
            ..data = tipo == 'duplicar' ? DateTime(dia.year, dia.month, dia.day + 7) : null
            ..resolvido = true;
          _mostrarPrevia(i);
        }
      case 'semanas52':
        await _abrir52(arg);
      case 'admin':
        // Admin › <item> (ex.: `admin:mercadopago`) — só quem é admin entra.
        if (!mounted) return;
        await Navigator.of(context).pushNamed('/admin', arguments: {'item': arg});
      case 'divisao_mp':
        setState(() => _pensando = true);
        _responder(await _svc.cardDivisaoMp());
      case 'financeiro_conta':
        // Mensagem de venda/estorno: Financeiro já na conta Mercado Pago.
        if (!mounted) return;
        Navigator.of(context).maybePop();
        FinanceShellNavigation.requestOpenFinanceiroFromOutside(accountId: arg.isEmpty ? null : arg);
      case 'rota':
        // Rota nomeada do app (ex.: `rota:/escolha-plano` da cobrança).
        if (!mounted || !arg.startsWith('/')) return;
        // Apple 3.1.1: no iPhone, rota de planos vira a tela neutra de renovação.
        if (IosPaymentsGate.isPlanPurchasePath(arg)) {
          await IosPaymentsGate.pushEscolhaPlano(context);
          return;
        }
        await Navigator.of(context).pushNamed(arg);
      default:
        _abrirModuloDoApp(c);
    }
  }

  Future<void> _editarCompromisso(QueryDocumentSnapshot<Map<String, dynamic>> d) async {
    final p = widget.profile;
    if (p == null) {
      _abrirModuloDoApp('agenda');
      return;
    }
    final r = await Navigator.of(context).push<CompromissoFormResult?>(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => CompromissoFormPage(profile: p, hasActiveLicense: p.hasActiveLicense, existingDoc: d),
    ));
    if (r == null || !mounted) return;
    setState(() => _pensando = true);
    RaioCard card;
    try {
      card = await _svc.salvarEdicao(d, r);
    } catch (e) {
      card = RaioCard.texto('Não consegui salvar a edição: ${erroAmigavel(e)}',
          titulo: tr('Não gravou'), emoji: '⚠️', cor: const Color(0xFFDC2626));
    }
    _responder(card);
  }

  Future<void> _abrir52(String goalId) async {
    final p = widget.profile;
    QueryDocumentSnapshot<Map<String, dynamic>>? g;
    try {
      g = await _svc.metaPorId(goalId);
    } catch (_) {
      g = null;
    }
    if (!mounted) return;
    if (g == null || p == null) {
      _abrirModuloDoApp('objetivos');
      return;
    }
    await showFiftyTwoWeeksScheduleSheet(context: context, goalDoc: g, profile: p, uid: _svc.uid);
  }

  void _finalizar() {
    setState(() {
      _emModulo = false;
      _msgs.clear();
      _previas.clear();
      _estados.clear();
    });
    unawaited(RaioService.instance.salvar(_msgs));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(tr('✔️ Conversa finalizada. Até a próxima!')), duration: Duration(seconds: 2)),
    );
    _voltarAoTopo();
  }

  void _limpar() {
    setState(() {
      _emModulo = false;
      _msgs.clear();
      _previas.clear();
      _estados.clear();
    });
    unawaited(RaioService.instance.salvar(_msgs));
    unawaited(_carregarSugestoesIntel());
    _voltarAoTopo();
  }

  void _nova() {
    _limpar();
    _foco.requestFocus();
  }

  /// Botão de cartão: comando (`tema:`, `editar:`…) ou módulo do app.
  /// Botão de um cartão do chat ([m]): entra no modo módulo a partir dele.
  void _tocouBotaoDe(RaioMensagem? m, String modulo) {
    if (!_emModulo) {
      final i = m == null ? -1 : _msgs.indexOf(m);
      setState(() => _entrarNoModulo(i < 0 ? _msgs.length : i));
    }
    _abrirModulo(modulo);
  }

  void _abrirModulo(String modulo) {
    if (modulo.contains(':')) {
      unawaited(_comando(modulo));
      return;
    }
    _abrirModuloDoApp(modulo);
  }

  void _abrirModuloDoApp(String modulo) {
    final f = widget.onAbrirModulo;
    if (f == null) return;
    Navigator.of(context).maybePop();
    f(modulo);
  }

  @override
  Widget build(BuildContext context) {
    final ini = _ini;
    final ultimaDoRaio = _ultimaDoRaio();
    final itens = <Widget>[
      // Em módulo (dono, 08/12/2026): só o assunto atual; o começo da conversa
      // (boas-vindas, avisos e mensagens antigas) fica em «Ver conversa anterior».
      if (ini > 0) _verConversaAnterior(),
      if (ini == 0) ...[
        _boasVindas(),
        ..._secaoAvisos(),
        if (_destaqueMp != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: RaioCartao(card: _destaqueMp!, onAbrirModulo: _abrirModulo),
          ),
      ],
      // Card FIXO «Vídeos — como usar» (sempre logo abaixo das boas-vindas,
      // também depois de Limpar / Nova conversa). Recolhe dentro de um módulo.
      if (!_emModulo && _sugestoesIntel != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: RaioSugestoesCartao(
            card: _sugestoesIntel!,
            onSugestao: _usarSugestao,
            onMemoria: () => unawaited(abrirRaioMemoria(context)),
          ),
        ),
      if (!_emModulo) const RaioVideosCard(),
      for (var i = ini; i < _msgs.length; i++) ...[
        // Dentro de um módulo, só a resposta mais recente do Raio mostra
        // botões — os das antigas recolhem (dono, 08/12/2026).
        _bolha(_msgs[i], botoes: !_emModulo || identical(_msgs[i], ultimaDoRaio)),
        // Padrão do dono (igual ao CT): TODA resposta do Raio — ação, prévia,
        // consulta, IA, passo a passo, saudação, erro — termina com
        // ✔️ Finalizar · 🧹 Limpar · ✨ Nova conversa · 🏠 Menu principal.
        if (!_msgs[i].deMim && (!_emModulo || identical(_msgs[i], ultimaDoRaio)))
          // ⚡ Fecho (padrão CT `raio_fecho.js`, dono 05/12/2026): ação concluída
          // («feito») termina com «Deseja realizar mais alguma coisa?».
          _botoesFim(fecho: identical(_msgs[i], ultimaDoRaio) && raioEhAcaoConcluida(_msgs[i].card)),
      ],
      if (_pensando) _digitando(),
    ];
    return Scaffold(
      backgroundColor: const Color(0xFFF1F5FB),
      body: Column(children: [
        _topo(context),
        Expanded(
          child: ListView(
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 20),
            children: [
              Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 820), child: Column(children: itens))),
            ],
          ),
        ),
        _entrada(),
      ]),
    );
  }

  /// Mensagens do servidor no topo: novas (e a do push) destacadas; as já
  /// lidas ficam recolhidas em «Mensagens anteriores».
  List<Widget> _secaoAvisos() {
    if (_avisos.isEmpty) return const [];
    final novas = [for (final a in _avisos) if (_destacadas.contains(a.id)) a];
    final antigas = [for (final a in _avisos) if (!_destacadas.contains(a.id)) a];
    return [
      if (novas.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 8, left: 4),
          child: Row(children: [
            const Text('📬', style: TextStyle(fontSize: 18)),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                trv(novas.length == 1 ? tr('Mensagem nova do Raio') : tr('{0} mensagens novas do Raio', [novas.length])),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: _azul),
              ),
            ),
          ]),
        ),
      for (final a in novas) _avisoCartao(a, destaque: true),
      if (antigas.isNotEmpty)
        Align(
          alignment: Alignment.centerLeft,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: TextButton.icon(
              onPressed: () => setState(() => _verAnteriores = !_verAnteriores),
              icon: Icon(_verAnteriores ? Icons.expand_less_rounded : Icons.mark_email_read_rounded, color: _azul),
              label: Text(
                trv(_verAnteriores ? tr('Esconder mensagens anteriores') : tr('Mensagens anteriores do Raio ({0})', [antigas.length])),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: _azul, fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ),
      if (_verAnteriores)
        for (final a in antigas) _avisoCartao(a, destaque: false),
    ];
  }

  Widget _avisoCartao(RaioAviso a, {required bool destaque}) {
    final chave = _chavesAvisos.putIfAbsent(a.id, GlobalKey.new);
    // Renovação do plano (18/12/2026): cartão próprio — iPhone só o texto neutro.
    final cartao = a.acaoRota == 'licenca_renovar'
        ? RaioLicencaCartao.doAviso(a)
        : RaioCartao(card: a.toCard(), onAbrirModulo: _abrirModulo);
    return Padding(
      key: chave,
      padding: const EdgeInsets.only(bottom: 12),
      child: !destaque
          ? cartao
          : Stack(clipBehavior: Clip.none, children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: _ouro, width: 2.2),
                  boxShadow: [BoxShadow(color: _ouro.withValues(alpha: 0.45), blurRadius: 18, spreadRadius: 1)],
                ),
                child: Padding(padding: const EdgeInsets.all(2), child: cartao),
              ),
              Positioned(
                right: 14,
                top: -9,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(color: _ouro, borderRadius: BorderRadius.circular(999)),
                  child: Text(tr('NOVA'),
                      style: TextStyle(color: _azulEscuro, fontWeight: FontWeight.w900, fontSize: 10.5, letterSpacing: 0.6)),
                ),
              ),
            ]),
    );
  }

  Widget _topo(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(colors: [_azulEscuro, _azul, Color(0xFF0E7490)]),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 6, 12, 10),
          child: Row(children: [
            // Só a seta (maior) — sobra espaço para «Raio ⚡ Assessor Digital» inteiro.
            IconButton(
              onPressed: () => Navigator.of(context).maybePop(),
              tooltip: tr('Retornar'),
              color: Colors.white,
              iconSize: 30,
              icon: const Icon(Icons.arrow_back_rounded),
            ),
            const SizedBox(width: 2),
            const RaioAvatar(tamanho: 48),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('Raio ⚡ Assessor Digital'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 17)),
                Text(tr('Consulta e faz: agenda · finanças · objetivos'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: Color(0xFFFFE08A), fontSize: 12.5, fontWeight: FontWeight.w600)),
              ]),
            ),
            // 🏠 Menu principal à vista no topo (dono, 08/12/2026).
            IconButton(
              onPressed: _irMenuPrincipal,
              tooltip: tr('Menu principal'),
              color: Colors.white,
              icon: const Icon(Icons.home_rounded),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _boasVindas() {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: const LinearGradient(colors: [_azulEscuro, _azul, Color(0xFF1E5BD6)]),
        border: Border.all(color: _ouro.withValues(alpha: 0.55)),
        boxShadow: [BoxShadow(color: _azul.withValues(alpha: 0.25), blurRadius: 18, offset: const Offset(0, 8))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const RaioAvatar(tamanho: 76),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(trv('👋 $_saudacao!'),
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 19)),
              const SizedBox(height: 4),
              Text(tr('Eu sou o Raio ⚡, seu Assessor Digital.'),
                  style: TextStyle(color: Color(0xFFFFE08A), fontWeight: FontWeight.w800, fontSize: 14.5)),
              const SizedBox(height: 6),
              Text(
                  tr('Pergunte sobre o tempo, suas finanças, agenda e objetivos — ou peça para eu lançar, marcar e guardar. '
                  'Toque numa sugestão:'),
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.9), fontSize: 13.5, height: 1.35)),
            ]),
          ),
        ]),
        const SizedBox(height: 12),
        // 🔤 A→Z (ou na ordem arrumada), cada um com a sua cor; no celular um
        // por linha, letra normal (dono, 08/12/2026, padrão CT).
        RaioBotoesLegiveis(children: [
          for (final s in _sugestoesOrdenadas)
            RaioBotaoColorido(emoji: s.emoji, texto: tr(s.texto), cor: s.cor, onTap: () => _enviar(s.texto)),
          RaioBotaoColorido(
              emoji: '🧠',
              texto: tr('Memória do Raio'),
              cor: const Color(0xFF7C3AED),
              onTap: () => unawaited(abrirRaioMemoria(context))),
          RaioBotaoColorido(
              emoji: '✋', texto: 'Organizar a ordem dos botões', cor: const Color(0xFF334155), onTap: _organizarMenu),
        ]),
      ]),
    );
  }

  /// Chip creme/dourado no topo do módulo: mostra a conversa inteira.
  Widget _verConversaAnterior() => Center(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: ActionChip(
            avatar: const Icon(Icons.expand_less_rounded, size: 18, color: Color(0xFF0A2540)),
            label: Text(tr('Ver conversa anterior'),
                style: TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF0A2540))),
            backgroundColor: const Color(0xFFFFF8E1),
            side: const BorderSide(color: Color(0xFFD4AF37)),
            shape: const StadiumBorder(),
            onPressed: () => setState(() => _inicioModulo = 0),
          ),
        ),
      );

  Widget _bolha(RaioMensagem m, {bool botoes = true}) {
    if (m.deMim) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          margin: const EdgeInsets.only(top: 10, left: 48),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: const BoxDecoration(
            gradient: LinearGradient(colors: [_azul, Color(0xFF1E5BD6)]),
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(18),
              topRight: Radius.circular(18),
              bottomLeft: Radius.circular(18),
              bottomRight: Radius.circular(4),
            ),
          ),
          child: SelectableText(trv(m.texto), style: const TextStyle(color: Colors.white, fontSize: 14.5, height: 1.35)),
        ),
      );
    }
    final previa = _previas[m];
    final Widget corpo;
    if (previa != null) {
      corpo = RaioPreviaCartao(
        intencao: previa,
        estado: _estados[m] ?? RaioPreviaEstado.pendente,
        onConfirmar: () => _confirmar(m),
        onEditar: () => _editarPrevia(m),
        onCancelar: () => _cancelar(m),
        onMudou: () => setState(() {}),
        onEscolherCor: () => _corDaPrevia(m),
        onVerLista: () async {
          final ok = await abrirRaioListaLimpar(context, previa);
          if (ok && mounted && _licencaOk()) await _gravar(previa, m);
        },
      );
    } else {
      corpo = RaioCartao(
        card: m.card ?? RaioCard.texto(m.texto),
        onAbrirModulo: botoes ? (x) => _tocouBotaoDe(m, x) : null,
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Padding(padding: EdgeInsets.only(top: 2), child: RaioAvatar(tamanho: 34)),
        const SizedBox(width: 8),
        Expanded(child: corpo),
      ]),
    );
  }

  /// «✨ Sim, mais uma coisa»: pergunta «O que mais?» e abre o campo.
  void _maisUmaCoisa() {
    _responder(RaioCard.texto(
      tr('O que mais? Escreva ou toque em uma sugestão do menu.'),
      titulo: tr('✨ O que mais?'),
      emoji: '✨',
      cor: const Color(0xFF2563EB),
    ));
    _foco.requestFocus();
  }

  Widget _botoesFim({bool fecho = false}) {
    Widget b(String rotulo, Color cor, VoidCallback onTap) => OutlinedButton(
          onPressed: onTap,
          style: OutlinedButton.styleFrom(
            foregroundColor: cor,
            side: BorderSide(color: cor.withValues(alpha: 0.5)),
            backgroundColor: Colors.white,
            shape: const StadiumBorder(),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          ),
          // 🔠 Letra normal, nunca miúda (dono, 08/12/2026).
          child: RaioRotuloLegivel(rotulo, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
        );
    return Padding(
      padding: const EdgeInsets.only(top: 10, left: 42),
      child: Align(
        alignment: Alignment.centerLeft,
        // 📱 No celular um botão por linha; web larga lado a lado (padrão CT).
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (fecho)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                tr('❓ Deseja realizar mais alguma coisa?'),
                key: const ValueKey('raio_fecho_pergunta'),
                style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: _azul),
              ),
            ),
          RaioBotoesLegiveis(children: [
          if (fecho)
            FilledButton(
              key: const ValueKey('raio_fecho_maisum'),
              onPressed: _maisUmaCoisa,
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF7C3AED),
                foregroundColor: Colors.white,
                shape: const StadiumBorder(),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              ),
              child: RaioRotuloLegivel(tr('✨ Sim, mais uma coisa'),
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
            ),
          b('✔️ Finalizar conversa', const Color(0xFF16A34A), _finalizar),
          b('🧹 Limpar conversa', const Color(0xFF64748B), _limpar),
          b('✨ Nova conversa', const Color(0xFF2563EB), _nova),
          // 🏠 Dono (08/12/2026): voltar ao menu principal no rodapé de toda resposta.
          b('🏠 Menu principal', const Color(0xFF0E7490), _irMenuPrincipal),
          ]),
        ]),
      ),
    );
  }

  Widget _digitando() {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(children: [
        const RaioAvatar(tamanho: 34),
        const SizedBox(width: 8),
        Flexible(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: _azul)),
              SizedBox(width: 10),
              Flexible(
                child: Text(tr('Raio está pensando…'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: Color(0xFF475569), fontWeight: FontWeight.w600)),
              ),
            ]),
          ),
        ),
      ]),
    );
  }

  Widget _entrada() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 10, offset: const Offset(0, -2))],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 820),
              child: Row(children: [
                Expanded(
                  child: TextField(
                    controller: _ctrl,
                    focusNode: _foco,
                    minLines: 1,
                    maxLines: 3,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _enviar(),
                    decoration: InputDecoration(
                      // Dica única para todos os projetos/profissões (dono, 08/12/2026).
                      hintText: tr('O que faço por você? Fale ou digite'),
                      hintMaxLines: 1,
                      filled: true,
                      fillColor: const Color(0xFFF1F5F9),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Material(
                  color: _azul,
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: _pensando ? null : _enviar,
                    child: const Padding(
                      padding: EdgeInsets.all(12),
                      child: Icon(Icons.send_rounded, color: _ouro),
                    ),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
