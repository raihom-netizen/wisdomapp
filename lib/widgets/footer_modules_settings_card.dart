import 'package:flutter/material.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';
import 'package:flutter/services.dart';

import '../services/footer_visible_modules_service.dart';
import '../theme/app_colors.dart';
import 'modern_module_ui.dart';

/// Card em Configurações: ORDEM e VISIBILIDADE dos atalhos do rodapé.
///
/// Arrastar (pela alça ☰ ou segurando a linha) muda a ordem; tocar mostra ou
/// esconde. Início é fixo no começo. Vem tudo marcado e na ordem padrão —
/// quem não mexer continua igual. Nada é apagado: o módulo segue no menu ☰.
/// A escolha vale para a conta (Firestore) em Android, iPhone e Web.
class FooterModulesSettingsCard extends StatefulWidget {
  const FooterModulesSettingsCard({
    super.key,
    required this.uid,
    required this.blocked,
  });

  final String uid;
  final bool blocked;

  @override
  State<FooterModulesSettingsCard> createState() => _FooterModulesSettingsCardState();
}

class _FooterModulesSettingsCardState extends State<FooterModulesSettingsCard> {
  Set<int> _ocultos = <int>{};
  List<int> _ordemSalva = <int>[];
  bool _carregando = true;
  bool _salvando = false;

  @override
  void initState() {
    super.initState();
    _ocultos = FooterVisibleModulesService.hiddenSync(widget.uid);
    _ordemSalva = FooterVisibleModulesService.orderSync(widget.uid);
    FooterVisibleModulesService.load(widget.uid).then((v) {
      if (!mounted) return;
      setState(() {
        _ocultos = v;
        _ordemSalva = FooterVisibleModulesService.orderSync(widget.uid);
        _carregando = false;
      });
    });
  }

  List<int> get _ordemCompleta =>
      FooterVisibleModulesService.ordered(kDefaultFooterModuleOrder, _ordemSalva);

  /// O que aparece na lista (Início fica fora: é fixo).
  List<int> get _moveis =>
      _ordemCompleta.where((i) => i != kFooterInicioIndex).toList();

  int get _totalLista => _moveis.length + 1;
  int get _visiveis => 1 + _moveis.where((i) => !_ocultos.contains(i)).length;

  bool get _ordemPadrao {
    final padrao = kDefaultFooterModuleOrder;
    final atual = _ordemCompleta;
    if (padrao.length != atual.length) return false;
    for (var k = 0; k < padrao.length; k++) {
      if (padrao[k] != atual[k]) return false;
    }
    return true;
  }

