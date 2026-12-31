import 'dart:convert';

enum VideoTranscodeStatus {
  pending,
  encoding,
  ready,
  failed,
  notNeeded;

  static VideoTranscodeStatus fromString(String? raw) {
    return VideoTranscodeStatus.values.firstWhere(
      (v) => v.name == raw,
      orElse: () => VideoTranscodeStatus.pending,
    );
  }
}

enum SelectionStatus {
  open,
  submitted,
  locked;

  static SelectionStatus fromString(String? raw) {
    return SelectionStatus.values.firstWhere(
      (v) => v.name == raw,
      orElse: () => SelectionStatus.open,
    );
  }
}

class R2Config {
  final bool enabled;
  final String accountId;
  final String bucket;
  final String accessKeyId;
  final String secretAccessKey;
  final String publicBaseUrl;

  const R2Config({
    this.enabled = false,
    this.accountId = '',
    this.bucket = '',
    this.accessKeyId = '',
    this.secretAccessKey = '',
    this.publicBaseUrl = '',
  });

  bool get isConfigured =>
      enabled &&
      accountId.trim().isNotEmpty &&
      bucket.trim().isNotEmpty &&
      accessKeyId.trim().isNotEmpty &&
      secretAccessKey.trim().isNotEmpty &&
      publicBaseUrl.trim().isNotEmpty;

  String get endpointHost => '${accountId.trim()}.r2.cloudflarestorage.com';

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'accountId': accountId,
        'bucket': bucket,
        'accessKeyId': accessKeyId,
        'secretAccessKey': secretAccessKey,
        'publicBaseUrl': publicBaseUrl,
      };

  factory R2Config.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const R2Config();
    return R2Config(
      enabled: json['enabled'] == true,
      accountId: (json['accountId'] as String?) ?? '',
      bucket: (json['bucket'] as String?) ?? '',
      accessKeyId: (json['accessKeyId'] as String?) ?? '',
      secretAccessKey: (json['secretAccessKey'] as String?) ?? '',
      publicBaseUrl: (json['publicBaseUrl'] as String?) ?? '',
    );
  }
}

class VaultConfig {
  final String studioName;
  final String studioTagline;
  final String studioPhone;
  final String publicBaseUrl;
  final String domainName;
  final String vaultRootDir;
  final int adminPort;
  final int publicPort;
  final int maxConcurrentStreams;
  final String hmacSecret;
  final String ffmpegPath;
  final R2Config r2;

  const VaultConfig({
    this.studioName = 'Gopal Studio',
    this.studioTagline = 'Wedding Photo Selection & Digital Film Vault',
    this.studioPhone = '',
    this.publicBaseUrl = 'http://localhost:8788',
    this.domainName = '',
    required this.vaultRootDir,
    this.adminPort = 8787,
    this.publicPort = 8788,
    this.maxConcurrentStreams = 12,
    required this.hmacSecret,
    this.ffmpegPath = 'ffmpeg',
    this.r2 = const R2Config(),
  });

  VaultConfig copyWith({
    String? studioName,
    String? studioTagline,
    String? studioPhone,
    String? publicBaseUrl,
    String? domainName,
    String? vaultRootDir,
    int? adminPort,
    int? publicPort,
    int? maxConcurrentStreams,
    String? hmacSecret,
    String? ffmpegPath,
    R2Config? r2,
  }) {
    return VaultConfig(
      studioName: studioName ?? this.studioName,
      studioTagline: studioTagline ?? this.studioTagline,
      studioPhone: studioPhone ?? this.studioPhone,
      publicBaseUrl: publicBaseUrl ?? this.publicBaseUrl,
      domainName: domainName ?? this.domainName,
      vaultRootDir: vaultRootDir ?? this.vaultRootDir,
      adminPort: adminPort ?? this.adminPort,
      publicPort: publicPort ?? this.publicPort,
      maxConcurrentStreams: maxConcurrentStreams ?? this.maxConcurrentStreams,
      hmacSecret: hmacSecret ?? this.hmacSecret,
      ffmpegPath: ffmpegPath ?? this.ffmpegPath,
      r2: r2 ?? this.r2,
    );
  }

  Map<String, dynamic> toJson({bool redactSecrets = false}) => {
        'studioName': studioName,
        'studioTagline': studioTagline,
        'studioPhone': studioPhone,
        'publicBaseUrl': publicBaseUrl,
        'domainName': domainName,
        'vaultRootDir': vaultRootDir,
        'adminPort': adminPort,
        'publicPort': publicPort,
        'maxConcurrentStreams': maxConcurrentStreams,
        if (!redactSecrets) 'hmacSecret': hmacSecret,
        'ffmpegPath': ffmpegPath,
        'r2': redactSecrets
            ? {
                'enabled': r2.enabled,
                'accountId': r2.accountId,
                'bucket': r2.bucket,
                'accessKeyId': r2.accessKeyId,
                'hasSecretKey': r2.secretAccessKey.isNotEmpty,
                'publicBaseUrl': r2.publicBaseUrl,
              }
            : r2.toJson(),
      };

