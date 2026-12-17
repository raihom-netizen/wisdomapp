import 'package:flutter/material.dart' as m;
import 'package:flutter/material.dart'
    show
        Alignment,
        AnimationController,
        AnimationStyle,
        BoxConstraints,
        BuildContext,
        Clip,
        Color,
        Colors,
        Column,
        CrossAxisAlignment,
        EdgeInsets,
        Flexible,
        FontWeight,
        Icon,
        Icons,
        MainAxisSize,
        Navigator,
        Offset,
        Padding,
        RouteSettings,
        ShapeBorder,
        Size,
        Text,
        TextStyle,
        Theme,
        ValueKey,
        Widget,
        WidgetBuilder;
import 'package:controle_total_premium/l10n/traducoes.dart';

/// Mesma assinatura do `showModalBottomSheet` do Flutter, com o botão **Voltar**
/// no topo: nem todo mundo sabe que a janela fecha arrastando ou tocando fora.
///
/// As telas importam o Material com `hide showModalBottomSheet` e usam este, como
/// já é feito com `showDatePicker`. Sheet com o botão próprio passa [comVoltar]
/// `false`.
Future<T?> showModalBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  Color? backgroundColor,
  String? barrierLabel,
  double? elevation,
  ShapeBorder? shape,
  Clip? clipBehavior,
  BoxConstraints? constraints,
  Color? barrierColor,
  bool isScrollControlled = false,
  double scrollControlDisabledMaxHeightRatio = 9.0 / 16.0,
  bool useRootNavigator = false,
  bool isDismissible = true,
  bool enableDrag = true,
  bool? showDragHandle,
  bool useSafeArea = false,
  RouteSettings? routeSettings,
  AnimationController? transitionAnimationController,
  Offset? anchorPoint,
  AnimationStyle? sheetAnimationStyle,
  bool? requestFocus,
  bool comVoltar = true,
}) {
  return m.showModalBottomSheet<T>(
    context: context,
    builder: comVoltar ? (ctx) => SheetComVoltar(child: builder(ctx)) : builder,
    backgroundColor: backgroundColor,
    barrierLabel: barrierLabel,
    elevation: elevation,
    shape: shape,
    clipBehavior: clipBehavior,
    constraints: constraints,
    barrierColor: barrierColor,
    isScrollControlled: isScrollControlled,
    scrollControlDisabledMaxHeightRatio: scrollControlDisabledMaxHeightRatio,
    useRootNavigator: useRootNavigator,
    isDismissible: isDismissible,
    enableDrag: enableDrag,
    showDragHandle: showDragHandle,
    useSafeArea: useSafeArea,
    routeSettings: routeSettings,
    transitionAnimationController: transitionAnimationController,
    anchorPoint: anchorPoint,
    sheetAnimationStyle: sheetAnimationStyle,
    requestFocus: requestFocus,
  );
}

/// Botão com fundo próprio: há sheets de fundo transparente, e ele não pode sumir.
class SheetComVoltar extends m.StatelessWidget {
  const SheetComVoltar({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final cores = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        m.Align(
          alignment: Alignment.centerLeft,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 2),
            child: m.TextButton.icon(
              key: const ValueKey('sheet_voltar'),
              style: m.TextButton.styleFrom(
                backgroundColor: cores.surfaceContainerHighest,
                foregroundColor: cores.onSurface,
                minimumSize: const Size(48, 40),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                disabledBackgroundColor: Colors.transparent,
              ),
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const Icon(Icons.arrow_back_rounded, size: 20),
              label: Text(tr('Voltar'), style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ),
        ),
        Flexible(child: child),
      ],
    );
  }
}
