import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'media_processor.dart';
import 'models.dart';
import 'security.dart';
import 'vault_store.dart';
import 'web_portal.dart';

class ByteRange {
  final int start;
  final int end;
  final bool valid;

  const ByteRange._(this.start, this.end, this.valid);

  const ByteRange.invalid() : this._(0, -1, false);
  const ByteRange.range(int start, int end) : this._(start, end, true);

  int get length => valid ? (end - start + 1) : 0;
}

class VaultHttpServer {
  final VaultStore store;
  final MediaProcessor processor;
  HttpServer? _adminServer;
  HttpServer? _publicServer;
  int _activeVideoStreams = 0;
  final DateTime _startedAt = DateTime.now();

  VaultHttpServer({
    required this.store,
    required this.processor,
  });

  int get adminPort => _adminServer?.port ?? store.config.adminPort;
  int get publicPort => _publicServer?.port ?? store.config.publicPort;
  int get activeVideoStreams => _activeVideoStreams;

  Future<void> start({
    int? overrideAdminPort,
    int? overridePublicPort,
  }) async {
    final aPort = overrideAdminPort ?? store.config.adminPort;
    final pPort = overridePublicPort ?? store.config.publicPort;

    _adminServer = await HttpServer.bind(InternetAddress.loopbackIPv4, aPort);
    _publicServer = await HttpServer.bind(InternetAddress.anyIPv4, pPort);

    unawaited(_adminServer!.forEach(_handleAdminRequest));
    unawaited(_publicServer!.forEach(_handlePublicRequest));
  }

  Future<void> stop() async {
    await _adminServer?.close(force: true);
    await _publicServer?.close(force: true);
    _adminServer = null;
    _publicServer = null;
  }

