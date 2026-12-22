import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:songbook/app/app.dart';
import 'package:songbook/app/router.dart';
import 'package:songbook/core/api/api_providers.dart';
import 'package:songbook/core/api/catalog_seed_loader.dart';
import 'package:songbook/core/storage/catalog_store.dart';
import 'package:songbook/core/storage/device_identity_service.dart';
import 'package:songbook/core/storage/drift/drift_catalog_store.dart';
import 'package:songbook/core/storage/drift/drift_user_data_store.dart';
import 'package:songbook/core/storage/drift/songbook_database.dart';
import 'package:songbook/core/storage/migration/legacy_v1_auto_migrator.dart';
import 'package:songbook/core/storage/migration/legacy_v1_migrator.dart';
import 'package:songbook/core/storage/storage_providers.dart';
import 'package:songbook/features/secret/secret_commander.dart';
import 'package:songbook/platform/platform_bridge.dart';
import 'package:songbook/platform/secure_kv.dart';

class _NoopSeedLoader extends CatalogSeedLoader {
  _NoopSeedLoader(CatalogStore store) : super(catalogStore: store);

  @override
  Future<bool> seedIfEmpty() async => false;
}

class _CapturingBinaryBridge extends NoopPlatformBridge {
  String? lastSavedName;
  Uint8List? lastSavedBytes;

  @override
  Future<bool> saveBinaryFile({
    required String suggestedName,
    required Uint8List bytes,
    String mimeType = 'application/octet-stream',
  }) async {
    lastSavedName = suggestedName;
    lastSavedBytes = bytes;
    return true;
  }
}

void main() {
  testWidgets(
    'My Songs shows v1 recovery banner on warning, Settings offers v1 Recovery tools (Re-import, Export ZIP, Daily backup), and v1 secret command works',
    (tester) async {
      tester.view.physicalSize = const Size(420, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final db = SongbookDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final catalogStore = DriftCatalogStore(db);
      final userStore = DriftUserDataStore(db);
      final kv = InMemorySecureKvStore();
      final identity = DeviceIdentityService(kv);
      final bridge = _CapturingBinaryBridge();

      final dailySongJson = jsonEncode({
        'songs': [
          {
            'id': 'daily-rescued-1',
            'title': 'Campfire Memories',
            'categoryName': 'Old Band',
            'content': '[G]Safe in daily backup',
          },
        ],
      });

      // Start with a corrupt customsongs.1.json (triggers warning banner on startup),
      // while also keeping a valid daily backup snapshot available for recovery.
      var scanResult = LegacyV1ScanResult(
        filesByName: {
          'customsongs.1.json':
              '{"songs":[{"id":"x","title":"Truncated","content":"[C]corrupt json without closing',
        },
        rawFilesForExport: {
          'files/customsongs.1.json':
              '{"songs":[{"id":"x","title":"Truncated","content":"[C]corrupt json without closing',
          'backup/customsongs/2026-12-20-customsongs.json': dailySongJson,
        },
        dailyCustomSongBackups: const [],
      );

      final migrator = LegacyV1AutoMigrator(
        userStore: userStore,
        catalogStore: catalogStore,
        deviceIdentity: identity,
        kvStore: kv,
        deviceScanner: () async => scanResult,
      );

      final router = createAppRouter(initialLocation: AppRoutes.customSongs);
      addTearDown(router.dispose);
      WidgetRef? capturedRef;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            songbookDatabaseProvider.overrideWithValue(db),
            catalogStoreProvider.overrideWithValue(catalogStore),
            userDataStoreProvider.overrideWithValue(userStore),
            secureKvStoreProvider.overrideWithValue(kv),
            catalogSeedLoaderProvider.overrideWithValue(
              _NoopSeedLoader(catalogStore),
            ),
            platformBridgeProvider.overrideWithValue(bridge),
            legacyV1AutoMigratorProvider.overrideWithValue(migrator),
            appRouterProvider.overrideWithValue(router),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              capturedRef = ref;
              return const SongbookApp();
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. My Songs displays recovery banner when startup v1 migration hit a warning.
      expect(
        find.byKey(const ValueKey<String>('my_songs_v1_recovery_banner')),
        findsOneWidget,
      );

      // Export untouched v1 ZIP from banner works.
      await tester.tap(
        find.byKey(const ValueKey<String>('my_songs_v1_export_btn')),
      );
      await tester.pumpAndSettle();
      expect(bridge.lastSavedName, 'songbook-v1-raw-files.zip');
      expect(bridge.lastSavedBytes, isNotEmpty);

      // 2. Expose daily backup in scanner and navigate to Settings > Sync & Data.
      scanResult = LegacyV1ScanResult(
        filesByName: scanResult.filesByName,
        rawFilesForExport: scanResult.rawFilesForExport,
        dailyCustomSongBackups: [
          LegacyDailyBackupInfo(
            filename: '2026-12-20-customsongs.json',
            dateLabel: '2026-12-20',
            content: dailySongJson,
            songCount: 1,
            sourcePath: '/tmp/backup/customsongs/2026-12-20-customsongs.json',
          ),
        ],
      );

      router.go('${AppRoutes.settings}?category=backup');
      await tester.pumpAndSettle();

      final listScroll = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey<String>('v1_recovery_daily_backups_tile')),
        200,
        scrollable: listScroll,
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('v1_recovery_reimport_tile')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('v1_recovery_export_zip_tile')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('v1_recovery_daily_backups_tile')),
        findsOneWidget,
      );

      // Restore from v1 daily backup merges the song into Drift!
      await tester.tap(
        find.byKey(const ValueKey<String>('v1_recovery_daily_backups_tile')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('2026-12-20'));
      await tester.pumpAndSettle();

      final restoredSongs = await userStore.getCustomSongs();
      expect(restoredSongs.length, 1);
      expect(restoredSongs.single.title, 'Campfire Memories');

      // 3. Diagnostic secret command `v1 status` reports migrated state & detected files.
      final commander = SecretCommander();
      final statusRes = (await tester.runAsync(
        () => commander.execute(capturedRef!, 'v1 status'),
      ))!;
      expect(statusRes.isError, isFalse);
      expect(statusRes.message, contains('v1 migration status: migrated'));
      expect(statusRes.message, contains('Daily backups: 1'));
    },
  );
}
