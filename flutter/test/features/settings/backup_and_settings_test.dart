import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:songbook/app/app.dart';
import 'package:songbook/app/router.dart';
import 'package:songbook/core/api/api_client.dart';
import 'package:songbook/core/api/api_providers.dart';
import 'package:songbook/core/api/catalog_seed_loader.dart';
import 'package:songbook/core/config/app_build_config.dart';
import 'package:songbook/core/models/models.dart';
import 'package:songbook/core/storage/catalog_store.dart';
import 'package:songbook/core/storage/device_identity_service.dart';
import 'package:songbook/core/storage/drift/drift_catalog_store.dart';
import 'package:songbook/core/storage/drift/drift_user_data_store.dart';
import 'package:songbook/core/storage/drift/songbook_database.dart';
import 'package:songbook/core/storage/migration/legacy_backup_codec.dart';
import 'package:songbook/core/storage/storage_providers.dart';
import 'package:songbook/core/storage/user_data_store.dart';
import 'package:songbook/features/catalog/library_controller.dart';
import 'package:songbook/features/preview/preview_panels.dart';
import 'package:songbook/features/settings/app_rating_sheet.dart';
import 'package:songbook/features/settings/backup_service.dart';
import 'package:songbook/features/settings/settings_screen.dart';
import 'package:songbook/platform/platform_bridge.dart';
import 'package:songbook/platform/secure_kv.dart';

class _NoopSeedLoader extends CatalogSeedLoader {
  _NoopSeedLoader(CatalogStore store) : super(catalogStore: store);

  @override
  Future<bool> seedIfEmpty() async => false;
}

class _MockDriveAdapter implements HttpClientAdapter {
  _MockDriveAdapter(this.handler);

