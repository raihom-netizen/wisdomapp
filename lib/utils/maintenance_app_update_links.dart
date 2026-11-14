import 'package:flutter/foundation.dart'
    show kIsWeb, defaultTargetPlatform, TargetPlatform;

import '../constants/promo_site_urls.dart';
import '../services/version_check_service.dart';
import 'app_update_launcher.dart';

/// URLs e visibilidade dos botões «Atualizar app» em avisos de manutenção/melhorias.
class MaintenanceAppUpdateLinks {
  final String androidUrl;
  final String iosUrl;
  final bool showAndroidButton;
  final bool showIosButton;

  const MaintenanceAppUpdateLinks({
    required this.androidUrl,
    required this.iosUrl,
    required this.showAndroidButton,
    required this.showIosButton,
  });

  bool get hasAnyButton => showAndroidButton || showIosButton;
}

/// Resolve links a partir de `system/config` (manutenção / melhorias).
MaintenanceAppUpdateLinks resolveMaintenanceAppUpdateLinks(
  Map<String, dynamic>? data,
) {
  final includeButtons = data?['maintenanceIncludeAppUpdateButtons'] != false;
  final useOfficial = data?['maintenancePromoUseOfficialSite'] == true;

  final rawAndroid =
      (data?['maintenancePromoUrlAndroid'] ?? '').toString().trim();
  final rawIos = (data?['maintenancePromoUrlIos'] ?? '').toString().trim();
  final legacy = (data?['maintenancePromoUrl'] ?? '').toString().trim();
  final promoId = (data?['maintenancePromoFirestoreId'] ?? '').toString().trim();

  String androidUrl;
  String iosUrl;

  if (useOfficial) {
    androidUrl = resolveMaintenancePromoLaunchUrl(
      useOfficialPromoSite: true,
      customUrl: '',
      promoFirestoreId: promoId,
    );
    iosUrl = resolveMaintenancePromoLaunchUrl(
      useOfficialPromoSite: true,
      customUrl: '',
      promoFirestoreId: promoId,
    );
  } else {
    androidUrl = resolveMaintenancePromoLaunchUrl(
      useOfficialPromoSite: false,
      customUrl: rawAndroid.isNotEmpty ? rawAndroid : legacy,
      promoFirestoreId: promoId,
    );
    iosUrl = resolveMaintenancePromoLaunchUrl(
      useOfficialPromoSite: false,
      customUrl: rawIos,
      promoFirestoreId: promoId,
    );
    if (includeButtons) {
      if (!_isHttp(androidUrl)) {
        androidUrl = VersionCheckService.playStoreAppUrl;
      }
      if (!_isHttp(iosUrl)) {
        iosUrl = VersionCheckService.effectiveTestFlightUrl;
      }
    }
  }

  final storeStyle = includeButtons && !useOfficial;
  final showAndroid =
      storeStyle && _isHttp(androidUrl) && showAndroidStoreUi;
  final showIos = storeStyle && _isHttp(iosUrl) && showIosStoreUi;

  return MaintenanceAppUpdateLinks(
    androidUrl: androidUrl,
    iosUrl: iosUrl,
    showAndroidButton: showAndroid,
    showIosButton: showIos,
  );
}

bool _isHttp(String u) => u.startsWith('http://') || u.startsWith('https://');

/// Preenche controladores do admin com links oficiais de atualização.
void applyDefaultMaintenanceAppUpdateUrls({
  required void Function(String android) setAndroid,
  required void Function(String ios) setIos,
}) {
  setAndroid(VersionCheckService.playStoreAppUrl);
  setIos(VersionCheckService.effectiveTestFlightUrl);
}

/// Texto sugerido para campanhas de melhoria com botões de atualização.
const String kMaintenanceImprovementsMessageDefault =
    'Temos melhorias e correções na nova versão do app. '
    'Toque no botão abaixo para atualizar e continuar com a melhor experiência.';


/// 'web' | 'android' | 'ios' | 'other' — plataforma atual do cliente.
String currentClientPlatformKey() {
  if (kIsWeb) return 'web';
  switch (defaultTargetPlatform) {
    case TargetPlatform.android:
      return 'android';
    case TargetPlatform.iOS:
      return 'ios';
    default:
      return 'other';
  }
}

/// Lista vazia/ausente em `maintenanceTargetUids` = aviso pra todos; senão só
/// os UIDs listados. Mesma regra para `maintenanceTargetPlatforms`
/// ('web'/'android'/'ios'): vazia = todas as plataformas; senão só as
/// marcadas. As duas condições combinam (E lógico). Igual ao Controle Total.
bool maintenanceAppliesToClient(Map<String, dynamic>? data, String? uid) {
  if (data == null) return false;
  final rawUids = data['maintenanceTargetUids'];
  final uidSet = (rawUids is List ? rawUids : const [])
      .map((e) => e.toString().trim())
      .where((s) => s.isNotEmpty)
      .toSet();
  final uidOk =
      uidSet.isEmpty || uid == null || uid.isEmpty || uidSet.contains(uid);

  final rawPlatforms = data['maintenanceTargetPlatforms'];
  final platformSet = (rawPlatforms is List ? rawPlatforms : const [])
      .map((e) => e.toString().trim().toLowerCase())
      .where((s) => s.isNotEmpty)
      .toSet();
  final platformOk =
      platformSet.isEmpty || platformSet.contains(currentClientPlatformKey());

  return uidOk && platformOk;
}
