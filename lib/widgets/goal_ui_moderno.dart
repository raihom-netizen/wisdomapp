import 'package:flutter/material.dart';

import '../services/compartilhar_item_service.dart';
import '../theme/app_colors.dart';
import '../theme/theme_context.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// Peças visuais do módulo Objetivos (padrão Controle Total, cores WISDOMAPP):
/// tela cheia com «Retornar» no topo, rodapé Cancelar/Gravar, botões de ação
/// coloridos e confirmação de exclusão moderna.

/// Azul-marinho e dourado da marca nas faixas principais do módulo.
const Color kGoalNavy = AppColors.deepBlue;
const Color kGoalNavyDeep = AppColors.deepBlueDark;
const Color kGoalDourado = kCompartilharDourado;

/// Abre [builder] em PRÉVIA TELA CHEIA (rota própria; o voltar do sistema
/// funciona).
Future<T?> abrirGoalTelaCheia<T>(
  BuildContext context,
  WidgetBuilder builder,
) {
  return Navigator.of(context).push<T>(
    MaterialPageRoute<T>(fullscreenDialog: true, builder: builder),
  );
}

/// Tela cheia padrão do módulo: cabeçalho em degradê com «Retornar», corpo
/// rolável e rodapé fixo opcional.
class GoalTelaCheia extends StatelessWidget {
  const GoalTelaCheia({
    super.key,
    required this.titulo,
    required this.icone,
    required this.children,
    this.subtitulo,
    this.cor = kGoalNavy,
    this.rodape,
    this.trailing,
    this.maxWidth = 760,
  });

  final String titulo;
  final String? subtitulo;
  final IconData icone;
  final Color cor;
  final List<Widget> children;
  final Widget? rodape;
  final Widget? trailing;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.appScaffold,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PreviaCabecalho(
            titulo: trv(titulo),
            subtitulo: trvN(subtitulo),
            icone: icone,
            cor: cor,
            topo: MediaQuery.paddingOf(context).top,
            trailing: trailing,
          ),
          Expanded(
            child: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: maxWidth),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: children,
                  ),
                ),
              ),
            ),
          ),
          if (rodape != null) rodape!,
        ],
      ),
    );
  }
}

/// Rodapé fixo «Cancelar · [principal]» das telas cheias do módulo.
class GoalRodapeAcoes extends StatelessWidget {
  const GoalRodapeAcoes({
    super.key,
    required this.rotuloPrincipal,
    required this.onPrincipal,
    this.iconePrincipal = Icons.check_rounded,
    this.cores = const [kGoalNavy, kGoalNavyDeep],
    this.onCancelar,
    this.salvando = false,
  });

  final String rotuloPrincipal;
  final IconData iconePrincipal;
  final VoidCallback? onPrincipal;
  final VoidCallback? onCancelar;
  final List<Color> cores;
  final bool salvando;

  @override
  Widget build(BuildContext context) {
    final dark = context.isDarkMode;
    return Container(
      padding: EdgeInsets.fromLTRB(
          16, 12, 16, 12 + MediaQuery.paddingOf(context).bottom),
      decoration: BoxDecoration(
        color: dark ? context.appDarkModuleSurface : Colors.white,
        border: Border(top: BorderSide(color: context.appBorderSubtle)),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: salvando
                      ? null
                      : (onCancelar ?? () => Navigator.of(context).maybePop()),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(50),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                  ),
                  child: Text(tr('Cancelar'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontWeight: FontWeight.w800)),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: GoalBotaoDegrade(
                  cores: cores,
                  icone: iconePrincipal,
                  rotulo: rotuloPrincipal,
                  onTap: salvando ? null : onPrincipal,
                  carregando: salvando,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Botão principal em degradê (Gravar / Criar meta / Depositar…).
class GoalBotaoDegrade extends StatelessWidget {
  const GoalBotaoDegrade({
    super.key,
    required this.cores,
    required this.icone,
    required this.rotulo,
    required this.onTap,
    this.carregando = false,
  });

  final List<Color> cores;
  final IconData icone;
  final String rotulo;
  final VoidCallback? onTap;
  final bool carregando;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: onTap == null && !carregando ? 0.55 : 1,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: cores),
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: cores.first.withValues(alpha: 0.35),
              blurRadius: 14,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(16),
            child: SizedBox(
              height: 50,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (carregando)
                      const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                      )
                    else
                      Icon(icone, color: Colors.white, size: 20),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        trv(rotulo),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 15,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Botão de ação colorido e arredondado (Editar, Compartilhar, Resgatar,
/// Excluir…) para usar sobre o card em degradê da meta: pílula branca com
/// ícone num círculo colorido e o rótulo embaixo.
class GoalAcaoBotao extends StatelessWidget {
  const GoalAcaoBotao({
    super.key,
    required this.icone,
    required this.rotulo,
    required this.cor,
    required this.onTap,
  });

  final IconData icone;
  final String rotulo;
  final Color cor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.94),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [cor, Color.lerp(cor, Colors.black, 0.22)!],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  shape: BoxShape.circle,
                ),
                child: Icon(icone, color: Colors.white, size: 17),
              ),
              const SizedBox(height: 4),
              Text(
                trv(rotulo),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w900,
                  color: Color.lerp(cor, Colors.black, 0.25),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Confirmação de exclusão moderna: faixa vermelha em degradê com ícone,
/// mensagem, opções extras ([extras], com o `setState` do diálogo) e botões
/// «Cancelar» / «Excluir».
Future<bool> confirmarExclusaoGoal(
  BuildContext context, {
  required String titulo,
  required String mensagem,
  String rotuloExcluir = 'Excluir',
  IconData icone = Icons.delete_forever_rounded,
  List<Widget> Function(BuildContext ctx, StateSetter setDlg)? extras,
}) async {
  const vermelho = AppColors.error;
  const vermelhoFundo = Color(0xFF991B1B);
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDlg) {
        final dark = ctx.isDarkMode;
        return Dialog(
          clipBehavior: Clip.antiAlias,
          backgroundColor: dark ? ctx.appSurface : Colors.white,
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      colors: [vermelho, vermelhoFundo],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 46,
                        height: 46,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                              color: Colors.white.withValues(alpha: 0.4)),
                        ),
                        child: Icon(icone, color: Colors.white, size: 26),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          trv(titulo),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w900,
                            fontSize: 18,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          trv(mensagem),
                          style: TextStyle(
                            fontSize: 14,
                            height: 1.4,
                            fontWeight: FontWeight.w600,
                            color: ctx.appTextPrimary,
                          ),
                        ),
                        if (extras != null) ...extras(ctx, setDlg),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size.fromHeight(48),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14)),
                          ),
                          child: Text(tr('Cancelar'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontWeight: FontWeight.w800)),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: GoalBotaoDegrade(
                          cores: const [vermelho, vermelhoFundo],
                          icone: Icons.delete_outline_rounded,
                          rotulo: rotuloExcluir,
                          onTap: () => Navigator.pop(ctx, true),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
  return ok == true;
}

/// Bloco colorido de seção (borda/tinta da cor do assunto).
Widget goalSecaoCard(
  BuildContext context, {
  required Widget child,
  required Color cor,
  EdgeInsets padding = const EdgeInsets.all(14),
}) {
  final dark = context.isDarkMode;
  return Container(
    padding: padding,
    decoration: BoxDecoration(
      color: context.appAccentSurface(cor, darkAlpha: 0.12, lightAlpha: 0.05),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: cor.withValues(alpha: dark ? 0.40 : 0.22)),
    ),
    child: child,
  );
}
