import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:songbook/app/router.dart';
import 'package:songbook/core/api/api_providers.dart';
import 'package:songbook/core/api/catalog_seed_loader.dart';
import 'package:songbook/core/models/models.dart';
import 'package:songbook/core/storage/catalog_store.dart';
import 'package:songbook/core/storage/drift/drift_catalog_store.dart';
import 'package:songbook/core/storage/drift/drift_user_data_store.dart';
import 'package:songbook/core/storage/drift/songbook_database.dart';
import 'package:songbook/core/storage/storage_providers.dart';
import 'package:songbook/features/catalog/library_controller.dart';
import 'package:songbook/features/settings/settings_screen.dart';
import 'package:songbook/platform/secure_kv.dart';

class _NoopSeedLoader extends CatalogSeedLoader {
  _NoopSeedLoader(CatalogStore store) : super(catalogStore: store);

  @override
  Future<bool> seedIfEmpty() async => false;
}

void main() {
  test('AppSettings defaults and round-trips new discoverable toggles', () {
    final defaults = AppSettings();
    expect(defaults.autoscrollDoubleTapStart, isTrue);
    expect(defaults.editorKeepVersionHistory, isTrue);

    final fromEmpty = AppSettings.fromJson(const {});
    expect(fromEmpty.autoscrollDoubleTapStart, isTrue);
    expect(fromEmpty.editorKeepVersionHistory, isTrue);

    final disabled = defaults.copyWith(
      autoscrollDoubleTapStart: false,
      editorKeepVersionHistory: false,
    );
    final decoded = AppSettings.fromJson(disabled.toJson());
    expect(decoded.autoscrollDoubleTapStart, isFalse);
    expect(decoded.editorKeepVersionHistory, isFalse);
    expect(decoded, disabled);
  });

  test('saveCustomSong skips new history snapshots when editorKeepVersionHistory is false', () async {
    final db = SongbookDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final catalogStore = DriftCatalogStore(db);
    final userStore = DriftUserDataStore(db);
    final container = ProviderContainer(
      overrides: [
        songbookDatabaseProvider.overrideWithValue(db),
        catalogStoreProvider.overrideWithValue(catalogStore),
        userDataStoreProvider.overrideWithValue(userStore),
        secureKvStoreProvider.overrideWithValue(InMemorySecureKvStore()),
        catalogSeedLoaderProvider.overrideWithValue(
          _NoopSeedLoader(catalogStore),
        ),
      ],
    );
    addTearDown(container.dispose);

    final notifier = container.read(libraryControllerProvider.notifier);
    await notifier.initialized;

    final v1 = await notifier.saveCustomSong(
      CustomSong(
        id: 'cs-1',
        title: 'My Song',
        content: '[G]First line',
      ),
    );
    final v2 = await notifier.saveCustomSong(
      v1.copyWith(content: '[G]Second line'),
    );
    expect(v2.versionHistory.length, 1);

    await notifier.updateSettings(
      container
          .read(libraryControllerProvider)
          .settings
          .copyWith(editorKeepVersionHistory: false),
    );
    final v3 = await notifier.saveCustomSong(
      v2.copyWith(content: '[G]Third line'),
    );
    // Existing snapshot stays intact, and no new snapshot is recorded.
    expect(v3.versionHistory.length, 1);
    expect(v3.versionHistory.single.content, '[G]First line');
  });

  testWidgets('Controls and Sync & Data expose and persist both new toggles', (
    tester,
  ) async {
    final db = SongbookDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final catalogStore = DriftCatalogStore(db);
    final userStore = DriftUserDataStore(db);
    final router = createAppRouter(
      initialLocation: '${AppRoutes.settings}?category=autoscroll',
    );
    addTearDown(router.dispose);

    final container = ProviderContainer(
      overrides: [
        songbookDatabaseProvider.overrideWithValue(db),
        catalogStoreProvider.overrideWithValue(catalogStore),
        userDataStoreProvider.overrideWithValue(userStore),
        secureKvStoreProvider.overrideWithValue(InMemorySecureKvStore()),
        catalogSeedLoaderProvider.overrideWithValue(
          _NoopSeedLoader(catalogStore),
        ),
        appRouterProvider.overrideWithValue(router),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    const dtKey = ValueKey<String>('autoscroll_double_tap_start_switch');
    await tester.scrollUntilVisible(find.byKey(dtKey), 200);
    expect(find.text('Double-tap to start autoscroll'), findsOneWidget);
    expect(tester.widget<SwitchListTile>(find.byKey(dtKey)).value, isTrue);
    await tester.tap(find.byKey(dtKey));
    await tester.pumpAndSettle();
    expect(
      container
          .read(libraryControllerProvider)
          .settings
          .autoscrollDoubleTapStart,
      isFalse,
    );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: SettingsScreen(initialCategory: 'backup'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    const histKey = ValueKey<String>('editor_keep_version_history_switch');
    await tester.scrollUntilVisible(
      find.byKey(histKey),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Keep editor version history'), findsOneWidget);
    expect(tester.widget<SwitchListTile>(find.byKey(histKey)).value, isTrue);
    await tester.tap(find.byKey(histKey));
    await tester.pumpAndSettle();
    expect(
      container
          .read(libraryControllerProvider)
          .settings
          .editorKeepVersionHistory,
      isFalse,
    );
  });
}