  // ─── Admin Loopback API (127.0.0.1 only) ────────────────────────────────────
  Future<void> _handleAdminRequest(HttpRequest req) async {
    _applyCorsHeaders(req.response);
    if (req.method == 'OPTIONS') {
      req.response.statusCode = HttpStatus.noContent;
      await req.response.close();
      return;
    }

    final segments = req.uri.pathSegments;
    try {
      if (req.method == 'GET' && _match(segments, ['admin', 'health'])) {
        final ffmpegOk = await processor.isFfmpegAvailable();
        return await _json(req.response, 200, {
          'ok': true,
          'startedAt': _startedAt.toIso8601String(),
          'uptimeSeconds': DateTime.now().difference(_startedAt).inSeconds,
          'adminPort': adminPort,
          'publicPort': publicPort,
          'activeVideoStreams': _activeVideoStreams,
          'maxConcurrentStreams': store.config.maxConcurrentStreams,
          'ffmpegAvailable': ffmpegOk,
          'r2Configured': store.config.r2.isConfigured,
          'weddingCount': store.weddings.length,
          'jobsRunning': processor.jobs.where((j) => j.status == 'running').length,
        });
      }

      if (req.method == 'GET' && _match(segments, ['admin', 'config'])) {
        return await _json(req.response, 200, store.config.toJson(redactSecrets: true));
      }

      if (req.method == 'PUT' && _match(segments, ['admin', 'config'])) {
        final body = await _readJsonBody(req);
        final current = store.config;
        final r2Json = body['r2'] as Map<String, dynamic>?;
        final updatedR2 = r2Json != null
            ? R2Config(
                enabled: r2Json['enabled'] ?? current.r2.enabled,
                accountId: (r2Json['accountId'] as String?) ?? current.r2.accountId,
                bucket: (r2Json['bucket'] as String?) ?? current.r2.bucket,
                accessKeyId:
                    (r2Json['accessKeyId'] as String?) ?? current.r2.accessKeyId,
                secretAccessKey: (r2Json['secretAccessKey'] as String?)
                            ?.trim()
                            .isNotEmpty ==
                        true
                    ? (r2Json['secretAccessKey'] as String).trim()
                    : current.r2.secretAccessKey,
                publicBaseUrl: (r2Json['publicBaseUrl'] as String?) ??
                    current.r2.publicBaseUrl,
              )
            : current.r2;

        final updated = current.copyWith(
          studioName: body['studioName'] as String?,
          studioTagline: body['studioTagline'] as String?,
          studioPhone: body['studioPhone'] as String?,
          publicBaseUrl: body['publicBaseUrl'] as String?,
          domainName: body['domainName'] as String?,
          vaultRootDir: body['vaultRootDir'] as String?,
          maxConcurrentStreams:
              (body['maxConcurrentStreams'] as num?)?.toInt(),
          ffmpegPath: body['ffmpegPath'] as String?,
          r2: updatedR2,
        );
        await store.updateConfig(updated);
        return await _json(req.response, 200, updated.toJson(redactSecrets: true));
      }

      if (req.method == 'GET' && _match(segments, ['admin', 'caddyfile'])) {
        return await _json(req.response, 200, {
          'caddyfile': store.buildCaddyfileContent(),
          'path': p.join(store.dataDir, 'caddy', 'Caddyfile'),
        });
      }

      if (req.method == 'POST' &&
          _match(segments, ['admin', 'caddyfile', 'write'])) {
        final caddyFile = File(p.join(store.dataDir, 'caddy', 'Caddyfile'));
        await caddyFile.parent.create(recursive: true);
        final content = store.buildCaddyfileContent();
        await caddyFile.writeAsString(content);
        return await _json(req.response, 200, {
          'path': caddyFile.path,
          'caddyfile': content,
        });
      }

      if (req.method == 'GET' && _match(segments, ['admin', 'jobs'])) {
        return await _json(req.response, 200, {
          'jobs': processor.jobs.map((j) => j.toJson()).toList(),
        });
      }

      if (req.method == 'GET' && _match(segments, ['admin', 'weddings'])) {
        return await _json(req.response, 200, {
          'weddings': store.weddings
              .map((w) => _decorateAdminWedding(w))
              .toList(),
        });
      }

      if (req.method == 'POST' && _match(segments, ['admin', 'weddings'])) {
        final body = await _readJsonBody(req);
        final coupleTitle = (body['coupleTitle'] as String?)?.trim() ?? '';
        if (coupleTitle.isEmpty) {
          return await _json(req.response, 400, {'error': 'coupleTitle is required'});
        }
        final expiryDays = (body['expiryDays'] as num?)?.toInt();
        final project = await store.createWedding(
          id: body['id'] as String?,
          coupleTitle: coupleTitle,
          eventDate: (body['eventDate'] as String?) ?? '',
          customSlug: body['slug'] as String?,
          customerId: body['customerId'] as String?,
          customerName: (body['customerName'] as String?) ?? '',
          customerMobile: (body['customerMobile'] as String?) ?? '',
          billId: body['billId'] as String?,
          pin: (body['pin'] as String?) ?? '1234',
          albumQuota: (body['albumQuota'] as num?)?.toInt() ?? 250,
          extraPhotoRate: (body['extraPhotoRate'] as num?)?.toDouble() ?? 0,
          expiresAt: (expiryDays != null && expiryDays > 0)
              ? DateTime.now().add(Duration(days: expiryDays))
              : null,
          originalDownloadLocked: body['originalDownloadLocked'] == true,
          originalLockMessage: body['originalLockMessage'] as String?,
        );
        return await _json(req.response, 201, _decorateAdminWedding(project));
      }

      if (segments.length == 3 &&
          segments[0] == 'admin' &&
          segments[1] == 'weddings') {
        final wid = segments[2];
        if (req.method == 'GET') {
          final project = store.getWedding(wid);
          if (project == null) {
            return await _json(req.response, 404, {'error': 'Wedding not found'});
          }
          return await _json(req.response, 200, _decorateAdminWedding(project));
        }

        if (req.method == 'PATCH') {
          final project = store.getWedding(wid);
          if (project == null) {
            return await _json(req.response, 404, {'error': 'Wedding not found'});
          }
          final body = await _readJsonBody(req);
          var next = project.copyWith(
            coupleTitle: body['coupleTitle'] as String?,
            eventDate: body['eventDate'] as String?,
            albumQuota: (body['albumQuota'] as num?)?.toInt(),
            extraPhotoRate: (body['extraPhotoRate'] as num?)?.toDouble(),
            selectionStatus: body['selectionStatus'] != null
                ? SelectionStatus.fromString(body['selectionStatus'] as String?)
                : null,
            originalDownloadLocked: body.containsKey('originalDownloadLocked')
                ? body['originalDownloadLocked'] == true
                : null,
            originalLockMessage: body['originalLockMessage'] as String?,
          );
          if (body['pin'] is String && (body['pin'] as String).trim().isNotEmpty) {
            final newPin = (body['pin'] as String).trim();
            final salt = VaultSecurity.generatePinSalt();
            next = next.copyWith(
              accessPinSalt: salt,
              accessPinHash: VaultSecurity.hashPin(newPin, salt),
              accessPinPlain: newPin,
            );
          }
          await store.upsertWedding(next);
          return await _json(req.response, 200, _decorateAdminWedding(next));
        }

        if (req.method == 'DELETE') {
          final deleteFiles = req.uri.queryParameters['deleteFiles'] == 'true';
          final ok = await store.deleteWedding(wid, deleteFiles: deleteFiles);
          return await _json(req.response, ok ? 200 : 404, {'deleted': ok});
        }
      }

      if (segments.length >= 4 &&
          segments[0] == 'admin' &&
          segments[1] == 'weddings') {
        final wid = segments[2];
        final tail = segments.sublist(3);

        if (req.method == 'POST' && _match(tail, ['photos', 'import'])) {
          final body = await _readJsonBody(req);
          final sourceDir = (body['sourceDir'] as String?)?.trim() ?? '';
          final job = await processor.importPhotoFolder(
            weddingId: wid,
            sourceDir: sourceDir,
            defaultFolderName: body['folderName'] as String?,
            runInBackground: body['sync'] != true,
          );
          return await _json(req.response, 202, job.toJson());
        }

        if (req.method == 'POST' && _match(tail, ['photos', 'sync-r2'])) {
          final job = await processor.syncWeddingPhotosToR2(wid);
          return await _json(req.response, 202, job.toJson());
        }

        if (req.method == 'POST' &&
            _match(tail, ['photos', 'export-selected'])) {
          final result = await store.exportSelectedOriginals(wid);
          return await _json(req.response, 200, result);
        }

        if (req.method == 'POST' && _match(tail, ['videos'])) {
          final body = await _readJsonBody(req);
          final originalPath = (body['originalPath'] as String?)?.trim() ?? '';
          final title = (body['title'] as String?)?.trim() ?? 'Wedding Film';
          final video = await processor.attachVideo(
            weddingId: wid,
            title: title,
            category: (body['category'] as String?) ?? 'Wedding Film',
            originalPath: originalPath,
            prebuiltSlimPath: body['slimPath'] as String?,
            autoGenerateSlim: body['autoGenerateSlim'] != false,
          );
          return await _json(req.response, 201, video.toJson());
        }

        if (req.method == 'POST' && _match(tail, ['selections', 'sync'])) {
          final body = await _readJsonBody(req);
          final updates = ((body['updates'] as List?) ?? const [])
              .cast<Map<String, dynamic>>();
          final status = body['selectionStatus'] != null
              ? SelectionStatus.fromString(body['selectionStatus'] as String?)
              : null;
          final updated = await store.applySelectionUpdates(
            weddingId: wid,
            updates: updates,
            nextStatus: status,
          );
          if (updated == null) {
            return await _json(req.response, 404, {'error': 'Wedding not found'});
          }
          return await _json(req.response, 200, _decorateAdminWedding(updated));
        }
      }

      return await _json(req.response, 404, {'error': 'Unknown admin endpoint'});
    } catch (e) {
      return await _json(req.response, 400, {'error': '$e'});
    }
  }

