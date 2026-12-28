import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:songbook/app/app.dart';
import 'package:songbook/app/router.dart';
import 'package:songbook/core/api/api_providers.dart';
import 'package:songbook/core/api/catalog_api_client.dart';
import 'package:songbook/core/api/catalog_seed_loader.dart';
import 'package:songbook/core/api/catalog_sync_service.dart';
import 'package:songbook/core/models/models.dart';
import 'package:songbook/core/storage/catalog_store.dart';
import 'package:songbook/core/storage/drift/drift_catalog_store.dart';
import 'package:songbook/core/storage/drift/drift_user_data_store.dart';
import 'package:songbook/core/storage/drift/songbook_database.dart';
import 'package:songbook/core/storage/storage_providers.dart';
import 'package:songbook/features/catalog/catalog_search_engine.dart';
import 'package:songbook/features/catalog/library_controller.dart';
import 'package:songbook/features/catalog/song_actions.dart';
import 'package:songbook/platform/secure_kv.dart';

class _NoopSeedLoader extends CatalogSeedLoader {
  _NoopSeedLoader(CatalogStore store) : super(catalogStore: store);

  @override
  Future<bool> seedIfEmpty() async => false;
}

class _UpToDateSyncService extends CatalogSyncService {
  _UpToDateSyncService(CatalogStore store)
    : super(api: CatalogApiClient(Dio()), catalogStore: store);

  @override
  Future<CatalogSyncResult> sync({bool forceFullSnapshot = false}) async {
    return CatalogSyncResult(
      mode: CatalogSyncMode.upToDate,
      syncState: await catalogStore.getSyncState(),
    );
  }
}

Future<(SongbookDatabase, GoRouter)> _pumpCatalogApp(
  WidgetTester tester, {
  String initialLocation = AppRoutes.top,
  Size size = const Size(420, 844),
  bool stubUpToDateSync = false,
  Future<void> Function(DriftUserDataStore userStore)? seedUserData,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final db = SongbookDatabase(NativeDatabase.memory());
  addTearDown(db.close);

  final catalogStore = DriftCatalogStore(db);
  final userStore = DriftUserDataStore(db);

  await catalogStore.replaceFullCatalog(
    songs: [
      Song(
        id: 'uuid-wish',
        legacyId: 42,
        title: 'Wish You Were Here',
        rank: 5.0,
        artists: const [Artist(id: 'art-pf', name: 'Pink Floyd')],
        defaultVersionId: 'ver-wish',
        updatedAt: DateTime.utc(2026, 11, 1),
        versions: [
          SongVersion(
            id: 'ver-wish',
            songId: 'uuid-wish',
            versionNumber: 1,
            isDefault: true,
            language: 'en',
            content: '[Em]So, so you think you can [G]tell',
            metadata: const {
              'chords_notation': 3,
              'tabs': 'e|--3--3--|',
              'tempo_bpm': 62,
            },
          ),
        ],
      ),
      Song(
        id: 'uuid-lodz',
        legacyId: 653,
        title: 'Żółta Łódź Podwodna',
        rank: 4.5,
        artists: const [
          Artist(id: 'art-beatles', name: 'The Beatles'),
          Artist(id: 'art-pl', name: 'Mój Zespół'),
        ],
        defaultVersionId: 'ver-lodz',
        updatedAt: DateTime.utc(2026, 10, 1),
        versions: [
          SongVersion(
            id: 'ver-lodz',
            songId: 'uuid-lodz',
            versionNumber: 1,
            isDefault: true,
            language: 'pl',
            content: '[C]W naszym mieście [G]żył marynarz',
            metadata: const {'chords_notation': 3},
          ),
        ],
      ),
      Song(
        id: 'uuid-other',
        legacyId: 77,
        title: 'Anonymous Folk',
        rank: 3.0,
        artists: const [],
        defaultVersionId: 'ver-other',
        updatedAt: DateTime.utc(2026, 1, 1),
        versions: [
          SongVersion(
            id: 'ver-other',
            songId: 'uuid-other',
            versionNumber: 1,
            isDefault: true,
            language: 'de',
            content: '[Am]Lied text',
            metadata: const {'chords_notation': 3},
          ),
        ],
      ),
    ],
    artists: const [
      Artist(id: 'art-pf', name: 'Pink Floyd'),
      Artist(id: 'art-beatles', name: 'The Beatles'),
      Artist(id: 'art-pl', name: 'Mój Zespół'),
    ],
    syncState: CatalogSyncState(
      catalogVersion: 92,
      lastRevision: 1144,
      updatedAt: DateTime.utc(2026, 12, 18, 12, 30),
    ),
  );

  // Add a playlist containing one live song and one unavailable deleted song.
  if (seedUserData != null) {
    await seedUserData(userStore);
  }
  await userStore.upsertPlaylist(
    Playlist(
      id: 'pl-1',
      name: 'Campfire Set',
      songs: const [
        SongRef(songId: 'uuid-wish', isCustom: false),
        SongRef(songId: 'deleted-song-id', isCustom: false),
      ],
    ),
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
        if (stubUpToDateSync)
          catalogSyncServiceProvider.overrideWithValue(
            _UpToDateSyncService(catalogStore),
          ),
        appRouterProvider.overrideWithValue(router),
      ],
      child: const SongbookApp(),
    ),
  );
  await tester.pumpAndSettle();
  return (db, router);
}

