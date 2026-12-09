import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../services/in_app_floating_message_service.dart';
import '../services/version_check_service.dart';
import 'ct_update_sheet.dart';
import 'floating_in_app_message_strip.dart';
import 'floating_version_update_strip.dart';

/// Faixas flutuantes no rodapé do shell: mensagem in-app (resumo / promo) + aviso de nova versão.
class FloatingShellBanners extends StatefulWidget {
  const FloatingShellBanners({super.key});

  @override
  State<FloatingShellBanners> createState() => _FloatingShellBannersState();
}

class _FloatingShellBannersState extends State<FloatingShellBanners> {
  // Para não reabrir a folha no mesmo release (abre 1x por versão/sessão).
  String? _folhaMostradaPara;

  @override
  void initState() {
    super.initState();
    VersionCheckService.forceUpdateNotifier.addListener(_talvezMostrarFolha);
    WidgetsBinding.instance
        .addPostFrameCallback((_) => _talvezMostrarFolha());
  }

  @override
  void dispose() {
    VersionCheckService.forceUpdateNotifier.removeListener(_talvezMostrarFolha);
    super.dispose();
  }

  void _talvezMostrarFolha() {
    if (kIsWeb) return;
    final v = VersionCheckService.pendingUpdateVersion;
    if (v == null || v == _folhaMostradaPara) return;
    _folhaMostradaPara = v;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      mostrarAvisoAtualizacaoCt(context);
    });
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<InAppFloatingPayload?>(
      valueListenable: InAppFloatingMessageService.notifier,
      builder: (context, msg, _) {
        return ValueListenableBuilder<bool>(
          valueListenable: VersionCheckService.forceUpdateNotifier,
          builder: (context, _, __) {
            final payload = msg;
            final hasMsg = payload != null;
            final hasVersion = VersionCheckService.pendingUpdateVersion != null;
            if (!hasMsg && !hasVersion) return const SizedBox.shrink();
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (payload != null) InAppFloatingBannerCard(payload: payload),
                if (hasMsg && hasVersion) const SizedBox(height: 8),
                if (hasVersion) const FloatingVersionUpdateStrip(),
              ],
            );
          },
        );
      },
    );
  }
}