  Map<String, dynamic> _decorateAdminWedding(WeddingProject w) {
    final base = store.config.publicBaseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final json = w.toJson(publicSafe: false);
    json['shareUrl'] = '$base/w/${w.slug}?share=${w.shareToken}';
    json['directPortalUrl'] = '$base/w/${w.slug}';
    return json;
  }

  // ─── Public Customer Server (behind Caddy HTTPS on port 443) ────────────────
  Future<void> _handlePublicRequest(HttpRequest req) async {
    _applyCorsHeaders(req.response);
    if (req.method == 'OPTIONS') {
      req.response.statusCode = HttpStatus.noContent;
      await req.response.close();
      return;
    }

    final segments = req.uri.pathSegments;
    try {
      // Customer Portal HTML & PWA routes
      if (req.method == 'GET' && segments.isEmpty) {
        return await _html(req.response, 200, buildCustomerWebPortalHtml(store.config));
      }
      if (req.method == 'GET' && segments.length == 2 && segments[0] == 'w') {
        return await _html(
          req.response,
          200,
          buildCustomerWebPortalHtml(store.config, initialSlug: segments[1]),
        );
      }
      if (req.method == 'GET' && _match(segments, ['manifest.webmanifest'])) {
        req.response.statusCode = 200;
        req.response.headers.contentType =
            ContentType('application', 'manifest+json', charset: 'utf-8');
        req.response.write(buildPwaManifestJson(store.config));
        await req.response.close();
        return;
      }

      if (req.method == 'GET' && _match(segments, ['api', 'public', 'status'])) {
        return await _json(req.response, 200, {
          'online': true,
          'studioName': store.config.studioName,
          'studioPhone': store.config.studioPhone,
          'r2Enabled': store.config.r2.isConfigured,
        });
      }

      if (req.method == 'POST' && _match(segments, ['api', 'public', 'login'])) {
        final body = await _readJsonBody(req);
        final shareToken = (body['shareToken'] as String?)?.trim() ?? '';
        final code = (body['code'] as String?)?.trim() ?? '';
        final pin = (body['pin'] as String?)?.trim() ?? '';

        WeddingProject? project;
        if (shareToken.isNotEmpty) {
          project = store.findWeddingByShareToken(shareToken);
          if (project == null) {
            return await _json(req.response, 401, {'error': 'Invalid invite link'});
          }
        } else {
          project = store.findWeddingBySlugOrCode(code);
          if (project == null ||
              !VaultSecurity.verifyPin(
                  pin, project.accessPinSalt, project.accessPinHash)) {
            return await _json(
                req.response, 401, {'error': 'Invalid Wedding Code or PIN'});
          }
        }

        if (project.isExpired) {
          return await _json(req.response, 403, {
            'error': 'This wedding gallery has expired. Please contact ${store.config.studioName}.'
          });
        }

        final token = VaultSecurity.signWeddingToken(
          weddingId: project.id,
          secret: store.config.hmacSecret,
          ttl: const Duration(hours: 48),
        );

        return await _json(req.response, 200, {
          'token': token,
          'wedding': project.toJson(publicSafe: true),
          'videos': _buildPublicVideos(project, token),
        });
      }

      // Authenticated photo listing
      if (req.method == 'GET' &&
          segments.length == 5 &&
          segments[0] == 'api' &&
          segments[1] == 'public' &&
          segments[2] == 'weddings' &&
          segments[4] == 'photos') {
        final wid = segments[3];
        final token = _extractBearerToken(req);
        if (token == null ||
            VaultSecurity.verifyWeddingToken(
                  token: token,
                  secret: store.config.hmacSecret,
                  expectedWeddingId: wid,
                ) ==
                null) {
          return await _json(req.response, 401, {'error': 'Unauthorized'});
        }

        final project = store.getWedding(wid);
        if (project == null) {
          return await _json(req.response, 404, {'error': 'Wedding not found'});
        }

        final folderFilter = req.uri.queryParameters['folder'];
        final photos = project.photos
            .where((p) =>
                folderFilter == null ||
                folderFilter.isEmpty ||
                p.folderName == folderFilter)
            .map((photo) => {
                  'id': photo.id,
                  'folderName': photo.folderName,
                  'fileName': photo.fileName,
                  'selected': photo.selected,
                  'comment': photo.comment,
                  'thumbUrl': (photo.thumbR2Url ?? '').isNotEmpty
                      ? photo.thumbR2Url
                      : '/api/public/media/photo/$token/${photo.id}?kind=thumb',
                  'previewUrl': (photo.previewR2Url ?? '').isNotEmpty
                      ? photo.previewR2Url
                      : '/api/public/media/photo/$token/${photo.id}?kind=preview',
                })
            .toList();

        return await _json(req.response, 200, {
          'wedding': project.toJson(publicSafe: true),
          'videos': _buildPublicVideos(project, token),
          'photos': photos,
        });
      }

      // Authenticated customer selection submission
      if (req.method == 'POST' &&
          segments.length == 5 &&
          segments[0] == 'api' &&
          segments[1] == 'public' &&
          segments[2] == 'weddings' &&
          segments[4] == 'selections') {
        final wid = segments[3];
        final token = _extractBearerToken(req);
        if (token == null ||
            VaultSecurity.verifyWeddingToken(
                  token: token,
                  secret: store.config.hmacSecret,
                  expectedWeddingId: wid,
                ) ==
                null) {
          return await _json(req.response, 401, {'error': 'Unauthorized'});
        }

        final project = store.getWedding(wid);
        if (project == null) {
          return await _json(req.response, 404, {'error': 'Wedding not found'});
        }
        if (project.selectionStatus == SelectionStatus.locked) {
          return await _json(req.response, 423, {
            'error': 'Photo selection is locked by ${store.config.studioName}.'
          });
        }

        final body = await _readJsonBody(req);
        final updates = ((body['updates'] as List?) ?? const [])
            .cast<Map<String, dynamic>>();
        final requestedStatus = body['selectionStatus'] as String?;
        final nextStatus = requestedStatus == 'submitted'
            ? SelectionStatus.submitted
            : null;

        final updated = await store.applySelectionUpdates(
          weddingId: wid,
          updates: updates,
          nextStatus: nextStatus,
        );

        return await _json(req.response, 200, {
          'ok': true,
          'selectedCount': updated?.selectedPhotoCount ?? 0,
          'selectionStatus': updated?.selectionStatus.name,
        });
      }

      // Signed Photo Thumbnail / Watermarked Preview Serving (NEVER Originals!)
      if (req.method == 'GET' &&
          segments.length == 6 &&
          segments[0] == 'api' &&
          segments[1] == 'public' &&
          segments[2] == 'media' &&
          segments[3] == 'photo') {
        final token = segments[4];
        final photoId = segments[5];
        final wid = VaultSecurity.verifyWeddingToken(
          token: token,
          secret: store.config.hmacSecret,
        );
        if (wid == null) {
          return await _json(req.response, 401, {'error': 'Invalid or expired link'});
        }
        final project = store.getWedding(wid);
        final photo =
            project?.photos.where((p) => p.id == photoId).firstOrNull;
        if (project == null || photo == null) {
          return await _json(req.response, 404, {'error': 'Photo not found'});
        }
        final kind = req.uri.queryParameters['kind'] == 'thumb'
            ? 'thumb'
            : 'preview';
        final path = kind == 'thumb'
            ? (photo.thumbPath ?? photo.previewPath)
            : (photo.previewPath ?? photo.thumbPath);
        if (path == null) {
          return await _json(req.response, 404, {'error': 'Preview not generated'});
        }
        return await _serveFileWithRange(
          req,
          File(path),
          contentType: 'image/jpeg',
          download: false,
          cacheControl: 'public, max-age=86400',
        );
      }

      // Signed Dual-Video Stream / Download Serving (HTTP 206 Byte Ranges)
      if ((req.method == 'GET' || req.method == 'HEAD') &&
          segments.length == 6 &&
          segments[0] == 'api' &&
          segments[1] == 'public' &&
          segments[2] == 'media' &&
          segments[3] == 'video') {
        final token = segments[4];
        final videoId = segments[5];
        final wid = VaultSecurity.verifyWeddingToken(
          token: token,
          secret: store.config.hmacSecret,
        );
        if (wid == null) {
          return await _json(req.response, 401, {'error': 'Invalid or expired link'});
        }
        final project = store.getWedding(wid);
        final video =
            project?.videos.where((v) => v.id == videoId).firstOrNull;
        if (project == null || video == null) {
          return await _json(req.response, 404, {'error': 'Video not found'});
        }
        if (project.isExpired) {
          return await _json(req.response, 403, {'error': 'Wedding link expired'});
        }

        final variant = req.uri.queryParameters['variant'] == 'original'
            ? 'original'
            : 'slim';
        final isDownload = req.uri.queryParameters['download'] == '1';

        // Firestore-controlled Original Download lock (defaults to false/unlocked!)
        if (variant == 'original' && project.originalDownloadLocked) {
          return await _json(req.response, 402, {
            'error': project.originalLockMessage,
            'locked': true,
          });
        }

        if (_activeVideoStreams >= store.config.maxConcurrentStreams) {
          return await _json(req.response, 503, {
            'error': 'Server busy streaming other wedding films. Please try again in a moment.',
          });
        }

        final targetPath = variant == 'original'
            ? video.originalPath
            : (video.hasSlimReady ? video.slimPath! : video.originalPath);
        final file = File(targetPath);
        if (!await file.exists()) {
          return await _json(req.response, 404, {'error': 'Video file missing on disk'});
        }

        final safeFileTitle =
            '${VaultSecurity.sanitizeSlug(project.coupleTitle)}_${VaultSecurity.sanitizeSlug(video.title)}_$variant${p.extension(targetPath)}';

        _activeVideoStreams++;
        try {
          return await _serveFileWithRange(
            req,
            file,
            contentType: _mimeForPath(targetPath),
            download: isDownload,
            downloadFilename: safeFileTitle,
          );
        } finally {
          _activeVideoStreams =
              (_activeVideoStreams - 1).clamp(0, 1000000);
        }
      }

      return await _json(req.response, 404, {'error': 'Not found'});
    } catch (e) {
      return await _json(req.response, 500, {'error': '$e'});
    }
  }

