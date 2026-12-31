import 'dart:async';
import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dio/dio.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../core/constants/app_constants.dart';
import '../firebase_options.dart';
import 'local_db_service.dart';

/// Parsed metadata for the latest release published on GitHub Releases.
class GitHubReleaseInfo {
  final String version;
  final String? releaseNotes;
  final String? downloadUrl;

  const GitHubReleaseInfo({
    required this.version,
    this.releaseNotes,
    this.downloadUrl,
  });
}

/// Represents the current activation and remote update status of the app.
class ActivationInfo {
  final bool isActive;
  final bool appIsActive;
  final bool vaultAppUnlocked;
  final bool vaultClientUnlocked;
  final String? vaultLockReason;
  final String appId;
  final String clientId;
  final DateTime? lastConnectedAt;
  final int daysDisconnected;
  final String? deactivationReason;
  final bool isOnline;
  final String platform;
  final String currentVersion;
  final String? latestVersion;
  final String? minRequiredVersion;
  final bool forceUpdate;
  final String? updateMessage;
  final String? downloadUrl;

  const ActivationInfo({
    required this.isActive,
    this.appIsActive = true,
    this.vaultAppUnlocked = true,
    this.vaultClientUnlocked = true,
    this.vaultLockReason,
    required this.appId,
    required this.clientId,
    this.lastConnectedAt,
    this.daysDisconnected = 0,
    this.deactivationReason,
    this.isOnline = false,
    this.platform = 'unknown',
    this.currentVersion = AppConstants.appVersion,
    this.latestVersion,
    this.minRequiredVersion,
    this.forceUpdate = false,
    this.updateMessage,
    this.downloadUrl,
  });

  /// Defaults to true (unlocked) until explicitly locked in Firestore (`vault_locked: true`).
  bool get isVaultUnlocked => isActive && vaultAppUnlocked && vaultClientUnlocked;

  String get effectiveVaultLockMessage =>
      (vaultLockReason != null && vaultLockReason!.trim().isNotEmpty)
          ? vaultLockReason!
          : 'Wedding Vault & Media Server payment lock is active. Please contact NeerTech Technologies to unlock.';

  bool get isGracePeriod => isActive && daysDisconnected > 0 && daysDisconnected <= 15;
  int get daysRemaining => (15 - daysDisconnected).clamp(0, 15);

  /// True when an administrator requires an update before using the app.
  bool get requiresForceUpdate {
    if (!isActive) return false;
    if (minRequiredVersion != null &&
        AppActivationService.isVersionLower(currentVersion, minRequiredVersion!)) {
      return true;
    }
    if (forceUpdate &&
        latestVersion != null &&
        AppActivationService.isVersionLower(currentVersion, latestVersion!)) {
      return true;
    }
    return false;
  }

  /// True when a newer version is available on Firestore but not mandatory.
  bool get hasOptionalUpdate {
    if (!isActive || requiresForceUpdate) return false;
    return latestVersion != null &&
        AppActivationService.isVersionLower(currentVersion, latestVersion!);
  }

  String get targetUpdateVersion {
    if (latestVersion != null &&
        (minRequiredVersion == null ||
            AppActivationService.compareVersions(latestVersion!, minRequiredVersion!) >= 0)) {
      return latestVersion!;
    }
    return minRequiredVersion ?? latestVersion ?? currentVersion;
  }

