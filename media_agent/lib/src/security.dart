import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

class VaultSecurity {
  static final _random = Random.secure();

  static String randomHex(int byteLength) {
    final bytes = List<int>.generate(byteLength, (_) => _random.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  static String generatePinSalt() => randomHex(16);

  static String hashPin(String pin, String salt) {
    final normalized = pin.trim();
    final bytes = utf8.encode('$salt:$normalized');
    return sha256.convert(bytes).toString();
  }

  static bool verifyPin(String pin, String salt, String expectedHash) {
    if (expectedHash.isEmpty) return false;
    final actual = hashPin(pin, salt);
    return constantTimeEquals(actual, expectedHash);
  }

  static bool constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  static String sanitizeSlug(String raw) {
    final lower = raw.trim().toLowerCase();
    final replaced = lower.replaceAll(RegExp(r'[^a-z0-9]+'), '-');
    final stripped = replaced.replaceAll(RegExp(r'^-+|-+$'), '');
    return stripped.isEmpty ? 'wedding-${randomHex(4)}' : stripped;
  }

  /// Signs a stateless token scoped to [weddingId] for [ttl] duration.
  static String signWeddingToken({
    required String weddingId,
    required String secret,
    Duration ttl = const Duration(hours: 24),
  }) {
    final exp = DateTime.now().add(ttl).millisecondsSinceEpoch ~/ 1000;
    final payloadMap = {
      'wid': weddingId,
      'exp': exp,
      'nonce': randomHex(6),
    };
    final payloadB64 =
        base64Url.encode(utf8.encode(jsonEncode(payloadMap))).replaceAll('=', '');
    final sig = _hmacSha256(payloadB64, secret);
    return '$payloadB64.$sig';
  }

  /// Verifies token integrity and expiration; returns `weddingId` or null.
  static String? verifyWeddingToken({
    required String token,
    required String secret,
    String? expectedWeddingId,
  }) {
    final parts = token.split('.');
    if (parts.length != 2) return null;
    final payloadB64 = parts[0];
    final sig = parts[1];
    final expectedSig = _hmacSha256(payloadB64, secret);
    if (!constantTimeEquals(sig, expectedSig)) return null;

    try {
      final padded = payloadB64.padRight(
        payloadB64.length + ((4 - payloadB64.length % 4) % 4),
        '=',
      );
      final jsonStr = utf8.decode(base64Url.decode(padded));
      final data = jsonDecode(jsonStr) as Map<String, dynamic>;
      final wid = data['wid'] as String?;
      final exp = (data['exp'] as num?)?.toInt();
      if (wid == null || wid.isEmpty || exp == null) return null;
      final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      if (nowSec > exp) return null;
      if (expectedWeddingId != null && wid != expectedWeddingId) return null;
      return wid;
    } catch (_) {
      return null;
    }
  }

  static String _hmacSha256(String data, String secret) {
    final hmac = Hmac(sha256, utf8.encode(secret));
    final digest = hmac.convert(utf8.encode(data));
    return base64Url.encode(digest.bytes).replaceAll('=', '');
  }

  /// Resolves [child] strictly inside [rootDir], throwing on traversal attempts.
  static String safeJoinInside(String rootDir, List<String> segments) {
    final rootCanonical = p.canonicalize(rootDir);
    final candidate = p.canonicalize(p.joinAll([rootCanonical, ...segments]));
    if (candidate != rootCanonical &&
        !p.isWithin(rootCanonical, candidate)) {
      throw ArgumentError('Path traversal rejected: $candidate');
    }
    return candidate;
  }
}
