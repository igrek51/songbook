import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:songbook/app/app.dart';
import 'package:songbook/app/router.dart';
import 'package:songbook/core/api/api_providers.dart';
import 'package:songbook/core/api/catalog_seed_loader.dart';
import 'package:songbook/core/storage/catalog_store.dart';
import 'package:songbook/core/storage/drift/drift_catalog_store.dart';
import 'package:songbook/core/storage/drift/drift_user_data_store.dart';
import 'package:songbook/core/storage/drift/songbook_database.dart';
import 'package:songbook/core/storage/storage_providers.dart';
import 'package:songbook/platform/secure_kv.dart';

class _NoopSeedLoader extends CatalogSeedLoader {
  _NoopSeedLoader(CatalogStore store) : super(catalogStore: store);

  @override
  Future<bool> seedIfEmpty() async => false;
}

Future<SongbookDatabase> _pumpEditorApp(
  WidgetTester tester, {
  String initialLocation = AppRoutes.customSongs,
  Size size = const Size(420, 844),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final db = SongbookDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  final catalogStore = DriftCatalogStore(db);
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
  return db;
}

void main() {
  testWidgets(
    'My Songs file-manager creates folders, creates/edits songs with chord tools, and tracks version history',
    (tester) async {
      final db = await _pumpEditorApp(tester);

      // 1. CrossTrack bar opens CrossTrack sheet.
      expect(find.textContaining('CrossTrack'), findsOneWidget);
      await tester.tap(find.textContaining('CrossTrack'));
      await tester.pumpAndSettle();
      expect(find.text('Google Drive Sync (Recommended)'), findsOneWidget);
      expect(find.text('Start 24h guest session'), findsOneWidget);
      Navigator.of(tester.element(find.text('Start 24h guest session'))).pop();
      await tester.pumpAndSettle();

      // 2. Create a folder in file-manager My Songs view and drill into it.
      await tester.tap(find.text('New folder'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Campfire');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(find.text('Campfire'), findsOneWidget);
      await tester.tap(find.text('Campfire'));
      await tester.pumpAndSettle();
      expect(find.textContaining('This folder is empty'), findsOneWidget);

      // 3. Create a new song inside Campfire folder via Editor.
      await tester.tap(find.text('New song'));
      await tester.pumpAndSettle();
      expect(find.text('New Song'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, 'Title'),
        'My Ballad',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Artist'),
        'Me',
      );
      await tester.enterText(
        find.byWidgetPredicate(
          (w) =>
              w is TextField &&
              (w.decoration?.hintText?.contains("Oh can't you [C]see") ?? false),
        ),
        'G        Em\nEvery breath you take',
      );
      await tester.pumpAndSettle();

      // Run Detect & Inline quick tool!
      await tester.tap(find.text('Detect & Inline'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('[G]Every bre[Em]ath you take'),
        findsOneWidget,
      );

      // Open Tools sheet & verify all tools are accessible.
      await tester.ensureVisible(find.text('Tools'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tools'));
      await tester.pumpAndSettle();
      expect(find.text('Chord Editor Tools'), findsOneWidget);
      await tester.ensureVisible(find.text('Align misplaced mid-word chords'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Align misplaced mid-word chords'));
      await tester.pumpAndSettle();

      // Open AI Helper sheet and verify both modes exist.
      await tester.ensureVisible(find.text('AI Helper'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('AI Helper'));
      await tester.pumpAndSettle();
      expect(find.text('Smart Prompt (Free)'), findsOneWidget);
      expect(find.text('Gemini API (BYOK)'), findsOneWidget);
      Navigator.of(tester.element(find.text('AI Chord Helper'))).pop();
      await tester.pumpAndSettle();

      // Save the new song.
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      // Song is now listed inside Campfire folder!
      expect(find.text('My Ballad'), findsOneWidget);

      // 4. Edit song again to verify automatic rolling local version history.
      await tester.tap(find.byTooltip('Edit song'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byWidgetPredicate(
          (w) =>
              w is TextField &&
              (w.decoration?.hintText?.contains("Oh can't you [C]see") ?? false),
        ),
        '[G]Updated lyrics version two',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      final userStore = DriftUserDataStore(db);
      final savedSongs = await userStore.getCustomSongs();
      expect(savedSongs.length, 1);
      expect(savedSongs.single.folder, 'Campfire');
      expect(savedSongs.single.versionHistory.length, 1);
      expect(savedSongs.single.content, '[G]Updated lyrics version two');
    },
  );

  testWidgets('Editor Tutorial screen renders Every Breath You Take guide and live preview', (
    tester,
  ) async {
    await _pumpEditorApp(tester, initialLocation: AppRoutes.editorTutorial);

    expect(find.text('Chord Format Guide'), findsOneWidget);
    expect(find.textContaining('Every Breath You Take'), findsOneWidget);
    final inlineChip = find.widgetWithText(ChoiceChip, 'Inline');
    await tester.scrollUntilVisible(
      inlineChip,
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(inlineChip);
    await tester.pumpAndSettle();
    await tester.tap(inlineChip);
    await tester.pumpAndSettle();
  });
}
