class VaultHealth {
  final bool ok;
  final int adminPort;
  final int publicPort;
  final int activeVideoStreams;
  final int maxConcurrentStreams;
  final bool ffmpegAvailable;
  final bool r2Configured;
  final int weddingCount;
  final int jobsRunning;
  final int uptimeSeconds;

  const VaultHealth({
    this.ok = false,
    this.adminPort = 8787,
    this.publicPort = 8788,
    this.activeVideoStreams = 0,
    this.maxConcurrentStreams = 12,
    this.ffmpegAvailable = false,
    this.r2Configured = false,
    this.weddingCount = 0,
    this.jobsRunning = 0,
    this.uptimeSeconds = 0,
  });

  factory VaultHealth.fromJson(Map<String, dynamic> json) => VaultHealth(
        ok: json['ok'] == true,
        adminPort: (json['adminPort'] as num?)?.toInt() ?? 8787,
        publicPort: (json['publicPort'] as num?)?.toInt() ?? 8788,
        activeVideoStreams: (json['activeVideoStreams'] as num?)?.toInt() ?? 0,
        maxConcurrentStreams:
            (json['maxConcurrentStreams'] as num?)?.toInt() ?? 12,
        ffmpegAvailable: json['ffmpegAvailable'] == true,
        r2Configured: json['r2Configured'] == true,
        weddingCount: (json['weddingCount'] as num?)?.toInt() ?? 0,
        jobsRunning: (json['jobsRunning'] as num?)?.toInt() ?? 0,
        uptimeSeconds: (json['uptimeSeconds'] as num?)?.toInt() ?? 0,
      );
}

class VaultR2ConfigModel {
  final bool enabled;
  final String accountId;
  final String bucket;
  final String accessKeyId;
  final bool hasSecretKey;
  final String publicBaseUrl;

  const VaultR2ConfigModel({
    this.enabled = false,
    this.accountId = '',
    this.bucket = '',
    this.accessKeyId = '',
    this.hasSecretKey = false,
    this.publicBaseUrl = '',
  });

  factory VaultR2ConfigModel.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const VaultR2ConfigModel();
    return VaultR2ConfigModel(
      enabled: json['enabled'] == true,
      accountId: (json['accountId'] as String?) ?? '',
      bucket: (json['bucket'] as String?) ?? '',
      accessKeyId: (json['accessKeyId'] as String?) ?? '',
      hasSecretKey: json['hasSecretKey'] == true,
      publicBaseUrl: (json['publicBaseUrl'] as String?) ?? '',
    );
  }
}

class VaultConfigModel {
  final String studioName;
  final String studioTagline;
  final String studioPhone;
  final String publicBaseUrl;
  final String domainName;
  final String vaultRootDir;
  final int adminPort;
  final int publicPort;
  final int maxConcurrentStreams;
  final String ffmpegPath;
  final VaultR2ConfigModel r2;

  const VaultConfigModel({
    this.studioName = 'Gopal Studio',
    this.studioTagline = 'Wedding Photo Selection & Digital Film Vault',
    this.studioPhone = '',
    this.publicBaseUrl = 'http://localhost:8788',
    this.domainName = '',
    this.vaultRootDir = '',
    this.adminPort = 8787,
    this.publicPort = 8788,
    this.maxConcurrentStreams = 12,
    this.ffmpegPath = 'ffmpeg',
    this.r2 = const VaultR2ConfigModel(),
  });

  factory VaultConfigModel.fromJson(Map<String, dynamic> json) =>
      VaultConfigModel(
        studioName: (json['studioName'] as String?) ?? 'Gopal Studio',
        studioTagline: (json['studioTagline'] as String?) ??
            'Wedding Photo Selection & Digital Film Vault',
        studioPhone: (json['studioPhone'] as String?) ?? '',
        publicBaseUrl:
            (json['publicBaseUrl'] as String?) ?? 'http://localhost:8788',
        domainName: (json['domainName'] as String?) ?? '',
        vaultRootDir: (json['vaultRootDir'] as String?) ?? '',
        adminPort: (json['adminPort'] as num?)?.toInt() ?? 8787,
        publicPort: (json['publicPort'] as num?)?.toInt() ?? 8788,
        maxConcurrentStreams:
            (json['maxConcurrentStreams'] as num?)?.toInt() ?? 12,
        ffmpegPath: (json['ffmpegPath'] as String?) ?? 'ffmpeg',
        r2: VaultR2ConfigModel.fromJson(json['r2'] as Map<String, dynamic>?),
      );
}

class VaultVideoModel {
  final String id;
  final String title;
  final String category;
  final String originalPath;
  final int originalSizeBytes;
  final String? slimPath;
  final int slimSizeBytes;
  final String transcodeStatus;
  final String? transcodeError;

  const VaultVideoModel({
    required this.id,
    required this.title,
    required this.category,
    required this.originalPath,
    required this.originalSizeBytes,
    this.slimPath,
    required this.slimSizeBytes,
    required this.transcodeStatus,
    this.transcodeError,
  });

  factory VaultVideoModel.fromJson(Map<String, dynamic> json) =>
      VaultVideoModel(
        id: json['id'] as String,
        title: (json['title'] as String?) ?? 'Wedding Film',
        category: (json['category'] as String?) ?? 'Wedding Film',
        originalPath: (json['originalPath'] as String?) ?? '',
        originalSizeBytes: (json['originalSizeBytes'] as num?)?.toInt() ?? 0,
        slimPath: json['slimPath'] as String?,
        slimSizeBytes: (json['slimSizeBytes'] as num?)?.toInt() ?? 0,
        transcodeStatus: (json['transcodeStatus'] as String?) ?? 'pending',
        transcodeError: json['transcodeError'] as String?,
      );
}

