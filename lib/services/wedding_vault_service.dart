import 'dart:async';
import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';
import '../shared/models/wedding_vault_models.dart';
import 'app_activation_service.dart';
import 'local_db_service.dart';

class WeddingVaultService {
  static WeddingVaultService? _instance;
  static WeddingVaultService get instance => _instance ??= WeddingVaultService._();
  WeddingVaultService._();

  static const int defaultAdminPort = 8787;
  final Dio _dio = Dio(
    BaseOptions(
      baseUrl: 'http://127.0.0.1:$defaultAdminPort',
      connectTimeout: const Duration(seconds: 3),
      receiveTimeout: const Duration(seconds: 15),
    ),
  );

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _weddingsSub;

  Future<VaultHealth> getHealth() async {
    try {
      final res = await _dio.get<Map<String, dynamic>>('/admin/health');
      if (res.data != null) return VaultHealth.fromJson(res.data!);
    } catch (_) {}
    return const VaultHealth(ok: false);
  }

  /// Resolves the sibling `StudioBillMediaAgent.exe` (Windows release) or dev entrypoint.
  String? resolveAgentBinaryPath() {
    if (kIsWeb) return null;
    if (Platform.isWindows) {
      final exeDir = File(Platform.resolvedExecutable).parent.path;
      final candidate = '$exeDir${Platform.pathSeparator}StudioBillMediaAgent.exe';
      if (File(candidate).existsSync()) return candidate;
    }
    return null;
  }

  String? resolveCaddyBinaryPath() {
    if (kIsWeb || !Platform.isWindows) return null;
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    final sibling = '$exeDir${Platform.pathSeparator}caddy.exe';
    if (File(sibling).existsSync()) return sibling;
    const programData = r'C:\ProgramData\StudioBillPro\caddy\caddy.exe';
    if (File(programData).existsSync()) return programData;
    return null;
  }