  List<Map<String, dynamic>> _buildPublicVideos(
    WeddingProject project,
    String token,
  ) {
    return project.videos.map((v) {
      final hasSlim = v.hasSlimReady;
      return {
        'id': v.id,
        'title': v.title,
        'category': v.category,
        'transcodeStatus': v.transcodeStatus.name,
        'originalSizeBytes': v.originalSizeBytes,
        'slimSizeBytes': hasSlim ? v.slimSizeBytes : v.originalSizeBytes,
        'streamUrl': '/api/public/media/video/$token/${v.id}?variant=slim&download=0',
        'slimDownloadUrl':
            '/api/public/media/video/$token/${v.id}?variant=slim&download=1',
        'originalDownloadUrl':
            '/api/public/media/video/$token/${v.id}?variant=original&download=1',
      };
    }).toList();
  }

  Future<void> _serveFileWithRange(
    HttpRequest req,
    File file, {
    required String contentType,
    required bool download,
    String? downloadFilename,
    String? cacheControl,
  }) async {
    if (!await file.exists()) {
      return await _json(req.response, 404, {'error': 'File not found'});
    }
    final stat = await file.stat();
    final totalLength = stat.size;
    final etag = '"${stat.modified.millisecondsSinceEpoch}-$totalLength"';

    req.response.headers.set('Accept-Ranges', 'bytes');
    req.response.headers.set('ETag', etag);
    req.response.headers.set(
      'Content-Type',
      contentType,
    );
    if (cacheControl != null) {
      req.response.headers.set('Cache-Control', cacheControl);
    }
    if (download) {
      final name = downloadFilename ?? p.basename(file.path);
      req.response.headers.set(
        'Content-Disposition',
        'attachment; filename="$name"',
      );
    } else {
      req.response.headers.set('Content-Disposition', 'inline');
    }

    final rangeHeader = req.headers.value(HttpHeaders.rangeHeader);
    if (rangeHeader != null && rangeHeader.trim().isNotEmpty) {
      final parsed = parseByteRange(rangeHeader, totalLength);
      if (!parsed.valid) {
        req.response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
        req.response.headers.set('Content-Range', 'bytes */$totalLength');
        await req.response.close();
        return;
      }
      req.response.statusCode = HttpStatus.partialContent;
      req.response.headers.set(
        'Content-Range',
        'bytes ${parsed.start}-${parsed.end}/$totalLength',
      );
      req.response.contentLength = parsed.length;
      if (req.method != 'HEAD' && totalLength > 0) {
        await req.response.addStream(file.openRead(parsed.start, parsed.end + 1));
      }
      await req.response.close();
      return;
    }

    req.response.statusCode = HttpStatus.ok;
    req.response.contentLength = totalLength;
    if (req.method != 'HEAD' && totalLength > 0) {
      await req.response.addStream(file.openRead());
    }
    await req.response.close();
  }

