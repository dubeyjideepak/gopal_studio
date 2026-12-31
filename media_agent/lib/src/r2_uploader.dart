import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'models.dart';

class R2UploadResult {
  final bool success;
  final String publicUrl;
  final String? error;

  const R2UploadResult({
    required this.success,
    this.publicUrl = '',
    this.error,
  });
}

/// Pure-Dart Cloudflare R2 (S3-compatible AWS SigV4) uploader.
class R2Uploader {
  final http.Client _client;

  R2Uploader({http.Client? client}) : _client = client ?? http.Client();

  Future<R2UploadResult> uploadFile({
    required R2Config config,
    required File file,
    required String objectKey,
    required String contentType,
  }) async {
    if (!config.isConfigured) {
      return const R2UploadResult(
        success: false,
        error: 'Cloudflare R2 is not configured.',
      );
    }
    if (!await file.exists()) {
      return R2UploadResult(
        success: false,
        error: 'File not found: ${file.path}',
      );
    }

    final bytes = await file.readAsBytes();
    final now = DateTime.now().toUtc();
    final headers = signPutHeaders(
      config: config,
      objectKey: objectKey,
      contentType: contentType,
      payloadBytes: bytes,
      timestampUtc: now,
    );

    final normalizedKey = objectKey.replaceFirst(RegExp(r'^/+'), '');
    final uri = Uri.https(
      config.endpointHost,
      '/${config.bucket.trim()}/$normalizedKey',
    );

    try {
      final response = await _client.put(uri, headers: headers, body: bytes);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final base = config.publicBaseUrl.trim().replaceAll(RegExp(r'/+$'), '');
        return R2UploadResult(
          success: true,
          publicUrl: '$base/$normalizedKey',
        );
      }
      return R2UploadResult(
        success: false,
        error: 'R2 HTTP ${response.statusCode}: ${response.body}',
      );
    } catch (e) {
      return R2UploadResult(success: false, error: 'R2 upload error: $e');
    }
  }

  /// Generates AWS Signature Version 4 headers for S3/R2 `PUT` requests.
  static Map<String, String> signPutHeaders({
    required R2Config config,
    required String objectKey,
    required String contentType,
    required List<int> payloadBytes,
    required DateTime timestampUtc,
  }) {
    final amzDate = _formatAmzDate(timestampUtc);
    final dateStamp = amzDate.substring(0, 8);
    const region = 'auto';
    const service = 's3';
    final host = config.endpointHost;
    final payloadHash = sha256.convert(payloadBytes).toString();
    final normalizedKey = objectKey.replaceFirst(RegExp(r'^/+'), '');
    final canonicalUri =
        '/${Uri.encodeComponent(config.bucket.trim())}/${normalizedKey.split('/').map(Uri.encodeComponent).join('/')}';

    final canonicalHeaders = 'content-type:$contentType\n'
        'host:$host\n'
        'x-amz-content-sha256:$payloadHash\n'
        'x-amz-date:$amzDate\n';
    const signedHeaders = 'content-type;host;x-amz-content-sha256;x-amz-date';

    final canonicalRequest = 'PUT\n'
        '$canonicalUri\n'
        '\n'
        '$canonicalHeaders\n'
        '$signedHeaders\n'
        '$payloadHash';

    final credentialScope = '$dateStamp/$region/$service/aws4_request';
    final canonicalRequestHash =
        sha256.convert(utf8.encode(canonicalRequest)).toString();
    final stringToSign = 'AWS4-HMAC-SHA256\n'
        '$amzDate\n'
        '$credentialScope\n'
        '$canonicalRequestHash';

    final kSecret = utf8.encode('AWS4${config.secretAccessKey.trim()}');
    final kDate = Hmac(sha256, kSecret).convert(utf8.encode(dateStamp)).bytes;
    final kRegion = Hmac(sha256, kDate).convert(utf8.encode(region)).bytes;
    final kService = Hmac(sha256, kRegion).convert(utf8.encode(service)).bytes;
    final kSigning =
        Hmac(sha256, kService).convert(utf8.encode('aws4_request')).bytes;
    final signature =
        Hmac(sha256, kSigning).convert(utf8.encode(stringToSign)).toString();

    final authorization =
        'AWS4-HMAC-SHA256 Credential=${config.accessKeyId.trim()}/$credentialScope, '
        'SignedHeaders=$signedHeaders, Signature=$signature';

    return {
      'Content-Type': contentType,
      'Host': host,
      'x-amz-content-sha256': payloadHash,
      'x-amz-date': amzDate,
      'Authorization': authorization,
      'Cache-Control': 'public, max-age=31536000, immutable',
    };
  }

  static String _formatAmzDate(DateTime dt) {
    final u = dt.toUtc();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${u.year}${two(u.month)}${two(u.day)}T${two(u.hour)}${two(u.minute)}${two(u.second)}Z';
  }
}