class VaultPhotoModel {
  final String id;
  final String folderName;
  final String fileName;
  final bool selected;
  final String comment;
  final String? thumbR2Url;
  final String? previewR2Url;

  const VaultPhotoModel({
    required this.id,
    required this.folderName,
    required this.fileName,
    this.selected = false,
    this.comment = '',
    this.thumbR2Url,
    this.previewR2Url,
  });

  factory VaultPhotoModel.fromJson(Map<String, dynamic> json) =>
      VaultPhotoModel(
        id: json['id'] as String,
        folderName: (json['folderName'] as String?) ?? 'All Photos',
        fileName: (json['fileName'] as String?) ?? '',
        selected: json['selected'] == true,
        comment: (json['comment'] as String?) ?? '',
        thumbR2Url: json['thumbR2Url'] as String?,
        previewR2Url: json['previewR2Url'] as String?,
      );
}

class VaultWeddingModel {
  final String id;
  final String slug;
  final String coupleTitle;
  final String eventDate;
  final String? customerId;
  final String customerName;
  final String customerMobile;
  final String? billId;
  final String accessPinPlain;
  final String shareUrl;
  final String directPortalUrl;
  final int albumQuota;
  final double extraPhotoRate;
  final String selectionStatus;
  final bool originalDownloadLocked;
  final String originalLockMessage;
  final int photoCount;
  final int selectedCount;
  final int videoCount;
  final DateTime createdAt;
  final DateTime? expiresAt;
  final List<VaultVideoModel> videos;
  final List<VaultPhotoModel> photos;

  const VaultWeddingModel({
    required this.id,
    required this.slug,
    required this.coupleTitle,
    required this.eventDate,
    this.customerId,
    this.customerName = '',
    this.customerMobile = '',
    this.billId,
    this.accessPinPlain = '',
    this.shareUrl = '',
    this.directPortalUrl = '',
    this.albumQuota = 250,
    this.extraPhotoRate = 0,
    this.selectionStatus = 'open',
    this.originalDownloadLocked = false,
    this.originalLockMessage = '',
    this.photoCount = 0,
    this.selectedCount = 0,
    this.videoCount = 0,
    required this.createdAt,
    this.expiresAt,
    this.videos = const [],
    this.photos = const [],
  });

  factory VaultWeddingModel.fromJson(Map<String, dynamic> json) {
    final photos = (json['photos'] as List?)
            ?.map((e) => VaultPhotoModel.fromJson(e as Map<String, dynamic>))
            .toList() ??
        const <VaultPhotoModel>[];
    final videos = (json['videos'] as List?)
            ?.map((e) => VaultVideoModel.fromJson(e as Map<String, dynamic>))
            .toList() ??
        const <VaultVideoModel>[];

    return VaultWeddingModel(
      id: json['id'] as String,
      slug: (json['slug'] as String?) ?? '',
      coupleTitle: (json['coupleTitle'] as String?) ?? '',
      eventDate: (json['eventDate'] as String?) ?? '',
      customerId: json['customerId'] as String?,
      customerName: (json['customerName'] as String?) ?? '',
      customerMobile: (json['customerMobile'] as String?) ?? '',
      billId: json['billId'] as String?,
      accessPinPlain: (json['accessPinPlain'] as String?) ?? '',
      shareUrl: (json['shareUrl'] as String?) ?? '',
      directPortalUrl: (json['directPortalUrl'] as String?) ?? '',
      albumQuota: (json['albumQuota'] as num?)?.toInt() ?? 250,
      extraPhotoRate: (json['extraPhotoRate'] as num?)?.toDouble() ?? 0,
      selectionStatus: (json['selectionStatus'] as String?) ?? 'open',
      originalDownloadLocked: json['originalDownloadLocked'] == true,
      originalLockMessage: (json['originalLockMessage'] as String?) ?? '',
      photoCount: (json['photoCount'] as num?)?.toInt() ?? photos.length,
      selectedCount: (json['selectedCount'] as num?)?.toInt() ??
          photos.where((p) => p.selected).length,
      videoCount: (json['videoCount'] as num?)?.toInt() ?? videos.length,
      createdAt: DateTime.tryParse((json['createdAt'] as String?) ?? '') ??
          DateTime.now(),
      expiresAt: json['expiresAt'] != null
          ? DateTime.tryParse(json['expiresAt'] as String)
          : null,
      videos: videos,
      photos: photos,
    );
  }
}

class VaultJobModel {
  final String id;
  final String weddingId;
  final String type;
  final String status;
  final double progress;
  final String message;

  const VaultJobModel({
    required this.id,
    required this.weddingId,
    required this.type,
    required this.status,
    this.progress = 0,
    this.message = '',
  });

  factory VaultJobModel.fromJson(Map<String, dynamic> json) => VaultJobModel(
        id: (json['id'] as String?) ?? '',
        weddingId: (json['weddingId'] as String?) ?? '',
        type: (json['type'] as String?) ?? '',
        status: (json['status'] as String?) ?? '',
        progress: (json['progress'] as num?)?.toDouble() ?? 0,
        message: (json['message'] as String?) ?? '',
      );
}

String formatVaultBytes(int bytes) {
  if (bytes <= 0) return '0 B';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var val = bytes.toDouble();
  var idx = 0;
  while (val >= 1024 && idx < units.length - 1) {
    val /= 1024;
    idx++;
  }
  return '${val.toStringAsFixed(idx >= 2 ? 2 : 0)} ${units[idx]}';
}
