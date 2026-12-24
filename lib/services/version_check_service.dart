import 'package:controle_total_premium/services/ios_payments_gate.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../constants/app_version.dart';
import 'version_check_web_stub.dart'
    if (dart.library.html) 'version_check_web_impl.dart' as reload_impl;

/// Checagem de versão no start: só avisa usuários quando o admin grava
/// `forceUpdate: true` em Firestore (`app_config/version`) pelo painel Admin.
/// Deploy web publica `version.json` mas **não** dispara aviso sozinho.
/// Mobile: marca [pendingUpdateVersion] para faixa/banner com link (Play / TestFlight).
class VersionCheckService {
  VersionCheckService._();

  static const _collection = 'app_config';
  static const _docId = 'version';
  static const _field = 'version';

  /// No mobile, quando há versão nova no servidor, fica aqui para a UI mostrar aviso.
  static String? pendingUpdateVersion;

  /// Build do servidor que disparou [pendingUpdateVersion] (para dispensar só uma vez por release).
  static int? pendingUpdateBuildNumber;

  /// Mensagem de melhorias editada pelo Admin ao liberar o aviso (`updateMessage`).
  /// A folha de atualização mostra este texto; vazio = texto padrão.
  static String? updateMessage;

  /// Preferência: aviso «nova versão» já dispensado pelo usuário (Mais tarde).
  static const String kVersionUpdateDismissedPrefsKey =
      'version_update_dismissed_notice_id';

  static String? _dismissedUpdateNoticeId;
  static bool _dismissedUpdateLoaded = false;

  static String noticeIdForServer({String? version, int? buildNumber}) {
    final v = (version ?? '').trim();
    final b = buildNumber ?? 0;
    return '$v#$b';
  }

  static Future<void> _ensureDismissedUpdateLoaded() async {
    if (_dismissedUpdateLoaded) return;
    _dismissedUpdateLoaded = true;
    try {
      final p = await SharedPreferences.getInstance();
      _dismissedUpdateNoticeId =
          p.getString(kVersionUpdateDismissedPrefsKey)?.trim();
    } catch (_) {}
  }

  static bool _shouldSuppressUpdateNotice({
    required String? serverVersion,
    required int? serverBuild,
  }) {
    final id =
        noticeIdForServer(version: serverVersion, buildNumber: serverBuild);
    if (id == '#0' || id == '#') {
      return false;
    }
    return _dismissedUpdateNoticeId == id;
  }

  /// Usuário tocou «Mais tarde» — não mostrar de novo até sair build/versão nova no servidor.
  static Future<void> dismissUpdateNotice() async {
    await _ensureDismissedUpdateLoaded();
    final id = noticeIdForServer(
      version: pendingUpdateVersion,
      buildNumber: pendingUpdateBuildNumber,
    );
    if (id != '#0' && id != '#') {
      _dismissedUpdateNoticeId = id;
      try {
        final p = await SharedPreferences.getInstance();
        await p.setString(kVersionUpdateDismissedPrefsKey, id);
      } catch (_) {}
    }
    clearPendingUpdate();
  }

  /// Link de atualização no Android (Play Store). Campo legado no Firestore: `apkDownloadUrl`.
  static String? apkDownloadUrl;

  /// Google Play — app oficial (banner "Nova versão" no painel).
  static const String playStoreAppUrl =
      'https://play.google.com/store/apps/details?id=com.wisdomapp.app';

  /// Link público TestFlight (beta iOS). Firestore `testFlightUrl`.
  static String? testFlightUrl;

  static const String defaultTestFlightPublicUrl =
      'https://testflight.apple.com/join/qWpWwhnN';

  static const String testFlightJoinUrl = defaultTestFlightPublicUrl;

  /// Página do app na App Store.
  static const String appStoreAppUrl =
      'https://apps.apple.com/app/id6783481316';

  static String get effectiveTestFlightUrl {
    final t = testFlightUrl?.trim();
    // App nativo do iPhone: só App Store (Apple 2.2 — nada de TestFlight).
    if (IosPaymentsGate.isIosNative) {
      return t != null && t.startsWith('https://apps.apple.com/')
          ? t
          : appStoreAppUrl;
    }
    if (t != null &&
        t.isNotEmpty &&
        (t.startsWith('http://') || t.startsWith('https://'))) {
      return t;
    }
    return defaultTestFlightPublicUrl;
  }

  /// Legado: aviso nunca bloqueia o app (só faixa com link). Mantido para compatibilidade.
  static bool forceUpdateRequired = false;

  static final ValueNotifier<bool> forceUpdateNotifier =
      ValueNotifier<bool>(false);

  static void clearPendingUpdate() {
    pendingUpdateVersion = null;
    pendingUpdateBuildNumber = null;
    apkDownloadUrl = null;
    forceUpdateRequired = false;
    forceUpdateNotifier.value = !forceUpdateNotifier.value;
  }