  factory VaultConfig.fromJson(Map<String, dynamic> json, {required String fallbackVaultRoot, required String fallbackSecret}) {
    return VaultConfig(
      studioName: (json['studioName'] as String?) ?? 'Gopal Studio',
      studioTagline: (json['studioTagline'] as String?) ??
          'Wedding Photo Selection & Digital Film Vault',
      studioPhone: (json['studioPhone'] as String?) ?? '',
      publicBaseUrl: (json['publicBaseUrl'] as String?) ?? 'http://localhost:8788',
      domainName: (json['domainName'] as String?) ?? '',
      vaultRootDir: (json['vaultRootDir'] as String?)?.trim().isNotEmpty == true
          ? (json['vaultRootDir'] as String).trim()
          : fallbackVaultRoot,
      adminPort: (json['adminPort'] as num?)?.toInt() ?? 8787,
      publicPort: (json['publicPort'] as num?)?.toInt() ?? 8788,
      maxConcurrentStreams:
          (json['maxConcurrentStreams'] as num?)?.toInt() ?? 12,
      hmacSecret: (json['hmacSecret'] as String?)?.trim().isNotEmpty == true
          ? (json['hmacSecret'] as String).trim()
          : fallbackSecret,
      ffmpegPath: (json['ffmpegPath'] as String?) ?? 'ffmpeg',
      r2: R2Config.fromJson(json['r2'] as Map<String, dynamic>?),
    );
  }
}

class WeddingVideo {
  final String id;
  final String title;
  final String category;
  final String originalPath;
  final int originalSizeBytes;
  final String? slimPath;
  final int slimSizeBytes;
  final VideoTranscodeStatus transcodeStatus;
  final String? transcodeError;
  final double progress;
  final DateTime addedAt;

  const WeddingVideo({
    required this.id,
    required this.title,
    this.category = 'Wedding Film',
    required this.originalPath,
    this.originalSizeBytes = 0,
    this.slimPath,
    this.slimSizeBytes = 0,
    this.transcodeStatus = VideoTranscodeStatus.pending,
    this.transcodeError,
    this.progress = 0,
    required this.addedAt,
  });

  bool get hasSlimReady =>
      slimPath != null &&
      slimPath!.isNotEmpty &&
      (transcodeStatus == VideoTranscodeStatus.ready ||
          transcodeStatus == VideoTranscodeStatus.notNeeded);

  WeddingVideo copyWith({
    String? title,
    String? category,
    String? originalPath,
    int? originalSizeBytes,
    String? slimPath,
    int? slimSizeBytes,
    VideoTranscodeStatus? transcodeStatus,
    String? transcodeError,
    double? progress,
  }) {
    return WeddingVideo(
      id: id,
      title: title ?? this.title,
      category: category ?? this.category,
      originalPath: originalPath ?? this.originalPath,
      originalSizeBytes: originalSizeBytes ?? this.originalSizeBytes,
      slimPath: slimPath ?? this.slimPath,
      slimSizeBytes: slimSizeBytes ?? this.slimSizeBytes,
      transcodeStatus: transcodeStatus ?? this.transcodeStatus,
      transcodeError: transcodeError,
      progress: progress ?? this.progress,
      addedAt: addedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'category': category,
        'originalPath': originalPath,
        'originalSizeBytes': originalSizeBytes,
        'slimPath': slimPath,
        'slimSizeBytes': slimSizeBytes,
        'transcodeStatus': transcodeStatus.name,
        'transcodeError': transcodeError,
        'progress': progress,
        'addedAt': addedAt.toIso8601String(),
      };

  factory WeddingVideo.fromJson(Map<String, dynamic> json) => WeddingVideo(
        id: json['id'] as String,
        title: json['title'] as String,
        category: (json['category'] as String?) ?? 'Wedding Film',
        originalPath: json['originalPath'] as String,
        originalSizeBytes: (json['originalSizeBytes'] as num?)?.toInt() ?? 0,
        slimPath: json['slimPath'] as String?,
        slimSizeBytes: (json['slimSizeBytes'] as num?)?.toInt() ?? 0,
        transcodeStatus:
            VideoTranscodeStatus.fromString(json['transcodeStatus'] as String?),
        transcodeError: json['transcodeError'] as String?,
        progress: (json['progress'] as num?)?.toDouble() ?? 0,
        addedAt: DateTime.tryParse((json['addedAt'] as String?) ?? '') ??
            DateTime.now(),
      );
}

class WeddingPhoto {
  final String id;
  final String folderName;
  final String fileName;
  final String originalPath;
  final String? thumbPath;
  final String? previewPath;
  final String? thumbR2Url;
  final String? previewR2Url;
  final bool selected;
  final String comment;
  final DateTime? updatedAt;