void main() {
  testWidgets(
    'Top tab displays ranked songs, metadata badges, and top-bar language filter sheet',
    (tester) async {
      await _pumpCatalogApp(tester);

      expect(find.text('Wish You Were Here'), findsOneWidget);
      expect(find.text('Żółta Łódź Podwodna'), findsOneWidget);
      // Inline metadata badges on song rows (no language, Key, or Capo badges).
      expect(find.text('Key G'), findsNothing);
      expect(find.text('Capo 2'), findsNothing);
      expect(find.textContaining('· EN'), findsNothing);
      expect(find.text('62 BPM'), findsOneWidget);
      expect(find.text('TAB'), findsOneWidget);
      // Songs list omits the per-row Favourite star button.
      expect(find.byTooltip('Add to favourites'), findsNothing);
      expect(find.byIcon(Icons.star_border), findsNothing);

      // Context menu offers "Manage playlists" (with pinned Favourites) instead of standalone Favourite.
      await tester.tap(find.byTooltip('Song options').first);
      await tester.pumpAndSettle();
      expect(find.text('Manage playlists'), findsOneWidget);
      expect(find.text('Add to favourites'), findsNothing);
      expect(find.text('Add to playlist'), findsNothing);
      Navigator.of(tester.element(find.text('Manage playlists'))).pop();
      await tester.pumpAndSettle();

      // Open language filter sheet from top-bar button.
      await tester.tap(find.byTooltip('Filter languages'));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(FilterChip, 'English (EN) · 1'), findsOneWidget);
      expect(find.widgetWithText(FilterChip, 'Polish (PL) · 1'), findsOneWidget);
      expect(find.widgetWithText(FilterChip, 'German (DE) · 1'), findsOneWidget);

      // Exclude EN language dynamically.
      await tester.tap(find.widgetWithText(FilterChip, 'English (EN) · 1'));
      await tester.pumpAndSettle();

      // Dismiss bottom sheet.
      Navigator.of(tester.element(find.text('Filter by language'))).pop();
      await tester.pumpAndSettle();

      expect(find.text('Wish You Were Here'), findsNothing);
      expect(find.text('Żółta Łódź Podwodna'), findsOneWidget);
    },
  );

  testWidgets('Search folds Polish diacritics and clears query', (
    tester,
  ) async {
    await _pumpCatalogApp(tester, initialLocation: AppRoutes.search);

    await tester.enterText(find.byType(TextField), 'zolta lodz');
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();

    expect(find.text('Żółta Łódź Podwodna'), findsOneWidget);
    expect(find.text('Wish You Were Here'), findsNothing);

    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();

    expect(find.text('Wish You Were Here'), findsOneWidget);
    expect(find.text('Żółta Łódź Podwodna'), findsOneWidget);
  });

  testWidgets(
    'Search tab auto-focuses search field on switch and lists matching Artists with drill-down',
    (tester) async {
      await _pumpCatalogApp(tester, initialLocation: AppRoutes.top);

      // Record raw TextInput channel messages on the very first switch to Search.
      tester.testTextInput.log.clear();

      // Switch to Search tab -> TextField automatically receives focus and opens TextInputConnection in valid order.
      await tester.tap(find.text('Search'));
      await tester.pumpAndSettle();

      final methods = tester.testTextInput.log.map((c) => c.method).toList();
      final setClientIdx = methods.indexOf('TextInput.setClient');
      final showIdx = methods.indexOf('TextInput.show');
      expect(setClientIdx, greaterThanOrEqualTo(0));
      expect(showIdx, greaterThan(setClientIdx));

      final searchField = tester.widget<TextField>(find.byType(TextField));
      expect(searchField.focusNode?.hasFocus, isTrue);

      // Typing immediately into the active TextInput connection (without tapping TextField) works on first open!
      tester.testTextInput.enterText('Pink');
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      expect(searchField.controller?.text, 'Pink');

      expect(find.text('1 artist · 1 song'), findsOneWidget);
      final searchList = find.byKey(const PageStorageKey<String>('tab_search_list'));
      final artistRow = find.descendant(
        of: searchList,
        matching: find.widgetWithIcon(ListTile, Icons.person_outline),
      );
      expect(artistRow, findsOneWidget);
      expect(
        find.descendant(of: artistRow, matching: find.text('Pink Floyd')),
        findsOneWidget,
      );

      // Tap matching Artist -> pushes ArtistsScreen showing that artist's songs, records History, and hides keyboard.
      await tester.tap(artistRow);
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Artists'),
        ),
        findsOneWidget,
      );
      expect(find.byTooltip('All artists'), findsOneWidget);
      expect(find.text('Wish You Were Here'), findsOneWidget);
      expect(searchField.focusNode?.hasFocus, isFalse);

      // Go back to all artists list via the All artists action.
      await tester.tap(find.byTooltip('All artists'));
      await tester.pumpAndSettle();
      expect(find.text('The Beatles'), findsOneWidget);

      // Pop back to Search tab -> re-focuses or remains on Search cleanly.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Search'),
        ),
        findsOneWidget,
      );

      // Switch to History tab -> Pink Floyd appears as an Artist history entry.
      await tester.tap(find.text('History'));
      await tester.pumpAndSettle();
      expect(find.text('Pink Floyd'), findsOneWidget);
      expect(find.text('Artist · 1 song'), findsOneWidget);

      // Tapping Pink Floyd in History re-opens Pink Floyd's songs directly.
      await tester.tap(find.text('Pink Floyd'));
      await tester.pumpAndSettle();
      expect(find.text('Wish You Were Here'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      // Switch back to Search tab -> re-focuses automatically.
      await tester.tap(find.text('Search'));
      await tester.pumpAndSettle();
      expect(searchField.focusNode?.hasFocus, isTrue);
    },
  );

  testWidgets('Artists tab groups multi-artist songs and Others and drills down', (
    tester,
  ) async {
    await _pumpCatalogApp(tester, initialLocation: AppRoutes.artists);

    expect(find.text('Pink Floyd'), findsOneWidget);
    expect(find.text('The Beatles'), findsOneWidget);
    expect(find.text('Mój Zespół'), findsOneWidget);
    expect(find.text('Others'), findsOneWidget);

    await tester.tap(find.text('Mój Zespół'));
    await tester.pumpAndSettle();
    expect(find.text('Żółta Łódź Podwodna'), findsOneWidget);

    await tester.tap(find.byTooltip('All artists'));
    await tester.pumpAndSettle();
    expect(find.text('Pink Floyd'), findsOneWidget);
  });

  testWidgets('opening song shows preview, transposes, manages playlists including Favourites, and records history', (
    tester,
  ) async {
    final (db, _) = await _pumpCatalogApp(tester);

    await tester.tap(find.text('Wish You Were Here'));
    await tester.pumpAndSettle();

    // Open docked Transpose panel and transpose +1
    await tester.tap(find.byTooltip('Transpose'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('+1'));
    await tester.pumpAndSettle();

    // Manage playlists is pinned directly on the default toolbar (no legacy Add to favourites / Add to playlist).
    await tester.tap(find.byTooltip('More options'));
    await tester.pumpAndSettle();
    expect(find.text('Add to favourites'), findsNothing);
    expect(find.text('Add to playlist'), findsNothing);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Manage playlists'), findsOneWidget);
    await tester.tap(find.byTooltip('Manage playlists'));
    await tester.pumpAndSettle();

    // Spotify-style sheet shows pinned Favourites + user playlists with checkboxes.
    final favCheckbox = find.byKey(
      const ValueKey<String>('manage-playlists-favourites'),
    );
    expect(favCheckbox, findsOneWidget);
    expect(find.text('Campfire Set'), findsOneWidget);
    await tester.tap(favCheckbox);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Done'));
    await tester.pumpAndSettle();

    // Save a personal copy -> SnackBar offers an Edit action that opens the editor directly.
    await tester.tap(find.byTooltip('More options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save a personal copy'));
    await tester.pumpAndSettle();
    expect(find.text('Saved "Wish You Were Here" to My Songs'), findsOneWidget);
    expect(find.widgetWithText(SnackBarAction, 'Edit'), findsOneWidget);

    await tester.tap(find.widgetWithText(SnackBarAction, 'Edit'));
    await tester.pumpAndSettle();
    expect(find.text('Song Editor'), findsOneWidget);
    expect(find.textContaining('Wish You Were Here'), findsOneWidget);

    final userStore = DriftUserDataStore(db);
    expect((await userStore.getFavourites()).single.songId, 'uuid-wish');
    expect((await userStore.getHistory()).single.songRef.songId, 'uuid-wish');
    expect(
      (await userStore.getTweak(
        const SongRef(songId: 'uuid-wish', isCustom: false),
      ))?.transposition,
      1,
    );
  });

  testWidgets('Playlists screen pins non-deletable Favourites at top, handles unavailable songs, and PlaylistFill toggles songs', (
    tester,
  ) async {
    await _pumpCatalogApp(tester, initialLocation: AppRoutes.playlists);

    // Automatic Favourites playlist is pinned above user playlists with no menu or drag handle.
    final pinnedFav = find.byKey(
      const ValueKey<String>('pinned-favourites-playlist'),
    );
    expect(pinnedFav, findsOneWidget);
    expect(
      find.descendant(of: pinnedFav, matching: find.text('Favorites')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: pinnedFav,
        matching: find.textContaining('Automatic playlist'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: pinnedFav, matching: find.byType(PopupMenuButton<String>)),
      findsNothing,
    );
    expect(
      find.descendant(of: pinnedFav, matching: find.byIcon(Icons.share_outlined)),
      findsNothing,
    );
    expect(
      find.descendant(of: pinnedFav, matching: find.byIcon(Icons.drag_handle)),
      findsNothing,
    );
    expect(
      tester.getTopLeft(pinnedFav).dy,
      lessThan(tester.getTopLeft(find.text('Campfire Set')).dy),
    );

    // Tapping pinned Favorites opens FavouritesScreen (non-shareable).
    await tester.tap(pinnedFav);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.text('Favorites'),
      ),
      findsOneWidget,
    );
    expect(find.byTooltip('Share playlist'), findsNothing);
    expect(find.byIcon(Icons.share_outlined), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.text('Campfire Set'), findsOneWidget);
    await tester.tap(find.text('Campfire Set'));
    await tester.pumpAndSettle();

    // Single unified AppBar with playlist name (no "Playlist: " prefix, no Rename/Share icons), song count, menu & back, and Playlists tab focused.
    expect(find.byType(AppBar), findsOneWidget);
    expect(find.text('Campfire Set'), findsOneWidget);
    expect(find.text('Playlist: Campfire Set'), findsNothing);
    expect(find.byTooltip('Rename playlist'), findsNothing);
    expect(find.byTooltip('Share playlist'), findsNothing);
    expect(find.byTooltip('Add songs'), findsOneWidget);
    expect(find.text('2 songs'), findsOneWidget);
    expect(find.byIcon(Icons.menu), findsOneWidget);
    expect(find.byIcon(Icons.arrow_back), findsOneWidget);
    final hasRail = find.byType(NavigationRail).evaluate().isNotEmpty;
    if (hasRail) {
      expect(
        tester.widget<NavigationRail>(find.byType(NavigationRail)).selectedIndex,
        3,
      );
    } else {
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        3,
      );
    }

    expect(find.text('Wish You Were Here'), findsOneWidget);
    expect(find.textContaining('Unavailable song'), findsOneWidget);

    // Add another song via PlaylistFillScreen.
    await tester.tap(find.byTooltip('Add songs'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Żółta Łódź Podwodna'));
    await tester.pumpAndSettle();

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.text('Żółta Łódź Podwodna'), findsOneWidget);
  });

  testWidgets(
    'Search tab has no filter chips and shares persisted top-right language filter with Top tab',
    (tester) async {
      final (db, router) = await _pumpCatalogApp(
        tester,
        initialLocation: AppRoutes.search,
      );
      final userStore = DriftUserDataStore(db);

      // No inline filter chips (Lyrics, Tabs, Strumming, Tag, or language ChoiceChips).
      expect(find.byType(FilterChip), findsNothing);
      expect(find.byType(ChoiceChip), findsNothing);
      expect(find.byType(InputChip), findsNothing);

      // Top-right language filter button is visible on Search tab.
      expect(find.byTooltip('Filter languages'), findsOneWidget);
      expect(find.text('Anonymous Folk'), findsOneWidget);

      // Exclude DE from the top-right language filter sheet on Search tab.
      await tester.tap(find.byTooltip('Filter languages'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('German (DE)'));
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.text('Filter by language'))).pop();
      await tester.pumpAndSettle();

      // Persisted in settings and immediately hides DE songs on Search tab.
      expect((await userStore.getSettings()).excludedLanguages, ['de']);
      expect(find.text('Anonymous Folk'), findsNothing);

      // Switching to Top tab remembers the exact same language filter.
      router.go(AppRoutes.top);
      await tester.pumpAndSettle();
      expect(find.text('Anonymous Folk'), findsNothing);
      expect(find.byTooltip('Filter languages'), findsOneWidget);
    },
  );

  testWidgets(
    'Artists wide layout uses 2-pane master-detail with filter, sort, and shuffle',
    (tester) async {
      await _pumpCatalogApp(
        tester,
        initialLocation: AppRoutes.artists,
        size: const Size(1100, 800),
      );

      expect(find.text('Select an artist'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Pink');
      await tester.pumpAndSettle();
      expect(find.text('Pink Floyd'), findsOneWidget);
      expect(find.text('The Beatles'), findsNothing);

      await tester.tap(find.text('Pink Floyd'));
      await tester.pumpAndSettle();
      expect(find.text('Wish You Were Here'), findsOneWidget);
      expect(find.text('1 song'), findsOneWidget);
      expect(find.byTooltip('Shuffle artist songs'), findsOneWidget);
      expect(find.text('A-Z'), findsNothing);
      expect(find.text('Popular'), findsNothing);
    },
  );

  testWidgets(
    'Playlists delete confirms, song removal offers Undo, and History confirms clear',
    (tester) async {
      final (db, _) = await _pumpCatalogApp(
        tester,
        initialLocation: AppRoutes.playlists,
      );
      final userStore = DriftUserDataStore(db);

      // Open playlist detail and verify song count + no Rename/Share icons in topbar + Undo on remove.
      await tester.tap(find.text('Campfire Set'));
      await tester.pumpAndSettle();
      expect(find.text('2 songs'), findsOneWidget);
      expect(find.byTooltip('Rename playlist'), findsNothing);
      expect(find.byTooltip('Share playlist'), findsNothing);

      // Playlist items use regular 3-dot Song options menu (no direct X delete button).
      expect(find.byIcon(Icons.close), findsNothing);
      await tester.tap(find.byTooltip('Song options').first);
      await tester.pumpAndSettle();
      expect(find.text('Remove from this playlist'), findsOneWidget);
      expect(find.text('Song info'), findsOneWidget);

      await tester.tap(find.text('Remove from this playlist'));
      await tester.pumpAndSettle();
      expect(find.text('Wish You Were Here'), findsNothing);
      expect(find.widgetWithText(SnackBarAction, 'Undo'), findsOneWidget);

      await tester.tap(find.widgetWithText(SnackBarAction, 'Undo'));
      await tester.pumpAndSettle();
      expect(find.text('Wish You Were Here'), findsOneWidget);

      // Back to Playlists list -> delete asks confirmation first.
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(find.text('Delete playlist?'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(await userStore.getPlaylists(), isEmpty);
    },
  );

  testWidgets(
    'History hides unavailable song entries without deleting them from storage',
    (tester) async {
      final (db, router) = await _pumpCatalogApp(
        tester,
        initialLocation: AppRoutes.top,
      );
      final userStore = DriftUserDataStore(db);
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      const missingRef = SongRef(songId: 'missing-uuid', isCustom: false);
      await userStore.recordSongOpen(missingRef, nowMs);

      final ctx = tester.element(find.byType(Scaffold).first);
      final container = ProviderScope.containerOf(ctx);
      await container
          .read(libraryControllerProvider.notifier)
          .recordSongOpen(missingRef);

      router.go(AppRoutes.history);
      await tester.pumpAndSettle();

      expect(find.textContaining('Unavailable song'), findsNothing);
      expect(find.text('No recent songs or artists'), findsOneWidget);
      expect(find.text('Today'), findsNothing);
      expect((await userStore.getHistory()).single.songRef, missingRef);

      await container
          .read(libraryControllerProvider.notifier)
          .recordSongOpen(const SongRef(songId: 'uuid-wish', isCustom: false));
      await tester.pumpAndSettle();

      expect(find.text('Wish You Were Here'), findsOneWidget);
      expect(find.textContaining('Unavailable song'), findsNothing);
      expect(await userStore.getHistory(), hasLength(2));
    },
  );

  testWidgets(
    'History shows Today header, confirms clear, and SongDetails displays custom metre/strumming/capo & activeVersion',
    (tester) async {
      final (db, router) = await _pumpCatalogApp(
        tester,
        initialLocation: AppRoutes.top,
      );
      // Open a song to record Today's history entry, then navigate to History.
      await tester.tap(find.text('Wish You Were Here'));
      await tester.pumpAndSettle();
      router.go(AppRoutes.history);
      await tester.pumpAndSettle();

      expect(find.text('Today'), findsOneWidget);
      expect(find.text('Wish You Were Here'), findsOneWidget);

      // Tapping Clear history shows confirmation dialog before clearing.
      await tester.tap(find.byTooltip('Clear history'));
      await tester.pumpAndSettle();
      expect(find.text('Clear open history?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Clear history'));
      await tester.pumpAndSettle();
      expect(await DriftUserDataStore(db).getHistory(), isEmpty);

      // Verify showSongDetailsDialog contract with detectedKey & userPreferences.
      final customSong = CustomSong(
        id: 'c-meta',
        title: 'Custom Acoustic',
        artist: 'Me',
        content: '[G]Hello',
        metadata: const {
          'metre': '4/4',
          'strumming_pattern': 'D DU UDU',
        },
      );
      final ctx = tester.element(find.byType(Scaffold).first);
      final detailsFuture = showSongDetailsDialog(
        ctx,
        SongListItem.fromCustom(customSong),
        detectedKey: 'G',
        userPreferences: const SongTweak(
          songRef: SongRef(songId: 'c-meta', isCustom: true),
          transposition: -2,
          capo: 3,
          autoscrollSpeed: 0.25,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('My Songs (Custom)'), findsOneWidget);
      expect(find.text('ID'), findsOneWidget);
      expect(find.text('c-meta'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('song_info_copy_title_btn')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('song_info_copy_artists_btn')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('song_info_copy_id_btn')),
        findsOneWidget,
      );
      expect(find.text('4/4'), findsOneWidget);
      expect(find.text('D DU UDU'), findsOneWidget);
      expect(find.text('Detected key'), findsOneWidget);
      expect(find.text('G'), findsOneWidget);
      expect(find.text('-2'), findsOneWidget);
      expect(find.text('Fret 3'), findsOneWidget);
      expect(find.text('0.25 /s'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      await detailsFuture;
    },
  );

  testWidgets(
    'Latest screen shows last update date instead of version, notifies up-to-date on refresh, and snackbar is horizontally swipe-dismissable',
    (tester) async {
      await _pumpCatalogApp(
        tester,
        initialLocation: AppRoutes.latest,
        stubUpToDateSync: true,
      );

      expect(find.text('Version 92'), findsNothing);
      expect(find.textContaining('Updated: 2026-12-18'), findsOneWidget);

      // Tap Refresh -> shows "Songs catalog is up-to-date" snackbar.
      await tester.tap(find.text('Refresh'));
      await tester.pumpAndSettle();
      expect(find.text('Songs catalog is up-to-date'), findsOneWidget);

      // Swipe snackbar horizontally to dismiss it.
      await tester.fling(
        find.text('Songs catalog is up-to-date'),
        const Offset(300, 0),
        1000,
      );
      await tester.pumpAndSettle();
      expect(find.text('Songs catalog is up-to-date'), findsNothing);
    },
  );

  testWidgets(
    'Song info dialog displays last update date and multiple clickable artist links that navigate to the tapped artist',
    (tester) async {
      await _pumpCatalogApp(tester, initialLocation: AppRoutes.top);

      // Open song info for the multi-artist song ("Żółta Łódź Podwodna" by The Beatles & Mój Zespół).
      final multiArtistSong = Song(
        id: 'uuid-multi',
        title: 'Multi Artist Song',
        artists: const [
          Artist(id: 'art-pf', name: 'Pink Floyd'),
          Artist(id: 'art-tb', name: 'The Beatles'),
        ],
        updatedAt: DateTime.utc(2026, 12, 18, 12, 30),
        defaultVersionId: 'ver-multi-1',
        versions: [
          SongVersion(
            id: 'ver-multi-1',
            songId: 'uuid-multi',
            versionNumber: 1,
            isDefault: true,
            language: 'en',
            content: '[C]Collab song',
            updatedAt: DateTime.utc(2026, 12, 18, 12, 30),
          ),
        ],
      );

      final ctx = tester.element(find.byType(Scaffold).first);
      final detailsFuture = showSongDetailsDialog(
        ctx,
        SongListItem.fromPublic(multiArtistSong),
      );
      await tester.pumpAndSettle();

      // Shows plural "Artists" label, ID + copy buttons, both distinct artist links, and "Last updated" date.
      expect(find.text('Artists'), findsOneWidget);
      expect(find.text('ID'), findsOneWidget);
      expect(find.text('uuid-multi'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('song_info_copy_title_btn')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('song_info_copy_artists_btn')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('song_info_copy_id_btn')),
        findsOneWidget,
      );
      expect(find.text('Hash'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('song_info_copy_hash_btn')),
        findsOneWidget,
      );
      expect(find.text('Last updated'), findsOneWidget);
      expect(find.textContaining('2026-12-18'), findsOneWidget);

      // Verify Title, Last updated, ID, and Hash are SelectableText and Artists are in a SelectionArea.
      expect(
        find.widgetWithText(SelectableText, 'Multi Artist Song'),
        findsOneWidget,
      );
      expect(find.widgetWithText(SelectableText, 'uuid-multi'), findsOneWidget);
      expect(find.byType(SelectableText), findsNWidgets(4));
      expect(find.byType(SelectionArea), findsOneWidget);

      // Verify ID and Hash are positioned after Last updated (at the end of the dialog).
      final lastUpdatedY = tester.getTopLeft(find.text('Last updated')).dy;
      final idY = tester.getTopLeft(find.text('ID')).dy;
      final hashY = tester.getTopLeft(find.text('Hash')).dy;
      expect(idY, greaterThan(lastUpdatedY));
      expect(hashY, greaterThan(idY));

      final dialog = find.byType(AlertDialog);
      final pinkFloydLink = find.descendant(
        of: dialog,
        matching: find.text('Pink Floyd'),
      );
      final beatlesLink = find.descendant(
        of: dialog,
        matching: find.text('The Beatles'),
      );
      expect(pinkFloydLink, findsOneWidget);
      expect(beatlesLink, findsOneWidget);

      // Tap "The Beatles" link -> closes dialog and opens Artists screen filtered to The Beatles.
      await tester.tap(beatlesLink);
      await tester.pumpAndSettle();
      await detailsFuture;

      expect(find.byType(AlertDialog), findsNothing);
      expect(find.widgetWithText(AppBar, 'Artists'), findsOneWidget);
      expect(find.text('The Beatles'), findsOneWidget);
      expect(find.text('Żółta Łódź Podwodna'), findsOneWidget);
      expect(find.text('Wish You Were Here'), findsNothing);
    },
  );

  testWidgets(
    'Custom song context menu on Playlists and Favorites shares core My Songs actions, omits extras and trailing edit icon, and deletes cleanly',
    (tester) async {
      final (_, router) = await _pumpCatalogApp(
        tester,
        initialLocation: AppRoutes.favourites,
        seedUserData: (userStore) async {
          final customSong = CustomSong(
            id: 'custom-campfire',
            title: 'Campfire Jam',
            artist: 'Me',
            content: '[G]Sing along [C]tonight',
          );
          await userStore.upsertCustomSong(customSong);
          await userStore.setFavourite(
            const SongRef(songId: 'custom-campfire', isCustom: true),
            isFavourite: true,
          );
          await userStore.upsertPlaylist(
            Playlist(
              id: 'pl-jam',
              name: 'Jam Night',
              songs: const [SongRef(songId: 'custom-campfire', isCustom: true)],
            ),
          );
        },
      );

      // Favorites: custom song has core menu, no Remove/Move/Export/Copy, no trailing Edit icon.
      expect(find.text('Campfire Jam'), findsOneWidget);
      expect(find.byTooltip('Edit song'), findsNothing);

      await tester.tap(find.byTooltip('Song options'));
      await tester.pumpAndSettle();
      expect(find.text('Remove from this playlist'), findsNothing);
      expect(find.text('Manage playlists'), findsOneWidget);
      expect(find.text('Edit song'), findsOneWidget);
      expect(find.text('Share link'), findsOneWidget);
      expect(find.text('Song info'), findsOneWidget);
      expect(find.text('Version history (0)'), findsOneWidget);
      expect(find.text('Propose to catalog'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);
      expect(find.text('Move to folder'), findsNothing);
      expect(find.text('Export as .txt file'), findsNothing);
      expect(find.text('Copy as .txt (with metadata)'), findsNothing);
      expect(find.text('Open'), findsNothing);

      Navigator.of(tester.element(find.text('Manage playlists'))).pop();
      await tester.pumpAndSettle();

      // Playlists: custom song also has Remove from this playlist first, exact ordering, and Delete refreshes list.
      router.go(AppRoutes.playlists);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Jam Night'));
      await tester.pumpAndSettle();
      expect(find.text('Campfire Jam'), findsOneWidget);
      expect(find.byTooltip('Edit song'), findsNothing);

      await tester.tap(find.byTooltip('Song options'));
      await tester.pumpAndSettle();
      final ys = [
        tester.getTopLeft(find.text('Remove from this playlist')).dy,
        tester.getTopLeft(find.text('Manage playlists')).dy,
        tester.getTopLeft(find.text('Edit song')).dy,
        tester.getTopLeft(find.text('Share link')).dy,
        tester.getTopLeft(find.text('Song info')).dy,
        tester.getTopLeft(find.text('Version history (0)')).dy,
        tester.getTopLeft(find.text('Propose to catalog')).dy,
        tester.getTopLeft(find.text('Delete')).dy,
      ];
      for (var i = 1; i < ys.length; i++) {
        expect(ys[i], greaterThan(ys[i - 1]));
      }
      expect(find.text('Move to folder'), findsNothing);
      expect(find.text('Export as .txt file'), findsNothing);
      expect(find.text('Copy as .txt (with metadata)'), findsNothing);

      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(find.text('Delete "Campfire Jam"?'), findsOneWidget);
      expect(
        find.text('"Campfire Jam" will be permanently removed from My Songs.'),
        findsOneWidget,
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(find.text('Campfire Jam'), findsNothing);
    },
  );

  testWidgets(
    'Bottom navigation tabs are visible on Artists, Latest, and Favorites screens',
    (tester) async {
      final (_, router) = await _pumpCatalogApp(
        tester,
        initialLocation: AppRoutes.artists,
      );
      expect(find.byType(NavigationBar), findsOneWidget);

      router.go(AppRoutes.latest);
      await tester.pumpAndSettle();
      expect(find.byType(NavigationBar), findsOneWidget);

      router.go(AppRoutes.favourites);
      await tester.pumpAndSettle();
      expect(find.byType(NavigationBar), findsOneWidget);

      // Tapping Search bottom tab from Favorites switches cleanly to Search.
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Search'),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        router.routerDelegate.currentConfiguration.last.matchedLocation,
        AppRoutes.search,
      );
    },
  );
}
