import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:songbook/app/router.dart';
import 'package:songbook/core/api/api_providers.dart';
import 'package:songbook/core/api/catalog_seed_loader.dart';
import 'package:songbook/core/storage/catalog_store.dart';
import 'package:songbook/core/storage/drift/drift_catalog_store.dart';
import 'package:songbook/core/storage/drift/drift_user_data_store.dart';
import 'package:songbook/core/storage/drift/songbook_database.dart';
import 'package:songbook/core/storage/storage_providers.dart';
import 'package:songbook/features/settings/install_web_app_dialog.dart';
import 'package:songbook/features/settings/settings_screen.dart';
import 'package:songbook/platform/client_info.dart';
import 'package:songbook/platform/secure_kv.dart';

class _NoopSeedLoader extends CatalogSeedLoader {
  _NoopSeedLoader(CatalogStore store) : super(catalogStore: store);

  @override
  Future<bool> seedIfEmpty() async => false;
}

void main() {
  group('detectWebInstallTarget', () {
    test('detects mobile and desktop browsers accurately', () {
      expect(
        detectWebInstallTarget(
          targetPlatform: TargetPlatform.android,
          userAgent:
              'Mozilla/5.0 (Android 15; Mobile; rv:134.0) Gecko/134.0 Firefox/134.0',
        ),
        WebInstallTarget.androidFirefox,
      );
      expect(
        detectWebInstallTarget(
          targetPlatform: TargetPlatform.android,
          userAgent:
              'Mozilla/5.0 (Linux; Android 15; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36',
        ),
        WebInstallTarget.androidChrome,
      );
      expect(
        detectWebInstallTarget(
          targetPlatform: TargetPlatform.android,
          userAgent:
              'Mozilla/5.0 (Linux; Android 15; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36 EdgA/131.0.0.0',
        ),
        WebInstallTarget.androidChrome,
      );
      expect(
        detectWebInstallTarget(
          targetPlatform: TargetPlatform.android,
          userAgent:
              'Mozilla/5.0 (Linux; Android 15; SAMSUNG SM-S928B) AppleWebKit/537.36 (KHTML, like Gecko) SamsungBrowser/27.0 Chrome/125.0 Mobile Safari/537.36',
        ),
        WebInstallTarget.androidOther,
      );
      expect(
        detectWebInstallTarget(
          targetPlatform: TargetPlatform.iOS,
          userAgent:
              'Mozilla/5.0 (iPhone; CPU iPhone OS 18_2 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.2 Mobile/15E148 Safari/604.1',
        ),
        WebInstallTarget.iosSafari,
      );
      // iPadOS Safari reports desktop Macintosh UA with touch points > 1.
      expect(
        detectWebInstallTarget(
          targetPlatform: TargetPlatform.macOS,
          userAgent:
              'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.2 Safari/605.1.15',
          maxTouchPoints: 5,
        ),
        WebInstallTarget.iosSafari,
      );
      expect(
        detectWebInstallTarget(
          targetPlatform: TargetPlatform.iOS,
          userAgent:
              'Mozilla/5.0 (iPhone; CPU iPhone OS 18_2 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) CriOS/131.0.0.0 Mobile/15E148 Safari/604.1',
        ),
        WebInstallTarget.iosOther,
      );
      expect(
        detectWebInstallTarget(
          targetPlatform: TargetPlatform.linux,
          userAgent:
              'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
        ),
        WebInstallTarget.desktopChrome,
      );
      expect(
        detectWebInstallTarget(
          targetPlatform: TargetPlatform.linux,
          userAgent:
              'Mozilla/5.0 (X11; Linux x86_64; rv:134.0) Gecko/20100101 Firefox/134.0',
        ),
        WebInstallTarget.desktopFirefox,
      );
      expect(
        detectWebInstallTarget(
          targetPlatform: TargetPlatform.macOS,
          userAgent:
              'Mozilla/5.0 (Macintosh; Intel Mac OS X 14_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.1 Safari/605.1.15',
          maxTouchPoints: 0,
        ),
        WebInstallTarget.desktopSafari,
      );
      expect(
        detectWebInstallTarget(
          targetPlatform: TargetPlatform.windows,
          userAgent: 'CustomBrowser/1.0',
        ),
        WebInstallTarget.desktopOther,
      );
    });
  });

  group('Settings > About Install as a Web App', () {
    Future<void> pumpSettings(
      WidgetTester tester, {
      required bool isWeb,
      required WebInstallTarget target,
    }) async {
      final db = SongbookDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final catalogStore = DriftCatalogStore(db);
      final userStore = DriftUserDataStore(db);
      final router = createAppRouter(initialLocation: '${AppRoutes.settings}?category=about');
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            songbookDatabaseProvider.overrideWithValue(db),
            catalogStoreProvider.overrideWithValue(catalogStore),
            userDataStoreProvider.overrideWithValue(userStore),
            secureKvStoreProvider.overrideWithValue(InMemorySecureKvStore()),
            catalogSeedLoaderProvider.overrideWithValue(
              _NoopSeedLoader(catalogStore),
            ),
            isWebRuntimeProvider.overrideWithValue(isWeb),
            webInstallTargetProvider.overrideWithValue(target),
            appRouterProvider.overrideWithValue(router),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('hides Install as a Web App on non-web platforms', (
      tester,
    ) async {
      await pumpSettings(
        tester,
        isWeb: false,
        target: WebInstallTarget.androidFirefox,
      );
      expect(
        find.byKey(const ValueKey<String>('settings_about_install_pwa_tile')),
        findsNothing,
      );
    });

    testWidgets(
      'shows detected browser guide, other browsers accordion, and copy link on web',
      (tester) async {
        String? copiedText;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, (call) async {
              if (call.method == 'Clipboard.setData') {
                final args = call.arguments as Map<dynamic, dynamic>;
                copiedText = args['text'] as String?;
              }
              return null;
            });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(SystemChannels.platform, null);
        });

        await pumpSettings(
          tester,
          isWeb: true,
          target: WebInstallTarget.androidFirefox,
        );

        final tile = find.byKey(
          const ValueKey<String>('settings_about_install_pwa_tile'),
        );
        expect(tile, findsOneWidget);
        await tester.tap(tile);
        await tester.pumpAndSettle();

        expect(find.text('Android (Firefox)'), findsOneWidget);
        expect(find.text('Detected'), findsOneWidget);
        expect(find.text('Tap Add app to Home screen.'), findsOneWidget);

        // Expand other browsers & devices section.
        await tester.tap(
          find.byKey(
            const ValueKey<String>('install_web_app_other_browsers_tile'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Android (Chrome)'), findsOneWidget);
        expect(find.text('iOS & iPadOS (Safari)'), findsOneWidget);
        expect(find.text('Tap Install and create shortcut.'), findsOneWidget);

        // Copy link action copies the Web PWA URL.
        await tester.tap(
          find.byKey(const ValueKey<String>('install_web_app_copy_link_btn')),
        );
        await tester.pumpAndSettle();
        expect(copiedText, kSongbookWebAppUrl);

        // Close dialog and verify version tile text & clipboard copy.
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();
        final versionTile = find.byKey(
          const ValueKey<String>('settings_about_version_tile'),
        );
        await tester.scrollUntilVisible(versionTile, 200);
        expect(find.text('Songbook version $kAppVersion'), findsOneWidget);
        await tester.tap(versionTile);
        await tester.pumpAndSettle();
        expect(copiedText, kAppVersion);
      },
    );

    test('formatAppBuildInfo and formatFullAppVersion compose injected values', () {
      expect(
        formatAppBuildInfo(gitDescribe: '', buildTime: ''),
        isEmpty,
      );
      expect(
        formatAppBuildInfo(
          gitDescribe: ' 2.0.3-12-g1e94e1a7 ',
          buildTime: '2026-12-27 00:32 UTC',
        ),
        '2.0.3-12-g1e94e1a7 · 2026-12-27 00:32 UTC',
      );
      expect(
        formatAppBuildInfo(gitDescribe: '2.0.3', buildTime: ''),
        '2.0.3',
      );
      expect(
        formatAppBuildInfo(gitDescribe: '', buildTime: '2026-12-27 00:32 UTC'),
        '2026-12-27 00:32 UTC',
      );
      expect(
        formatFullAppVersion(appVersion: '2.0.3', gitDescribe: '', buildTime: ''),
        '2.0.3',
      );
      expect(
        formatFullAppVersion(
          appVersion: '2.0.3',
          gitDescribe: '2.0.3-12-g1e94e1a7',
          buildTime: '2026-12-27 00:32 UTC',
        ),
        '2.0.3 (2.0.3-12-g1e94e1a7 · 2026-12-27 00:32 UTC)',
      );
    });

    test('shouldShowChangelogPrompt handles fresh, same, and upgraded versions', () {
      expect(
        shouldShowChangelogPrompt(
          lastSeenVersion: null,
          currentVersion: '2.0.3',
        ),
        isFalse,
      );
      expect(
        shouldShowChangelogPrompt(
          lastSeenVersion: '   ',
          currentVersion: '2.0.3',
        ),
        isFalse,
      );
      expect(
        shouldShowChangelogPrompt(
          lastSeenVersion: '2.0.3',
          currentVersion: '2.0.3',
        ),
        isFalse,
      );
      expect(
        shouldShowChangelogPrompt(
          lastSeenVersion: '2.0.2',
          currentVersion: '2.0.3',
        ),
        isTrue,
      );
      expect(
        shouldShowChangelogPrompt(
          lastSeenVersion: '2.0.2',
          currentVersion: '',
        ),
        isFalse,
      );
    });
  });
}