  ActivationInfo copyWith({
    bool? isActive,
    bool? appIsActive,
    bool? vaultAppUnlocked,
    bool? vaultClientUnlocked,
    String? vaultLockReason,
    String? appId,
    String? clientId,
    DateTime? lastConnectedAt,
    int? daysDisconnected,
    String? deactivationReason,
    bool? isOnline,
    String? platform,
    String? currentVersion,
    String? latestVersion,
    String? minRequiredVersion,
    bool? forceUpdate,
    String? updateMessage,
    String? downloadUrl,
  }) {
    return ActivationInfo(
      isActive: isActive ?? this.isActive,
      appIsActive: appIsActive ?? this.appIsActive,
      vaultAppUnlocked: vaultAppUnlocked ?? this.vaultAppUnlocked,
      vaultClientUnlocked: vaultClientUnlocked ?? this.vaultClientUnlocked,
      vaultLockReason: vaultLockReason ?? this.vaultLockReason,
      appId: appId ?? this.appId,
      clientId: clientId ?? this.clientId,
      lastConnectedAt: lastConnectedAt ?? this.lastConnectedAt,
      daysDisconnected: daysDisconnected ?? this.daysDisconnected,
      deactivationReason: deactivationReason ?? this.deactivationReason,
      isOnline: isOnline ?? this.isOnline,
      platform: platform ?? this.platform,
      currentVersion: currentVersion ?? this.currentVersion,
      latestVersion: latestVersion ?? this.latestVersion,
      minRequiredVersion: minRequiredVersion ?? this.minRequiredVersion,
      forceUpdate: forceUpdate ?? this.forceUpdate,
      updateMessage: updateMessage ?? this.updateMessage,
      downloadUrl: downloadUrl ?? this.downloadUrl,
    );
  }
}

/// Riverpod StateNotifier to track live activation and force-update status.
final activationStateProvider =
    StateNotifierProvider<ActivationNotifier, AsyncValue<ActivationInfo>>((ref) {
  return ActivationNotifier();
});

class ActivationNotifier extends StateNotifier<AsyncValue<ActivationInfo>> {
  ActivationNotifier() : super(const AsyncValue.loading()) {
    AppActivationService.instance.addListener(_onServiceUpdate);
    checkActivation();
  }

  void _onServiceUpdate(ActivationInfo info) {
    if (!mounted) return;
    state = AsyncValue.data(info);
  }

  Future<ActivationInfo> checkActivation({bool forceOnlineCheck = false}) async {
    if (forceOnlineCheck || !state.hasValue) {
      state = const AsyncValue.loading();
    }
    try {
      final info = await AppActivationService.instance
          .checkAndSyncActivation(force: forceOnlineCheck);
      if (mounted) {
        state = AsyncValue.data(info);
      }
      await AppActivationService.instance.startRealtimeListeners();
      return info;
    } catch (e, st) {
      if (mounted) {
        state = AsyncValue.error(e, st);
      }
      rethrow;
    }
  }

  @override
  void dispose() {
    AppActivationService.instance.removeListener(_onServiceUpdate);
    super.dispose();
  }
}

class AppActivationService {
  static AppActivationService? _instance;
  static AppActivationService get instance => _instance ??= AppActivationService._();
  AppActivationService._();

  // ─── Multi-App Identifiers ──────────────────────────────────────────────────
  static const String appId = 'studiobill_pro';
  static const int maxOfflineDaysAllowed = 15;

  static const String _keyClientId = 'app_activation_client_id';
  static const String _keyPlatform = 'app_activation_platform';
  static const String _keyLastConnected = 'app_activation_last_connected_epoch';
  static const String _keyLocalIsActive = 'app_activation_local_is_active';
  static const String _keyDeactivationReason = 'app_activation_deactivation_reason';
  static const String _keyWasDeactivatedByTimeout = 'app_activation_timeout_locked';

  // Persisted global kill-switch & force-update metadata
  static const String _keyAppIsActive = 'app_remote_app_is_active';
  static const String _keyAppLockReason = 'app_remote_app_lock_reason';
  static const String _keyVaultAppUnlocked = 'app_remote_vault_app_unlocked';
  static const String _keyVaultAppLockReason = 'app_remote_vault_app_lock_reason';
  static const String _keyVaultClientUnlocked = 'app_remote_vault_client_unlocked';
  static const String _keyVaultClientLockReason =
      'app_remote_vault_client_lock_reason';
  static const String _keyLatestVersion = 'app_remote_latest_version';
  static const String _keyMinRequiredVersion = 'app_remote_min_required_version';
  static const String _keyForceUpdate = 'app_remote_force_update';
  static const String _keyUpdateMessage = 'app_remote_update_message';
  static const String _keyDownloadUrl = 'app_remote_download_url';

  // Persisted GitHub Releases metadata
  static const String _keyGithubLatestVersion = 'app_github_latest_version';
  static const String _keyGithubUpdateMessage = 'app_github_update_message';
  static const String _keyGithubDownloadUrl = 'app_github_download_url';

