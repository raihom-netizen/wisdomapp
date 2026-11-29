import 'dart:async';

import 'package:flutter/material.dart';

import 'raio_cartao.dart';
import 'raio_modelo.dart';
import 'raio_videos_ui.dart';

/// Abre a conversa com o Raio ⚡ em tela cheia.
Future<void> abrirRaio(
  BuildContext context, {
  String nome = '',
  void Function(String modulo)? onAbrirModulo,
}) {
  return Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => RaioChatPage(nome: nome, onAbrirModulo: onAbrirModulo),
  ));
}

/// Conversa do Raio ⚡ Assessor Digital (padrão de todos os projetos):
/// Raio SOLTO no topo (sem bolinha), boas-vindas «👋 Bom dia, Fulano! Eu sou o
/// Raio ⚡, seu Assessor Digital.», respostas em CARTÃO colorido com Copiar ·
/// WhatsApp · Compartilhar e, no fim de toda resposta, ✔️ Finalizar conversa ·
/// 🧹 Limpar conversa · ✨ Nova conversa (voltam ao topo, nas boas-vindas).
class RaioChatPage extends StatefulWidget {
  const RaioChatPage({super.key, this.nome = '', this.onAbrirModulo});

  final String nome;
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

  String get _primeiroNome {
    final n = widget.nome.trim();
    if (n.isEmpty || n.contains('@')) return '';
    return n.split(RegExp(r'\s+')).first;
  }

  String get _saudacao {
    final h = DateTime.now().hour;
    final s = h < 12 ? 'Bom dia' : (h < 18 ? 'Boa tarde' : 'Boa noite');
    return _primeiroNome.isEmpty ? s : '$s, $_primeiroNome';
  }

  static const _sugestoes = <(String, String)>[
    ('🌤️', 'Previsão do tempo em Goiânia'),
    ('📊', 'Meu resumo do mês'),
    ('🧾', 'Contas a pagar'),
    ('💸', 'Quanto gastei com mercado esse mês?'),
    ('🎯', 'Como estão meus objetivos?'),
    ('📅', 'O que tenho na agenda essa semana?'),
    ('🙏', 'Me dê uma dica financeira com versículo'),
    ('❓', 'Como lanço uma despesa fixa?'),
  ];

  @override
  void initState() {
    super.initState();
    RaioService.instance.carregar().then((l) {
      if (!mounted || l.isEmpty) return;
      setState(() => _msgs.addAll(l));
      _rolarParaFim();
    });
  }

  @override
  void dispose() {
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
    final historico = List<RaioMensagem>.of(_msgs);
    setState(() {
      _msgs.add(RaioMensagem(deMim: true, texto: texto, em: DateTime.now()));
      _pensando = true;
    });
    _rolarParaFim();

    RaioCard? resposta = _local(texto);
    if (resposta == null) {
      final acao = raioDetectarAcao(texto);
      if (acao != null) resposta = await RaioService.instance.dados(acao, texto);
    }
    if (resposta == null) {
      final t = await RaioService.instance.perguntar(texto, historico, nome: _primeiroNome);
      resposta = t == null
          ? RaioCard.texto(
              'Não consegui falar com a inteligência agora 😕. Confira a internet e pergunte de novo em instantes.\n\n'
              'Enquanto isso, posso buscar: previsão do tempo, resumo do mês, contas a pagar, gastos, agenda e objetivos.',
              titulo: 'Raio ⚡',
              cor: const Color(0xFFD97706),
            )
          : RaioCard.texto(t);
    }
    if (!mounted) return;
    setState(() {
      _msgs.add(RaioMensagem(deMim: false, card: resposta, em: DateTime.now()));
      _pensando = false;
    });
    unawaited(RaioService.instance.salvar(_msgs));
    _rolarParaFim();
  }

  /// Respostas instantâneas (sem rede).
  RaioCard? _local(String texto) {
    final t = raioSemAcento(texto);
    if (RegExp(r'^(oi|ola|bom dia|boa tarde|boa noite|e ai|opa)[!. ]*$').hasMatch(t)) {
      return RaioCard.texto(
        '👋 $_saudacao! Eu sou o Raio ⚡, seu Assessor Digital.\n\n'
        'Pergunte o que quiser: previsão do tempo, seu resumo do mês, contas a pagar, quanto gastou com algo, '
        'sua agenda, seus objetivos — ou qualquer dúvida do dia a dia.',
        titulo: 'Olá!',
        emoji: '👋',
        cor: const Color(0xFF16A34A),
      );
    }
    if (RegExp(r'(quem e voce|seu nome|o que voce faz|o que voce sabe)').hasMatch(t)) {
      return RaioCard.texto(
        'Eu sou o Raio ⚡, o Assessor Digital do WisdomApp. 🤖\n\n'
        '• Busco a previsão do tempo da sua cidade\n'
        '• Mostro seu resumo do mês, contas a pagar e a receber\n'
        '• Digo quanto você gastou com cada coisa\n'
        '• Vejo sua agenda e seus objetivos\n'
        '• E respondo qualquer pergunta, com sabedoria bíblica quando couber 🙏',
        titulo: 'Raio ⚡ Assessor Digital',
        emoji: '⚡',
        cor: _azul,
      );
    }
    if (RegExp(r'^(obrigad[oa]|valeu|vlw|show|top|perfeito|ok|beleza)[!. ]*$').hasMatch(t)) {
      return RaioCard.texto('Por nada! 😊 Estou aqui quando precisar.', titulo: 'Raio ⚡', emoji: '🙌', cor: const Color(0xFF16A34A));
    }
    return null;
  }

