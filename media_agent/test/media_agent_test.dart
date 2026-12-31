import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:studiobill_media_agent/studiobill_media_agent.dart';
import 'package:test/test.dart';

void main() {
  late Directory tempRoot;
  late VaultStore store;
  late MediaProcessor processor;
  late VaultHttpServer server;

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('vault_agent_test_');
    store = VaultStore(dataDir: p.join(tempRoot.path, 'agent_data'));
    await store.init();
    processor = MediaProcessor(store: store);
    server = VaultHttpServer(store: store, processor: processor);
    await server.start(overrideAdminPort: 0, overridePublicPort: 0);
  });

  tearDown(() async {
    await server.stop();
    if (await tempRoot.exists()) {
      await tempRoot.delete(recursive: true);
    }
  });

  group('Security & Token Tests', () {
    test('PIN hashing and verification are salt-scoped and accurate', () {
      final salt = VaultSecurity.generatePinSalt();
      final hash = VaultSecurity.hashPin('2580', salt);
      expect(VaultSecurity.verifyPin('2580', salt, hash), isTrue);
      expect(VaultSecurity.verifyPin('9999', salt, hash), isFalse);
    });

    test('HMAC wedding tokens reject tampering and cross-wedding access', () {
      const secret = 'super-secret-studio-key';
      final token = VaultSecurity.signWeddingToken(
        weddingId: 'wed-1',
        secret: secret,
        ttl: const Duration(hours: 1),
      );
      expect(
        VaultSecurity.verifyWeddingToken(
          token: token,
          secret: secret,
          expectedWeddingId: 'wed-1',
        ),
        equals('wed-1'),
      );
      expect(
        VaultSecurity.verifyWeddingToken(
          token: token,
          secret: secret,
          expectedWeddingId: 'wed-2',
        ),
        isNull,
      );
      expect(
        VaultSecurity.verifyWeddingToken(
          token: '${token}x',
          secret: secret,
        ),
        isNull,
      );
    });

    test('safeJoinInside blocks path traversal', () {
      expect(
        () => VaultSecurity.safeJoinInside('/tmp/vault', ['..', 'etc', 'passwd']),
        throwsArgumentError,
      );
    });
  });

  group('Cloudflare R2 SigV4 Tests', () {
    test('signs PUT request headers and builds custom public CDN URL', () async {
      late http.Request captured;
      final mockClient = MockClient((req) async {
        captured = req;
        return http.Response('', 200);
      });
      final uploader = R2Uploader(client: mockClient);
      final testFile = File(p.join(tempRoot.path, 'thumb.jpg'))
        ..writeAsBytesSync([1, 2, 3, 4]);

      const cfg = R2Config(
        enabled: true,
        accountId: 'acc123',
        bucket: 'gopal-vault',
        accessKeyId: 'AKIAEXAMPLE',
        secretAccessKey: 'SECRETEXAMPLE',
        publicBaseUrl: 'https://cdn.gopalstudio.in/',
      );

      final result = await uploader.uploadFile(
        config: cfg,
        file: testFile,
        objectKey: 'weddings/w1/thumbs/p1.jpg',
        contentType: 'image/jpeg',
      );

      expect(result.success, isTrue);
      expect(
        result.publicUrl,
        equals('https://cdn.gopalstudio.in/weddings/w1/thumbs/p1.jpg'),
      );
      expect(captured.headers['Authorization'], startsWith('AWS4-HMAC-SHA256 '));
      expect(
        captured.headers['Authorization'],
        contains('Credential=AKIAEXAMPLE/'),
      );
      expect(captured.headers['x-amz-content-sha256'], hasLength(64));
    });
  });

  group('Multi-Wedding Photo Selection & Dual-Video HTTP 206 Tests', () {
    test('supports photo import, watermark preview, selection export, and dual-video range streaming', () async {
      // 1. Create sample wedding photos in subfolders
      final photoSrcDir = Directory(p.join(tempRoot.path, 'sample_photos'));
      final haldiDir = Directory(p.join(photoSrcDir.path, 'Haldi'))..createSync(recursive: true);
      final sampleImg = img.Image(width: 800, height: 600);
      img.fill(sampleImg, color: img.ColorRgb8(180, 120, 60));
      final p1 = File(p.join(haldiDir.path, 'HALDI_001.jpg'))
        ..writeAsBytesSync(img.encodeJpg(sampleImg));
      final p2 = File(p.join(haldiDir.path, 'HALDI_002.jpg'))
        ..writeAsBytesSync(img.encodeJpg(sampleImg));
      expect(await p1.exists(), isTrue);
      expect(await p2.exists(), isTrue);

      // 2. Create sample Original Mixed & Slimmed Video files
      final origVideo = File(p.join(tempRoot.path, 'rohit_priya_original.mp4'))
        ..writeAsBytesSync(utf8.encode('0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ'));
      final slimVideo = File(p.join(tempRoot.path, 'rohit_priya_slim.mp4'))
        ..writeAsBytesSync(utf8.encode('SLIM_HD_CONTENT_0123456789'));

      final client = http.Client();
      addTearDown(client.close);

      final adminBase = 'http://127.0.0.1:${server.adminPort}';
      final publicBase = 'http://127.0.0.1:${server.publicPort}';

      // Configure studio domain & generate Caddyfile
      final cfgRes = await client.put(
        Uri.parse('$adminBase/admin/config'),
        body: jsonEncode({
          'studioName': 'Gopal Studio',
          'domainName': 'vault.gopalstudio.in',
        }),
      );
      expect(cfgRes.statusCode, equals(200));

      final caddyRes = await client.get(Uri.parse('$adminBase/admin/caddyfile'));
      expect(caddyRes.statusCode, equals(200));
      final caddyJson = jsonDecode(caddyRes.body) as Map<String, dynamic>;
      expect(caddyJson['caddyfile'], contains('vault.gopalstudio.in'));
      expect(caddyJson['caddyfile'], contains('flush_interval -1'));

      // Create two weddings to confirm multi-wedding isolation
      final w1Res = await client.post(
        Uri.parse('$adminBase/admin/weddings'),
        body: jsonEncode({
          'coupleTitle': 'Rohit & Priya',
          'pin': '4321',
          'albumQuota': 200,
        }),
      );
      expect(w1Res.statusCode, equals(201));
      final w1 = jsonDecode(w1Res.body) as Map<String, dynamic>;
      final w1Id = w1['id'] as String;
      // Default unlocked!
      expect(w1['originalDownloadLocked'], isFalse);

      final w2Res = await client.post(
        Uri.parse('$adminBase/admin/weddings'),
        body: jsonEncode({
          'coupleTitle': 'Aman & Neha',
          'pin': '9999',
        }),
      );
      expect(w2Res.statusCode, equals(201));
      final w2 = jsonDecode(w2Res.body) as Map<String, dynamic>;

      // Import photos synchronously for deterministic test
      final impRes = await client.post(
        Uri.parse('$adminBase/admin/weddings/$w1Id/photos/import'),
        body: jsonEncode({'sourceDir': photoSrcDir.path, 'sync': true}),
      );
      expect(impRes.statusCode, equals(202));

      // Attach dual video (Original + Prebuilt Slim)
      final vidRes = await client.post(
        Uri.parse('$adminBase/admin/weddings/$w1Id/videos'),
        body: jsonEncode({
          'title': 'Full Wedding Film',
          'originalPath': origVideo.path,
          'slimPath': slimVideo.path,
          'autoGenerateSlim': false,
        }),
      );
      expect(vidRes.statusCode, equals(201));

      // Customer login to Wedding 1
      final badLogin = await client.post(
        Uri.parse('$publicBase/api/public/login'),
        body: jsonEncode({'code': w1['slug'], 'pin': '0000'}),
      );
      expect(badLogin.statusCode, equals(401));

      final loginRes = await client.post(
        Uri.parse('$publicBase/api/public/login'),
        body: jsonEncode({'code': w1['slug'], 'pin': '4321'}),
      );
      expect(loginRes.statusCode, equals(200));
      final session = jsonDecode(loginRes.body) as Map<String, dynamic>;
      final token = session['token'] as String;
      final videos = session['videos'] as List;
      expect(videos, hasLength(1));

      // Token from Wedding 1 cannot read Wedding 2
      final crossRes = await client.get(
        Uri.parse('$publicBase/api/public/weddings/${w2['id']}/photos'),
        headers: {'Authorization': 'Bearer $token'},
      );
      expect(crossRes.statusCode, equals(401));

      // Read Wedding 1 photos & preview bytes
      final photosRes = await client.get(
        Uri.parse('$publicBase/api/public/weddings/$w1Id/photos'),
        headers: {'Authorization': 'Bearer $token'},
      );
      expect(photosRes.statusCode, equals(200));
      final photosPayload = jsonDecode(photosRes.body) as Map<String, dynamic>;
      final photos = (photosPayload['photos'] as List).cast<Map<String, dynamic>>();
      expect(photos, hasLength(2));
      expect(photos.first['folderName'], equals('Haldi'));

      final previewFetch = await client.get(
        Uri.parse('$publicBase${photos.first['previewUrl']}'),
      );
      expect(previewFetch.statusCode, equals(200));
      expect(previewFetch.bodyBytes.length, greaterThan(100));

      // Customer selects photo 1 with note
      final selRes = await client.post(
        Uri.parse('$publicBase/api/public/weddings/$w1Id/selections'),
        headers: {'Authorization': 'Bearer $token'},
        body: jsonEncode({
          'updates': [
            {
              'photoId': photos.first['id'],
              'selected': true,
              'comment': 'Make album cover',
            }
          ],
          'selectionStatus': 'submitted',
        }),
      );
      expect(selRes.statusCode, equals(200));
      expect((jsonDecode(selRes.body) as Map)['selectedCount'], equals(1));

      // Studio exports selected originals with 1 click
      final expRes = await client.post(
        Uri.parse('$adminBase/admin/weddings/$w1Id/photos/export-selected'),
      );
      expect(expRes.statusCode, equals(200));
      final expJson = jsonDecode(expRes.body) as Map<String, dynamic>;
      expect(expJson['copied'], equals(1));
      final manifest = await File(expJson['manifestPath'] as String).readAsString();
      expect(manifest, contains(photos.first['fileName']));
      expect(manifest, contains('Make album cover'));

      // Verify HTTP 206 Partial Content Range streaming for Slim Play & Original Download
      final v = videos.first as Map<String, dynamic>;
      final rangeSlimRes = await client.get(
        Uri.parse('$publicBase${v['streamUrl']}'),
        headers: {'Range': 'bytes=0-6'},
      );
      expect(rangeSlimRes.statusCode, equals(206));
      expect(rangeSlimRes.headers['content-range'], equals('bytes 0-6/26'));
      expect(rangeSlimRes.body, equals('SLIM_HD'));

      // Original is unlocked by default!
      final origRangeRes = await client.get(
        Uri.parse('$publicBase${v['originalDownloadUrl']}'),
        headers: {'Range': 'bytes=10-15'},
      );
      expect(origRangeRes.statusCode, equals(206));
      expect(origRangeRes.headers['content-disposition'], contains('attachment;'));
      expect(origRangeRes.body, equals('ABCDEF'));

      // Lock Original Download via admin API (simulating Firestore remote trigger!)
      final lockRes = await client.patch(
        Uri.parse('$adminBase/admin/weddings/$w1Id'),
        body: jsonEncode({
          'originalDownloadLocked': true,
          'originalLockMessage': 'Clear final balance with Gopal Studio to unlock Original Download.',
        }),
      );
      expect(lockRes.statusCode, equals(200));

      final blockedOrigRes = await client.get(
        Uri.parse('$publicBase${v['originalDownloadUrl']}'),
      );
      expect(blockedOrigRes.statusCode, equals(402));
      expect(blockedOrigRes.body, contains('Clear final balance'));

      // Slim streaming still works even if Original download is locked!
      final slimStillWorks = await client.get(
        Uri.parse('$publicBase${v['streamUrl']}'),
      );
      expect(slimStillWorks.statusCode, equals(200));

      // Attach a second video without Slim4K copy -> verifies no auto-FFmpeg job runs
      // and customer playback/download points cleanly to Original without failing.
      final origOnlyRes = await client.post(
        Uri.parse('$adminBase/admin/weddings/$w1Id/videos'),
        body: jsonEncode({
          'title': 'Reception Reel',
          'originalPath': origVideo.path,
        }),
      );
      expect(origOnlyRes.statusCode, equals(201));
      final origOnlyJson = jsonDecode(origOnlyRes.body) as Map<String, dynamic>;
      expect(origOnlyJson['transcodeStatus'], equals('notNeeded'));
      expect(origOnlyJson['slimPath'], isNull);

      final login2 = await client.post(
        Uri.parse('$publicBase/api/public/login'),
        body: jsonEncode({'code': w1['slug'], 'pin': '4321'}),
      );
      final vids2 = ((jsonDecode(login2.body) as Map)['videos'] as List)
          .cast<Map<String, dynamic>>();
      final origOnlyPublic = vids2.firstWhere((x) => x['title'] == 'Reception Reel');
      expect(origOnlyPublic['hasSlimFile'], isFalse);
      expect(origOnlyPublic['slimDownloadUrl'], isNull);
      expect(origOnlyPublic['streamUrl'], contains('variant=original'));

      // Verify branded HTML portal & PWA manifest load cleanly
      final portalRes = await client.get(Uri.parse('$publicBase/w/${w1['slug']}'));
      expect(portalRes.statusCode, equals(200));
      expect(portalRes.body, contains('Gopal Studio'));
      final manifestRes = await client.get(Uri.parse('$publicBase/manifest.webmanifest'));
      expect(manifestRes.statusCode, equals(200));
      expect(manifestRes.body, contains('Gopal Studio Wedding Gallery'));
    });
  });
}