  final Set<void Function(ActivationInfo)> _listeners = {};
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _appDocSub;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _clientDocSub;
  bool _realtimeStarted = false;
  Future<ActivationInfo>? _inFlightCheck;

  @visibleForTesting
  String? versionOverride;

  @visibleForTesting
  Future<GitHubReleaseInfo?> Function(String platform)? githubReleaseFetcherOverride;

  void addListener(void Function(ActivationInfo) listener) =>
      _listeners.add(listener);

  void removeListener(void Function(ActivationInfo) listener) =>
      _listeners.remove(listener);

  void _emit(ActivationInfo info) {
    for (final listener in _listeners.toList()) {
      listener(info);
    }
  }

  /// Compares two semantic version strings (e.g. "1.2.0" vs "1.10.0").
  static int compareVersions(String v1, String v2) {
    List<int> parse(String raw) {
      final core =
          raw.trim().replaceFirst(RegExp(r'^[vV]'), '').split(RegExp(r'[+\-]')).first;
      if (core.isEmpty) return const [];
      return core.split('.').map((p) => int.tryParse(p.trim()) ?? 0).toList();
    }

    final p1 = parse(v1);
    final p2 = parse(v2);
    if (p1.isEmpty && p2.isEmpty) return 0;
    final maxLen = p1.length > p2.length ? p1.length : p2.length;
    for (var i = 0; i < maxLen; i++) {
      final a = i < p1.length ? p1[i] : 0;
      final b = i < p2.length ? p2[i] : 0;
      if (a != b) return a.compareTo(b);
    }
    return 0;
  }

  /// Returns true when [current] is strictly lower than [target].
  static bool isVersionLower(String current, String target) {
    if (target.trim().isEmpty) return false;
    return compareVersions(current, target) < 0;
  }

  /// Resolves the running app version (strips build number).
  Future<String> getCurrentAppVersion() async {
    if (versionOverride != null && versionOverride!.isNotEmpty) {
      return versionOverride!;
    }
    try {
      final info = await PackageInfo.fromPlatform();
      if (info.version.trim().isNotEmpty) return info.version.trim();
    } catch (_) {}
    return AppConstants.appVersion;
  }