  const WeddingPhoto({
    required this.id,
    required this.folderName,
    required this.fileName,
    required this.originalPath,
    this.thumbPath,
    this.previewPath,
    this.thumbR2Url,
    this.previewR2Url,
    this.selected = false,
    this.comment = '',
    this.updatedAt,
  });

  WeddingPhoto copyWith({
    String? folderName,
    String? fileName,
    String? originalPath,
    String? thumbPath,
    String? previewPath,
    String? thumbR2Url,
    String? previewR2Url,
    bool? selected,
    String? comment,
    DateTime? updatedAt,
  }) {
    return WeddingPhoto(
      id: id,
      folderName: folderName ?? this.folderName,
      fileName: fileName ?? this.fileName,
      originalPath: originalPath ?? this.originalPath,
      thumbPath: thumbPath ?? this.thumbPath,
      previewPath: previewPath ?? this.previewPath,
      thumbR2Url: thumbR2Url ?? this.thumbR2Url,
      previewR2Url: previewR2Url ?? this.previewR2Url,
      selected: selected ?? this.selected,
      comment: comment ?? this.comment,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'folderName': folderName,
        'fileName': fileName,
        'originalPath': originalPath,
        'thumbPath': thumbPath,
        'previewPath': previewPath,
        'thumbR2Url': thumbR2Url,
        'previewR2Url': previewR2Url,
        'selected': selected,
        'comment': comment,
        'updatedAt': updatedAt?.toIso8601String(),
      };

  factory WeddingPhoto.fromJson(Map<String, dynamic> json) => WeddingPhoto(
        id: json['id'] as String,
        folderName: (json['folderName'] as String?) ?? 'All Photos',
        fileName: json['fileName'] as String,
        originalPath: json['originalPath'] as String,
        thumbPath: json['thumbPath'] as String?,
        previewPath: json['previewPath'] as String?,
        thumbR2Url: json['thumbR2Url'] as String?,
        previewR2Url: json['previewR2Url'] as String?,
        selected: json['selected'] == true,
        comment: (json['comment'] as String?) ?? '',
        updatedAt: DateTime.tryParse((json['updatedAt'] as String?) ?? ''),
      );
}

class WeddingProject {
  final String id;
  final String slug;
  final String coupleTitle;
  final String eventDate;
  final String? customerId;
  final String customerName;
  final String customerMobile;
  final String? billId;
  final String accessPinSalt;
  final String accessPinHash;
  final String accessPinPlain; // Stored locally only for WhatsApp quick share by studio
  final String shareToken;
  final int albumQuota;
  final double extraPhotoRate;
  final SelectionStatus selectionStatus;
  /// Defaults to false (UNLOCKED by default) and can be toggled remotely from Firestore.
  final bool originalDownloadLocked;
  final String originalLockMessage;
  final DateTime createdAt;
  final DateTime? expiresAt;
  final List<WeddingVideo> videos;
  final List<WeddingPhoto> photos;

  const WeddingProject({
    required this.id,
    required this.slug,
    required this.coupleTitle,
    required this.eventDate,
    this.customerId,
    this.customerName = '',
    this.customerMobile = '',
    this.billId,
    required this.accessPinSalt,
    required this.accessPinHash,
    this.accessPinPlain = '',
    required this.shareToken,
    this.albumQuota = 250,
    this.extraPhotoRate = 0,
    this.selectionStatus = SelectionStatus.open,
    this.originalDownloadLocked = false,
    this.originalLockMessage =
        'Original studio quality download is currently locked. Please contact Gopal Studio.',
    required this.createdAt,
    this.expiresAt,
    this.videos = const [],
    this.photos = const [],
  });

  int get selectedPhotoCount => photos.where((p) => p.selected).length;

  bool get isExpired =>
      expiresAt != null && DateTime.now().isAfter(expiresAt!);