  static String _resolveAndroidUpdateUrl(String? serverUrl) {
    final hasValidServerUrl = serverUrl != null &&
        serverUrl.isNotEmpty &&
        (serverUrl.startsWith('http://') || serverUrl.startsWith('https://'));
    if (hasValidServerUrl) {
      final lower = serverUrl.toLowerCase();
      if (lower.contains('play.google.com')) return serverUrl;
    }
    return playStoreAppUrl;
  }

  static void _onNewVersionFound(String serverVersion, {int? serverBuild}) {
    pendingUpdateVersion = serverVersion;
    pendingUpdateBuildNumber = serverBuild;
    // Nunca bloqueia Android/iOS — diálogo com «Atualizar agora» / «Mais tarde».
    forceUpdateRequired = false;
    forceUpdateNotifier.value = true;
  }

  static int? _parsePositiveInt(dynamic v) {
    if (v == null) return null;
    if (v is int) return v >= 0 ? v : null;
    return int.tryParse(v.toString().trim());
  }

  static bool _serverIsNewer(
      {required int? serverBuild, required String? serverVersion}) {
    if (serverBuild != null && serverBuild > AppVersion.buildNumber) {
      return true;
    }
    if (serverVersion != null &&
        serverVersion.isNotEmpty &&
        AppVersion.isNewer(serverVersion, AppVersion.current)) {
      return true;
    }
    return false;
  }

  static bool _isAdminForcedUpdate(dynamic forceVal) => forceVal == true;

  static void reloadWebPageNow({bool force = true}) {
    if (!kIsWeb || pendingUpdateVersion == null) return;
    if (reload_impl.isWebReloadLoopBlocked(pendingUpdateVersion!)) return;
    reload_impl.reloadPage(pendingUpdateVersion, force);
  }

  static void forceWebReload() {
    if (kIsWeb) reload_impl.reloadPage(null, true);
  }

  /// Firestore com `forceUpdate: true` + versão/build mais novos que o cliente.
  static Future<void> checkAndReloadIfNeeded() async {
    // Web (igual ao Controle Total): o site publicado JÁ É a versão mais nova
    // — aviso ou recarga na web só causava laço. Quem usa o site atualiza
    // recarregando o navegador.
    if (kIsWeb) return;
    await _ensureDismissedUpdateLoaded();
    try {
      final snap = await FirebaseFirestore.instance
          .collection(_collection)
          .doc(_docId)
          .get(const GetOptions(source: Source.server))
          .timeout(const Duration(seconds: 2));
      final data = snap.data();
      if (data == null) return;
      final msg = data['updateMessage']?.toString().trim();
      updateMessage = (msg != null && msg.isNotEmpty) ? msg : null;

      // Quem decide se o usuário vê aviso é o Admin, no botão do painel —
      // NUNCA o deploy (igual ao Controle Total). `avisoLiberado` é gravado só
      // por aquele botão; `forceUpdate` era ligado por scripts de release e
      // ficava `true` para sempre, avisando todo mundo a cada deploy.
      final forceVal = data['avisoLiberado'];
      if (!_isAdminForcedUpdate(forceVal)) {
        if (forceUpdateRequired || pendingUpdateVersion != null) {
          forceUpdateRequired = false;
          pendingUpdateVersion = null;
          apkDownloadUrl = null;
          forceUpdateNotifier.value = !forceUpdateNotifier.value;
        }
        return;
      }

      final serverVersion = data[_field]?.toString().trim();
      final serverBuild = _parsePositiveInt(data['buildNumber']);
      if (!_serverIsNewer(
          serverBuild: serverBuild, serverVersion: serverVersion)) {
        return;
      }

      final tf = data['testFlightUrl']?.toString().trim();
      if (tf != null &&
          tf.isNotEmpty &&
          (tf.startsWith('http://') || tf.startsWith('https://'))) {
        testFlightUrl = tf;
      } else {
        testFlightUrl = null;
      }

      final url = data['apkDownloadUrl']?.toString().trim();
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        apkDownloadUrl = _resolveAndroidUpdateUrl(url);
      } else {
        final hasValidUrl = url != null &&
            url.isNotEmpty &&
            (url.startsWith('http://') || url.startsWith('https://'));
        apkDownloadUrl = hasValidUrl ? url : null;
      }

      final label = serverVersion != null && serverVersion.isNotEmpty
          ? serverVersion
          : AppVersion.current;
      if (_shouldSuppressUpdateNotice(
        serverVersion: label,
        serverBuild: serverBuild,
      )) {
        return;
      }
      _onNewVersionFound(label, serverBuild: serverBuild);
    } catch (_) {}
  }

  static void startWatchingForUpdates() {
    reload_impl.registerUpdateChecker(() {
      checkAndReloadIfNeeded();
    });
  }
}