  final Future<(int, Object?, String)> Function(RequestOptions opts) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final (status, body, contentType) = await handler(options);
    final str = body is String ? body : jsonEncode(body);
    return ResponseBody.fromString(
      str,
      status,
      headers: {
        Headers.contentTypeHeader: [contentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  group('PortableBackupService', () {
    test('exports portable JSON, merges LWW custom songs, and migrates v1 .bak', () async {
      final db = SongbookDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final catalogStore = DriftCatalogStore(db);
      final userStore = DriftUserDataStore(db);
      final identity = DeviceIdentityService(InMemorySecureKvStore());

      await catalogStore.upsertSongs([
        Song(
          id: 'uuid-catalog-42',
          legacyId: 42,
          title: 'Wish You Were Here',
          artists: const [Artist(id: 'pf', name: 'Pink Floyd')],
          versions: [
            SongVersion(
              id: 'v42',
              songId: 'uuid-catalog-42',
              versionNumber: 1,
              isDefault: true,
              content: '[Em7]So, so you think you can tell',
            ),
          ],
        ),
      ]);

      await userStore.upsertCustomSong(
        CustomSong(
          id: 'local-1',
          title: 'Local Draft',
          content: '[C]Old lyrics',
          updateTimeMs: 1000,
        ),
      );

      final service = PortableBackupService(
        userDataStore: userStore,
        catalogStore: catalogStore,
        identityService: identity,
      );

      final exported = await service.exportPortableBackupJson();
      expect(exported, contains('Local Draft'));

      // Incoming backup updates local-1 with newer timestamp and adds local-2.
      final incomingSnapshot = UserDataSnapshot(
        customSongs: [
          CustomSong(
            id: 'local-1',
            title: 'Local Draft Updated',
            content: '[C]New lyrics',
            updateTimeMs: 2000,
          ),
          CustomSong(
            id: 'local-2',
            title: 'Campfire Song',
            content: '[G]Fire',
            updateTimeMs: 1500,
          ),
        ],
        favourites: const [SongRef(songId: 'uuid-catalog-42', isCustom: false)],
      );
      final mergeReport = await service.importPortableBackupJson(
        jsonEncode(incomingSnapshot.toJson()),
        merge: true,
      );
      expect(mergeReport.customSongsCount, 2);
      final songsAfterMerge = await userStore.getCustomSongs();
      expect(songsAfterMerge.length, 2);
      expect(
        songsAfterMerge.firstWhere((s) => s.id == 'local-1').title,
        'Local Draft Updated',
      );

      // Now import a synthetic Android v1 composite .bak referencing legacy song ID 42.
      final codec = LegacyBackupCodec();
      final bakJson = codec.encodeCompositeBackup({
        'favourites.1.json': jsonEncode({
          'favourites': [
            {'songId': 42, 'custom': false},
          ],
        }),
        'playlist.1.json': jsonEncode({
          'playlists': [
            {
              'id': 1,
              'name': 'V1 Classics',
              'songs': [
                {'songId': 42, 'custom': false},
              ],
            },
          ],
        }),
      });

      final v1Report = await service.importLegacyV1Backup(bakJson, merge: true);
      expect(v1Report.playlistsCount, 1);
      expect(v1Report.remappedLegacyCount, greaterThanOrEqualTo(1));

      final playlists = await userStore.getPlaylists();
      final v1Pl = playlists.firstWhere((p) => p.name == 'V1 Classics');
      expect(v1Pl.songs.single.songId, 'uuid-catalog-42');
    });
  });

  group('DriveBackupClient (pure OAuth2 PKCE + Drive v3)', () {
    test('generates PKCE pair, builds drive.file auth URI, and handles upload/live edit', () async {
      final kv = InMemorySecureKvStore();
      String? savedContent;
      String? readmeUploadBody;
      var folderCreated = false;

      final dio = Dio();
      dio.httpClientAdapter = _MockDriveAdapter((opts) async {
        if (opts.path.endsWith('/drive/v3/files') && opts.method == 'GET') {
          final q = (opts.queryParameters['q'] ?? '').toString();
          if (q.contains("mimeType = 'application/vnd.google-apps.folder'")) {
            return (
              200,
              {
                'files': folderCreated
                    ? [
                        {'id': 'folder-1', 'name': 'Songbook'},
                      ]
                    : <Object?>[],
              },
              'application/json',
            );
          }
          if (q.contains(kDriveBackupFilename) ||
              q.contains(kDriveRoleUnifiedBackup)) {
            return (200, {'files': <Object?>[]}, 'application/json');
          }
          return (
            200,
            {
              'files': [
                {
                  'id': 'song-file-1',
                  'name': 'campfire.txt',
                  'mimeType': 'text/plain',
                },
              ],
            },
            'application/json',
          );
        }
        if (opts.path.contains('/upload/drive/v3/files') &&
            opts.method == 'POST') {
          final body = opts.data?.toString() ?? '';
          if (body.contains(kDriveRoleReadme)) {
            readmeUploadBody = body;
            return (
              200,
              {'id': 'readme-file-1', 'name': kDriveReadmeFilename},
              'application/json',
            );
          }
          return (200, {'id': 'backup-file-1'}, 'application/json');
        }
        if (opts.path.endsWith('/drive/v3/files') && opts.method == 'POST') {
          folderCreated = true;
          return (200, {'id': 'folder-1'}, 'application/json');
        }
        if (opts.path.endsWith('/drive/v3/files/song-file-1') &&
            opts.method == 'GET') {
          return (200, '[G]Hello Drive', 'text/plain');
        }
        if (opts.path.endsWith('/upload/drive/v3/files/song-file-1') &&
            opts.method == 'PATCH') {
          savedContent = opts.data?.toString();
          return (200, {'id': 'song-file-1'}, 'application/json');
        }
        throw StateError('Unexpected Drive call ${opts.method} ${opts.path}');
      });

      final unconfigured = DriveBackupClient(kv: kv, dio: dio, clientId: '');
      expect(unconfigured.isConfigured, isFalse);

      final client = DriveBackupClient(
        kv: kv,
        dio: dio,
        clientId: 'test-client-id.apps.googleusercontent.com',
      );
      expect(client.isConfigured, isTrue);

      final pkce = DriveBackupClient.generatePkcePair();
      expect(pkce.codeVerifier.length, greaterThanOrEqualTo(40));
      expect(pkce.codeChallenge, isNot(contains('=')));

      final authUri = client.buildAuthorizationUri(
        redirectUri: 'https://songbook.igrek.dev/app/',
        codeChallenge: pkce.codeChallenge,
      );
      expect(authUri.queryParameters['scope'], kGoogleDriveScope);
      expect(authUri.queryParameters['code_challenge_method'], 'S256');

      await client.storeAccessTokenDirectly(accessToken: 'fake-access-token');
      expect(await client.isSignedIn(), isTrue);

      final uploadedId = await client.uploadBackupJson('{"schema_version":2}');
      expect(uploadedId, 'backup-file-1');
      expect(folderCreated, isTrue);
      expect(readmeUploadBody, isNotNull);
      expect(readmeUploadBody, contains('"name":"README.txt"'));
      expect(readmeUploadBody, contains('"parents":["folder-1"]'));
      expect(readmeUploadBody, contains('"songbook_role":"folder_readme"'));
      expect(readmeUploadBody, contains('drive.file'));
      expect(readmeUploadBody, contains('move this folder'));
      expect(readmeUploadBody, contains('Deleting it is safe'));

      final driveSongs = await client.listDriveSongs();
      expect(driveSongs.single.name, 'campfire.txt');
      expect(await client.readDriveFile('song-file-1'), '[G]Hello Drive');

      await client.saveDriveFileInPlace('song-file-1', '[G]Edited in place');
      expect(savedContent, '[G]Edited in place');
    });
  });

  group('Hierarchical Settings UI', () {
    testWidgets('shows 6 categories, filters by search, and hides Drive when unconfigured', (
      tester,
    ) async {
      final db = SongbookDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final catalogStore = DriftCatalogStore(db);
      final userStore = DriftUserDataStore(db);

      final router = createAppRouter(initialLocation: AppRoutes.settings);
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
            appRouterProvider.overrideWithValue(router),
          ],
          child: const SongbookApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Display'), findsOneWidget);
      expect(find.text('Chords'), findsOneWidget);
      expect(find.text('Controls'), findsOneWidget);
      expect(find.text('Catalog'), findsOneWidget);
      expect(find.text('Sync & Data'), findsOneWidget);
      expect(find.text('About'), findsOneWidget);

      // Search for AMOLED filters to Pure black entry
      await tester.enterText(find.byType(TextField), 'amoled');
      await tester.pumpAndSettle();
      expect(find.text('Pure black (AMOLED)'), findsOneWidget);

      // Clear search and drill into Sync & Data
      await tester.tap(find.byTooltip('Clear search'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sync & Data'));
      await tester.pumpAndSettle();

      expect(find.text('Export portable backup (JSON)'), findsOneWidget);
      expect(find.text('Import legacy Android v1 backup (.bak)'), findsOneWidget);
      final autosaveSwitch = find.byKey(
        const ValueKey<String>('editor_autosave_drafts_switch'),
      );
      await tester.scrollUntilVisible(
        autosaveSwitch,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(autosaveSwitch, findsOneWidget);
      expect(tester.widget<SwitchListTile>(autosaveSwitch).value, isFalse);
      await tester.tap(autosaveSwitch);
      await tester.pumpAndSettle();
      expect((await userStore.getSettings()).editorAutosaveDrafts, isTrue);
      expect(AppSettings().editorAutosaveDrafts, isFalse);
      await tester.scrollUntilVisible(
        find.text('Export portable backup (JSON)'),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      // Redundant Cross-Device Editing / CrossTrack Sync loop is removed from Settings.
      expect(find.text('Cross-Device Editing'), findsNothing);
      expect(find.text('CrossTrack Sync'), findsNothing);
      // Unconfigured build omits Google Drive section cleanly.
      expect(find.text('Sign in with Google'), findsNothing);

      // Go back and drill into Display to verify live chords style preview.
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Display'));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byType(ChordsDisplayStylePreview),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.byType(ChordsDisplayStylePreview), findsOneWidget);
      final stylePreview = tester.widget<ChordsDisplayStylePreview>(
        find.byType(ChordsDisplayStylePreview),
      );
      expect(stylePreview.rawContent, kExampleSongSnippet);
      expect(stylePreview.fontSize, AppSettings().fontSize);

      // Verify legacy random_favourite_songs_only JSON maps into randomPlaylistSongs.
      expect(
        AppSettings.fromJson(const {'random_favourite_songs_only': true})
            .randomPlaylistSongs,
        isTrue,
      );

      // Go back and drill into Catalog to verify startup catalog refresh & merged random song toggles.
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Catalog'));
      await tester.pumpAndSettle();

      final startupRefreshFinder = find.byKey(
        const ValueKey<String>('settings_refresh_catalog_startup_switch'),
      );
      expect(startupRefreshFinder, findsOneWidget);
      expect(
        tester.widget<SwitchListTile>(startupRefreshFinder).value,
        equals(kDefaultRefreshCatalogOnStartup),
      );
      await tester.tap(startupRefreshFinder);
      await tester.pumpAndSettle();
      expect(
        (await userStore.getSettings()).refreshCatalogOnStartup,
        equals(!kDefaultRefreshCatalogOnStartup),
      );
      expect(
        AppSettings.fromJson(const {'refresh_catalog_on_startup': false})
            .refreshCatalogOnStartup,
        isFalse,
      );
      expect(
        AppSettings().refreshCatalogOnStartup,
        equals(kDefaultRefreshCatalogOnStartup),
      );

      await tester.scrollUntilVisible(
        find.byKey(
          const ValueKey<String>('settings_random_from_opened_playlist_switch'),
        ),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      final randomOpenedPlFinder = find.byKey(
        const ValueKey<String>('settings_random_from_opened_playlist_switch'),
      );
      expect(randomOpenedPlFinder, findsOneWidget);
      expect(
        tester.widget<SwitchListTile>(randomOpenedPlFinder).value,
        isTrue,
      );
      await tester.tap(randomOpenedPlFinder);
      await tester.pumpAndSettle();
      expect((await userStore.getSettings()).randomFromOpenedPlaylist, isFalse);
      expect(AppSettings().randomFromOpenedPlaylist, isTrue);

      await tester.scrollUntilVisible(
        find.text('Pick from your playlists and favorites only'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Pick from your playlists and favorites only'),
        findsOneWidget,
      );
      expect(find.text('Pick from favourites only'), findsNothing);
      expect(find.text('Pick from playlists only'), findsNothing);

      // Verify chord notation ordering (English first) and Option 1 labels.
      expect(ChordsNotation.values, const [
        ChordsNotation.english,
        ChordsNotation.german,
        ChordsNotation.germanIs,
        ChordsNotation.dutch,
        ChordsNotation.solfege,
        ChordsNotation.japanese,
      ]);
      expect(
        ChordsNotation.values.map((n) => chordsNotationLabel(n)).toList(),
        const [
          'English (B, F#)',
          'German (H, F#)',
          'German (H, Fis)',
          'Dutch (B, Fis)',
          'Solfege (Do-Re)',
          'Japanese',
        ],
      );
    });

    testWidgets(
      'wide viewport renders 2-pane Settings with indexed search and modal radio pickers',
      (tester) async {
        tester.view.physicalSize = const Size(1100, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final db = SongbookDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final catalogStore = DriftCatalogStore(db);
        final userStore = DriftUserDataStore(db);

        final router = createAppRouter(initialLocation: AppRoutes.settings);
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
              appRouterProvider.overrideWithValue(router),
            ],
            child: const SongbookApp(),
          ),
        );
        await tester.pumpAndSettle();

        // Both master list and active Display body are visible simultaneously.
        expect(find.text('Chords'), findsOneWidget);
        expect(find.text('Appearance'), findsOneWidget);

        // Search newly indexed setting ("restore transposition") and jump to Chords.
        await tester.enterText(find.byType(TextField), 'transposition');
        await tester.pumpAndSettle();
        expect(find.text('Restore transposition per song'), findsOneWidget);

        await tester.tap(find.text('Restore transposition per song'));
        await tester.pumpAndSettle();

        // Right pane switches to Chords & Instruments with modal radio picker.
        expect(find.text('Chord diagram orientation'), findsOneWidget);
        await tester.tap(find.text('Chord notation'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('German (H, F#)'));
        await tester.pumpAndSettle();
        expect(find.text('German (H, F#)'), findsOneWidget);
      },
    );

    test('formatSafFolderUri formats Android content:// tree URIs cleanly', () {
      expect(
        formatSafFolderUri(
          'content://com.android.externalstorage.documents/tree/primary%3ADocuments%2FSongbook',
        ),
        'Documents/Songbook',
      );
      expect(
        formatSafFolderUri('/home/user/Songbook'),
        '/home/user/Songbook',
      );
    });

    testWidgets(
      'Settings Sync Device Account generates default Adjective Animal nickname and supports regenerating inline and in dialog',
      (tester) async {
        tester.view.physicalSize = const Size(1100, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final db = SongbookDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final catalogStore = DriftCatalogStore(db);
        final userStore = DriftUserDataStore(db);
        final kv = InMemorySecureKvStore();
        final router = createAppRouter(initialLocation: AppRoutes.settings);
        addTearDown(router.dispose);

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
              appRouterProvider.overrideWithValue(router),
            ],
            child: const SongbookApp(),
          ),
        );
        await tester.pumpAndSettle();

        // Open Sync & Data category -> Device Account -> Display nickname.
        await tester.tap(find.text('Sync & Data'));
        await tester.pumpAndSettle();

        final nickFinder = find.byKey(
          const ValueKey<String>('settings_nickname_value'),
        );
        expect(nickFinder, findsOneWidget);
        expect(find.text('Not set (anonymous)'), findsNothing);

        final initialNick = tester.widget<Text>(nickFinder).data!.trim();
        expect(initialNick, isNotEmpty);
        expect(initialNick, isNot('...'));
        expect(initialNick.split(' '), hasLength(2));

        // Tap inline regenerate button -> generates a new distinct Adjective Animal name.
        await tester.tap(
          find.byKey(const ValueKey<String>('settings_regenerate_nickname_btn')),
        );
        await tester.pumpAndSettle();
        final afterInlineReset = tester.widget<Text>(nickFinder).data!.trim();
        expect(afterInlineReset.split(' '), hasLength(2));
        expect(afterInlineReset, isNot(equals(initialNick)));

        // Tap Display nickname row -> edit dialog also has regenerate button.
        await tester.tap(find.text('Display nickname'));
        await tester.pumpAndSettle();
        final dialogResetBtn = find.byKey(
          const ValueKey<String>('dialog_regenerate_name_btn'),
        );
        expect(dialogResetBtn, findsOneWidget);
        await tester.tap(dialogResetBtn);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();

        final afterDialogReset = tester.widget<Text>(nickFinder).data!.trim();
        expect(afterDialogReset.split(' '), hasLength(2));
        expect(afterDialogReset, isNot(equals(afterInlineReset)));
      },
    );

    testWidgets(
      'Android Google Drive OAuth deep link completes sign-in automatically and updates Sync settings without paste dialog',
      (tester) async {
        tester.view.physicalSize = const Size(1100, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final db = SongbookDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final catalogStore = DriftCatalogStore(db);
        final userStore = DriftUserDataStore(db);
        final kv = InMemorySecureKvStore();
        final eventStream = StreamController<PlatformEvent>.broadcast();
        addTearDown(eventStream.close);

        final mockDio = Dio();
        mockDio.httpClientAdapter = _MockDriveAdapter((opts) async {
          if (opts.path.contains('oauth2.googleapis.com/token') ||
              opts.path.contains('/drive/oauth/exchange')) {
            return (
              200,
              {
                'access_token': 'auto-access-tok',
                'refresh_token': 'auto-refresh-tok',
                'expires_in': 3600,
              },
              'application/json',
            );
          }
          if (opts.path.contains('/drive/v3/files')) {
            final q = opts.queryParameters['q']?.toString() ?? '';
            if (q.contains('vnd.google-apps.folder')) {
              return (
                200,
                {
                  'files': <Object?>[
                    {'id': 'songbook-folder-42', 'name': 'Songbook'},
                  ],
                },
                'application/json',
              );
            }
            return (200, {'files': <Object?>[]}, 'application/json');
          }
          return (404, {'error': 'not found'}, 'application/json');
        });
        final driveClient = DriveBackupClient(
          kv: kv,
          dio: mockDio,
          clientId: 'test-client-id.apps.googleusercontent.com',
        );
        addTearDown(driveClient.dispose);

        final fakeBridge = _FakeDriveDeepLinkBridge(eventStream.stream);
        final router = createAppRouter(initialLocation: AppRoutes.settings);
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              songbookDatabaseProvider.overrideWithValue(db),
              catalogStoreProvider.overrideWithValue(catalogStore),
              userDataStoreProvider.overrideWithValue(userStore),
              secureKvStoreProvider.overrideWithValue(kv),
              driveBackupClientProvider.overrideWithValue(driveClient),
              platformBridgeProvider.overrideWithValue(fakeBridge),
              catalogSeedLoaderProvider.overrideWithValue(
                _NoopSeedLoader(catalogStore),
              ),
              appRouterProvider.overrideWithValue(router),
            ],
            child: const SongbookApp(),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Sync & Data'));
        await tester.pumpAndSettle();

        expect(find.text('Cloud Sync & Backup'), findsOneWidget);
        expect(find.text('Cloud Backup'), findsNothing);
        expect(find.text('Google Drive (Songbook/ folder)'), findsNothing);
        expect(find.text('Cross-Device Editing'), findsNothing);
        expect(find.text('CrossTrack Sync'), findsNothing);
        expect(find.text('Sign in with Google'), findsOneWidget);
        expect(find.text('Finish Google Drive sign-in'), findsNothing);

        // Simulate pending PKCE session started for Android redirect, then
        // Android delivering the songbook://oauth/android?code=...&state=... deep link.
        final authUri = await driveClient.beginAuthorization(
          redirectUri: 'https://songbook.igrek.dev/oauth/android',
        );
        final state = authUri.queryParameters['state']!;
        eventStream.add(
          PlatformEvent(
            type: PlatformEventType.deepLink,
            payload: 'songbook://oauth/android?code=auth-code-99&state=$state',
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();

        expect(await driveClient.isSignedIn(), isTrue);
        expect(find.text('Finish Google Drive sign-in'), findsNothing);
        expect(find.text('Sign in with Google'), findsNothing);
        expect(find.text('Cloud Sync & Backup'), findsOneWidget);
        expect(find.text('Open Sync Data folder'), findsOneWidget);
        expect(
          find.text('Open the Songbook folder in Google Drive'),
          findsOneWidget,
        );
        expect(find.text('Sync custom songs after edits'), findsOneWidget);
        expect(find.text('Sync settings automatically'), findsOneWidget);
        expect(find.text('Sync settings and songs on startup'), findsOneWidget);
        final customSongsSwitch = tester.widget<SwitchListTile>(
          find.byKey(const ValueKey<String>('cloud_sync_custom_songs_switch')),
        );
        final autoSettingsSwitch = tester.widget<SwitchListTile>(
          find.byKey(const ValueKey<String>('cloud_auto_sync_switch')),
        );
        final startupSyncSwitch = tester.widget<SwitchListTile>(
          find.byKey(const ValueKey<String>('cloud_sync_on_startup_switch')),
        );
        expect(customSongsSwitch.value, isTrue);
        expect(autoSettingsSwitch.value, isTrue);
        expect(startupSyncSwitch.value, isTrue);
        expect(find.text('Import portable backup (JSON)'), findsNothing);
        expect(find.text('Connected to Google Drive.'), findsOneWidget);

        // Tap "Open Sync Data folder" item inside Cloud Sync & Backup -> opens exact Drive folder URL.
        final openFolderBtn = find.byKey(
          const ValueKey<String>('open_drive_folder_btn'),
        );
        expect(openFolderBtn, findsOneWidget);
        await tester.tap(openFolderBtn);
        await tester.pumpAndSettle();
        expect(
          fakeBridge.openedUrls,
          contains('https://drive.google.com/drive/folders/songbook-folder-42'),
        );

        // Open About category -> verify website, manual, author & GitHub repo links open externally.
        await tester.tap(find.text('About'));
        await tester.pumpAndSettle();
        final websiteTile = find.byKey(
          const ValueKey<String>('settings_about_website_tile'),
        );
        expect(websiteTile, findsOneWidget);
        expect(find.text('Songbook website'), findsOneWidget);
        expect(find.text('https://songbook.igrek.dev/'), findsOneWidget);
        await tester.tap(websiteTile);
        await tester.pumpAndSettle();
        expect(
          fakeBridge.openedUrls,
          contains('https://songbook.igrek.dev/'),
        );

        final manualTile = find.byKey(
          const ValueKey<String>('settings_about_manual_tile'),
        );
        expect(manualTile, findsOneWidget);
        expect(find.text('Songbook Manual'), findsOneWidget);
        expect(
          find.text('https://igrek51.github.io/songbook/'),
          findsOneWidget,
        );
        await tester.tap(manualTile);
        await tester.pumpAndSettle();
        expect(
          fakeBridge.openedUrls,
          contains('https://igrek51.github.io/songbook/'),
        );

        final authorTile = find.byKey(
          const ValueKey<String>('settings_about_author_tile'),
        );
        expect(authorTile, findsOneWidget);
        expect(find.text('Author: Ireneusz Szulc'), findsOneWidget);
        expect(find.text('https://github.com/igrek51'), findsOneWidget);
        await tester.tap(authorTile);
        await tester.pumpAndSettle();
        expect(
          fakeBridge.openedUrls,
          contains('https://github.com/igrek51'),
        );

        final repoTile = find.byKey(
          const ValueKey<String>('settings_about_github_repo_tile'),
        );
        expect(repoTile, findsOneWidget);
        expect(
          find.text('Source code (Free & Open-Source)'),
          findsOneWidget,
        );
        expect(find.text('Free & Open-Source (GPL-3.0)'), findsNothing);
        expect(find.text('https://github.com/igrek51/songbook'), findsOneWidget);
        await tester.tap(repoTile);
        await tester.pumpAndSettle();
        expect(
          fakeBridge.openedUrls,
          contains('https://github.com/igrek51/songbook'),
        );

        // Non-Android / FOSS bridge hides "Rate the app" completely, and About hides Admin tile.
        expect(
          find.byKey(const ValueKey<String>('settings_about_rate_app_tile')),
          findsNothing,
        );
        expect(find.text('Open Admin Panel'), findsNothing);
        expect(find.text('Admin login'), findsNothing);
      },
    );

    test('in-app review eligibility requires Android play support, 5+ songs, 3+ distinct milestones, and one-time guard', () {
      expect(
        isEligibleForAutoInAppReview(
          AppSettings(
            ratingSongsOpenedCount: 4,
            ratingMilestones: const [
              RatingMilestones.customSong,
              RatingMilestones.tuner,
              RatingMilestones.chordDiagrams,
            ],
          ),
          isSupported: true,
        ),
        isFalse,
      );
      expect(
        isEligibleForAutoInAppReview(
          AppSettings(
            ratingSongsOpenedCount: 5,
            ratingMilestones: const [
              RatingMilestones.customSong,
              RatingMilestones.tuner,
              RatingMilestones.tuner,
            ],
          ),
          isSupported: true,
        ),
        isFalse,
      );
      expect(
        isEligibleForAutoInAppReview(
          AppSettings(
            ratingSongsOpenedCount: 5,
            ratingMilestones: const [
              RatingMilestones.customSong,
              RatingMilestones.tuner,
              RatingMilestones.chordDiagrams,
            ],
          ),
          isSupported: false,
        ),
        isFalse,
      );
      expect(
        isEligibleForAutoInAppReview(
          AppSettings(
            ratingSongsOpenedCount: 5,
            ratingMilestones: const [
              RatingMilestones.customSong,
              RatingMilestones.tuner,
              RatingMilestones.chordDiagrams,
            ],
          ),
          isSupported: true,
        ),
        isTrue,
      );
      expect(
        isEligibleForAutoInAppReview(
          AppSettings(
            ratingPromptShown: true,
            ratingSongsOpenedCount: 5,
            ratingMilestones: const [
              RatingMilestones.customSong,
              RatingMilestones.tuner,
              RatingMilestones.chordDiagrams,
            ],
          ),
          isSupported: true,
        ),
        isFalse,
      );

      // Cloud Backup merge preserves ratingPromptShown and unions milestones.
      final merged = PortableBackupService.mergeSnapshots(
        UserDataSnapshot(
          settings: AppSettings(
            ratingPromptShown: false,
            ratingSongsOpenedCount: 3,
            ratingMilestones: const [RatingMilestones.customSong],
          ),
        ),
        UserDataSnapshot(
          settings: AppSettings(
            ratingPromptShown: true,
            ratingSongsOpenedCount: 5,
            ratingMilestones: const [
              RatingMilestones.tuner,
              RatingMilestones.chordDiagrams,
            ],
          ),
        ),
      );
      expect(merged.settings.ratingPromptShown, isTrue);
      expect(merged.settings.ratingSongsOpenedCount, 5);
      expect(
        merged.settings.ratingMilestones,
        unorderedEquals(const [
          RatingMilestones.customSong,
          RatingMilestones.tuner,
          RatingMilestones.chordDiagrams,
        ]),
      );
    });

    testWidgets(
      'Android play build shows Rate the app in About and auto-requests system Google Play review once after 5+ songs and 3+ milestones',
      (tester) async {
        tester.view.physicalSize = const Size(1100, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final db = SongbookDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final catalogStore = DriftCatalogStore(db);
        final userStore = DriftUserDataStore(db);
        await userStore.saveSettings(
          AppSettings(
            ratingSongsOpenedCount: 5,
            ratingMilestones: const [
              RatingMilestones.customSong,
              RatingMilestones.tuner,
              RatingMilestones.chordDiagrams,
            ],
          ),
        );

        final fakeBridge = _FakePlayReviewBridge();
        final router = createAppRouter(initialLocation: AppRoutes.top);
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              songbookDatabaseProvider.overrideWithValue(db),
              catalogStoreProvider.overrideWithValue(catalogStore),
              userDataStoreProvider.overrideWithValue(userStore),
              secureKvStoreProvider.overrideWithValue(InMemorySecureKvStore()),
              platformBridgeProvider.overrideWithValue(fakeBridge),
              catalogSeedLoaderProvider.overrideWithValue(
                _NoopSeedLoader(catalogStore),
              ),
              appRouterProvider.overrideWithValue(router),
            ],
            child: const SongbookApp(),
          ),
        );
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();

        expect(fakeBridge.inAppReviewCalls, 1);
        expect((await userStore.getSettings()).ratingPromptShown, isTrue);

        // Navigate to Settings > About -> Rate the app opens Google Play Store directly.
        router.go(AppRoutes.settings);
        await tester.pumpAndSettle();
        await tester.tap(find.text('About'));
        await tester.pumpAndSettle();
        final rateTile = find.byKey(
          const ValueKey<String>('settings_about_rate_app_tile'),
        );
        expect(rateTile, findsOneWidget);
        await tester.tap(rateTile);
        await tester.pumpAndSettle();
        expect(fakeBridge.inAppReviewCalls, 1);
        expect(fakeBridge.openedUrls, contains(kGooglePlayMarketUrl));
      },
    );

    testWidgets(
      'Google Drive OAuth callback from non-Settings route shows success snackbar and opens Settings > Sync & Data',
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
        final eventStream = StreamController<PlatformEvent>.broadcast();
        addTearDown(eventStream.close);

        final mockDio = Dio();
        mockDio.httpClientAdapter = _MockDriveAdapter((opts) async {
          if (opts.path.contains('oauth2.googleapis.com/token') ||
              opts.path.contains('/drive/oauth/exchange')) {
            return (
              200,
              {
                'access_token': 'web-access-tok',
                'refresh_token': 'web-refresh-tok',
                'expires_in': 3600,
              },
              'application/json',
            );
          }
          if (opts.path.contains('/drive/v3/files')) {
            return (200, {'files': <Object?>[]}, 'application/json');
          }
          return (404, {'error': 'not found'}, 'application/json');
        });
        final driveClient = DriveBackupClient(
          kv: kv,
          dio: mockDio,
          clientId: 'test-client-id.apps.googleusercontent.com',
        );
        addTearDown(driveClient.dispose);

        final fakeBridge = _FakeDriveDeepLinkBridge(eventStream.stream);
        final router = createAppRouter(initialLocation: AppRoutes.top);
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              songbookDatabaseProvider.overrideWithValue(db),
              catalogStoreProvider.overrideWithValue(catalogStore),
              userDataStoreProvider.overrideWithValue(userStore),
              secureKvStoreProvider.overrideWithValue(kv),
              driveBackupClientProvider.overrideWithValue(driveClient),
              platformBridgeProvider.overrideWithValue(fakeBridge),
              catalogSeedLoaderProvider.overrideWithValue(
                _NoopSeedLoader(catalogStore),
              ),
              appRouterProvider.overrideWithValue(router),
            ],
            child: const SongbookApp(),
          ),
        );
        await tester.pumpAndSettle();

        final authUri = await driveClient.beginAuthorization(
          redirectUri: 'https://songbook.igrek.dev/oauth/android',
        );
        final state = authUri.queryParameters['state']!;
        // Web `/app/?code=...` redirects must be ignored by the native deep-link handler.
        eventStream.add(
          PlatformEvent(
            type: PlatformEventType.deepLink,
            payload: 'https://songbook.igrek.dev/app/?code=web-code-1&state=$state',
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();
        expect(await driveClient.isSignedIn(), isFalse);

        eventStream.add(
          PlatformEvent(
            type: PlatformEventType.deepLink,
            payload:
                'https://songbook.igrek.dev/oauth/android?code=android-code-1&state=$state',
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();

        expect(await driveClient.isSignedIn(), isTrue);
        expect(find.text('Sync & Data'), findsOneWidget);
        expect(find.text('Sync custom songs after edits'), findsOneWidget);
        expect(find.text('Sync settings automatically'), findsOneWidget);
        expect(find.text('Sync settings and songs on startup'), findsOneWidget);
        expect(
          tester
              .widget<SwitchListTile>(
                find.byKey(
                  const ValueKey<String>('cloud_sync_custom_songs_switch'),
                ),
              )
              .value,
          isTrue,
        );
        expect(
          tester
              .widget<SwitchListTile>(
                find.byKey(const ValueKey<String>('cloud_auto_sync_switch')),
              )
              .value,
          isTrue,
        );
        expect(
          tester
              .widget<SwitchListTile>(
                find.byKey(const ValueKey<String>('cloud_sync_on_startup_switch')),
              )
              .value,
          isTrue,
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('cloud_sync_on_startup_switch')),
        );
        await tester.pumpAndSettle();
        expect(
          (await userStore.getSettings()).syncDriveOnStartup,
          isFalse,
        );
        expect(find.text('Connected to Google Drive.'), findsOneWidget);
      },
    );

    testWidgets(
      'Settings category navigation updates router URI on mobile and wide layouts and restores direct deep links',
      (tester) async {
        final db = SongbookDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final catalogStore = DriftCatalogStore(db);
        final userStore = DriftUserDataStore(db);
        final kv = InMemorySecureKvStore();

        // 1. Mobile layout: tapping About pushes /settings?category=about.
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final mobileRouter = createAppRouter(initialLocation: AppRoutes.settings);
        addTearDown(mobileRouter.dispose);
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
              appRouterProvider.overrideWithValue(mobileRouter),
            ],
            child: const SongbookApp(),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('About'));
        await tester.pumpAndSettle();
        expect(
          currentRouterUri(mobileRouter).toString(),
          '/settings?category=about',
        );
        expect(
          find.byKey(const ValueKey<String>('settings_about_version_tile')),
          findsOneWidget,
        );

        // 2. Direct load / refresh on /settings?category=about renders About with Back to /settings.
        final refreshRouter = createAppRouter(
          initialLocation: '/settings?category=about',
        );
        addTearDown(refreshRouter.dispose);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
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
              appRouterProvider.overrideWithValue(refreshRouter),
            ],
            child: const SongbookApp(),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('settings_about_version_tile')),
          findsOneWidget,
        );
        await tester.tap(find.byIcon(Icons.arrow_back));
        await tester.pumpAndSettle();
        expect(
          currentRouterUri(refreshRouter).toString(),
          '/settings',
        );

        // 3. Wide layout: selecting About replaces URI to /settings?category=about.
        tester.view.physicalSize = const Size(1100, 800);
        await tester.tap(find.text('About'));
        await tester.pumpAndSettle();
        expect(
          currentRouterUri(refreshRouter).toString(),
          '/settings?category=about',
        );
      },
    );

    testWidgets(
      'picking SAF backup folder with existing backup prompts instead of overwriting',
      (tester) async {
        tester.view.physicalSize = const Size(500, 950);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final db = SongbookDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final catalogStore = DriftCatalogStore(db);
        final userStore = DriftUserDataStore(db);
        final kv = InMemorySecureKvStore();
        final bridge = _FakeSafBackupBridge();
        final backupService = PortableBackupService(
          userDataStore: userStore,
          catalogStore: catalogStore,
          identityService: DeviceIdentityService(kv),
        );
        final existingSong = CustomSong(
          id: 'saf-song-1',
          title: 'Saved Campfire Song',
          artist: 'Tester',
          content: '[C]Hello [G]world',
          createTimeMs: 1000,
          updateTimeMs: 1000,
        );
        await userStore.upsertCustomSong(existingSong);
        bridge.existingContent = await backupService.exportPortableBackupJson();
        await userStore.deleteCustomSong('saf-song-1');

        final router = createAppRouter(
          initialLocation: '/settings?category=backup',
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              songbookDatabaseProvider.overrideWithValue(db),
              catalogStoreProvider.overrideWithValue(catalogStore),
              userDataStoreProvider.overrideWithValue(userStore),
              secureKvStoreProvider.overrideWithValue(kv),
              platformBridgeProvider.overrideWithValue(bridge),
              catalogSeedLoaderProvider.overrideWithValue(
                _NoopSeedLoader(catalogStore),
              ),
              appRouterProvider.overrideWithValue(router),
            ],
            child: const SongbookApp(),
          ),
        );
        await tester.pumpAndSettle();

        final tile = find.text('Choose local backup folder');
        await tester.scrollUntilVisible(
          tile,
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(
          find.textContaining('you will be asked before overwriting'),
          findsOneWidget,
        );

        // 1. Cancel leaves backup untouched and does not connect folder.
        await tester.tap(tile);
        await tester.pumpAndSettle();
        expect(find.text('Existing backup found'), findsOneWidget);
        expect(find.textContaining('1 songs, 0 playlists'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(bridge.writes, 0);
        expect((await userStore.getSettings()).localBackupFolderUri, isNull);

        // 2. Restore & merge imports the existing song without overwriting.
        await tester.tap(tile);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Restore & merge'));
        await tester.pumpAndSettle();
        expect(bridge.writes, 0);
        expect(
          (await userStore.getSettings()).localBackupFolderUri,
          'content://tree/songbook',
        );
        final restoredSongs = await userStore.getCustomSongs();
        expect(restoredSongs.map((s) => s.title), ['Saved Campfire Song']);

        // 3. Picking again and choosing Overwrite writes the backup file.
        final connectedTile = find.text('Backup folder connected');
        await tester.tap(connectedTile);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Overwrite'));
        await tester.pumpAndSettle();
        expect(bridge.writes, 1);
      },
    );

    testWidgets(
      'API server URL setting validates, normalizes, persists, updates Dio baseUrl, and forces full catalog resync on server change',
      (tester) async {
        final db = SongbookDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final catalogStore = DriftCatalogStore(db);
        final userStore = DriftUserDataStore(db);
        final kv = InMemorySecureKvStore();
        final requestedUrls = <String>[];

        final adapter = _MockDriveAdapter((opts) async {
          requestedUrls.add(opts.uri.toString());
          if (opts.path == '/catalog/manifest') {
            return (
              200,
              {
                'catalog_version': 2,
                'schema_version': 1,
                'revision': 5,
                'song_count': 0,
              },
              'application/json',
            );
          }
          if (opts.path == '/catalog/songs') {
            return (
              200,
              {
                'catalog_version': 2,
                'revision': 5,
                'songs': <Object?>[],
                'has_more': false,
              },
              'application/json',
            );
          }
          if (opts.path == '/catalog/changes') {
            return (
              200,
              {
                'catalog_version': 2,
                'next_revision': 5,
                'events': <Object?>[],
                'has_more': false,
              },
              'application/json',
            );
          }
          return (404, {'error': 'not found'}, 'application/json');
        });

        await catalogStore.replaceFullCatalog(
          songs: const [],
          artists: const [],
          syncState: const CatalogSyncState(
            catalogVersion: 1,
            schemaVersion: 1,
            lastRevision: 3,
          ),
        );

        final router = createAppRouter(initialLocation: AppRoutes.settings);
        addTearDown(router.dispose);

        final container = ProviderContainer(
          overrides: [
            songbookDatabaseProvider.overrideWithValue(db),
            catalogStoreProvider.overrideWithValue(catalogStore),
            userDataStoreProvider.overrideWithValue(userStore),
            secureKvStoreProvider.overrideWithValue(kv),
            catalogSeedLoaderProvider.overrideWithValue(
              _NoopSeedLoader(catalogStore),
            ),
            songbookDioProvider.overrideWith((ref) {
              final dio = createSongbookDio(
                identityService: ref.watch(deviceIdentityServiceProvider),
                baseUrl: ref.watch(apiBaseUrlProvider),
                httpClientAdapter: adapter,
              );
              ref.onDispose(dio.close);
              return dio;
            }),
            appRouterProvider.overrideWithValue(router),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const SongbookApp(),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Catalog'));
        await tester.pumpAndSettle();

        final tileFinder = find.byKey(
          const ValueKey<String>('settings_api_server_url_tile'),
        );
        expect(tileFinder, findsOneWidget);
        expect(
          find.text('https://songbook.igrek.dev (default)'),
          findsOneWidget,
        );

        await tester.tap(tileFinder);
        await tester.pumpAndSettle();

        final fieldFinder = find.byKey(
          const ValueKey<String>('settings_api_server_url_field'),
        );
        await tester.enterText(fieldFinder, 'https://invalid.example.com/api');
        await tester.tap(
          find.byKey(const ValueKey<String>('settings_api_server_url_save_btn')),
        );
        await tester.pumpAndSettle();
        expect(
          find.text(
            'Enter only protocol and hostname (e.g. https://songbook.igrek.dev)',
          ),
          findsOneWidget,
        );

        await tester.enterText(fieldFinder, 'https://selfhost.example.com/');
        await tester.tap(
          find.byKey(const ValueKey<String>('settings_api_server_url_save_btn')),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('https://selfhost.example.com (custom)'),
          findsOneWidget,
        );
        expect(
          await kv.read(kApiServerUrlKvKey),
          'https://selfhost.example.com',
        );
        expect(
          container.read(songbookDioProvider).options.baseUrl,
          'https://selfhost.example.com/api/v2',
        );

        // Next sync hits the new server and forces a full snapshot (/catalog/songs)
        // instead of replaying incremental revisions from the old server.
        await tester.runAsync(
          () => container.read(libraryControllerProvider.notifier).syncCatalog(),
        );
        expect(
          requestedUrls.any(
            (u) => u.startsWith(
              'https://selfhost.example.com/api/v2/catalog/songs',
            ),
          ),
          isTrue,
        );

        // Privacy & Data reflects the custom server host.
        await tester.pageBack();
        await tester.pumpAndSettle();
        await tester.tap(find.text('Sync & Data'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('selfhost.example.com'),
          findsOneWidget,
        );

        // Reset restores the default server URL and clears the KV override.
        await tester.pageBack();
        await tester.pumpAndSettle();
        await tester.tap(find.text('Catalog'));
        await tester.pumpAndSettle();
        await tester.tap(tileFinder);
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('settings_api_server_url_reset_btn')),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('https://songbook.igrek.dev (default)'),
          findsOneWidget,
        );
        expect(await kv.read(kApiServerUrlKvKey), isNull);
      },
    );

    testWidgets(
      'empty catalog shows Load catalog and My Songs actions instead of language filter message',
      (tester) async {
        final db = SongbookDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final catalogStore = DriftCatalogStore(db);
        final userStore = DriftUserDataStore(db);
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
              appRouterProvider.overrideWithValue(router),
            ],
            child: const SongbookApp(),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('No songs yet'), findsOneWidget);
        expect(find.text('Load catalog'), findsOneWidget);
        expect(find.text('My Songs'), findsWidgets);
        expect(
          find.text('Your language filter hides all songs in this view.'),
          findsNothing,
        );
      },
    );
  });
}