  /// Standardized operating system platform name ('macos', 'windows', 'android', 'ios', 'linux', 'web')
  static String get currentPlatform {
    if (kIsWeb) return 'web';
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return 'android';
      case TargetPlatform.iOS:
        return 'ios';
      case TargetPlatform.macOS:
        return 'macos';
      case TargetPlatform.windows:
        return 'windows';
      case TargetPlatform.linux:
        return 'linux';
      default:
        try {
          return Platform.operatingSystem.toLowerCase();
        } catch (_) {
          return 'unknown';
        }
    }
  }

  /// Detailed OS name and kernel/build version
  static String get platformDetails {
    if (kIsWeb) return 'Web Browser';
    try {
      return '${Platform.operatingSystem} (${Platform.operatingSystemVersion})';
    } catch (_) {
      return currentPlatform;
    }
  }

  bool _firebaseInitialized = false;

  /// Ensure Firebase is ready
  Future<void> ensureFirebase() async {
    if (_firebaseInitialized) return;
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        );
      }
      _firebaseInitialized = true;
    } catch (_) {
      // Offline or initialization handled gracefully
    }
  }

  /// Retrieve or generate a unique persistent client ID for this installation
  Future<String> getClientId() async {
    final prefs = await SharedPreferences.getInstance();
    var clientId = prefs.getString(_keyClientId);
    if (clientId == null || clientId.isEmpty) {
      final hex = const Uuid().v4().replaceAll('-', '').substring(0, 8).toUpperCase();
      clientId = 'SBP-${hex.substring(0, 4)}-${hex.substring(4, 8)}';
      await prefs.setString(_keyClientId, clientId);
    }
    return clientId;
  }

  /// Parses the GitHub Releases API `/releases/latest` payload for [platform].
  static GitHubReleaseInfo? parseGitHubReleaseJson(
    Map<String, dynamic> json,
    String platform,
  ) {
    final rawTag = (json['tag_name'] as String?)?.trim() ?? '';
    final version = rawTag.replaceFirst(RegExp(r'^[vV]'), '').trim();
    if (version.isEmpty) return null;

    String? pickAssetBySuffix(List<dynamic> assets, List<String> suffixes) {
      for (final suffix in suffixes) {
        for (final item in assets) {
          if (item is! Map) continue;
          final url = item['browser_download_url'];
          final name = (item['name'] as String?)?.toLowerCase() ?? '';
          if (url is String &&
              url.trim().isNotEmpty &&
              (name.endsWith(suffix) || url.toLowerCase().endsWith(suffix))) {
            return url.trim();
          }
        }
      }
      return null;
    }

    final assets = json['assets'] as List? ?? const [];
    final suffixes = switch (platform) {
      'windows' => const ['.exe', '.zip'],
      'android' => const ['.apk'],
      'macos' => const ['.dmg', '.zip'],
      _ => const <String>[],
    };

    final assetUrl = pickAssetBySuffix(assets, suffixes);
    final htmlUrl = (json['html_url'] as String?)?.trim();
    final downloadUrl = assetUrl ??
        ((htmlUrl != null && htmlUrl.isNotEmpty) ? htmlUrl : null);
    final rawBody = (json['body'] as String?)?.trim();

    return GitHubReleaseInfo(
      version: version,
      releaseNotes: (rawBody != null && rawBody.isNotEmpty) ? rawBody : null,
      downloadUrl: downloadUrl,
    );
  }

  /// Fetches latest release info from GitHub Releases API for [platform].
  Future<GitHubReleaseInfo?> fetchLatestGitHubRelease(String platform) async {
    if (githubReleaseFetcherOverride != null) {
      return githubReleaseFetcherOverride!(platform);
    }
    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 4),
        receiveTimeout: const Duration(seconds: 4),
        headers: const {'Accept': 'application/vnd.github+json'},
      ),
    );
    try {
      final response = await dio.get<Map<String, dynamic>>(
        AppConstants.githubReleasesUrl,
      );
      final data = response.data;
      if (data == null) return null;
      return parseGitHubReleaseJson(data, platform);
    } catch (_) {
      return null;
    } finally {
      dio.close();
    }
  }

  Future<void> _persistGitHubRelease(
    SharedPreferences prefs,
    GitHubReleaseInfo release,
  ) async {
    await prefs.setString(_keyGithubLatestVersion, release.version);
    if (release.releaseNotes != null && release.releaseNotes!.isNotEmpty) {
      await prefs.setString(_keyGithubUpdateMessage, release.releaseNotes!);
    } else {
      await prefs.remove(_keyGithubUpdateMessage);
    }
    if (release.downloadUrl != null && release.downloadUrl!.isNotEmpty) {
      await prefs.setString(_keyGithubDownloadUrl, release.downloadUrl!);
    } else {
      await prefs.remove(_keyGithubDownloadUrl);
    }
  }

  String? _pickDownloadUrl(Map<String, dynamic> data, String platform) {
    final candidates = [
      data['${platform}_download_url'],
      data['download_url'],
    ];
    for (final raw in candidates) {
      if (raw is String && raw.trim().isNotEmpty) {
        return raw.trim();
      }
    }
    return null;
  }

  bool _parseVaultUnlockedFlag(Map<String, dynamic> data) {
    if (data['vault_locked'] == true) return false;
    if (data.containsKey('vault_active') && data['vault_active'] == false) {
      return false;
    }
    return true;
  }

  Future<void> _persistAppConfig(
    SharedPreferences prefs,
    Map<String, dynamic> data,
    String platform,
  ) async {
    final bool appIsActive =
        data.containsKey('app_is_active') ? (data['app_is_active'] == true) : true;
    await prefs.setBool(_keyAppIsActive, appIsActive);

    final bool vaultUnlocked = _parseVaultUnlockedFlag(data);
    await prefs.setBool(_keyVaultAppUnlocked, vaultUnlocked);
    final rawVaultMsg = (data['vault_lock_message'] ?? data['lock_message']) as String?;
    if (!vaultUnlocked && rawVaultMsg != null && rawVaultMsg.trim().isNotEmpty) {
      await prefs.setString(_keyVaultAppLockReason, rawVaultMsg.trim());
    } else {
      await prefs.remove(_keyVaultAppLockReason);
    }

    final rawLockMsg =
        (data['lock_message'] ?? data['deactivation_reason']) as String?;
    if (rawLockMsg != null && rawLockMsg.trim().isNotEmpty) {
      await prefs.setString(_keyAppLockReason, rawLockMsg.trim());
    } else {
      await prefs.remove(_keyAppLockReason);
    }

    final latestVersion = (data['latest_version'] as String?)?.trim();
    if (latestVersion != null && latestVersion.isNotEmpty) {
      await prefs.setString(_keyLatestVersion, latestVersion);
    } else {
      await prefs.remove(_keyLatestVersion);
    }

    final minVersion = (data['min_required_version'] as String?)?.trim();
    if (minVersion != null && minVersion.isNotEmpty) {
      await prefs.setString(_keyMinRequiredVersion, minVersion);
    } else {
      await prefs.remove(_keyMinRequiredVersion);
    }

    await prefs.setBool(_keyForceUpdate, data['force_update'] == true);

    final updateMsg = (data['update_message'] as String?)?.trim();
    if (updateMsg != null && updateMsg.isNotEmpty) {
      await prefs.setString(_keyUpdateMessage, updateMsg);
    } else {
      await prefs.remove(_keyUpdateMessage);
    }

    final url = _pickDownloadUrl(data, platform);
    if (url != null) {
      await prefs.setString(_keyDownloadUrl, url);
    } else {
      await prefs.remove(_keyDownloadUrl);
    }
  }

  Future<void> _persistClientState(
    SharedPreferences prefs,
    Map<String, dynamic> data,
  ) async {
    final bool vaultUnlocked = _parseVaultUnlockedFlag(data);
    await prefs.setBool(_keyVaultClientUnlocked, vaultUnlocked);
    final rawVaultMsg =
        (data['vault_lock_message'] ?? data['deactivation_reason']) as String?;
    if (!vaultUnlocked && rawVaultMsg != null && rawVaultMsg.trim().isNotEmpty) {
      await prefs.setString(_keyVaultClientLockReason, rawVaultMsg.trim());
    } else {
      await prefs.remove(_keyVaultClientLockReason);
    }

    final bool serverIsActive =
        data.containsKey('is_active') ? (data['is_active'] == true) : true;
    await prefs.setBool(_keyLocalIsActive, serverIsActive);
    await prefs.setBool(_keyWasDeactivatedByTimeout, false);
    if (!serverIsActive) {
      final reason =
          (data['deactivation_reason'] ?? data['lock_message']) as String?;
      await prefs.setString(
        _keyDeactivationReason,
        (reason != null && reason.trim().isNotEmpty)
            ? reason.trim()
            : 'Deactivated by administrator in Firebase Console.',
      );
    } else {
      await prefs.remove(_keyDeactivationReason);
    }
  }

  Future<ActivationInfo> _evaluateCachedState(
    SharedPreferences prefs, {
    required String clientId,
    required String platform,
    required String currentVersion,
    required bool isOnline,
  }) async {
    final now = DateTime.now();
    final lastConnectedEpoch = prefs.getInt(_keyLastConnected);
    final lastConnected = lastConnectedEpoch != null
        ? DateTime.fromMillisecondsSinceEpoch(lastConnectedEpoch)
        : null;
    final daysSinceConnection =
        lastConnected != null ? now.difference(lastConnected).inDays : 0;
    final wasTimeoutLocked = prefs.getBool(_keyWasDeactivatedByTimeout) ?? false;

    final appIsActive = prefs.getBool(_keyAppIsActive) ?? true;
    final appLockReason = prefs.getString(_keyAppLockReason);
    final vaultAppUnlocked = prefs.getBool(_keyVaultAppUnlocked) ?? true;
    final vaultAppLockReason = prefs.getString(_keyVaultAppLockReason);
    final clientIsActive = prefs.getBool(_keyLocalIsActive) ?? true;
    final clientLockReason = prefs.getString(_keyDeactivationReason);
    final vaultClientUnlocked = prefs.getBool(_keyVaultClientUnlocked) ?? true;
    final vaultClientLockReason = prefs.getString(_keyVaultClientLockReason);

    final fsLatestVersion = prefs.getString(_keyLatestVersion);
    final minRequiredVersion = prefs.getString(_keyMinRequiredVersion);
    final forceUpdate = prefs.getBool(_keyForceUpdate) ?? false;
    final fsUpdateMessage = prefs.getString(_keyUpdateMessage);
    final fsDownloadUrl = prefs.getString(_keyDownloadUrl);

    final ghLatestVersion = prefs.getString(_keyGithubLatestVersion);
    final ghUpdateMessage = prefs.getString(_keyGithubUpdateMessage);
    final ghDownloadUrl = prefs.getString(_keyGithubDownloadUrl);

    final bool githubIsNewer = ghLatestVersion != null &&
        (fsLatestVersion == null ||
            compareVersions(ghLatestVersion, fsLatestVersion) > 0);
    final latestVersion = githubIsNewer ? ghLatestVersion : fsLatestVersion;
    final updateMessage = githubIsNewer
        ? (ghUpdateMessage ?? fsUpdateMessage)
        : (fsUpdateMessage ?? ghUpdateMessage);
    final downloadUrl = githubIsNewer
        ? (ghDownloadUrl ?? fsDownloadUrl)
        : (fsDownloadUrl ?? ghDownloadUrl);

    final bool exceededGrace = !isOnline &&
        lastConnected != null &&
        daysSinceConnection > maxOfflineDaysAllowed;

    if (exceededGrace) {
      await prefs.setBool(_keyWasDeactivatedByTimeout, true);
      await prefs.setBool(_keyLocalIsActive, false);
      await prefs.setString(
        _keyDeactivationReason,
        'Disconnected from server for $daysSinceConnection days (exceeded 15-day limit). Re-activation required from Firebase.',
      );
    }

    final bool effectivelyActive =
        appIsActive && clientIsActive && !exceededGrace && !wasTimeoutLocked;

    String? effectiveReason;
    if (!appIsActive) {
      effectiveReason = appLockReason ??
          'This application is currently disabled by the administrator in Firebase.';
    } else if (!effectivelyActive) {
      effectiveReason = clientLockReason ??
          prefs.getString(_keyDeactivationReason) ??
          'Disconnected from server for $daysSinceConnection days (limit: 15 days). Connect to internet and activate via Firebase.';
    }

    return ActivationInfo(
      isActive: effectivelyActive,
      appIsActive: appIsActive,
      vaultAppUnlocked: vaultAppUnlocked,
      vaultClientUnlocked: vaultClientUnlocked,
      vaultLockReason: !vaultAppUnlocked
          ? vaultAppLockReason
          : (!vaultClientUnlocked ? vaultClientLockReason : null),
      appId: appId,
      clientId: clientId,
      lastConnectedAt: lastConnected,
      daysDisconnected: isOnline ? 0 : daysSinceConnection,
      deactivationReason: effectiveReason,
      isOnline: isOnline,
      platform: platform,
      currentVersion: currentVersion,
      latestVersion: latestVersion,
      minRequiredVersion: minRequiredVersion,
      forceUpdate: forceUpdate,
      updateMessage: updateMessage,
      downloadUrl: downloadUrl,
    );
  }

  Future<void> _emitEvaluatedState(
    SharedPreferences prefs, {
    required String clientId,
    required String platform,
    required bool isOnline,
  }) async {
    final currentVersion = await getCurrentAppVersion();
    final info = await _evaluateCachedState(
      prefs,
      clientId: clientId,
      platform: platform,
      currentVersion: currentVersion,
      isOnline: isOnline,
    );
    _emit(info);
  }

  /// Applies an updated remote global config snapshot (`apps/studiobill_pro`)
  /// and notifies all active listeners (e.g. GoRouter refresh) immediately.
  Future<void> handleRemoteAppConfig(
    Map<String, dynamic> data, {
    bool isOnline = true,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final clientId = await getClientId();
    final platform = currentPlatform;
    await _persistAppConfig(prefs, data, platform);
    await _emitEvaluatedState(
      prefs,
      clientId: clientId,
      platform: platform,
      isOnline: isOnline,
    );
  }

  /// Applies an updated remote client license snapshot
  /// (`apps/studiobill_pro/clients/<clientId>`) and notifies listeners immediately.
  Future<void> handleRemoteClientConfig(
    Map<String, dynamic> data, {
    bool isOnline = true,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final clientId = await getClientId();
    final platform = currentPlatform;
    await _persistClientState(prefs, data);
    if (isOnline) {
      await prefs.setInt(
          _keyLastConnected, DateTime.now().millisecondsSinceEpoch);
    }
    await _emitEvaluatedState(
      prefs,
      clientId: clientId,
      platform: platform,
      isOnline: isOnline,
    );
  }

  Future<void> startRealtimeListeners() async {
    if (_realtimeStarted) return;
    await ensureFirebase();
    if (!_firebaseInitialized) return;
    _realtimeStarted = true;

    try {
      final clientId = await getClientId();
      final appDocRef = FirebaseFirestore.instance.collection('apps').doc(appId);
      final clientDocRef = appDocRef.collection('clients').doc(clientId);

      _appDocSub = appDocRef.snapshots().listen(
        (snapshot) async {
          if (!snapshot.exists || snapshot.data() == null) return;
          await handleRemoteAppConfig(
            snapshot.data()!,
            isOnline: !snapshot.metadata.isFromCache,
          );
        },
        onError: (_) {},
      );

      _clientDocSub = clientDocRef.snapshots().listen(
        (snapshot) async {
          if (!snapshot.exists || snapshot.data() == null) return;
          await handleRemoteClientConfig(
            snapshot.data()!,
            isOnline: !snapshot.metadata.isFromCache,
          );
        },
        onError: (_) {},
      );
    } catch (_) {
      _realtimeStarted = false;
    }
  }

  /// Check and sync activation & remote app update configuration with Firestore.
  Future<ActivationInfo> checkAndSyncActivation({bool force = false}) async {
    if (!force && _inFlightCheck != null) return _inFlightCheck!;
    final future = _performCheckAndSyncActivation(force: force);
    _inFlightCheck = future;
    try {
      return await future;
    } finally {
      if (identical(_inFlightCheck, future)) {
        _inFlightCheck = null;
      }
    }
  }

  Future<ActivationInfo> _performCheckAndSyncActivation({bool force = false}) async {
    final prefs = await SharedPreferences.getInstance();
    final clientId = await getClientId();
    final platform = currentPlatform;
    await prefs.setString(_keyPlatform, platform);
    final currentVersion = await getCurrentAppVersion();
    final now = DateTime.now();

    final lastConnectedEpoch = prefs.getInt(_keyLastConnected);
    final lastConnected = lastConnectedEpoch != null
        ? DateTime.fromMillisecondsSinceEpoch(lastConnectedEpoch)
        : null;
    final daysSinceConnection =
        lastConnected != null ? now.difference(lastConnected).inDays : 0;

    // 1. Offline grace period check prior to network sync
    if (lastConnected != null && daysSinceConnection > maxOfflineDaysAllowed) {
      await prefs.setBool(_keyWasDeactivatedByTimeout, true);
      await prefs.setBool(_keyLocalIsActive, false);
      await prefs.setString(
        _keyDeactivationReason,
        'Disconnected from server for $daysSinceConnection days (exceeded 15-day limit). Re-activation required from Firebase.',
      );
    }

    // 2. Attempt Firestore sync
    await ensureFirebase();
    bool isOnline = false;

    try {
      if (_firebaseInitialized) {
        final profile = await LocalDbService.instance.getBusinessProfile();
        final appDocRef = FirebaseFirestore.instance.collection('apps').doc(appId);
        final clientDocRef = appDocRef.collection('clients').doc(clientId);
        final mirrorDocRef = FirebaseFirestore.instance
            .collection('app_activations')
            .doc('${appId}_$clientId');

        // 2a. Fetch/seed global app config (kill switch + force update)
        try {
          final appSnap =
              await appDocRef.get().timeout(const Duration(seconds: 6));
          if (appSnap.exists && appSnap.data() != null) {
            await _persistAppConfig(prefs, appSnap.data()!, platform);
          } else {
            final defaults = <String, dynamic>{
              'app_id': appId,
              'app_name': AppConstants.appName,
              'app_is_active': true,
              'vault_active': true,
              'vault_locked': false,
              'vault_lock_message': '',
              'lock_message': '',
              'latest_version': currentVersion,
              'min_required_version': currentVersion,
              'force_update': false,
              'update_message':
                  'A new version of StudioBill Pro is available. Please update to continue.',
              'windows_download_url': '',
              'android_download_url': '',
              'macos_download_url': '',
              'download_url': '',
              'updated_at': FieldValue.serverTimestamp(),
            };
            await appDocRef.set(defaults, SetOptions(merge: true));
            await _persistAppConfig(prefs, defaults, platform);
          }
        } catch (_) {
          // Keep existing cached app config if app doc is temporarily unreadable
        }

        // 2b. Fetch/register per-client activation record
        final snapshot =
            await clientDocRef.get().timeout(const Duration(seconds: 6));
        isOnline = true;

        if (snapshot.exists && snapshot.data() != null) {
          final data = snapshot.data()!;
          await _persistClientState(prefs, data);

          if (data['is_active'] == true) {
            final updateData = {
              'app_id': appId,
              'client_id': clientId,
              'is_active': true,
              'client_name': profile.businessName,
              'phone': profile.phone1,
              'platform': platform,
              'platform_details': platformDetails,
              'app_version': currentVersion,
              'last_connected_at': FieldValue.serverTimestamp(),
              'last_connected_str': now.toIso8601String(),
              'days_offline': 0,
            };

            await clientDocRef.set(updateData, SetOptions(merge: true));
            await mirrorDocRef.set(updateData, SetOptions(merge: true));
            await prefs.setInt(_keyLastConnected, now.millisecondsSinceEpoch);
          }
        } else {
          final initialData = {
            'app_id': appId,
            'app_name': AppConstants.appName,
            'client_id': clientId,
            'is_active': true,
            'vault_active': true,
            'vault_locked': false,
            'vault_lock_message': '',
            'client_name': profile.businessName,
            'owner_name': profile.ownerName,
            'phone': profile.phone1,
            'platform': platform,
            'platform_details': platformDetails,
            'app_version': currentVersion,
            'created_at': FieldValue.serverTimestamp(),
            'created_str': now.toIso8601String(),
            'last_connected_at': FieldValue.serverTimestamp(),
            'last_connected_str': now.toIso8601String(),
            'days_offline': 0,
          };

          await clientDocRef.set(initialData);
          await mirrorDocRef.set(initialData);

          await prefs.setBool(_keyLocalIsActive, true);
          await prefs.setBool(_keyWasDeactivatedByTimeout, false);
          await prefs.remove(_keyDeactivationReason);
          await prefs.setInt(_keyLastConnected, now.millisecondsSinceEpoch);
        }
      }
    } catch (_) {
      isOnline = false;
    }

    // 2c. Check GitHub Releases if online, forced, or mocked in tests
    if (githubReleaseFetcherOverride != null || isOnline || force) {
      final ghRelease = await fetchLatestGitHubRelease(platform);
      if (ghRelease != null) {
        await _persistGitHubRelease(prefs, ghRelease);
      }
    }

    // 3. Offline fallback: preserve initial fresh-install clock if never connected
    if (!isOnline && lastConnected == null) {
      await prefs.setInt(_keyLastConnected, now.millisecondsSinceEpoch);
      if (!prefs.containsKey(_keyLocalIsActive)) {
        await prefs.setBool(_keyLocalIsActive, true);
      }
    }

    final info = await _evaluateCachedState(
      prefs,
      clientId: clientId,
      platform: platform,
      currentVersion: currentVersion,
      isOnline: isOnline,
    );
    _emit(info);
    return info;
  }

  Future<void> dispose() async {
    await _appDocSub?.cancel();
    await _clientDocSub?.cancel();
    _appDocSub = null;
    _clientDocSub = null;
    _realtimeStarted = false;
    _inFlightCheck = null;
  }
}