  WeddingProject copyWith({
    String? slug,
    String? coupleTitle,
    String? eventDate,
    String? customerId,
    String? customerName,
    String? customerMobile,
    String? billId,
    String? accessPinSalt,
    String? accessPinHash,
    String? accessPinPlain,
    String? shareToken,
    int? albumQuota,
    double? extraPhotoRate,
    SelectionStatus? selectionStatus,
    bool? originalDownloadLocked,
    String? originalLockMessage,
    DateTime? expiresAt,
    List<WeddingVideo>? videos,
    List<WeddingPhoto>? photos,
  }) {
    return WeddingProject(
      id: id,
      slug: slug ?? this.slug,
      coupleTitle: coupleTitle ?? this.coupleTitle,
      eventDate: eventDate ?? this.eventDate,
      customerId: customerId ?? this.customerId,
      customerName: customerName ?? this.customerName,
      customerMobile: customerMobile ?? this.customerMobile,
      billId: billId ?? this.billId,
      accessPinSalt: accessPinSalt ?? this.accessPinSalt,
      accessPinHash: accessPinHash ?? this.accessPinHash,
      accessPinPlain: accessPinPlain ?? this.accessPinPlain,
      shareToken: shareToken ?? this.shareToken,
      albumQuota: albumQuota ?? this.albumQuota,
      extraPhotoRate: extraPhotoRate ?? this.extraPhotoRate,
      selectionStatus: selectionStatus ?? this.selectionStatus,
      originalDownloadLocked:
          originalDownloadLocked ?? this.originalDownloadLocked,
      originalLockMessage: originalLockMessage ?? this.originalLockMessage,
      createdAt: createdAt,
      expiresAt: expiresAt ?? this.expiresAt,
      videos: videos ?? this.videos,
      photos: photos ?? this.photos,
    );
  }

  Map<String, dynamic> toJson({bool publicSafe = false}) => {
        'id': id,
        'slug': slug,
        'coupleTitle': coupleTitle,
        'eventDate': eventDate,
        'customerId': customerId,
        'customerName': customerName,
        'customerMobile': publicSafe ? '' : customerMobile,
        'billId': billId,
        if (!publicSafe) 'accessPinSalt': accessPinSalt,
        if (!publicSafe) 'accessPinHash': accessPinHash,
        if (!publicSafe) 'accessPinPlain': accessPinPlain,
        if (!publicSafe) 'shareToken': shareToken,
        'albumQuota': albumQuota,
        'extraPhotoRate': extraPhotoRate,
        'selectionStatus': selectionStatus.name,
        'originalDownloadLocked': originalDownloadLocked,
        'originalLockMessage': originalLockMessage,
        'createdAt': createdAt.toIso8601String(),
        'expiresAt': expiresAt?.toIso8601String(),
        'photoCount': photos.length,
        'selectedCount': selectedPhotoCount,
        'videoCount': videos.length,
        if (!publicSafe) 'videos': videos.map((v) => v.toJson()).toList(),
        if (!publicSafe) 'photos': photos.map((p) => p.toJson()).toList(),
      };

  factory WeddingProject.fromJson(Map<String, dynamic> json) => WeddingProject(
        id: json['id'] as String,
        slug: json['slug'] as String,
        coupleTitle: json['coupleTitle'] as String,
        eventDate: (json['eventDate'] as String?) ?? '',
        customerId: json['customerId'] as String?,
        customerName: (json['customerName'] as String?) ?? '',
        customerMobile: (json['customerMobile'] as String?) ?? '',
        billId: json['billId'] as String?,
        accessPinSalt: (json['accessPinSalt'] as String?) ?? '',
        accessPinHash: (json['accessPinHash'] as String?) ?? '',
        accessPinPlain: (json['accessPinPlain'] as String?) ?? '',
        shareToken: (json['shareToken'] as String?) ?? '',
        albumQuota: (json['albumQuota'] as num?)?.toInt() ?? 250,
        extraPhotoRate: (json['extraPhotoRate'] as num?)?.toDouble() ?? 0,
        selectionStatus:
            SelectionStatus.fromString(json['selectionStatus'] as String?),
        originalDownloadLocked: json['originalDownloadLocked'] == true,
        originalLockMessage: (json['originalLockMessage'] as String?) ??
            'Original studio quality download is currently locked. Please contact Gopal Studio.',
        createdAt: DateTime.tryParse((json['createdAt'] as String?) ?? '') ??
            DateTime.now(),
        expiresAt: json['expiresAt'] != null
            ? DateTime.tryParse(json['expiresAt'] as String)
            : null,
        videos: (json['videos'] as List?)
                ?.map((e) => WeddingVideo.fromJson(e as Map<String, dynamic>))
                .toList() ??
            const [],
        photos: (json['photos'] as List?)
                ?.map((e) => WeddingPhoto.fromJson(e as Map<String, dynamic>))
                .toList() ??
            const [],
      );
}

class MediaJob {
  final String id;
  final String weddingId;
  final String type; // 'photos' | 'video_slim' | 'r2_sync'
  final String status; // 'queued' | 'running' | 'done' | 'failed'
  final double progress;
  final String message;

  const MediaJob({
    required this.id,
    required this.weddingId,
    required this.type,
    this.status = 'queued',
    this.progress = 0,
    this.message = '',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'weddingId': weddingId,
        'type': type,
        'status': status,
        'progress': progress,
        'message': message,
      };
}

String encodePrettyJson(Object data) =>
    const JsonEncoder.withIndent('  ').convert(data);