  void _aviso(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(trv(msg)), behavior: SnackBarBehavior.floating),
    );
  }

  Future<void> _alternar(int index) async {
    if (widget.blocked || _salvando) return;
    final novo = Set<int>.from(_ocultos);
    if (!novo.remove(index)) novo.add(index);
    if (_moveis.where((i) => !novo.contains(i)).isEmpty) {
      _aviso('Deixe pelo menos um atalho além do Início.');
      return;
    }
    HapticFeedback.selectionClick();
    setState(() {
      _ocultos = novo;
      _salvando = true;
    });
    try {
      await FooterVisibleModulesService.save(widget.uid, novo);
    } catch (_) {
      if (mounted) _aviso('Não foi possível salvar. Tente de novo.');
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  Future<void> _reordenar(int oldIndex, int newIndex) async {
    if (widget.blocked) return;
    final lista = List<int>.from(_moveis);
    if (oldIndex < 0 || oldIndex >= lista.length) return;
    final item = lista.removeAt(oldIndex);
    lista.insert(newIndex.clamp(0, lista.length), item);

    final completa = <int>[kFooterInicioIndex, ...lista];
    HapticFeedback.lightImpact();
    setState(() {
      _ordemSalva = completa;
      _salvando = true;
    });
    try {
      await FooterVisibleModulesService.saveOrder(widget.uid, completa);
    } catch (_) {
      if (mounted) _aviso('Não foi possível salvar a ordem. Tente de novo.');
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  Future<void> _restaurarPadrao() async {
    if (widget.blocked || _salvando) return;
    if (_ordemPadrao && _ocultos.isEmpty) {
      _aviso('O rodapé já está no padrão WISDOMAPP.');
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.settings_backup_restore_rounded),
        title: Text(tr('Restaurar padrão WISDOMAPP?')),
        content: Text(
          tr('O rodapé volta para a ordem original do app e todos os atalhos ficam marcados de novo.'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Cancelar'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Restaurar'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() {
      _ordemSalva = <int>[];
      _ocultos = <int>{};
      _salvando = true;
    });
    try {
      await FooterVisibleModulesService.saveOrder(widget.uid, const <int>[]);
      await FooterVisibleModulesService.save(widget.uid, <int>{});
      if (mounted) _aviso('Pronto: padrão WISDOMAPP restaurado — ordem original e todos os atalhos marcados.');
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  Widget _linha(int index, {required int posicao, required bool fixo}) {
    final meta = kFooterModuleMeta[index];
    if (meta == null) return const SizedBox.shrink();
    final marcado = fixo || !_ocultos.contains(index);
    final conteudo = AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(4, 4, 8, 4),
      decoration: BoxDecoration(
        color: marcado
            ? meta.accent.withValues(alpha: 0.10)
            : ModernModuleUI.cardBg(context).withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: marcado ? meta.accent.withValues(alpha: 0.5) : ModernModuleUI.subtleBorder(context),
          width: marcado ? 1.3 : 1,
        ),
      ),
      child: Row(
        children: [
          // Alça: arrasta na hora (no restante da linha é toque longo).
          SizedBox(
            width: 40,
            height: 40,
            child: fixo
                ? Icon(Icons.push_pin_rounded, size: 18, color: ModernModuleUI.onSurfaceMuted(context))
                : ReorderableDragStartListener(
                    index: posicao,
                    enabled: !widget.blocked,
                    child: Icon(Icons.drag_indicator_rounded, color: ModernModuleUI.onSurfaceMuted(context)),
                  ),
          ),
          Container(
            width: 22,
            height: 22,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: marcado ? meta.accent : ModernModuleUI.subtleBorder(context),
              shape: BoxShape.circle,
            ),
            child: Text(
              trv('${fixo ? 1 : posicao + 2}'),
              style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w900),
            ),
          ),
          const SizedBox(width: 8),
          Icon(meta.icon, size: 19, color: marcado ? meta.accent : ModernModuleUI.onSurfaceMuted(context)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              tr(meta.label),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 13.5,
                color: marcado ? ModernModuleUI.onSurface(context) : ModernModuleUI.onSurfaceMuted(context),
                decoration: marcado ? null : TextDecoration.lineThrough,
              ),
            ),
          ),
          if (fixo)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text('fixo', style: TextStyle(fontSize: 11.5, color: ModernModuleUI.onSurfaceMuted(context))),
            )
          else
            Transform.scale(
              scale: 0.85,
              child: Switch.adaptive(
                value: marcado,
                activeTrackColor: meta.accent,
                onChanged: widget.blocked || _salvando ? null : (_) => _alternar(index),
              ),
            ),
        ],
      ),
    );
    if (fixo) return conteudo;
    return ReorderableDelayedDragStartListener(
      key: ValueKey('rodape_$index'),
      index: posicao,
      enabled: !widget.blocked,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: widget.blocked || _salvando ? null : () => _alternar(index),
          child: conteudo,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final moveis = _moveis;

    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: AppColors.primary.withValues(alpha: 0.18)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                ModernModuleUI.iconBadge(
                  icon: Icons.dashboard_customize_rounded,
                  gradient: const [Color(0xFF1E3A8A), Color(0xFF38BDF8)],
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('Atalhos do rodapé'),
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 15.5,
                          color: ModernModuleUI.onSurface(context),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        trv(_carregando ? tr('Carregando…') : tr('{0} de {1} aparecendo na barra', [_visiveis, _totalLista])),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: ModernModuleUI.onSurfaceMuted(context),
                        ),
                      ),
                    ],
                  ),
                ),
                if (_salvando)
                  const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2)),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.07),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.primary.withValues(alpha: 0.2)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.swap_vert_rounded, size: 20, color: AppColors.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      tr('Arraste para mudar a ordem do rodapé: segure a alça ⋮⋮ (ou a linha) e solte na posição '
                      'desejada. Use a chave para mostrar ou esconder o atalho. Início é fixo. '
                      'Nada é apagado: o módulo continua no menu ☰.'),
                      style: TextStyle(fontSize: 12, height: 1.35, color: ModernModuleUI.onSurface(context)),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            _linha(kFooterInicioIndex, posicao: -1, fixo: true),
            ReorderableListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              padding: EdgeInsets.zero,
              itemCount: moveis.length,
              onReorderItem: _reordenar,
              proxyDecorator: (child, index, animation) => Material(
                elevation: 6,
                color: Colors.transparent,
                shadowColor: Colors.black26,
                borderRadius: BorderRadius.circular(14),
                child: child,
              ),
              itemBuilder: (context, k) => _linha(moveis[k], posicao: k, fixo: false),
            ),
            const SizedBox(height: 6),
            // Sempre visível: volta a ordem original do app e marca tudo.
            OutlinedButton.icon(
              onPressed: widget.blocked || _salvando ? null : _restaurarPadrao,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(46),
                foregroundColor: AppColors.primary,
                side: BorderSide(color: AppColors.primary.withValues(alpha: 0.45)),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              icon: const Icon(Icons.settings_backup_restore_rounded, size: 20),
              label: Text(
                trv(_ordemPadrao && _ocultos.isEmpty
                    ? tr('Padrão WISDOMAPP (em uso)')
                    : tr('Restaurar padrão WISDOMAPP')),
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