  /// Parses standard HTTP `Range: bytes=start-end` header against [totalLength].
  static ByteRange parseByteRange(String header, int totalLength) {
    if (totalLength <= 0) return const ByteRange.invalid();
    final trimmed = header.trim().toLowerCase();
    if (!trimmed.startsWith('bytes=')) return const ByteRange.invalid();
    final spec = trimmed.substring(6).split(',').first.trim();
    final parts = spec.split('-');
    if (parts.length != 2) return const ByteRange.invalid();

    final startStr = parts[0].trim();
    final endStr = parts[1].trim();

    if (startStr.isEmpty) {
      // Suffix byte range: bytes=-500
      final suffix = int.tryParse(endStr);
      if (suffix == null || suffix <= 0) return const ByteRange.invalid();
      final start = (totalLength - suffix).clamp(0, totalLength - 1);
      return ByteRange.range(start, totalLength - 1);
    }

    final start = int.tryParse(startStr);
    if (start == null || start < 0 || start >= totalLength) {
      return const ByteRange.invalid();
    }

    if (endStr.isEmpty) {
      return ByteRange.range(start, totalLength - 1);
    }

    final parsedEnd = int.tryParse(endStr);
    if (parsedEnd == null || parsedEnd < start) {
      return const ByteRange.invalid();
    }
    final end = parsedEnd.clamp(start, totalLength - 1);
    return ByteRange.range(start, end);
  }

