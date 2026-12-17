import 'package:flutter/material.dart';

import '../theme/theme_context.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';


/// Uma seção do documento (título, parágrafos, ícone e cor).
class SecaoLegal {
  const SecaoLegal(this.titulo, this.paragrafos, this.icone, this.cor);
  final String titulo;
  final List<String> paragrafos;
  final IconData icone;
  final Color cor;
}

/// Página moderna de documento legal (Termos de Uso, Privacidade): topo em
/// degradê com «Retornar», cartão de abertura com a logo, cada seção num card
/// colorido numerado e «Retornar» também no rodapé. Usada no app e no site.
class DocumentoLegalPage extends StatelessWidget {
  const DocumentoLegalPage({
    super.key,
    required this.titulo,
    required this.atualizacao,
    required this.introducao,
    required this.secoes,
    required this.icone,
    required this.cores,
  });

  final String titulo;
  final String atualizacao;
  final String introducao;
  final List<SecaoLegal> secoes;
  final IconData icone;
  final List<Color> cores;

  void _voltar(BuildContext context) {
    final nav = Navigator.of(context);
    if (nav.canPop()) {
      nav.pop();
    } else {
      // Aberto direto pelo link do site: volta para a página inicial.
      nav.pushReplacementNamed('/');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c0 = cores.first;
    return Scaffold(
      key: const ValueKey('documento_legal'),
      backgroundColor: context.appScaffold,
      appBar: AppBar(
        foregroundColor: Colors.white,
        backgroundColor: c0,
        leadingWidth: 118,
        leading: TextButton.icon(
          key: const ValueKey('documento_legal_retornar_topo'),
          onPressed: () => _voltar(context),
          style: TextButton.styleFrom(foregroundColor: Colors.white),
          icon: const Icon(Icons.arrow_back_rounded),
          label: Text(tr('Retornar'),
              style: TextStyle(fontWeight: FontWeight.w800)),
        ),
        titleSpacing: 0,
        title:
            Text(trv(titulo), style: const TextStyle(fontWeight: FontWeight.w900)),
        flexibleSpace: DecoratedBox(
          decoration: BoxDecoration(gradient: LinearGradient(colors: cores)),
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            itemCount: secoes.length + 1,
            itemBuilder: (context, i) {
              if (i == 0) return _abertura(context);
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _cardSecao(context, i, secoes[i - 1]),
              );
            },
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: SizedBox(
          height: 52,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              gradient: LinearGradient(colors: cores),
              boxShadow: [
                BoxShadow(
                    color: c0.withValues(alpha: 0.3),
                    blurRadius: 12,
                    offset: const Offset(0, 5)),
              ],
            ),
            child: TextButton.icon(
              key: const ValueKey('documento_legal_retornar_rodape'),
              onPressed: () => _voltar(context),
              style: TextButton.styleFrom(
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16)),
                textStyle:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
              ),
              icon: const Icon(Icons.arrow_back_rounded),
              label: Text(tr('Retornar')),
            ),
          ),
        ),
      ),
    );
  }

  Widget _abertura(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: cores,
        ),
        boxShadow: [
          BoxShadow(
              color: cores.first.withValues(alpha: 0.3),
              blurRadius: 16,
              offset: const Offset(0, 6)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Image.asset('assets/images/icon_no_bg.png', width: 52, height: 52, fit: BoxFit.contain),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(icone, color: Colors.white, size: 20),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(trv(titulo),
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 20,
                                  fontWeight: FontWeight.w900)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 3),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(trv(atualizacao),
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800)),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(trv(introducao),
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  height: 1.5,
                  fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  Widget _cardSecao(BuildContext context, int n, SecaoLegal s) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: context.appSurface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: s.cor.withValues(alpha: 0.22)),
        boxShadow: [
          BoxShadow(
              color: s.cor.withValues(alpha: 0.06),
              blurRadius: 10,
              offset: const Offset(0, 3)),
        ],
      ),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          border: Border(left: BorderSide(color: s.cor, width: 5)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: [
                      s.cor,
                      Color.lerp(s.cor, Colors.black, 0.25)!
                    ]),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(s.icone, color: Colors.white, size: 20),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(trv(s.titulo),
                      style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                          color: context.appTextPrimary)),
                ),
              ],
            ),
            const SizedBox(height: 10),
            for (final p in s.paragrafos)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(trv(p),
                    style: TextStyle(
                        fontSize: 14,
                        height: 1.55,
                        color: context.appTextPrimary)),
              ),
          ],
        ),
      ),
    );
  }
}
