import 'package:flutter/widgets.dart';

import 'alteracoes_sync_service.dart';

/// Tela de módulo que se atualiza SOZINHA quando outro aparelho (ou o
/// servidor: Open Finance, Mercado Pago, sub-login…) cria, edita, exclui,
/// bloqueia ou libera algo (dono, 07/12/2026).
///
/// Uso: `class _XState extends State<X> with RecarregaComAlteracoes<X>` e
/// implementar [colecoesQueRecarregam] + [recarregarPorAlteracaoRemota].
/// O [AlteracoesSyncService] já limpou a memória do módulo antes de avisar;
/// aqui só se pede a releitura do servidor.
///
/// Só para telas que leem uma vez (`get`/Future + cache). Tela que já escuta
/// a coleção ao vivo NÃO precisa — e nunca criar uma escuta `snapshots()` por
/// tela só para isto: ela custa a lista inteira.
mixin RecarregaComAlteracoes<T extends StatefulWidget> on State<T> {
  /// Coleções de `users/{uid}` que esta tela mostra (ex.: `{'fixed_expenses'}`).
  /// Para um documento de configuração use `settings/<id>`.
  Set<String> get colecoesQueRecarregam;

  /// Relê os dados do servidor (sem voltar ao topo, se possível).
  void recarregarPorAlteracaoRemota();

  void _aoAlterar() {
    if (!mounted) return;
    if (!AlteracoesSyncService.mexeuEm(colecoesQueRecarregam)) return;
    recarregarPorAlteracaoRemota();
  }

  @override
  void initState() {
    super.initState();
    AlteracoesSyncService.revisao.addListener(_aoAlterar);
  }

  @override
  void dispose() {
    AlteracoesSyncService.revisao.removeListener(_aoAlterar);
    super.dispose();
  }
}
