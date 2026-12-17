import 'package:flutter/material.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

import '../theme/app_colors.dart';
import '../theme/theme_context.dart';

/// Ações padrão dos cards/linhas do app inteiro (ver, editar, excluir…).
///
/// Visual único: ícone Material arredondado dentro de um círculo colorido
/// suave (40 px de toque), cor fixa por ação — o mesmo de Anotações/Links e
/// da Frota. Ícone Material (e não emoji) porque emoji depende da fonte do
/// aparelho/navegador e some no site e em alguns Android.
///
/// Uso:
/// ```dart
/// LinhaAcoesCard(children: [
///   AcaoCard.ver(onPressed: () => abrir(item)),
///   AcaoCard.editar(onPressed: () => editar(item)),
///   AcaoCard.excluir(onPressed: () => excluir(item)),
/// ])
/// ```
class AcaoCardCores {
  AcaoCardCores._();

  static const Color ver = Color(0xFF0284C7);
  static const Color editar = Color(0xFF7C3AED);
  static const Color excluir = AppColors.error;
  static const Color copiar = Color(0xFF475569);
  static const Color compartilhar = Color(0xFF16A34A);
  static const Color duplicar = Color(0xFF0D9488);
  static const Color whatsapp = Color(0xFF25D366);
  static const Color pdf = Color(0xFFDC2626);
  static const Color restaurar = Color(0xFF16A34A);
  static const Color pessoa = Color(0xFFEA580C);
  static const Color baixar = Color(0xFF2563EB);
  static const Color mais = Color(0xFF64748B);
  static const Color anexar = Color(0xFFD97706);
}

class AcaoCard extends StatelessWidget {
  /// Ação livre (ícone/cor próprios), no mesmo visual das demais.
  const AcaoCard({
    super.key,
    required this.icone,
    required this.cor,
    required this.dica,
    required this.onPressed,
    this.tamanho = 40,
    this.tamanhoIcone,
  });

  const AcaoCard.ver({
    super.key,
    required this.onPressed,
    this.dica = 'Ver detalhes',
    this.tamanho = 40,
    this.tamanhoIcone,
  })  : icone = Icons.visibility_rounded,
        cor = AcaoCardCores.ver;

  const AcaoCard.editar({
    super.key,
    required this.onPressed,
    this.dica = 'Editar',
    this.tamanho = 40,
    this.tamanhoIcone,
  })  : icone = Icons.edit_rounded,
        cor = AcaoCardCores.editar;

  const AcaoCard.excluir({
    super.key,
    required this.onPressed,
    this.dica = 'Excluir',
    this.tamanho = 40,
    this.tamanhoIcone,
  })  : icone = Icons.delete_outline_rounded,
        cor = AcaoCardCores.excluir;

  const AcaoCard.copiar({
    super.key,
    required this.onPressed,
    this.dica = 'Copiar',
    this.tamanho = 40,
    this.tamanhoIcone,
  })  : icone = Icons.copy_rounded,
        cor = AcaoCardCores.copiar;

  const AcaoCard.compartilhar({
    super.key,
    required this.onPressed,
    this.dica = 'Compartilhar',
    this.tamanho = 40,
    this.tamanhoIcone,
  })  : icone = Icons.share_rounded,
        cor = AcaoCardCores.compartilhar;

  const AcaoCard.duplicar({
    super.key,
    required this.onPressed,
    this.dica = 'Duplicar',
    this.tamanho = 40,
    this.tamanhoIcone,
  })  : icone = Icons.control_point_duplicate_rounded,
        cor = AcaoCardCores.duplicar;

  const AcaoCard.whatsapp({
    super.key,
    required this.onPressed,
    this.dica = 'Enviar pelo WhatsApp',
    this.tamanho = 40,
    this.tamanhoIcone,
  })  : icone = Icons.chat_rounded,
        cor = AcaoCardCores.whatsapp;

  const AcaoCard.pdf({
    super.key,
    required this.onPressed,
    this.dica = 'Gerar PDF',
    this.tamanho = 40,
    this.tamanhoIcone,
  })  : icone = Icons.picture_as_pdf_rounded,
        cor = AcaoCardCores.pdf;

  const AcaoCard.restaurar({
    super.key,
    required this.onPressed,
    this.dica = 'Restaurar',
    this.tamanho = 40,
    this.tamanhoIcone,
  })  : icone = Icons.restore_rounded,
        cor = AcaoCardCores.restaurar;