  void _finalizar() {
    setState(_msgs.clear);
    unawaited(RaioService.instance.salvar(_msgs));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('✔️ Conversa finalizada. Até a próxima!'), duration: Duration(seconds: 2)),
    );
    _voltarAoTopo();
  }

  void _limpar() {
    setState(_msgs.clear);
    unawaited(RaioService.instance.salvar(_msgs));
    _voltarAoTopo();
  }

  void _nova() {
    _limpar();
    _foco.requestFocus();
  }

  void _abrirModulo(String modulo) {
    final f = widget.onAbrirModulo;
    if (f == null) return;
    Navigator.of(context).maybePop();
    f(modulo);
  }

  @override
  Widget build(BuildContext context) {
    final itens = <Widget>[
      _boasVindas(),
      // Card FIXO «Vídeos — como usar» (sempre logo abaixo das boas-vindas,
      // também depois de Limpar / Nova conversa).
      const RaioVideosCard(),
      for (var i = 0; i < _msgs.length; i++) ...[
        _bolha(_msgs[i]),
        if (!_msgs[i].deMim && i == _msgs.length - 1 && !_pensando) _botoesFim(),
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
            TextButton.icon(
              onPressed: () => Navigator.of(context).maybePop(),
              style: TextButton.styleFrom(foregroundColor: Colors.white),
              icon: const Icon(Icons.arrow_back_rounded),
              label: const Text('Retornar', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
            const SizedBox(width: 4),
            const RaioAvatar(tamanho: 48),
            const SizedBox(width: 10),
            const Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Raio ⚡ Assessor Digital',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 17)),
                Text('Tempo · suas finanças · qualquer pergunta',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: Color(0xFFFFE08A), fontSize: 12.5, fontWeight: FontWeight.w600)),
              ]),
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
              Text('👋 $_saudacao!',
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 19)),
              const SizedBox(height: 4),
              const Text('Eu sou o Raio ⚡, seu Assessor Digital.',
                  style: TextStyle(color: Color(0xFFFFE08A), fontWeight: FontWeight.w800, fontSize: 14.5)),
              const SizedBox(height: 6),
              Text('Pergunte sobre o tempo, suas finanças, agenda e objetivos — ou qualquer dúvida. Toque numa sugestão:',
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.9), fontSize: 13.5, height: 1.35)),
            ]),
          ),
        ]),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final (e, s) in _sugestoes)
            ActionChip(
              onPressed: () => _enviar(s),
              backgroundColor: Colors.white,
              side: BorderSide(color: _ouro.withValues(alpha: 0.6)),
              shape: const StadiumBorder(),
              label: Text('$e $s',
                  style: const TextStyle(color: _azul, fontWeight: FontWeight.w700, fontSize: 12.5)),
            ),
        ]),
      ]),
    );
  }

  Widget _bolha(RaioMensagem m) {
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
          child: SelectableText(m.texto, style: const TextStyle(color: Colors.white, fontSize: 14.5, height: 1.35)),
        ),
      );
    }
    final card = m.card ?? RaioCard.texto(m.texto);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Padding(padding: EdgeInsets.only(top: 2), child: RaioAvatar(tamanho: 34)),
        const SizedBox(width: 8),
        Expanded(child: RaioCartao(card: card, onAbrirModulo: widget.onAbrirModulo == null ? null : _abrirModulo)),
      ]),
    );
  }

  Widget _botoesFim() {
    Widget b(String rotulo, Color cor, VoidCallback onTap) => OutlinedButton(
          onPressed: onTap,
          style: OutlinedButton.styleFrom(
            foregroundColor: cor,
            side: BorderSide(color: cor.withValues(alpha: 0.5)),
            backgroundColor: Colors.white,
            shape: const StadiumBorder(),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          ),
          child: Text(rotulo, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
        );
    return Padding(
      padding: const EdgeInsets.only(top: 10, left: 42),
      child: Wrap(spacing: 8, runSpacing: 8, children: [
        b('✔️ Finalizar conversa', const Color(0xFF16A34A), _finalizar),
        b('🧹 Limpar conversa', const Color(0xFF64748B), _limpar),
        b('✨ Nova conversa', const Color(0xFF2563EB), _nova),
      ]),
    );
  }

  Widget _digitando() {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(children: [
        const RaioAvatar(tamanho: 34),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
          child: const Row(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: _azul)),
            SizedBox(width: 10),
            Text('Raio está pensando…', style: TextStyle(color: Color(0xFF475569), fontWeight: FontWeight.w600)),
          ]),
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
                    maxLines: 4,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _enviar(),
                    decoration: InputDecoration(
                      hintText: 'Pergunte ao Raio ⚡…',
                      filled: true,
                      fillColor: const Color(0xFFF1F5F9),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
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