class _FakeSafBackupBridge extends NoopPlatformBridge {
  String? existingContent;
  int writes = 0;

  @override
  bool get supportsSafFolderBackup => true;

  @override
  Future<String?> pickBackupFolder() async => 'content://tree/songbook';

  @override
  Future<String?> readBackupFromFolder({
    required String folderUri,
    required String filename,
  }) async => existingContent;

  @override
  Future<bool> writeBackupToFolder({
    required String folderUri,
    required String filename,
    required String content,
    String mimeType = 'application/json',
  }) async {
    writes++;
    existingContent = content;
    return true;
  }
}

class _FakePlayReviewBridge extends NoopPlatformBridge {
  int inAppReviewCalls = 0;
  final List<String> openedUrls = <String>[];

  @override
  Future<bool> isInAppReviewSupported() async => true;

  @override
  Future<bool> requestInAppReview() async {
    inAppReviewCalls++;
    return true;
  }

  @override
  Future<bool> openExternalUrl(String url) async {
    openedUrls.add(url);
    return true;
  }
}

class _FakeDriveDeepLinkBridge extends NoopPlatformBridge {
  _FakeDriveDeepLinkBridge(this._stream);

  final Stream<PlatformEvent> _stream;
  final List<String> openedUrls = [];

  @override
  Stream<PlatformEvent> get events => _stream;

  @override
  Future<bool> openExternalUrl(String url) async {
    openedUrls.add(url);
    return true;
  }
}