  const AcaoCard.pessoa({
    super.key,
    required this.onPressed,
    this.dica = 'Vincular pessoa',
    this.tamanho = 40,
    this.tamanhoIcone,
  })  : icone = Icons.person_rounded,
        cor = AcaoCardCores.pessoa;

  const AcaoCard.baixar({
    super.key,
    required this.onPressed,
    this.dica = 'Baixar',
    this.tamanho = 40,
    this.tamanhoIcone,
  })  : icone = Icons.download_rounded,
        cor = AcaoCardCores.baixar;

  const AcaoCard.anexar({
    super.key,
    required this.onPressed,
    this.dica = 'Anexar',
    this.tamanho = 40,
    this.tamanhoIcone,
  })  : icone = Icons.attach_file_rounded,
        cor = AcaoCardCores.anexar;

  const AcaoCard.mais({
    super.key,
    required this.onPressed,
    this.dica = 'Mais ações',
    this.tamanho = 40,
    this.tamanhoIcone,
  })  : icone = Icons.more_horiz_rounded,
        cor = AcaoCardCores.mais;

  final IconData icone;
  final Color cor;
  final String dica;

  /// `null` = desabilitado (fica apagado, sem toque).
  final VoidCallback? onPressed;

  /// Diâmetro do círculo (= área de toque). Padrão 40.
  final double tamanho;
  final double? tamanhoIcone;

  /// Cor do ícone já ajustada ao tema (mais clara no escuro para contraste).
  static Color corIcone(BuildContext context, Color cor) =>
      context.isDarkMode ? Color.lerp(cor, Colors.white, 0.28)! : cor;

  /// Estilo do círculo — também usado pelo [AcaoCardMenu].
  static ButtonStyle estilo(BuildContext context, Color cor, double tamanho) {
    final dark = context.isDarkMode;
    return IconButton.styleFrom(
      minimumSize: Size(tamanho, tamanho),
      fixedSize: Size(tamanho, tamanho),
      padding: EdgeInsets.zero,
      tapTargetSize: MaterialTapTargetSize.padded,
      shape: const CircleBorder(),
      backgroundColor: cor.withValues(alpha: dark ? 0.20 : 0.10),
      disabledBackgroundColor: cor.withValues(alpha: 0.05),
      hoverColor: cor.withValues(alpha: dark ? 0.30 : 0.18),
      highlightColor: cor.withValues(alpha: dark ? 0.38 : 0.26),
      focusColor: cor.withValues(alpha: 0.24),
    );
  }

  /// Visual moderno «3D» (dono, 07/12/2026): quadrado arredondado em degradê
  /// da cor, brilho de vidro em cima, borda clara, sombra colorida e ícone
  /// branco — o mesmo em todos os módulos e no painel admin.
  @override
  Widget build(BuildContext context) {
    final ativo = onPressed != null;
    final hsl = HSLColor.fromColor(cor);
    Color luz(double d) => hsl.withLightness((hsl.lightness + d).clamp(0.0, 1.0)).toColor();
    final lado = tamanho * 0.86;
    final raio = BorderRadius.circular(lado * 0.32);
    final caixa = Container(
      width: lado,
      height: lado,
      decoration: BoxDecoration(
        borderRadius: raio,
        gradient: LinearGradient(
          colors: ativo ? [luz(0.16), cor, luz(-0.12)] : [cor.withValues(alpha: 0.25), cor.withValues(alpha: 0.25)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        border: Border.all(color: Colors.white.withValues(alpha: 0.7), width: 1.1),
        boxShadow: ativo ? [BoxShadow(color: luz(-0.2).withValues(alpha: 0.40), blurRadius: 5, offset: const Offset(0, 2.5))] : null,
      ),
      child: Stack(alignment: Alignment.center, children: [
        Positioned(
          top: 1,
          left: 2.5,
          right: 2.5,
          height: lado * 0.42,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.vertical(top: Radius.circular(lado * 0.28), bottom: Radius.circular(lado * 0.5)),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.white.withValues(alpha: 0.45), Colors.white.withValues(alpha: 0.0)],
              ),
            ),
          ),
        ),
        Icon(
          icone,
          size: tamanhoIcone ?? (tamanho * 0.48).clamp(15.0, 22.0),
          color: Colors.white.withValues(alpha: ativo ? 1 : 0.7),
          shadows: const [Shadow(color: Color(0x55000000), blurRadius: 2, offset: Offset(0, 1))],
        ),
      ]),
    );
    return Tooltip(
      message: trv(dica),
      child: Semantics(
        button: true,
        label: trv(dica),
        // Toque na área inteira (≥ 40 px), não só no quadrado.
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(tamanho * 0.3),
            onTap: onPressed,
            child: SizedBox(width: tamanho, height: tamanho, child: Center(child: caixa)),
          ),
        ),
      ),
    );
  }
}