  String _mimeForPath(String filePath) {
    switch (p.extension(filePath).toLowerCase()) {
      case '.mp4':
      case '.m4v':
        return 'video/mp4';
      case '.mov':
        return 'video/quicktime';
      case '.webm':
        return 'video/webm';
      case '.mkv':
        return 'video/x-matroska';
      case '.jpg':
      case '.jpeg':
        return 'image/jpeg';
      case '.png':
        return 'image/png';
      case '.webp':
        return 'image/webp';
      default:
        return 'application/octet-stream';
    }
  }

  String? _extractBearerToken(HttpRequest req) {
    final auth = req.headers.value(HttpHeaders.authorizationHeader);
    if (auth != null && auth.toLowerCase().startsWith('bearer ')) {
      return auth.substring(7).trim();
    }
    return req.uri.queryParameters['token']?.trim();
  }

  bool _match(List<String> actual, List<String> expected) {
    if (actual.length != expected.length) return false;
    for (var i = 0; i < actual.length; i++) {
      if (actual[i] != expected[i]) return false;
    }
    return true;
  }

  Future<Map<String, dynamic>> _readJsonBody(HttpRequest req) async {
    final raw = await utf8.decoder.bind(req).join();
    if (raw.trim().isEmpty) return <String, dynamic>{};
    return jsonDecode(raw) as Map<String, dynamic>;
  }

  void _applyCorsHeaders(HttpResponse res) {
    res.headers.set('Access-Control-Allow-Origin', '*');
    res.headers.set('Access-Control-Allow-Headers', 'Authorization, Content-Type, Range');
    res.headers.set('Access-Control-Allow-Methods', 'GET, POST, PUT, PATCH, DELETE, OPTIONS');
    res.headers.set('Access-Control-Expose-Headers', 'Content-Range, Accept-Ranges, Content-Length');
  }

  Future<void> _json(HttpResponse res, int status, Object data) async {
    res.statusCode = status;
    res.headers.contentType = ContentType.json;
    res.write(jsonEncode(data));
    await res.close();
  }

  Future<void> _html(HttpResponse res, int status, String html) async {
    res.statusCode = status;
    res.headers.contentType = ContentType.html;
    res.write(html);
    await res.close();
  }
}

extension _IterableFirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
