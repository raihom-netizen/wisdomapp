import 'package:flutter/material.dart';

import '../l10n/traducoes.dart';
import '../services/link_renovacao_service.dart';

/// Aviso NEUTRO de renovação do plano para o iPhone (Apple 3.1.1, dono
/// 18/12/2026). Sem preço, botão de pagar, link nem site: só diz que as
/// informações de renovação foram enviadas para o e-mail. Ao aparecer, pede o
/// envio ao servidor sozinho ([LinkRenovacaoService]).
class RenovacaoIosAviso extends StatefulWidget {
  const RenovacaoIosAviso({super.key, this.titulo, this.mensagem, this.pedirEnvio = true});

  /// Título (padrão «Renovação do plano»).
  final String? titulo;

  /// Linha de cima (ex.: «Seu plano vence em 10/01/2027.»).
  final String? mensagem;

  /// `false` em teste / prévia (não chama o servidor).
  final bool pedirEnvio;

  @override
  State<RenovacaoIosAviso> createState() => _RenovacaoIosAvisoState();
}

class _RenovacaoIosAvisoState extends State<RenovacaoIosAviso> {
  String _status = '';

  @override
  void initState() {
    super.initState();
    _status = LinkRenovacaoService.ultimo?.texto ??
        tr('Enviamos as informações de renovação para o seu e-mail.');
    if (widget.pedirEnvio) {
      LinkRenovacaoService.enviar().then((r) {
        if (mounted) setState(() => _status = r.texto);
      });
    }
  }

  static const _ambar = Color(0xFFD97706);
  static const _marinho = Color(0xFF0A2540);

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('renovacao.ios.aviso'),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [BoxShadow(color: _ambar.withValues(alpha: 0.12), blurRadius: 16, offset: const Offset(0, 6))],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            decoration: const BoxDecoration(gradient: LinearGradient(colors: [Color(0xFFB45309), _ambar])),
            child: Row(children: [
              const Text('🔑', style: TextStyle(fontSize: 22)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  trv(widget.titulo ?? tr('Renovação do plano')),
                  maxLines: 2,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16),
                ),
              ),
            ]),
          ),
          Container(
            margin: const EdgeInsets.fromLTRB(12, 12, 12, 12),
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            decoration: BoxDecoration(
              color: const Color(0xFFFFFBEB),
              borderRadius: BorderRadius.circular(12),
              border: const Border(left: BorderSide(color: _ambar, width: 4)),
            ),
            child: Text(
              trv([if ((widget.mensagem ?? '').isNotEmpty) widget.mensagem!, _status].join('\n')),
              key: const ValueKey('renovacao.ios.texto'),
              style: const TextStyle(color: _marinho, fontSize: 14.5, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}

/// Tela cheia (com «← Retornar») que substitui, no iPhone, a tela de planos,
/// o checkout e qualquer rota de compra.
class RenovacaoIosInfoPage extends StatelessWidget {
  const RenovacaoIosInfoPage({super.key, this.mensagem, this.bloqueado = false, this.pedirEnvio = true});

  final String? mensagem;

  /// `false` em teste / prévia (não chama o servidor).
  final bool pedirEnvio;

  /// Acesso bloqueado (carência terminou): sem «Retornar» para o app.
  final bool bloqueado;

  @override
  Widget build(BuildContext context) {
    final podeVoltar = !bloqueado;
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FB),
      appBar: AppBar(
        automaticallyImplyLeading: false,
        backgroundColor: const Color(0xFF0A2540),
        foregroundColor: Colors.white,
        titleSpacing: 4,
        title: podeVoltar
            ? TextButton.icon(
                onPressed: () {
                  final nav = Navigator.of(context);
                  if (nav.canPop()) {
                    nav.pop();
                  } else {
                    nav.pushNamedAndRemoveUntil('/', (_) => false);
                  }
                },
                icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                label: Text(tr('Retornar'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
              )
            : Text(tr('Renovação do plano'), style: const TextStyle(fontWeight: FontWeight.w800)),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(3),
          child: ColoredBox(color: Color(0xFFD4AF37), child: SizedBox(height: 3, width: double.infinity)),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (bloqueado)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  tr('Seu acesso está bloqueado porque o plano venceu e a carência de 3 dias terminou.'),
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Color(0xFF7F1D1D)),
                ),
              ),
            RenovacaoIosAviso(mensagem: mensagem, pedirEnvio: pedirEnvio),
          ],
        ),
      ),
    );
  }
}
