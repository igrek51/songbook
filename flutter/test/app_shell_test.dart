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

class _NoopSeedLoader extends CatalogSeedLoader {
  _NoopSeedLoader(CatalogStore store) : super(catalogStore: store);

  @override
  Future<bool> seedIfEmpty() async => false;
}

void main() {
  Future<void> pumpApp(
    WidgetTester tester, {
    Size size = const Size(390, 844),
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
        for (var i = 1; i <= 30; i++)
          Song(
            id: 'song-$i',
            legacyId: i,
            title: 'Top Song #$i',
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
                content: '[C]Sample song $i',
              ),
            ],
          ),
      ],
      artists: [for (var i = 1; i <= 30; i++) Artist(id: 'art-$i', name: 'Artist $i')],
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

  testWidgets('mobile shell switches tabs and preserves Top scroll offset', (
    tester,
  ) async {
    await pumpApp(tester);

    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
    expect(find.text('Songbook · Top'), findsOneWidget);

    final topListFinder = find.byKey(const PageStorageKey<String>('tab_top_list'));
    await tester.drag(topListFinder, const Offset(0, -600));
    await tester.pumpAndSettle();
    final scrolledBefore = tester.state<ScrollableState>(
      find.descendant(of: topListFinder, matching: find.byType(Scrollable)),
    );
    expect(scrolledBefore.position.pixels, greaterThan(200));
    final savedOffset = scrolledBefore.position.pixels;

    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
    expect(find.text('Songbook · Search'), findsOneWidget);

    await tester.tap(find.text('My Songs'));
    await tester.pumpAndSettle();
    expect(find.text('Songbook · My Songs'), findsOneWidget);

    await tester.tap(find.text('Top'));
    await tester.pumpAndSettle();
    expect(find.text('Songbook · Top'), findsOneWidget);

    final scrolledAfter = tester.state<ScrollableState>(
      find.descendant(of: topListFinder, matching: find.byType(Scrollable)),
    );
    expect(scrolledAfter.position.pixels, closeTo(savedOffset, 1.0));
  });

  testWidgets('wide viewport uses NavigationRail instead of NavigationBar', (
    tester,
  ) async {
    await pumpApp(tester, size: const Size(1280, 800));

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);

    await tester.tap(find.text('Artists'));
    await tester.pumpAndSettle();
    expect(find.text('Songbook · Artists'), findsOneWidget);
  });

  testWidgets('drawer navigates to Settings and switches theme mode', (
    tester,
  ) async {
    await pumpApp(tester);

    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Display & Reading'), findsOneWidget);

    await tester.tap(find.text('Display & Reading'));
    await tester.pumpAndSettle();
    expect(find.text('Appearance'), findsOneWidget);

    expect(
      Theme.of(tester.element(find.text('Appearance'))).brightness,
      Brightness.dark,
    );

    // Toggle Pure Black (AMOLED) in dark mode.
    await tester.tap(find.text('Pure black (AMOLED)'));
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(find.text('Appearance')))
          .scaffoldBackgroundColor,
      Colors.black,
    );

    await tester.tap(find.text('Light'));
    await tester.pumpAndSettle();

    expect(
      Theme.of(tester.element(find.text('Appearance'))).brightness,
      Brightness.light,
    );
  });

  testWidgets('cast room deep link route renders room code', (tester) async {
    await pumpApp(tester, initialLocation: '${AppRoutes.cast}/809102');

    expect(find.textContaining('#809102'), findsOneWidget);
  });

  testWidgets('root path / redirects cleanly to Top Songs', (tester) async {
    await pumpApp(tester, initialLocation: '/');

    expect(find.text('Songbook · Top'), findsOneWidget);
  });
}
