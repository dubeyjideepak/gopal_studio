import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';
import 'models.dart';
import 'security.dart';

class VaultStore {
  final String dataDir;
  late VaultConfig _config;
  final Map<String, WeddingProject> _weddings = {};
  final _uuid = const Uuid();
  Future<void> _saveQueue = Future.value();

  VaultStore({required this.dataDir});

  VaultConfig get config => _config;
  List<WeddingProject> get weddings {
    final list = _weddings.values.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  String get _indexFilePath => p.join(dataDir, 'vault_index.json');
  String get _configFilePath => p.join(dataDir, 'vault_config.json');

  Future<void> init() async {
    await Directory(dataDir).create(recursive: true);

    final cfgFile = File(_configFilePath);
    if (await cfgFile.exists()) {
      try {
        final raw =
            jsonDecode(await cfgFile.readAsString()) as Map<String, dynamic>;
        _config = VaultConfig.fromJson(
          raw,
          fallbackVaultRoot: p.join(dataDir, 'weddings'),
          fallbackSecret: VaultSecurity.randomHex(32),
        );
      } catch (_) {
        _config = _defaultConfig();
        await _saveConfig();
      }
    } else {
      _config = _defaultConfig();
      await _saveConfig();
    }

    await Directory(_config.vaultRootDir).create(recursive: true);

    final idxFile = File(_indexFilePath);
    if (await idxFile.exists()) {
      try {
        final raw =
            jsonDecode(await idxFile.readAsString()) as Map<String, dynamic>;
        final list = (raw['weddings'] as List?) ?? const [];
        for (final item in list) {
          final w = WeddingProject.fromJson(item as Map<String, dynamic>);
          _weddings[w.id] = w;
        }
      } catch (_) {
        // Ignore corrupt cache and start clean if unreadable
      }
    }
  }

  VaultConfig _defaultConfig() => VaultConfig(
        vaultRootDir: p.join(dataDir, 'weddings'),
        hmacSecret: VaultSecurity.randomHex(32),
      );

  Future<void> _atomicWrite(String path, String content) {
    _saveQueue = _saveQueue.then((_) async {
      final target = File(path);
      await target.parent.create(recursive: true);
      final tmp = File('$path.tmp');
      await tmp.writeAsString(content, flush: true);
      if (await target.exists()) {
        await target.delete();
      }
      await tmp.rename(path);
    });
    return _saveQueue;
  }

  Future<void> _saveConfig() => _atomicWrite(
        _configFilePath,
        encodePrettyJson(_config.toJson()),
      );

  Future<void> _saveIndex() => _atomicWrite(
        _indexFilePath,
        encodePrettyJson({
          'version': 1,
          'updatedAt': DateTime.now().toIso8601String(),
          'weddings': _weddings.values.map((w) => w.toJson()).toList(),
        }),
      );

  Future<VaultConfig> updateConfig(VaultConfig updated) async {
    _config = updated;
    await Directory(_config.vaultRootDir).create(recursive: true);
    await _saveConfig();
    return _config;
  }

  String weddingBaseDir(String weddingId) =>
      VaultSecurity.safeJoinInside(_config.vaultRootDir, [weddingId]);

  String weddingThumbsDir(String weddingId) =>
      VaultSecurity.safeJoinInside(weddingBaseDir(weddingId), ['photos', 'thumbs']);

  String weddingPreviewsDir(String weddingId) => VaultSecurity.safeJoinInside(
      weddingBaseDir(weddingId), ['photos', 'previews']);

  String weddingSelectedExportDir(String weddingId) =>
      VaultSecurity.safeJoinInside(
          weddingBaseDir(weddingId), ['photos', 'selected_for_album']);

  String weddingSlimVideosDir(String weddingId) => VaultSecurity.safeJoinInside(
      weddingBaseDir(weddingId), ['videos', 'slim']);

  WeddingProject? getWedding(String id) => _weddings[id];

  WeddingProject? findWeddingBySlugOrCode(String codeOrSlug) {
    final normalized = codeOrSlug.trim().toLowerCase();
    for (final w in _weddings.values) {
      if (w.id.toLowerCase() == normalized ||
          w.slug.toLowerCase() == normalized) {
        return w;
      }
    }
    return null;
  }

  WeddingProject? findWeddingByShareToken(String token) {
    final t = token.trim();
    if (t.isEmpty) return null;
    for (final w in _weddings.values) {
      if (VaultSecurity.constantTimeEquals(w.shareToken, t)) {
        return w;
      }
    }
    return null;
  }

  Future<WeddingProject> createWedding({
    String? id,
    required String coupleTitle,
    String eventDate = '',
    String? customSlug,
    String? customerId,
    String customerName = '',
    String customerMobile = '',
    String? billId,
    required String pin,
    int albumQuota = 250,
    double extraPhotoRate = 0,
    DateTime? expiresAt,
    bool originalDownloadLocked = false,
    String? originalLockMessage,
  }) async {
    final wid = (id != null && id.trim().isNotEmpty) ? id.trim() : _uuid.v4();
    var slug = VaultSecurity.sanitizeSlug(
      (customSlug != null && customSlug.trim().isNotEmpty)
          ? customSlug
          : coupleTitle,
    );
    // Ensure unique slug across multi-wedding vault
    if (_weddings.values.any((w) => w.slug == slug && w.id != wid)) {
      slug = '$slug-${wid.substring(0, 4)}';
    }

    final salt = VaultSecurity.generatePinSalt();
    final effectivePin = pin.trim().isEmpty ? '1234' : pin.trim();
    final project = WeddingProject(
      id: wid,
      slug: slug,
      coupleTitle: coupleTitle.trim(),
      eventDate: eventDate.trim(),
      customerId: customerId,
      customerName: customerName.trim(),
      customerMobile: customerMobile.trim(),
      billId: billId,
      accessPinSalt: salt,
      accessPinHash: VaultSecurity.hashPin(effectivePin, salt),
      accessPinPlain: effectivePin,
      shareToken: VaultSecurity.randomHex(16),
      albumQuota: albumQuota,
      extraPhotoRate: extraPhotoRate,
      originalDownloadLocked: originalDownloadLocked,
      originalLockMessage: (originalLockMessage != null &&
              originalLockMessage.trim().isNotEmpty)
          ? originalLockMessage.trim()
          : 'Original studio quality download is currently locked. Please contact ${_config.studioName}.',
      createdAt: DateTime.now(),
      expiresAt: expiresAt,
    );

    await Directory(weddingThumbsDir(wid)).create(recursive: true);
    await Directory(weddingPreviewsDir(wid)).create(recursive: true);
    await Directory(weddingSlimVideosDir(wid)).create(recursive: true);

    _weddings[wid] = project;
    await _saveIndex();
    return project;
  }

  Future<WeddingProject> upsertWedding(WeddingProject project) async {
    _weddings[project.id] = project;
    await _saveIndex();
    return project;
  }

  Future<bool> deleteWedding(String weddingId, {bool deleteFiles = false}) async {
    final removed = _weddings.remove(weddingId);
    if (removed == null) return false;
    if (deleteFiles) {
      final dir = Directory(weddingBaseDir(weddingId));
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    }
    await _saveIndex();
    return true;
  }

  Future<WeddingProject?> applySelectionUpdates({
    required String weddingId,
    required List<Map<String, dynamic>> updates,
    SelectionStatus? nextStatus,
  }) async {
    final project = _weddings[weddingId];
    if (project == null) return null;

    final byId = <String, Map<String, dynamic>>{};
    for (final u in updates) {
      final pid = u['photoId'] as String?;
      if (pid != null) byId[pid] = u;
    }

    final now = DateTime.now();
    final updatedPhotos = project.photos.map((photo) {
      final patch = byId[photo.id];
      if (patch == null) return photo;
      return photo.copyWith(
        selected: patch.containsKey('selected')
            ? patch['selected'] == true
            : photo.selected,
        comment: patch.containsKey('comment')
            ? (patch['comment'] as String? ?? '')
            : photo.comment,
        updatedAt: now,
      );
    }).toList();

    final updated = project.copyWith(
      photos: updatedPhotos,
      selectionStatus: nextStatus ?? project.selectionStatus,
    );
    _weddings[weddingId] = updated;
    await _saveIndex();
    return updated;
  }

  Future<Map<String, dynamic>> exportSelectedOriginals(String weddingId) async {
    final project = _weddings[weddingId];
    if (project == null) {
      throw StateError('Wedding not found: $weddingId');
    }

    final exportDir = weddingSelectedExportDir(weddingId);
    await Directory(exportDir).create(recursive: true);

    var copied = 0;
    var missing = 0;
    final manifestLines = <String>[];

    for (final photo in project.photos.where((p) => p.selected)) {
      final src = File(photo.originalPath);
      if (!await src.exists()) {
        missing++;
        continue;
      }
      final safeFolder = VaultSecurity.sanitizeSlug(photo.folderName);
      final destFolder = p.join(exportDir, safeFolder);
      await Directory(destFolder).create(recursive: true);
      final destPath = p.join(destFolder, photo.fileName);
      await src.copy(destPath);
      copied++;
      final noteSuffix =
          photo.comment.trim().isNotEmpty ? ' | Note: ${photo.comment.trim()}' : '';
      manifestLines.add('${photo.folderName}/${photo.fileName}$noteSuffix');
    }

    final notesFile = File(p.join(exportDir, 'selection_manifest.txt'));
    await notesFile.writeAsString(
      'Wedding: ${project.coupleTitle}\n'
      'Exported: ${DateTime.now().toIso8601String()}\n'
      'Selected Photos: $copied (Missing: $missing)\n'
      '----------------------------------------\n'
      '${manifestLines.join('\n')}\n',
    );

    return {
      'weddingId': weddingId,
      'exportDir': exportDir,
      'copied': copied,
      'missing': missing,
      'manifestPath': notesFile.path,
    };
  }

  /// Generates a ready-to-run Caddyfile terminating TLS via Let's Encrypt on port 443.
  String buildCaddyfileContent() {
    final domain = _config.domainName.trim();
    final siteAddress = domain.isNotEmpty ? domain : ':80';
    return '''# Auto-generated by StudioBill Pro Media Agent
# Point DNS A-record for ${domain.isNotEmpty ? domain : '<your-domain>'} to your Static Public IPv4
# Forward router ports 80 & 443 (TCP) -> this PC

$siteAddress {
  encode zstd gzip

  # Public Customer Portal, Photos, Streaming & Downloads (never exposes localhost-only admin port)
  reverse_proxy 127.0.0.1:${_config.publicPort} {
    flush_interval -1
  }
}
''';
  }
}
