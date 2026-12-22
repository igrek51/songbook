import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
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
import 'package:songbook/core/storage/drift/drift_user_data_store.dart';
import 'package:songbook/core/storage/drift/songbook_database.dart';
import 'package:songbook/core/storage/storage_providers.dart';
import 'package:songbook/features/catalog/song_actions.dart';
import 'package:songbook/platform/platform_bridge.dart';
import 'package:songbook/platform/secure_kv.dart';

class _NoopSeedLoader extends CatalogSeedLoader {
  _NoopSeedLoader(CatalogStore store) : super(catalogStore: store);

  @override
  Future<bool> seedIfEmpty() async => false;
}

void main() {
  testWidgets('Top continue bar, ? shortcuts dialog, and playlist Prev/Next with HUD pill', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final db = SongbookDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final catalogStore = DriftCatalogStore(db);
    final userStore = DriftUserDataStore(db);

    await catalogStore.upsertSongs([
      Song(
        id: 'song-a',
        title: 'Wish You Were Here',
        artists: const [Artist(id: 'pf', name: 'Pink Floyd')],
        rank: 100,
        versions: [
          SongVersion(
            id: 'va',
            songId: 'song-a',
            versionNumber: 1,
            isDefault: true,
            content: '[Em7]So, so you think you can tell',
          ),
        ],
      ),
      Song(
        id: 'song-b',
        title: 'Hotel California',
        artists: const [Artist(id: 'eg', name: 'Eagles')],
        rank: 90,
        versions: [
          SongVersion(
            id: 'vb',
            songId: 'song-b',
            versionNumber: 1,
            isDefault: true,
            content: '[Bm]On a dark desert highway',
          ),
        ],
      ),
    ]);

    await userStore.recordSongOpen(
      const SongRef(songId: 'song-a', isCustom: false),
      DateTime.now().millisecondsSinceEpoch,
    );
    await userStore.upsertPlaylist(
      Playlist(
        id: 'pl-1',
        name: 'Campfire Set',
        songs: const [
          SongRef(songId: 'song-a', isCustom: false),
          SongRef(songId: 'song-b', isCustom: false),
        ],
      ),
    );

    final router = createAppRouter(initialLocation: AppRoutes.top);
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
          platformBridgeProvider.overrideWithValue(NoopPlatformBridge()),
          appRouterProvider.overrideWithValue(router),
        ],
        child: const SongbookApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Continue bar appears on Top tab.
    expect(find.textContaining('Continue · Wish You Were Here'), findsOneWidget);

    // `?` (Shift + `/`) opens the Keyboard Shortcuts cheatsheet dialog.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.slash);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expect(find.text('Keyboard Shortcuts'), findsOneWidget);
    await tester.tap(find.text('Got it'));
    await tester.pumpAndSettle();

    // Open song-a inside playlist context -> shows Playlist nav bar & advances to song-b.
    unawaited(
      router.push(
        songPreviewPath(
          const SongRef(songId: 'song-a', isCustom: false),
          playlistId: 'pl-1',
          playlistIndex: 0,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Campfire Set · 1 / 2'), findsOneWidget);

    // Transpose via '+' shows brief HUD pill.
    await tester.sendKeyEvent(LogicalKeyboardKey.equal);
    await tester.pump();
    expect(find.text('Transpose: +1'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Transpose: +1'), findsNothing);

    // Tap Next song in playlist -> loads Hotel California (2 / 2).
    await tester.tap(find.byTooltip('Next song in playlist'));
    await tester.pumpAndSettle();
    expect(find.text('Hotel California'), findsOneWidget);
    expect(find.text('Campfire Set · 2 / 2'), findsOneWidget);
  });

  testWidgets('Song Editor prompts before discarding unsaved edits', (
    tester,
  ) async {
    final db = SongbookDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final catalogStore = DriftCatalogStore(db);
    final userStore = DriftUserDataStore(db);

    final router = createAppRouter(initialLocation: AppRoutes.customSongs);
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
          platformBridgeProvider.overrideWithValue(NoopPlatformBridge()),
          appRouterProvider.overrideWithValue(router),
        ],
        child: const SongbookApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('New song'));
    await tester.pumpAndSettle();
    expect(find.text('New Song'), findsOneWidget);

    // Edit title inside metadata sheet -> marks editor dirty.
    await tester.tap(find.text('Edit metadata'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Title'), 'Draft Song');
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('New Song *'), findsOneWidget);

    // Press AppBar back button -> triggers Unsaved changes dialog.
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Unsaved changes'), findsOneWidget);

    // Tap Discard -> returns to My Songs without saving.
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'My Songs'), findsOneWidget);
    expect(await userStore.getCustomSongs(), isEmpty);
  });
}
