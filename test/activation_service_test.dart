import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gopal_studio_pro/app.dart';
import 'package:gopal_studio_pro/services/app_activation_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppActivationService.instance.dispose();
    AppActivationService.instance.versionOverride = null;
    AppActivationService.instance.githubReleaseFetcherOverride = null;
  });

  tearDown(() async {
    AppActivationService.instance.versionOverride = null;
    AppActivationService.instance.githubReleaseFetcherOverride = null;
    await AppActivationService.instance.dispose();
  });

  group('AppActivationService Offline & Expiry Tests', () {
    test('generates persistent unique client_id with SBP prefix', () async {
      final service = AppActivationService.instance;
      final clientId1 = await service.getClientId();
      final clientId2 = await service.getClientId();

      expect(clientId1, startsWith('SBP-'));
      expect(clientId1, equals(clientId2));
    });

    test('active by default on fresh installation within grace period', () async {
      final service = AppActivationService.instance;
      final info = await service.checkAndSyncActivation();

      expect(info.isActive, isTrue);
      expect(info.appId, equals('studiobill_pro'));
      expect(info.clientId, startsWith('SBP-'));
      expect(info.platform, isNotEmpty);
      expect(info.daysDisconnected, equals(0));
    });

    test('deactivates if disconnected for more than 15 days', () async {
      final prefs = await SharedPreferences.getInstance();
      final sixteenDaysAgo = DateTime.now().subtract(const Duration(days: 16));
      await prefs.setInt(
          'app_activation_last_connected_epoch', sixteenDaysAgo.millisecondsSinceEpoch);
      await prefs.setBool('app_activation_local_is_active', true);

      final service = AppActivationService.instance;
      final info = await service.checkAndSyncActivation();

      expect(info.isActive, isFalse);
      expect(info.daysDisconnected, greaterThanOrEqualTo(16));
      expect(info.deactivationReason, contains('15-day limit'));
    });

    test('remains active within 15-day grace period (e.g. 5 days offline)', () async {
      final prefs = await SharedPreferences.getInstance();
      final fiveDaysAgo = DateTime.now().subtract(const Duration(days: 5));
      await prefs.setInt(
          'app_activation_last_connected_epoch', fiveDaysAgo.millisecondsSinceEpoch);
      await prefs.setBool('app_activation_local_is_active', true);

      final service = AppActivationService.instance;
      final info = await service.checkAndSyncActivation();

      expect(info.isActive, isTrue);
      expect(info.daysDisconnected, equals(5));
      expect(info.isGracePeriod, isTrue);
      expect(info.daysRemaining, equals(10));
    });
  });

  group('Version Comparison, Remote Kill-Switch & Force Update Tests', () {
    test('compares semantic versions numerically across major/minor/patch', () {
      expect(AppActivationService.compareVersions('1.2.0', '1.10.0'), lessThan(0));
      expect(AppActivationService.compareVersions('v1.0.0+5', '1.0.0'), equals(0));
      expect(AppActivationService.compareVersions('1.1', '1.0.9'), greaterThan(0));
      expect(AppActivationService.isVersionLower('1.0.0', '1.0.1'), isTrue);
      expect(AppActivationService.isVersionLower('1.2.0', '1.2.0'), isFalse);
    });

    test('min_required_version forces update even when force_update flag is false', () async {
      final service = AppActivationService.instance;
      service.versionOverride = '1.0.0';

      await service.handleRemoteAppConfig({
        'app_is_active': true,
        'latest_version': '1.2.0',
        'min_required_version': '1.1.0',
        'force_update': false,
        'update_message': 'Minimum supported version is 1.1.0',
        'download_url': 'https://neertechtechnologies.in/download',
      });

      final info = await service.checkAndSyncActivation();
      expect(info.isActive, isTrue);
      expect(info.requiresForceUpdate, isTrue);
      expect(info.hasOptionalUpdate, isFalse);
      expect(info.targetUpdateVersion, equals('1.2.0'));
      expect(info.downloadUrl, equals('https://neertechtechnologies.in/download'));

      // Installing newer version clears force-update requirement even offline.
      service.versionOverride = '1.1.0';
      final upgraded = await service.checkAndSyncActivation();
      expect(upgraded.requiresForceUpdate, isFalse);
      expect(upgraded.hasOptionalUpdate, isTrue);
    });

    test('force_update flag with higher latest_version forces update and persists offline', () async {
      final service = AppActivationService.instance;
      service.versionOverride = '1.0.0';

      await service.handleRemoteAppConfig({
        'app_is_active': true,
        'latest_version': '1.0.5',
        'min_required_version': '1.0.0',
        'force_update': true,
        'download_url': 'https://neertechtechnologies.in/v105',
      });

      final cachedRestart = await service.checkAndSyncActivation();
      expect(cachedRestart.requiresForceUpdate, isTrue);
      expect(cachedRestart.targetUpdateVersion, equals('1.0.5'));
    });

    testWidgets(
      'live Firestore app kill-switch, client lock, force update, and optional update redirect router',
      (WidgetTester tester) async {
        final service = AppActivationService.instance;
        service.versionOverride = '1.0.0';

        await tester.pumpWidget(
          const ProviderScope(
            child: GopalStudioApp(),
          ),
        );
        await tester.pumpAndSettle();

        // Starts unlocked on Dashboard.
        expect(find.text('Outstanding Bills'), findsOneWidget);

        // 1. Admin sets global app_is_active = false in Firestore.
        await service.handleRemoteAppConfig({
          'app_is_active': false,
          'lock_message': 'Suspended from Firebase Console',
        });
        await tester.pumpAndSettle();

        expect(find.text('Activation Required'), findsOneWidget);
        expect(find.text('Suspended from Firebase Console'), findsOneWidget);

        // 2. Admin restores global app_is_active = true -> unlocks back to Dashboard.
        await service.handleRemoteAppConfig({'app_is_active': true});
        await tester.pumpAndSettle();

        expect(find.text('Outstanding Bills'), findsOneWidget);

        // 3. Admin sets per-client is_active = false -> locks immediately.
        await service.handleRemoteClientConfig({
          'is_active': false,
          'deactivation_reason': 'Subscription paused for this client',
        });
        await tester.pumpAndSettle();

        expect(find.text('Activation Required'), findsOneWidget);
        expect(find.text('Subscription paused for this client'), findsOneWidget);

        // 4. Admin reactivates client -> unlocks back to Dashboard.
        await service.handleRemoteClientConfig({'is_active': true});
        await tester.pumpAndSettle();

        expect(find.text('Outstanding Bills'), findsOneWidget);

        // 5. Admin enforces mandatory update -> redirects to ForceUpdateScreen.
        await service.handleRemoteAppConfig({
          'app_is_active': true,
          'latest_version': '2.0.0',
          'min_required_version': '2.0.0',
          'force_update': true,
          'update_message': 'Critical GST & billing update required',
          'download_url': 'https://neertechtechnologies.in/studiobill',
        });
        await tester.pumpAndSettle();

        expect(find.text('Update Required'), findsOneWidget);
        expect(find.text('v1.0.0'), findsOneWidget);
        expect(find.text('v2.0.0'), findsOneWidget);
        expect(find.text('Critical GST & billing update required'), findsOneWidget);
        expect(find.text('Download Update (v2.0.0)'), findsOneWidget);

        // 6. Admin relaxes update to optional -> returns to Dashboard with update banner.
        await service.handleRemoteAppConfig({
          'app_is_active': true,
          'latest_version': '2.0.0',
          'min_required_version': '1.0.0',
          'force_update': false,
          'download_url': 'https://neertechtechnologies.in/studiobill',
        });
        await tester.pumpAndSettle();

        expect(find.text('Update v2.0.0 is available'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Outstanding Bills'),
          150,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Outstanding Bills'), findsOneWidget);

        // Unmount ProviderScope so Riverpod/GoRouter listeners dispose cleanly before later non-widget tests.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );
  });

  group('GitHub Releases Auto-Update & Hybrid Merge Tests', () {
    test('parseGitHubReleaseJson selects platform-specific installer assets', () {
      final sampleJson = {
        'tag_name': 'v1.4.0',
        'body': 'Added self-updater & faster PDFs',
        'html_url': 'https://github.com/dubeyjideepak/gopal_studio/releases/tag/v1.4.0',
        'assets': [
          {
            'name': 'StudioBillPro-Windows-Portable.zip',
            'browser_download_url':
                'https://github.com/dubeyjideepak/gopal_studio/releases/download/v1.4.0/StudioBillPro-Windows-Portable.zip',
          },
          {
            'name': 'StudioBillPro_v1.4.0_Setup.exe',
            'browser_download_url':
                'https://github.com/dubeyjideepak/gopal_studio/releases/download/v1.4.0/StudioBillPro_v1.4.0_Setup.exe',
          },
          {
            'name': 'app-release.apk',
            'browser_download_url':
                'https://github.com/dubeyjideepak/gopal_studio/releases/download/v1.4.0/app-release.apk',
          },
        ],
      };

      final win = AppActivationService.parseGitHubReleaseJson(sampleJson, 'windows');
      expect(win, isNotNull);
      expect(win!.version, equals('1.4.0'));
      expect(win.releaseNotes, contains('self-updater'));
      expect(win.downloadUrl, endsWith('StudioBillPro_v1.4.0_Setup.exe'));

      final android = AppActivationService.parseGitHubReleaseJson(sampleJson, 'android');
      expect(android!.downloadUrl, endsWith('app-release.apk'));

      final mac = AppActivationService.parseGitHubReleaseJson(sampleJson, 'macos');
      expect(mac!.downloadUrl, endsWith('StudioBillPro-Windows-Portable.zip'));
    });

    test('GitHub Release auto-populates update & works with Firestore force_update', () async {
      final service = AppActivationService.instance;
      service.versionOverride = '1.1.0';
      service.githubReleaseFetcherOverride = (platform) async => const GitHubReleaseInfo(
            version: '1.3.0',
            releaseNotes: 'GitHub release notes for 1.3.0',
            downloadUrl:
                'https://github.com/dubeyjideepak/gopal_studio/releases/download/v1.3.0/StudioBillPro_v1.3.0_Setup.exe',
          );

      // Even without Firestore setting latest_version or download_url, GitHub release surfaces optional update.
      final optionalInfo = await service.checkAndSyncActivation();
      expect(optionalInfo.latestVersion, equals('1.3.0'));
      expect(optionalInfo.hasOptionalUpdate, isTrue);
      expect(optionalInfo.requiresForceUpdate, isFalse);
      expect(optionalInfo.downloadUrl, endsWith('StudioBillPro_v1.3.0_Setup.exe'));
      expect(optionalInfo.updateMessage, equals('GitHub release notes for 1.3.0'));

      // Setting force_update = true in Firestore immediately turns GitHub release into a mandatory update.
      await service.handleRemoteAppConfig({
        'app_is_active': true,
        'latest_version': '1.1.0',
        'min_required_version': '1.1.0',
        'force_update': true,
      });

      final forcedInfo = await service.checkAndSyncActivation();
      expect(forcedInfo.requiresForceUpdate, isTrue);
      expect(forcedInfo.targetUpdateVersion, equals('1.3.0'));
      expect(forcedInfo.downloadUrl, endsWith('StudioBillPro_v1.3.0_Setup.exe'));

      // Once user installs 1.3.0, update prompts clear completely.
      service.versionOverride = '1.3.0';
      final upToDate = await service.checkAndSyncActivation();
      expect(upToDate.requiresForceUpdate, isFalse);
      expect(upToDate.hasOptionalUpdate, isFalse);
    });
  });

  group('Wedding Vault Default-Unlocked Remote Payment Lock Tests', () {
    test('vault is unlocked by default even without vault flags in Firestore', () async {
      final service = AppActivationService.instance;
      final info = await service.checkAndSyncActivation();
      expect(info.isVaultUnlocked, isTrue);

      await service.handleRemoteAppConfig({'app_is_active': true});
      final afterApp = await service.checkAndSyncActivation();
      expect(afterApp.isVaultUnlocked, isTrue);
    });

    test('admin can remotely lock & unlock Wedding Vault from Firestore global or client doc', () async {
      final service = AppActivationService.instance;

      await service.handleRemoteAppConfig({
        'app_is_active': true,
        'vault_locked': true,
        'vault_lock_message': 'Activate Annual Media Vault Plan to resume.',
      });
      var info = await service.checkAndSyncActivation();
      expect(info.isActive, isTrue); // Billing remains active!
      expect(info.isVaultUnlocked, isFalse);
      expect(
        info.effectiveVaultLockMessage,
        equals('Activate Annual Media Vault Plan to resume.'),
      );

      // Re-unlock globally, then test per-client payment lock
      await service.handleRemoteAppConfig({'app_is_active': true, 'vault_locked': false});
      await service.handleRemoteClientConfig({
        'is_active': true,
        'vault_locked': true,
        'vault_lock_message': 'Client vault subscription payment due.',
      });
      info = await service.checkAndSyncActivation();
      expect(info.isVaultUnlocked, isFalse);
      expect(
        info.effectiveVaultLockMessage,
        equals('Client vault subscription payment due.'),
      );

      await service.handleRemoteClientConfig({
        'is_active': true,
        'vault_locked': false,
      });
      info = await service.checkAndSyncActivation();
      expect(info.isVaultUnlocked, isTrue);
    });
  });
}
