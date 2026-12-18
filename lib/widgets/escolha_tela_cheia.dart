import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/compartilhar_item_service.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// Uma opção da escolha em tela cheia.
class EscolhaOpcao<T> {
  const EscolhaOpcao({
    required this.valor,
    required this.titulo,
    required this.icone,
    required this.cor,
    this.subtitulo = '',
    this.destaque = false,
  });

  final T valor;
  final String titulo;
  final String subtitulo;
  final IconData icone;
  final Color cor;

  /// Opção principal (cartão cheio, em degradê).
  final bool destaque;
}

/// Escolha em TELA CHEIA (padrão Controle Total) no lugar do diálogo simples:
/// cabeçalho colorido com «Retornar» no topo, explicação clara e uma opção
/// por cartão colorido, com ícone. «Retornar» devolve `null` (= cancelar).
Future<T?> mostrarEscolhaTelaCheia<T>(
  BuildContext context, {
  required String titulo,
  required List<EscolhaOpcao<T>> opcoes,
  String? subtitulo,
  String? mensagem,
  String? rodape,
  IconData icone = Icons.help_outline_rounded,
  Color cor = kCompartilharNavy,
}) {
  return Navigator.of(context, rootNavigator: true).push<T>(
    MaterialPageRoute<T>(
      fullscreenDialog: true,
      builder: (_) => _EscolhaTelaCheia<T>(
        titulo: titulo,
        subtitulo: subtitulo,
        mensagem: mensagem,
        rodape: rodape,
        icone: icone,
        cor: cor,
        opcoes: opcoes,
      ),
    ),
  );
}

/// Confirmação clara em tela cheia (Excluir / Cancelar). `true` = confirmou.
Future<bool> confirmarTelaCheia(
  BuildContext context, {
  required String titulo,
  required String mensagem,
  String rotuloConfirmar = 'Excluir',
  String subConfirmar = '',
  IconData iconeConfirmar = Icons.delete_outline_rounded,
  Color cor = const Color(0xFFB91C1C),
  IconData icone = Icons.delete_outline_rounded,
  String? rodape,
}) async {
  final r = await mostrarEscolhaTelaCheia<bool>(
    context,
    titulo: trv(titulo),
    mensagem: trv(mensagem),
    rodape: rodape,
    icone: icone,
    cor: cor,
    opcoes: [
      EscolhaOpcao(
        valor: true,
        titulo: trv(rotuloConfirmar),
        subtitulo: trv(subConfirmar),
        icone: iconeConfirmar,
        cor: cor,
        destaque: true,
      ),
      EscolhaOpcao(
        valor: false,
        titulo: tr('Cancelar'),
        subtitulo: tr('Não mudar nada'),
        icone: Icons.close_rounded,
        cor: Color(0xFF475569),
      ),
    ],
  );
  return r == true;
}

class _EscolhaTelaCheia<T> extends StatelessWidget {
  const _EscolhaTelaCheia({
    required this.titulo,
    required this.opcoes,
    required this.icone,
    required this.cor,
    this.subtitulo,
    this.mensagem,
    this.rodape,
  });

  final String titulo;
  final String? subtitulo;
  final String? mensagem;
  final String? rodape;
  final IconData icone;
  final Color cor;
  final List<EscolhaOpcao<T>> opcoes;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final topo = MediaQuery.paddingOf(context).top;
    final cartao = dark ? const Color(0xFF111827) : Colors.white;
    final texto = dark ? const Color(0xFFE5E7EB) : const Color(0xFF0F172A);
    final sec = dark ? const Color(0xFF9CA3AF) : const Color(0xFF475569);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: dark ? const Color(0xFF0B1220) : const Color(0xFFEFF2F7),
        body: ListView(
          padding: EdgeInsets.zero,
          children: [
            PreviaCabecalho(
              titulo: trv(titulo),
              subtitulo: trvN(subtitulo),
              icone: icone,
              cor: cor,
              topo: topo,
            ),
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 16, 14, 28),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if ((mensagem ?? '').isNotEmpty) ...[
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: cartao,
                            borderRadius: BorderRadius.circular(18),
                            border: Border(left: BorderSide(color: cor, width: 5)),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.06),
                                blurRadius: 12,
                                offset: const Offset(0, 3),
                              ),
                            ],
                          ),
                          child: Text(
                            trv(mensagem!),
                            style: TextStyle(
                                fontSize: 14.5,
                                height: 1.45,
                                fontWeight: FontWeight.w600,
                                color: texto),
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],
                      for (final o in opcoes) ...[
                        _opcao(context, o, cartao, texto, sec),
                        const SizedBox(height: 10),
                      ],
                      if ((rodape ?? '').isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(Icons.info_outline_rounded, size: 16, color: sec),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  trv(rodape!),
                                  style: TextStyle(
                                      fontSize: 12,
                                      height: 1.35,
                                      fontWeight: FontWeight.w600,
                                      color: sec),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _opcao(BuildContext context, EscolhaOpcao<T> o, Color cartao,
      Color texto, Color sec) {
    final cheio = o.destaque;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => Navigator.of(context).pop<T>(o.valor),
        child: Ink(
          padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
          decoration: BoxDecoration(
            gradient: cheio
                ? LinearGradient(
                    colors: [o.cor, Color.lerp(o.cor, Colors.white, 0.18)!],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  )
                : LinearGradient(colors: [cartao, o.cor.withValues(alpha: 0.07)]),
            borderRadius: BorderRadius.circular(18),
            border: cheio ? null : Border.all(color: o.cor.withValues(alpha: 0.35)),
            boxShadow: [
              BoxShadow(
                color: o.cor.withValues(alpha: cheio ? 0.32 : 0.12),
                blurRadius: 12,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: cheio ? Colors.white.withValues(alpha: 0.2) : o.cor,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(o.icone, color: Colors.white, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      trv(o.titulo),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w900,
                          color: cheio ? Colors.white : texto),
                    ),
                    if (o.subtitulo.isNotEmpty)
                      Text(
                        trv(o.subtitulo),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 12.5,
                            height: 1.3,
                            fontWeight: FontWeight.w600,
                            color: cheio
                                ? Colors.white.withValues(alpha: 0.9)
                                : sec),
                      ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded,
                  color: cheio ? Colors.white : o.cor),
            ],
          ),
        ),
      ),
    );
  }
}