/// Menu ⋯ com o mesmo visual circular das ações (para as ações secundárias).
class AcaoCardMenu<T> extends StatelessWidget {
  const AcaoCardMenu({
    super.key,
    required this.itemBuilder,
    required this.onSelected,
    this.dica = 'Mais ações',
    this.tamanho = 40,
    this.icone = Icons.more_horiz_rounded,
  });

  final PopupMenuItemBuilder<T> itemBuilder;
  final PopupMenuItemSelected<T>? onSelected;
  final String dica;
  final double tamanho;
  final IconData icone;

  @override
  Widget build(BuildContext context) {
    const cor = AcaoCardCores.mais;
    return PopupMenuButton<T>(
      tooltip: tr(dica),
      itemBuilder: itemBuilder,
      onSelected: onSelected,
      style: AcaoCard.estilo(context, cor, tamanho),
      icon: Icon(icone,
          size: (tamanho * 0.52).clamp(16.0, 24.0),
          color: AcaoCard.corIcone(context, cor)),
    );
  }
}

/// Linha de ações à direita do card (espaçamento padrão de 4 px).
///
/// Não é `Expanded`: coloque o título num `Expanded` e esta linha ao lado,
/// ou numa linha própria (rodapé) para caber em 360 px.
class LinhaAcoesCard extends StatelessWidget {
  const LinhaAcoesCard({
    super.key,
    required this.children,
    this.espaco = 4,
    this.alinhamento = MainAxisAlignment.end,
  });

  final List<Widget> children;
  final double espaco;
  final MainAxisAlignment alinhamento;

  @override
  Widget build(BuildContext context) {
    final itens = <Widget>[];
    for (final w in children) {
      if (itens.isNotEmpty) itens.add(SizedBox(width: espaco));
      itens.add(w);
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: alinhamento,
      children: itens,
    );
  }
}

/// Item de menu padrão (ícone colorido + texto) para usar no ⋯.
class AcaoCardMenuItem extends StatelessWidget {
  const AcaoCardMenuItem(this.icone, this.texto, {super.key, this.cor});

  final IconData icone;
  final String texto;
  final Color? cor;

  @override
  Widget build(BuildContext context) {
    final c = cor == null ? context.appTextSecondary : AcaoCard.corIcone(context, cor!);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icone, size: 20, color: c),
      const SizedBox(width: 10),
      Flexible(child: Text(tr(texto), overflow: TextOverflow.ellipsis)),
    ]);
  }
}

/// Confirmação padrão de exclusão. Devolve `true` só se o usuário confirmar.
Future<bool> confirmarExclusaoPadrao(
  BuildContext context, {
  String titulo = 'Excluir?',
  String? mensagem,
  String rotuloConfirmar = 'Excluir',
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: const Icon(Icons.delete_outline_rounded, color: AppColors.error, size: 30),
      title: Text(tr(titulo), textAlign: TextAlign.center),
      content: mensagem == null ? null : Text(tr(mensagem)),
      actionsAlignment: MainAxisAlignment.spaceBetween,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(tr('Cancelar')),
        ),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: AppColors.error),
          onPressed: () => Navigator.of(ctx).pop(true),
          icon: const Icon(Icons.delete_outline_rounded, size: 18),
          label: Text(tr(rotuloConfirmar)),
        ),
      ],
    ),
  );
  return ok == true;
}

/// SnackBar padrão «Excluído — Desfazer» (some sozinho: `persist: false`).
void mostrarDesfazerExclusao(
  BuildContext context, {
  String mensagem = 'Excluído.',
  VoidCallback? onDesfazer,
}) {
  final m = ScaffoldMessenger.maybeOf(context);
  if (m == null) return;
  m.hideCurrentSnackBar();
  m.showSnackBar(
    SnackBar(
      persist: false,
      content: Text(tr(mensagem)),
      action: onDesfazer == null
          ? null
          : SnackBarAction(label: tr('Desfazer'), onPressed: onDesfazer),
    ),
  );
}
