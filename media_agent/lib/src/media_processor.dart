import 'dart:async';
import 'dart:io';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';
import 'models.dart';
import 'r2_uploader.dart';
import 'security.dart';
import 'vault_store.dart';

class MediaProcessor {
  static const _supportedPhotoExts = {'.jpg', '.jpeg', '.png', '.webp'};

  final VaultStore store;
  final R2Uploader r2Uploader;
  final _uuid = const Uuid();
  final Map<String, MediaJob> _jobs = {};
  final List<Future<void> Function()> _taskQueue = [];
  bool _runningQueue = false;

  MediaProcessor({required this.store, R2Uploader? r2Uploader})
      : r2Uploader = r2Uploader ?? R2Uploader();

  List<MediaJob> get jobs => _jobs.values.toList();

  Future<bool> isFfmpegAvailable() async {
    try {
      final result = await Process.run(
        store.config.ffmpegPath,
        const ['-version'],
      );
      return result.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _hasNvencEncoder() async {
    try {
      final result = await Process.run(
        store.config.ffmpegPath,
        const ['-hide_banner', '-encoders'],
      );
      return result.exitCode == 0 &&
          result.stdout.toString().contains('h264_nvenc');
    } catch (_) {
      return false;
    }
  }

  void _enqueue(Future<void> Function() task) {
    _taskQueue.add(task);
    if (!_runningQueue) {
      unawaited(_drainQueue());
    }
  }

  Future<void> _drainQueue() async {
    _runningQueue = true;
    try {
      while (_taskQueue.isNotEmpty) {
        final task = _taskQueue.removeAt(0);
        try {
          await task();
        } catch (_) {}
      }
    } finally {
      _runningQueue = false;
    }
  }

  /// Imports photos recursively from [sourceDir], creating 400px thumbnails
  /// and 1600px watermarked previews synchronously or via queued job.
  Future<MediaJob> importPhotoFolder({
    required String weddingId,
    required String sourceDir,
    String? defaultFolderName,
    bool runInBackground = true,
  }) async {
    final project = store.getWedding(weddingId);
    if (project == null) {
      throw StateError('Wedding not found: $weddingId');
    }
    final dir = Directory(sourceDir);
    if (!await dir.exists()) {
      throw StateError('Source photo folder does not exist: $sourceDir');
    }

    final jobId = _uuid.v4();
    _jobs[jobId] = MediaJob(
      id: jobId,
      weddingId: weddingId,
      type: 'photos',
      status: runInBackground ? 'queued' : 'running',
      message: 'Scanning photos in $sourceDir',
    );

    Future<void> work() async {
      await _processPhotoImport(
        jobId: jobId,
        weddingId: weddingId,
        sourceDir: sourceDir,
        defaultFolderName: defaultFolderName,
      );
    }

    if (runInBackground) {
      _enqueue(work);
    } else {
      await work();
    }
    return _jobs[jobId]!;
  }

  Future<void> _processPhotoImport({
    required String jobId,
    required String weddingId,
    required String sourceDir,
    String? defaultFolderName,
  }) async {
    _jobs[jobId] = MediaJob(
      id: jobId,
      weddingId: weddingId,
      type: 'photos',
      status: 'running',
      progress: 0.05,
      message: 'Generating thumbnails & watermarked previews...',
    );

    try {
      final rootPath = p.canonicalize(sourceDir);
      final files = <File>[];
      await for (final entity in Directory(rootPath).list(recursive: true)) {
        if (entity is File) {
          final ext = p.extension(entity.path).toLowerCase();
          if (_supportedPhotoExts.contains(ext)) {
            files.add(entity);
          }
        }
      }
      files.sort((a, b) => a.path.compareTo(b.path));

      final existing = store.getWedding(weddingId);
      if (existing == null) return;

      final knownPaths = {
        for (final photo in existing.photos)
          p.canonicalize(photo.originalPath): photo,
      };
      final resultPhotos = List<WeddingPhoto>.from(existing.photos);

      final thumbsDir = store.weddingThumbsDir(weddingId);
      final previewsDir = store.weddingPreviewsDir(weddingId);
      await Directory(thumbsDir).create(recursive: true);
      await Directory(previewsDir).create(recursive: true);

      final brandText = store.config.studioName.trim().isNotEmpty
          ? store.config.studioName.trim()
          : 'Gopal Studio';

      for (var i = 0; i < files.length; i++) {
        final file = files[i];
        final canonicalOrig = p.canonicalize(file.path);
        final relDir = p.dirname(p.relative(canonicalOrig, from: rootPath));
        final folderName = (relDir == '.' || relDir.isEmpty)
            ? (defaultFolderName?.trim().isNotEmpty == true
                ? defaultFolderName!.trim()
                : p.basename(rootPath))
            : p.basename(relDir);

        final existingPhoto = knownPaths[canonicalOrig];
        final photoId = existingPhoto?.id ?? _uuid.v4();
        final thumbPath = p.join(thumbsDir, '$photoId.jpg');
        final previewPath = p.join(previewsDir, '$photoId.jpg');

        if (!await File(thumbPath).exists() ||
            !await File(previewPath).exists()) {
          await _generateThumbAndWatermarkedPreview(
            source: file,
            thumbOut: File(thumbPath),
            previewOut: File(previewPath),
            watermarkText: brandText,
          );
        }

        String? thumbR2Url = existingPhoto?.thumbR2Url;
        String? previewR2Url = existingPhoto?.previewR2Url;

        if (store.config.r2.isConfigured) {
          if (thumbR2Url == null || thumbR2Url.isEmpty) {
            final res = await r2Uploader.uploadFile(
              config: store.config.r2,
              file: File(thumbPath),
              objectKey: 'weddings/$weddingId/thumbs/$photoId.jpg',
              contentType: 'image/jpeg',
            );
            if (res.success) thumbR2Url = res.publicUrl;
          }
          if (previewR2Url == null || previewR2Url.isEmpty) {
            final res = await r2Uploader.uploadFile(
              config: store.config.r2,
              file: File(previewPath),
              objectKey: 'weddings/$weddingId/previews/$photoId.jpg',
              contentType: 'image/jpeg',
            );
            if (res.success) previewR2Url = res.publicUrl;
          }
        }

        final updatedPhoto = WeddingPhoto(
          id: photoId,
          folderName: folderName,
          fileName: p.basename(file.path),
          originalPath: canonicalOrig,
          thumbPath: thumbPath,
          previewPath: previewPath,
          thumbR2Url: thumbR2Url,
          previewR2Url: previewR2Url,
          selected: existingPhoto?.selected ?? false,
          comment: existingPhoto?.comment ?? '',
          updatedAt: existingPhoto?.updatedAt,
        );

        if (existingPhoto != null) {
          final idx = resultPhotos.indexWhere((x) => x.id == photoId);
          if (idx >= 0) resultPhotos[idx] = updatedPhoto;
        } else {
          resultPhotos.add(updatedPhoto);
        }

        _jobs[jobId] = MediaJob(
          id: jobId,
          weddingId: weddingId,
          type: 'photos',
          status: 'running',
          progress: files.isEmpty ? 1 : (i + 1) / files.length,
          message: 'Processed ${i + 1}/${files.length} photos',
        );
      }

      final latest = store.getWedding(weddingId);
      if (latest != null) {
        await store.upsertWedding(latest.copyWith(photos: resultPhotos));
      }

      _jobs[jobId] = MediaJob(
        id: jobId,
        weddingId: weddingId,
        type: 'photos',
        status: 'done',
        progress: 1.0,
        message: 'Imported ${files.length} photos cleanly.',
      );
    } catch (e) {
      _jobs[jobId] = MediaJob(
        id: jobId,
        weddingId: weddingId,
        type: 'photos',
        status: 'failed',
        message: 'Photo import failed: $e',
      );
    }
  }

  Future<void> _generateThumbAndWatermarkedPreview({
    required File source,
    required File thumbOut,
    required File previewOut,
    required String watermarkText,
  }) async {
    final bytes = await source.readAsBytes();
    final decoded = img.decodeImage(bytes);
    if (decoded == null) {
      await source.copy(thumbOut.path);
      await source.copy(previewOut.path);
      return;
    }

    final baked = img.bakeOrientation(decoded);

    final thumb = baked.width > 420
        ? img.copyResize(baked, width: 420, interpolation: img.Interpolation.linear)
        : baked;
    await thumbOut.writeAsBytes(img.encodeJpg(thumb, quality: 78));

    final preview = baked.width > 1600
        ? img.copyResize(baked, width: 1600, interpolation: img.Interpolation.average)
        : img.Image.from(baked);

    // Stamp subtle branded preview watermark bar in bottom-right corner
    final label = '$watermarkText • PREVIEW';
    final estTextWidth = label.length * 10 + 28;
    final boxW = estTextWidth.clamp(140, preview.width);
    const boxH = 34;
    final x1 = (preview.width - boxW - 18).clamp(0, preview.width - 1);
    final y1 = (preview.height - boxH - 18).clamp(0, preview.height - 1);
    img.fillRect(
      preview,
      x1: x1,
      y1: y1,
      x2: (x1 + boxW).clamp(0, preview.width - 1),
      y2: (y1 + boxH).clamp(0, preview.height - 1),
      color: img.ColorRgba8(10, 10, 14, 155),
    );
    img.drawString(
      preview,
      label,
      font: img.arial14,
      x: x1 + 12,
      y: y1 + 10,
      color: img.ColorRgba8(212, 175, 55, 235),
    );

    await previewOut.writeAsBytes(img.encodeJpg(preview, quality: 84));
  }

  /// Syncs any un-uploaded thumbnails & watermarked previews to Cloudflare R2.
  Future<MediaJob> syncWeddingPhotosToR2(String weddingId) async {
    final project = store.getWedding(weddingId);
    if (project == null) throw StateError('Wedding not found: $weddingId');
    final jobId = _uuid.v4();
    _jobs[jobId] = MediaJob(
      id: jobId,
      weddingId: weddingId,
      type: 'r2_sync',
      status: 'queued',
      message: 'Queued Cloudflare R2 preview sync',
    );

    _enqueue(() async {
      if (!store.config.r2.isConfigured) {
        _jobs[jobId] = MediaJob(
          id: jobId,
          weddingId: weddingId,
          type: 'r2_sync',
          status: 'failed',
          message: 'Cloudflare R2 credentials not configured.',
        );
        return;
      }
      final current = store.getWedding(weddingId);
      if (current == null) return;
      final updated = <WeddingPhoto>[];
      var uploadedCount = 0;

      for (var i = 0; i < current.photos.length; i++) {
        var ph = current.photos[i];
        if ((ph.thumbR2Url ?? '').isEmpty &&
            ph.thumbPath != null &&
            await File(ph.thumbPath!).exists()) {
          final res = await r2Uploader.uploadFile(
            config: store.config.r2,
            file: File(ph.thumbPath!),
            objectKey: 'weddings/$weddingId/thumbs/${ph.id}.jpg',
            contentType: 'image/jpeg',
          );
          if (res.success) {
            ph = ph.copyWith(thumbR2Url: res.publicUrl);
            uploadedCount++;
          }
        }
        if ((ph.previewR2Url ?? '').isEmpty &&
            ph.previewPath != null &&
            await File(ph.previewPath!).exists()) {
          final res = await r2Uploader.uploadFile(
            config: store.config.r2,
            file: File(ph.previewPath!),
            objectKey: 'weddings/$weddingId/previews/${ph.id}.jpg',
            contentType: 'image/jpeg',
          );
          if (res.success) {
            ph = ph.copyWith(previewR2Url: res.publicUrl);
          }
        }
        updated.add(ph);
        _jobs[jobId] = MediaJob(
          id: jobId,
          weddingId: weddingId,
          type: 'r2_sync',
          status: 'running',
          progress: current.photos.isEmpty ? 1 : (i + 1) / current.photos.length,
          message: 'Uploaded ${i + 1}/${current.photos.length} previews to R2',
        );
      }

      final latest = store.getWedding(weddingId);
      if (latest != null) {
        await store.upsertWedding(latest.copyWith(photos: updated));
      }
      _jobs[jobId] = MediaJob(
        id: jobId,
        weddingId: weddingId,
        type: 'r2_sync',
        status: 'done',
        progress: 1.0,
        message: 'Synced $uploadedCount thumbnails/previews to Cloudflare R2.',
      );
    });

    return _jobs[jobId]!;
  }

  /// Attaches an Original Mixed Video file and optionally starts background
  /// FFmpeg slim encoding or attaches a pre-made slim MP4 file.
  Future<WeddingVideo> attachVideo({
    required String weddingId,
    required String title,
    String category = 'Wedding Film',
    required String originalPath,
    String? prebuiltSlimPath,
    bool autoGenerateSlim = true,
  }) async {
    final project = store.getWedding(weddingId);
    if (project == null) throw StateError('Wedding not found: $weddingId');

    final origFile = File(originalPath);
    if (!await origFile.exists()) {
      throw StateError('Original video file does not exist: $originalPath');
    }
    final origSize = await origFile.length();
    final vidId = _uuid.v4();

    int slimSize = 0;
    VideoTranscodeStatus status = VideoTranscodeStatus.pending;
    String? slimPath;

    if (prebuiltSlimPath != null && prebuiltSlimPath.trim().isNotEmpty) {
      final sf = File(prebuiltSlimPath.trim());
      if (await sf.exists()) {
        slimPath = sf.path;
        slimSize = await sf.length();
        status = VideoTranscodeStatus.notNeeded;
      }
    } else if (!autoGenerateSlim) {
      slimPath = origFile.path;
      slimSize = origSize;
      status = VideoTranscodeStatus.notNeeded;
    }

    final video = WeddingVideo(
      id: vidId,
      title: title.trim(),
      category: category.trim(),
      originalPath: origFile.path,
      originalSizeBytes: origSize,
      slimPath: slimPath,
      slimSizeBytes: slimSize,
      transcodeStatus: status,
      addedAt: DateTime.now(),
    );

    final updatedVideos = [...project.videos, video];
    await store.upsertWedding(project.copyWith(videos: updatedVideos));

    if (status == VideoTranscodeStatus.pending && autoGenerateSlim) {
      _enqueue(() => _transcodeSlimMp4(weddingId: weddingId, videoId: vidId));
    }

    return video;
  }

  Future<void> _transcodeSlimMp4({
    required String weddingId,
    required String videoId,
  }) async {
    final jobId = 'vid_$videoId';
    _jobs[jobId] = MediaJob(
      id: jobId,
      weddingId: weddingId,
      type: 'video_slim',
      status: 'running',
      message: 'Starting slim HD encode...',
    );

    await _updateVideo(weddingId, videoId,
        (v) => v.copyWith(transcodeStatus: VideoTranscodeStatus.encoding));

    try {
      final project = store.getWedding(weddingId);
      final video = project?.videos.where((v) => v.id == videoId).firstOrNull;
      if (project == null || video == null) return;

      final hasFfmpeg = await isFfmpegAvailable();
      if (!hasFfmpeg) {
        await _updateVideo(
          weddingId,
          videoId,
          (v) => v.copyWith(
            transcodeStatus: VideoTranscodeStatus.failed,
            transcodeError:
                'FFmpeg not found (${store.config.ffmpegPath}). Install FFmpeg or attach a slim MP4 manually.',
          ),
        );
        _jobs[jobId] = MediaJob(
          id: jobId,
          weddingId: weddingId,
          type: 'video_slim',
          status: 'failed',
          message: 'FFmpeg executable not found.',
        );
        return;
      }

      final slimDir = store.weddingSlimVideosDir(weddingId);
      await Directory(slimDir).create(recursive: true);
      final safeName = VaultSecurity.sanitizeSlug(video.title);
      final outPath = p.join(slimDir, '${safeName}_${videoId.substring(0, 6)}_slim.mp4');

      final useNvenc = await _hasNvencEncoder();
      final args = <String>[
        '-y',
        '-i',
        video.originalPath,
        '-vf',
        "scale='min(1920,iw)':-2",
        '-pix_fmt',
        'yuv420p',
        if (useNvenc) ...[
          '-c:v',
          'h264_nvenc',
          '-preset',
          'p4',
          '-cq',
          '23',
        ] else ...[
          '-c:v',
          'libx264',
          '-profile:v',
          'high',
          '-level',
          '4.2',
          '-preset',
          'medium',
          '-crf',
          '22',
        ],
        '-c:a',
        'aac',
        '-b:a',
        '192k',
        '-ac',
        '2',
        '-movflags',
        '+faststart',
        outPath,
      ];

      final proc = await Process.run(store.config.ffmpegPath, args);
      if (proc.exitCode == 0 && await File(outPath).exists()) {
        final slimBytes = await File(outPath).length();
        await _updateVideo(
          weddingId,
          videoId,
          (v) => v.copyWith(
            slimPath: outPath,
            slimSizeBytes: slimBytes,
            transcodeStatus: VideoTranscodeStatus.ready,
            progress: 1.0,
          ),
        );
        _jobs[jobId] = MediaJob(
          id: jobId,
          weddingId: weddingId,
          type: 'video_slim',
          status: 'done',
          progress: 1.0,
          message: 'Slim HD MP4 ready!',
        );
      } else {
        final err = proc.stderr.toString();
        await _updateVideo(
          weddingId,
          videoId,
          (v) => v.copyWith(
            transcodeStatus: VideoTranscodeStatus.failed,
            transcodeError:
                err.length > 300 ? err.substring(err.length - 300) : err,
          ),
        );
        _jobs[jobId] = MediaJob(
          id: jobId,
          weddingId: weddingId,
          type: 'video_slim',
          status: 'failed',
          message: 'FFmpeg failed with exit ${proc.exitCode}',
        );
      }
    } catch (e) {
      await _updateVideo(
        weddingId,
        videoId,
        (v) => v.copyWith(
          transcodeStatus: VideoTranscodeStatus.failed,
          transcodeError: '$e',
        ),
      );
      _jobs[jobId] = MediaJob(
        id: jobId,
        weddingId: weddingId,
        type: 'video_slim',
        status: 'failed',
        message: '$e',
      );
    }
  }

  Future<void> _updateVideo(
    String weddingId,
    String videoId,
    WeddingVideo Function(WeddingVideo current) updater,
  ) async {
    final project = store.getWedding(weddingId);
    if (project == null) return;
    final list = project.videos
        .map((v) => v.id == videoId ? updater(v) : v)
        .toList();
    await store.upsertWedding(project.copyWith(videos: list));
  }
}

extension _FirstOrNullExt<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
