import 'package:flutter/material.dart';

/// Módulo aberto dentro do [HomeShell] (rodapé fixo: ícones + versículo).
bool isHomeShellEmbeddedModule({
  ScrollController? shellScrollController,
  Object? onNavigateTo,
}) =>
    shellScrollController != null || onNavigateTo != null;

/// [SafeArea] inferior: no shell o rodapé já reserva o inset do dispositivo.
bool homeShellSafeAreaBottom({required bool embeddedInHomeShell}) =>
    !embeddedInHomeShell;

/// Folga no FIM das listas dos módulos do shell para os botões flutuantes do
/// canto direito: o Raio ⚡ (58 px, ~96–154 px acima do topo do rodapé) e o
/// botão verde «voltar ao topo» (~12–60 px). Sem ela o último item (ex.: a
/// lixeira no «Resumo do dia» da Agenda) ficava embaixo do Raio sem como
/// rolar mais.
const double kShellBotoesFlutuantesFolga = 164;

/// Padding inferior de scroll/lista — **não** somar [MediaQuery.padding.bottom] no shell.
/// No shell soma [kShellBotoesFlutuantesFolga] (Raio + subir ao topo).
double homeShellScrollBottomPadding(
  BuildContext context, {
  required bool embeddedInHomeShell,
  double tail = 8,
}) {
  if (embeddedInHomeShell) return tail + kShellBotoesFlutuantesFolga;
  return tail + MediaQuery.paddingOf(context).bottom;
}

/// Espaço para FAB acima do rodapé do shell (sem safe area duplicada).
double homeShellFabScrollTail(
  BuildContext context, {
  required bool embeddedInHomeShell,
  double fabClearance = 72,
}) {
  if (embeddedInHomeShell) {
    return fabClearance < kShellBotoesFlutuantesFolga
        ? kShellBotoesFlutuantesFolga
        : fabClearance;
  }
  return fabClearance + MediaQuery.paddingOf(context).bottom;
}
