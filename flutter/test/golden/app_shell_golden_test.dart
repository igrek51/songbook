import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:songbook/app/app.dart';
import 'package:songbook/app/router.dart';
import 'package:songbook/core/api/api_providers.dart';
import 'package:songbook/core/api/catalog_seed_loader.dart';
import 'package:songbook/core/models/models.dart';
import 'package:songbook/core/storage/catalog_store.dart';
import 'package:songbook/core/storage/drift/drift_catalog_store.dart';
import 'package:songbook/core/storage/drift/songbook_database.dart';
import 'package:songbook/core/storage/storage_providers.dart';
import 'package:songbook/platform/secure_kv.dart';

import 'golden_helper.dart';

class _NoopSeedLoader extends CatalogSeedLoader {
  _NoopSeedLoader(CatalogStore store) : super(catalogStore: store);

  @override
  Future<bool> seedIfEmpty() async => false;
}

void main() {
  setUpAll(loadAppFontsForGoldens);

  Future<void> pumpShell(
    WidgetTester tester, {
    required Size size,
    String initialLocation = AppRoutes.top,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final db = SongbookDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final catalogStore = DriftCatalogStore(db);
    await catalogStore.replaceFullCatalog(
      songs: [
        for (var i = 1; i <= 15; i++)
          Song(
            id: 'song-$i',
            legacyId: i,
            title: 'Song Title #$i',
            rank: 100.0 - i,
            artists: [Artist(id: 'art-$i', name: 'Artist $i')],
            defaultVersionId: 'ver-$i',
            versions: [
              SongVersion(
                id: 'ver-$i',
                songId: 'song-$i',
                versionNumber: 1,
                isDefault: true,
                language: i.isEven ? 'pl' : 'en',
                content: '[C]Lyrics $i',
              ),
            ],
          ),
      ],
      artists: [for (var i = 1; i <= 15; i++) Artist(id: 'art-$i', name: 'Artist $i')],
      syncState: const CatalogSyncState(catalogVersion: 92, lastRevision: 1144),
    );

    final router = createAppRouter(initialLocation: initialLocation);
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          songbookDatabaseProvider.overrideWithValue(db),
          secureKvStoreProvider.overrideWithValue(InMemorySecureKvStore()),
          catalogSeedLoaderProvider.overrideWithValue(
            _NoopSeedLoader(catalogStore),
          ),
          appRouterProvider.overrideWithValue(router),
        ],
        child: const SongbookApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('golden: mobile dark shell', (tester) async {
    await pumpShell(tester, size: const Size(390, 844));
    await expectLater(
      find.byType(SongbookApp),
      matchesGoldenFile('goldens/shell_mobile_dark.png'),
    );
  });

  testWidgets('golden: desktop dark shell', (tester) async {
    await pumpShell(tester, size: const Size(1280, 800));
    await expectLater(
      find.byType(SongbookApp),
      matchesGoldenFile('goldens/shell_desktop_dark.png'),
    );
  });
}