  /// Launches the background `StudioBillMediaAgent` if not already online.
  Future<bool> ensureAgentRunning() async {
    final current = await getHealth();
    if (current.ok) return true;
    if (kIsWeb) return false;

    final sep = Platform.pathSeparator;
    final bin = resolveAgentBinaryPath();
    if (bin != null) {
      await Process.start(
        bin,
        const [],
        mode: ProcessStartMode.detached,
      );
    } else {
      // Development mode fallback (macOS / Linux / debug run inside repo)
      final agentDir = '${Directory.current.path}${sep}media_agent';
      final devScript = '$agentDir${sep}bin${sep}media_agent.dart';
      if (File(devScript).existsSync()) {
        await Process.start(
          'dart',
          ['run', devScript],
          workingDirectory: agentDir,
          mode: ProcessStartMode.detached,
        );
      } else {
        return false;
      }
    }

    for (var i = 0; i < 12; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 350));
      final h = await getHealth();
      if (h.ok) return true;
    }
    return false;
  }

  /// Registers an always-on Windows Scheduled Task so sharing runs automatically when Windows starts.
  Future<String> installAlwaysOnWindowsTask() async {
    if (kIsWeb || !Platform.isWindows) {
      return 'Automatic startup is only needed on Windows PCs.';
    }
    final bin = resolveAgentBinaryPath();
    if (bin == null) {
      return 'Background sharing helper was not found next to StudioBillPro.exe.';
    }

    final result = await Process.run('schtasks', [
      '/Create',
      '/TN',
      'StudioBillMediaAgent',
      '/SC',
      'ONLOGON',
      '/RL',
      'HIGHEST',
      '/F',
      '/TR',
      '"$bin"',
    ]);
    if (result.exitCode == 0) {
      return 'Turned on! Sharing will start automatically whenever Windows opens.';
    }
    return 'Could not turn on automatic startup (${result.exitCode}). Please run as Administrator.';
  }

  Future<VaultConfigModel> getConfig() async {
    final res = await _dio.get<Map<String, dynamic>>('/admin/config');
    return VaultConfigModel.fromJson(res.data ?? const {});
  }

  Future<VaultConfigModel> updateConfig(Map<String, dynamic> patch) async {
    final res = await _dio.put<Map<String, dynamic>>('/admin/config', data: patch);
    return VaultConfigModel.fromJson(res.data ?? const {});
  }

  Future<Map<String, dynamic>> writeCaddyfile() async {
    final res = await _dio.post<Map<String, dynamic>>('/admin/caddyfile/write');
    return res.data ?? const {};
  }

  Future<List<VaultWeddingModel>> listWeddings() async {
    final res = await _dio.get<Map<String, dynamic>>('/admin/weddings');
    final list = (res.data?['weddings'] as List?) ?? const [];
    return list
        .map((e) => VaultWeddingModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<VaultWeddingModel> getWedding(String id) async {
    final res = await _dio.get<Map<String, dynamic>>('/admin/weddings/$id');
    return VaultWeddingModel.fromJson(res.data!);
  }

  Future<VaultWeddingModel> createWedding({
    required String coupleTitle,
    String eventDate = '',
    String? slug,
    String? customerId,
    String customerName = '',
    String customerMobile = '',
    String? billId,
    required String pin,
    int albumQuota = 250,
    double extraPhotoRate = 0,
    int? expiryDays,
  }) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/admin/weddings',
      data: {
        'coupleTitle': coupleTitle,
        'eventDate': eventDate,
        'slug': slug,
        'customerId': customerId,
        'customerName': customerName,
        'customerMobile': customerMobile,
        'billId': billId,
        'pin': pin,
        'albumQuota': albumQuota,
        'extraPhotoRate': extraPhotoRate,
        'expiryDays': expiryDays,
        // Always unlocked by default! Controlled remotely from Firestore if needed.
        'originalDownloadLocked': false,
      },
    );
    final created = VaultWeddingModel.fromJson(res.data!);
    await syncWeddingToFirestore(created);
    return created;
  }

  Future<VaultWeddingModel> updateWedding(
    String id,
    Map<String, dynamic> patch,
  ) async {
    final res = await _dio.patch<Map<String, dynamic>>(
      '/admin/weddings/$id',
      data: patch,
    );
    final updated = VaultWeddingModel.fromJson(res.data!);
    await syncWeddingToFirestore(updated);
    return updated;
  }

  Future<void> deleteWedding(String id, {bool deleteFiles = false}) async {
    await _dio.delete('/admin/weddings/$id', queryParameters: {
      'deleteFiles': deleteFiles.toString(),
    });
  }

  Future<VaultJobModel> importPhotoFolder({
    required String weddingId,
    required String sourceDir,
    String? folderName,
  }) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/admin/weddings/$weddingId/photos/import',
      data: {
        'sourceDir': sourceDir,
        if (folderName != null && folderName.trim().isNotEmpty)
          'folderName': folderName.trim(),
      },
    );
    return VaultJobModel.fromJson(res.data!);
  }

  Future<VaultJobModel> syncPhotosToR2(String weddingId) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/admin/weddings/$weddingId/photos/sync-r2',
    );
    return VaultJobModel.fromJson(res.data!);
  }

  Future<Map<String, dynamic>> exportSelectedOriginals(String weddingId) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/admin/weddings/$weddingId/photos/export-selected',
    );
    return res.data ?? const {};
  }

  Future<VaultVideoModel> attachVideo({
    required String weddingId,
    required String title,
    String category = 'Wedding Film',
    required String originalPath,
    String? slimPath,
    bool autoGenerateSlim = false,
  }) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/admin/weddings/$weddingId/videos',
      data: {
        'title': title,
        'category': category,
        'originalPath': originalPath,
        if (slimPath != null && slimPath.trim().isNotEmpty) 'slimPath': slimPath,
        'autoGenerateSlim': autoGenerateSlim,
      },
    );
    return VaultVideoModel.fromJson(res.data!);
  }

  Future<List<VaultJobModel>> listJobs() async {
    final res = await _dio.get<Map<String, dynamic>>('/admin/jobs');
    final list = (res.data?['jobs'] as List?) ?? const [];
    return list
        .map((e) => VaultJobModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// Syncs wedding metadata & default-unlocked payment flag to Firestore (`weddings/{id}`).
  Future<void> syncWeddingToFirestore(VaultWeddingModel wedding) async {
    try {
      await AppActivationService.instance.ensureFirebase();
      final clientId = await AppActivationService.instance.getClientId();
      final profile = await LocalDbService.instance.getBusinessProfile();
      await FirebaseFirestore.instance
          .collection('weddings')
          .doc(wedding.id)
          .set({
        'id': wedding.id,
        'slug': wedding.slug,
        'couple_title': wedding.coupleTitle,
        'event_date': wedding.eventDate,
        'customer_id': wedding.customerId,
        'customer_name': wedding.customerName,
        'customer_mobile': wedding.customerMobile,
        'bill_id': wedding.billId,
        'share_url': wedding.shareUrl,
        'direct_portal_url': wedding.directPortalUrl,
        'album_quota': wedding.albumQuota,
        'photo_count': wedding.photoCount,
        'selected_count': wedding.selectedCount,
        'video_count': wedding.videoCount,
        'selection_status': wedding.selectionStatus,
        // Remote lock controls (default false / unlocked)
        'original_download_locked': wedding.originalDownloadLocked,
        'original_lock_message': wedding.originalLockMessage,
        'studio_client_id': clientId,
        'studio_name': profile.businessName,
        'server_heartbeat_at': FieldValue.serverTimestamp(),
        'updated_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (_) {}
  }

  /// Listens to remote Firestore `weddings` docs so remote lock toggles
  /// (`original_download_locked: true/false`) propagate into the local Media Agent live!
  Future<void> startFirestoreSyncListener() async {
    if (_weddingsSub != null) return;
    try {
      await AppActivationService.instance.ensureFirebase();
      final clientId = await AppActivationService.instance.getClientId();
      _weddingsSub = FirebaseFirestore.instance
          .collection('weddings')
          .where('studio_client_id', isEqualTo: clientId)
          .snapshots()
          .listen((snapshot) async {
        for (final doc in snapshot.docs) {
          final data = doc.data();
          final locked = data['original_download_locked'] == true;
          final msg = (data['original_lock_message'] as String?)?.trim();
          try {
            await _dio.patch('/admin/weddings/${doc.id}', data: {
              'originalDownloadLocked': locked,
              if (msg != null && msg.isNotEmpty) 'originalLockMessage': msg,
            });
          } catch (_) {}
        }
      }, onError: (_) {});
    } catch (_) {}
  }

  Future<void> shareWeddingInviteViaWhatsApp(VaultWeddingModel wedding) async {
    final profile = await LocalDbService.instance.getBusinessProfile();
    final msg = StringBuffer()
      ..writeln('*${profile.businessName}* — Your Wedding Photos & Videos')
      ..writeln('')
      ..writeln('Wedding: *${wedding.coupleTitle}*')
      ..writeln('Photos to Choose for Album: ${wedding.albumQuota}')
      ..writeln('')
      ..writeln('Open Your Wedding Link:')
      ..writeln(wedding.shareUrl.isNotEmpty
          ? wedding.shareUrl
          : wedding.directPortalUrl)
      ..writeln('')
      ..writeln('Wedding Code: *${wedding.slug}*')
      ..writeln('PIN: *${wedding.accessPinPlain}*')
      ..writeln('')
      ..writeln(
        'Open the link on your phone to choose favorite photos for your album, watch your wedding video online, or download full quality!',
      );

    final digits = wedding.customerMobile.replaceAll(RegExp(r'\D'), '');
    final phone = digits.length == 10 ? '91$digits' : digits;
    final encoded = Uri.encodeComponent(msg.toString());
    final url = phone.isNotEmpty
        ? Uri.parse('https://wa.me/$phone?text=$encoded')
        : Uri.parse('https://wa.me/?text=$encoded');

    if (await canLaunchUrl(url)) {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> dispose() async {
    await _weddingsSub?.cancel();
    _weddingsSub = null;
  }
}
