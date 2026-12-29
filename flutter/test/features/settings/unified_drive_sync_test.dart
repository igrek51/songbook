import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:songbook/core/models/models.dart';
import 'package:songbook/core/storage/device_identity_service.dart';
import 'package:songbook/core/storage/drift/drift_catalog_store.dart';
import 'package:songbook/core/storage/drift/drift_user_data_store.dart';
import 'package:songbook/core/storage/drift/songbook_database.dart';
import 'package:songbook/core/storage/user_data_store.dart';
import 'package:songbook/features/settings/backup_service.dart';
import 'package:songbook/platform/secure_kv.dart';

class _MockAdapter implements HttpClientAdapter {
  _MockAdapter(this.handler);

  final Future<(int, Object)> Function(RequestOptions opts) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final (status, body) = await handler(options);
    final encoded = body is String ? body : jsonEncode(body);
    return ResponseBody.fromString(
      encoded,
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  group('Unified per-song LWW CRDT merge with tombstones', () {
    test('resolves per-song conflicts, snapshots overwritten edits, and honors tombstones', () {
      final local = UserDataSnapshot(
        customSongs: [
          CustomSong(
            id: 'song-remote-newer',
            title: 'Old Local Title',
            content: '[G]Old local lyrics',
            folder: 'Acoustic',
            updateTimeMs: 1000 * 1000,
          ),
          CustomSong(
            id: 'song-local-newer',
            title: 'Fresh Local Title',
            content: '[C]Fresh local lyrics',
            updateTimeMs: 3000 * 1000,
          ),
          CustomSong(
            id: 'song-deleted-on-other',
            title: 'Should Vanish',
            content: '[Am]Bye',
            updateTimeMs: 1000 * 1000,
          ),
          CustomSong(
            id: 'song-recreated-after-delete',
            title: 'Back Alive',
            content: '[D]Returned',
            updateTimeMs: 5000 * 1000,
          ),
        ],
        playlists: [
          Playlist(id: 'pl-keep', name: 'Keep Me'),
          Playlist(id: 'pl-deleted', name: 'Delete Me'),
        ],
        favourites: const [
          SongRef(songId: 'fav-keep', isCustom: false),
          SongRef(songId: 'fav-removed', isCustom: false),
        ],
        crossTrackSyncState: CrossTrackSyncState(
          localTrash: const {'song-recreated-after-delete': 2000},
        ),
      );

      final remote = UserDataSnapshot(
        customSongs: [
          CustomSong(
            id: 'song-remote-newer',
            title: 'New Remote Title',
            content: '[G]Updated on Web PWA',
            folder: 'Acoustic',
            updateTimeMs: 2500 * 1000,
          ),
          CustomSong(
            id: 'song-local-newer',
            title: 'Stale Remote Title',
            content: '[C]Stale',
            updateTimeMs: 1200 * 1000,
          ),
        ],
        playlists: [Playlist(id: 'pl-keep', name: 'Keep Me')],
        favourites: const [SongRef(songId: 'fav-keep', isCustom: false)],
        crossTrackSyncState: CrossTrackSyncState(
          localTrash: const {'song-deleted-on-other': 2000},
          deletedPlaylists: const {'pl-deleted': 2000},
          deletedFavourites: const {'public:fav-removed': 2000},
        ),
      );

      final merged = PortableBackupService.mergeSnapshots(local, remote);
      final byId = {for (final s in merged.customSongs) s.id: s};

      expect(byId.keys, {
        'song-remote-newer',
        'song-local-newer',
        'song-recreated-after-delete',
      });
      // Remote winner preserved local folder and snapshotted old local version.
      expect(byId['song-remote-newer']!.title, 'New Remote Title');
      expect(byId['song-remote-newer']!.folder, 'Acoustic');
      expect(
        byId['song-remote-newer']!.versionHistory.single.title,
        'Old Local Title',
      );
      // Local winner preserved.
      expect(byId['song-local-newer']!.title, 'Fresh Local Title');
      // Recreated song cleared its old tombstone.
      expect(
        merged.crossTrackSyncState.localTrash.containsKey(
          'song-recreated-after-delete',
        ),
        isFalse,
      );
      // Deleted song/playlist/favourite tombstones honored.
      expect(
        merged.crossTrackSyncState.localTrash['song-deleted-on-other'],
        2000,
      );
      expect(merged.playlists.map((p) => p.id).toList(), ['pl-keep']);
      expect(merged.favourites.map((f) => f.songId).toList(), ['fav-keep']);
    });
  });

  group('DriveBackupClient unified sync & stateless OAuth proxy', () {
    test('discovers client_id via backend proxy, syncs two devices via appProperties, and skips redundant uploads', () async {
      final apiCalls = <String>[];
      final apiDio = Dio(BaseOptions(baseUrl: 'https://songbook.igrek.dev/api/v2'));
      apiDio.httpClientAdapter = _MockAdapter((opts) async {
        apiCalls.add('${opts.method} ${opts.path}');
        if (opts.path == '/drive/oauth/config') {
          return (200, {
            'enabled': true,
            'client_id': 'server-client.apps.googleusercontent.com',
          });
        }
        if (opts.path == '/drive/oauth/exchange') {
          return (200, {
            'access_token': 'ya29.proxied-token',
            'refresh_token': '1//proxied-refresh',
            'expires_in': 3600,
          });
        }
        if (opts.path == '/drive/oauth/refresh') {
          return (200, {
            'access_token': 'ya29.refreshed-proxied',
            'expires_in': 3600,
          });
        }
        throw StateError('Unexpected API call: ${opts.path}');
      });

      // Simulated Google Drive cloud state (2 separate files) shared by Device 1 and Device 2.
      String? storedSongsJson;
      String? storedSettingsJson;
      var songsVersion = 0;
      var settingsVersion = 0;
      var songsUploadCount = 0;
      var settingsUploadCount = 0;
      const songsFileId = 'drive-songs-moved-99';
      const settingsFileId = 'drive-settings-moved-99';

      final driveDio = Dio();
      driveDio.httpClientAdapter = _MockAdapter((opts) async {
        final path = opts.uri.path;
        final q = opts.queryParameters['q']?.toString() ?? '';
        // Direct file metadata or media read
        if (path == '/drive/v3/files/$songsFileId' && opts.method == 'GET') {
          if (opts.queryParameters['alt'] == 'media') {
            return (200, storedSongsJson ?? '');
          }
          if (storedSongsJson == null) return (404, {'error': 'not found'});
          return (200, {
            'id': songsFileId,
            'name': 'Renamed_Songs.json',
            'md5Checksum': 'songs-md5-v$songsVersion',
            'trashed': false,
          });
        }
        if (path == '/drive/v3/files/$settingsFileId' && opts.method == 'GET') {
          if (opts.queryParameters['alt'] == 'media') {
            return (200, storedSettingsJson ?? '');
          }
          if (storedSettingsJson == null) return (404, {'error': 'not found'});
          return (200, {
            'id': settingsFileId,
            'name': 'Renamed_Settings.json',
            'md5Checksum': 'settings-md5-v$settingsVersion',
            'trashed': false,
          });
        }
        // Drive files list query (appProperties or name)
        if (path == '/drive/v3/files' && opts.method == 'GET') {
          if (q.contains(kDriveRoleCustomSongs) && storedSongsJson != null) {
            return (200, {
              'files': [
                {
                  'id': songsFileId,
                  'name': 'Renamed_Songs.json',
                  'md5Checksum': 'songs-md5-v$songsVersion',
                },
              ],
            });
          }
          if (q.contains(kDriveRoleSettingsBackup) &&
              storedSettingsJson != null) {
            return (200, {
              'files': [
                {
                  'id': settingsFileId,
                  'name': 'Renamed_Settings.json',
                  'md5Checksum': 'settings-md5-v$settingsVersion',
                },
              ],
            });
          }
          if (q.contains(kDriveRoleFolder)) {
            return (200, {
              'files': [
                {'id': 'folder-moved-1', 'name': 'My Relocated Songbook'},
              ],
            });
          }
          return (200, {'files': <Object?>[]});
        }
        // Multipart create file
        if (path == '/upload/drive/v3/files' && opts.method == 'POST') {
          final rawBody = opts.data.toString();
          if (rawBody.contains(kDriveRoleReadme)) {
            return (200, {
              'id': 'readme-file-1',
              'name': kDriveReadmeFilename,
            });
          }
          final parts = rawBody.split('\r\n\r\n');
          final jsonPart =
              parts.last.split('\r\n--songbook_drive_boundary_v2--').first;
          if (rawBody.contains(kDriveRoleCustomSongs)) {
            songsUploadCount++;
            songsVersion++;
            storedSongsJson = jsonPart;
            return (200, {
              'id': songsFileId,
              'name': kDriveCustomSongsFilename,
              'md5Checksum': 'songs-md5-v$songsVersion',
            });
          }
          settingsUploadCount++;
          settingsVersion++;
          storedSettingsJson = jsonPart;
          return (200, {
            'id': settingsFileId,
            'name': kDriveSettingsFilename,
            'md5Checksum': 'settings-md5-v$settingsVersion',
          });
        }
        // Media patch existing file
        if (path == '/upload/drive/v3/files/$songsFileId' &&
            opts.method == 'PATCH') {
          songsUploadCount++;
          songsVersion++;
          storedSongsJson = opts.data.toString();
          return (200, {
            'id': songsFileId,
            'name': 'Renamed_Songs.json',
            'md5Checksum': 'songs-md5-v$songsVersion',
          });
        }
        if (path == '/upload/drive/v3/files/$settingsFileId' &&
            opts.method == 'PATCH') {
          settingsUploadCount++;
          settingsVersion++;
          storedSettingsJson = opts.data.toString();
          return (200, {
            'id': settingsFileId,
            'name': 'Renamed_Settings.json',
            'md5Checksum': 'settings-md5-v$settingsVersion',
          });
        }
        throw StateError('Unexpected Drive call: ${opts.method} ${opts.uri}');
      });

      // Device 1: Sign in via stateless backend OAuth proxy & sync Song 1 + settings.
      final db1 = SongbookDatabase(NativeDatabase.memory());
      addTearDown(db1.close);
      final store1 = DriftUserDataStore(db1);
      final kv1 = InMemorySecureKvStore();
      await store1.upsertCustomSong(
        CustomSong(
          id: 'song-1',
          title: 'Phone Song',
          content: '[G]Created on phone',
          updateTimeMs: 1700000000000,
        ),
      );

      final client1 = DriveBackupClient(
        kv: kv1,
        dio: driveDio,
        apiDio: apiDio,
        clientId: '',
      );
      expect(await client1.resolveConfiguration(), isTrue);
      expect(client1.clientId, 'server-client.apps.googleusercontent.com');

      final authUri = await client1.beginAuthorization(
        redirectUri: 'https://songbook.igrek.dev/app/',
      );
      await client1.completeAuthorizationCallback(
        Uri.parse(
          'https://songbook.igrek.dev/app/?code=code-1&state=${authUri.queryParameters['state']}',
        ),
      );
      expect(apiCalls, contains('POST /drive/oauth/exchange'));

      final backup1 = PortableBackupService(
        userDataStore: store1,
        catalogStore: DriftCatalogStore(db1),
        identityService: DeviceIdentityService(kv1),
      );
      final res1 = await client1.syncWithDriveNow(backupService: backup1);
      expect(res1.pushed, isTrue);
      expect(songsUploadCount, 1);
      expect(settingsUploadCount, 1);

      // Immediate second sync on Device 1 with no edits must skip upload for BOTH files!
      final res1Again = await client1.syncWithDriveNow(backupService: backup1);
      expect(res1Again.upToDate, isTrue);
      expect(res1Again.pushed, isFalse);
      expect(songsUploadCount, 1);
      expect(settingsUploadCount, 1);

      // Device 2 (fresh Web browser): finds moved/renamed files via appProperties,
      // pulls Phone Song, merges its own Web Song, and pushes merged custom-songs file only!
      final db2 = SongbookDatabase(NativeDatabase.memory());
      addTearDown(db2.close);
      final store2 = DriftUserDataStore(db2);
      final kv2 = InMemorySecureKvStore();
      await store2.upsertCustomSong(
        CustomSong(
          id: 'song-2',
          title: 'Web Song',
          content: '[C]Created on web',
          updateTimeMs: 1700000010000,
        ),
      );

      final client2 = DriveBackupClient(
        kv: kv2,
        dio: driveDio,
        apiDio: apiDio,
        clientId: '',
      );
      await client2.resolveConfiguration();
      await client2.storeAccessTokenDirectly(accessToken: 'ya29.web-token');

      final backup2 = PortableBackupService(
        userDataStore: store2,
        catalogStore: DriftCatalogStore(db2),
        identityService: DeviceIdentityService(kv2),
      );
      final res2 = await client2.syncWithDriveNow(
        backupService: backup2,
        scope: DriveSyncScope.customSongs,
      );
      expect(res2.pulled, isTrue);
      expect(res2.pushed, isTrue);
      expect(res2.syncedCustomSongs, isTrue);
      expect(res2.syncedSettings, isFalse);
      expect(res2.customSongsCount, 2);
      expect(songsUploadCount, 2);
      expect(settingsUploadCount, 1);
      expect((await store2.getCustomSongs()).map((s) => s.id).toSet(), {
        'song-1',
        'song-2',
      });

      // Device 1 syncs custom songs again -> receives Web Song without uploading!
      final res1Pull = await client1.syncWithDriveNow(
        backupService: backup1,
        scope: DriveSyncScope.customSongs,
      );
      expect(res1Pull.pulled, isTrue);
      expect(res1Pull.pushed, isFalse);
      expect((await store1.getCustomSongs()).map((s) => s.id).toSet(), {
        'song-1',
        'song-2',
      });
    });

    test('LWW merge preserves re-favourites, newer playlist/tweak edits, root moves, and validates Replace JSON + OAuth state', () async {
      final local = UserDataSnapshot(
        customSongs: [
          CustomSong(
            id: 'moved-to-root',
            title: 'Root Song',
            content: '[G]Now at root',
            folder: null,
            updateTimeMs: 1700000005000,
          ),
          CustomSong(
            id: 'same-sec-del',
            title: 'Deleted',
            content: '[C]Gone',
            updateTimeMs: 1700000002000,
          ),
        ],
        favourites: const [SongRef(songId: 'fav-readded', isCustom: false)],
        playlists: [
          Playlist(
            id: 'pl-1',
            name: 'Newer Local Playlist',
            songs: const [SongRef(songId: 's-new', isCustom: false)],
          ),
        ],
        tweaks: const [
          SongTweak(
            songRef: SongRef(songId: 's-tweak', isCustom: false),
            transposition: -3,
          ),
        ],
        crossTrackSyncState: CrossTrackSyncState(
          favouriteUpdatedAtMs: const {'public:fav-readded': 1700000006000},
          playlistUpdatedAtMs: const {'pl-1': 1700000006000},
          tweakUpdatedAtMs: const {'public:s-tweak': 1700000006000},
        ),
      );

      final remote = UserDataSnapshot(
        customSongs: [
          CustomSong(
            id: 'moved-to-root',
            title: 'Root Song',
            content: '[G]Old folder',
            folder: 'OldFolder',
            updateTimeMs: 1700000001000,
          ),
        ],
        playlists: [
          Playlist(
            id: 'pl-1',
            name: 'Older Remote Playlist',
            songs: const [SongRef(songId: 's-old', isCustom: false)],
          ),
        ],
        tweaks: const [
          SongTweak(
            songRef: SongRef(songId: 's-tweak', isCustom: false),
            transposition: 2,
          ),
        ],
        crossTrackSyncState: CrossTrackSyncState(
          localTrash: const {'same-sec-del': 1700000002000},
          deletedFavourites: const {'public:fav-readded': 1700000003000},
          playlistUpdatedAtMs: const {'pl-1': 1700000002000},
          tweakUpdatedAtMs: const {'public:s-tweak': 1700000002000},
        ),
      );

      final merged = PortableBackupService.mergeSnapshots(local, remote);
      final songById = {for (final s in merged.customSongs) s.id: s};
      expect(songById.keys, {'moved-to-root'});
      expect(songById['moved-to-root']!.folder, isNull);
      expect(merged.favourites.map((f) => f.songId), ['fav-readded']);
      expect(
        merged.crossTrackSyncState.deletedFavourites.containsKey(
          'public:fav-readded',
        ),
        isFalse,
      );
      expect(merged.playlists.single.name, 'Newer Local Playlist');
      expect(merged.tweaks.single.transposition, -3);

      // Unrecognized JSON in Replace mode must throw FormatException without wiping data.
      final db = SongbookDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final store = DriftUserDataStore(db);
      final kv = InMemorySecureKvStore();
      await store.upsertCustomSong(
        CustomSong(id: 'keep-me', title: 'Safe Song', content: '[C]Safe'),
      );
      final backupService = PortableBackupService(
        userDataStore: store,
        catalogStore: DriftCatalogStore(db),
        identityService: DeviceIdentityService(kv),
      );
      await expectLater(
        backupService.importPortableBackupJson('{"unrelated":true}', merge: false),
        throwsFormatException,
      );
      expect((await store.getCustomSongs()).single.id, 'keep-me');

      // OAuth callback with missing CSRF state must throw FormatException.
      final driveClient = DriveBackupClient(
        kv: kv,
        dio: Dio(),
        clientId: 'client-123',
      );
      await driveClient.beginAuthorization(
        redirectUri: 'https://songbook.igrek.dev/app/',
      );
      expect(await driveClient.hasPendingAuthorization(), isTrue);
      await expectLater(
        driveClient.completeAuthorizationCallback(
          Uri.parse('https://songbook.igrek.dev/app/?code=abc'),
        ),
        throwsFormatException,
      );
    });

    test(
      'mergeSnapshots preserves capo in LWW tweak merges, honors reset tombstones, and digest changes with capo',
      () {
        const refA = SongRef(songId: 'song-a', isCustom: false);
        const refB = SongRef(songId: 'song-b', isCustom: false);

        final baseSnap = UserDataSnapshot(
          tweaks: const [SongTweak(songRef: refA, transposition: -2, capo: 2)],
        );
        final capoChangedSnap = UserDataSnapshot(
          tweaks: const [SongTweak(songRef: refA, transposition: -2, capo: 4)],
        );
        expect(
          PortableBackupService.computeSyncContentDigest(baseSnap),
          isNot(
            PortableBackupService.computeSyncContentDigest(capoChangedSnap),
          ),
        );

        final local = UserDataSnapshot(
          tweaks: const [
            SongTweak(songRef: refA, transposition: -2, capo: 2),
            SongTweak(songRef: refB, capo: 3),
          ],
          crossTrackSyncState: CrossTrackSyncState(
            tweakUpdatedAtMs: const {
              'public:song-a': 1700000001000,
              'public:song-b': 1700000001000,
            },
          ),
        );
        final remote = UserDataSnapshot(
          tweaks: const [
            // Newer remote capo update wins for song-a.
            SongTweak(songRef: refA, transposition: -2, capo: 5),
            // song-b omitted because remote reset preferences to default at newer ts.
          ],
          crossTrackSyncState: CrossTrackSyncState(
            tweakUpdatedAtMs: const {
              'public:song-a': 1700000005000,
              'public:song-b': 1700000005000,
            },
          ),
        );

        final merged = PortableBackupService.mergeSnapshots(local, remote);
        expect(merged.tweaks, hasLength(1));
        expect(merged.tweaks.single.songRef, refA);
        expect(merged.tweaks.single.transposition, -2);
        expect(merged.tweaks.single.capo, 5);
      },
    );

    test(
      'first sync merges additive local & cloud data, preserves both conflict directions in versionHistory, unions untimestamped playlists, and re-uploads merged backup',
      () async {
        final db = SongbookDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final userStore = DriftUserDataStore(db);
        final kv = InMemorySecureKvStore();
        await kv.write('songbook.drive.access_token', 'tok');
        await kv.write(
          'songbook.drive.expires_at_ms',
          '${DateTime.now().millisecondsSinceEpoch + 3600000}',
        );

        // Local unsynced device already has local-only song, playlist, fav, tweak,
        // plus one newer edit and one older edit on shared song IDs.
        await userStore.upsertCustomSong(
          CustomSong(
            id: 'song-local-only',
            title: 'Local Original',
            content: '[G]Written offline before first sync',
            updateTimeMs: 1700000010000,
          ),
        );
        await userStore.upsertCustomSong(
          CustomSong(
            id: 'song-local-wins',
            title: 'Shared Song (Local Newer)',
            content: '[C]Local newer lyrics',
            updateTimeMs: 1700000020000,
          ),
        );
        await userStore.upsertCustomSong(
          CustomSong(
            id: 'song-remote-wins',
            title: 'Shared Song (Local Older)',
            content: '[Am]Local older lyrics',
            updateTimeMs: 1700000005000,
          ),
        );
        await userStore.upsertPlaylist(
          Playlist(
            id: 'pl-local-only',
            name: 'Local Set',
            songs: const [SongRef(songId: 'song-local-only', isCustom: true)],
          ),
        );
        await userStore.upsertPlaylist(
          Playlist(
            id: 'pl-legacy-same-id',
            name: 'Campfire',
            songs: const [
              SongRef(songId: 'pub-1', isCustom: false),
              SongRef(songId: 'pub-2', isCustom: false),
            ],
          ),
        );
        await userStore.setFavourite(
          const SongRef(songId: 'pub-fav-local', isCustom: false),
          isFavourite: true,
        );
        await userStore.upsertTweak(
          const SongTweak(
            songRef: SongRef(songId: 'pub-tweak-local', isCustom: false),
            transposition: -2,
          ),
        );

        // Cloud already has a backup from another device.
        final initialCloud = UserDataSnapshot(
          customSongs: [
            CustomSong(
              id: 'song-cloud-only',
              title: 'Cloud Original',
              content: '[D]Added on other device',
              updateTimeMs: 1700000011000,
            ),
            CustomSong(
              id: 'song-local-wins',
              title: 'Shared Song (Cloud Older)',
              content: '[C]Cloud older lyrics',
              updateTimeMs: 1700000009000,
            ),
            CustomSong(
              id: 'song-remote-wins',
              title: 'Shared Song (Cloud Newer)',
              content: '[Am]Cloud newer lyrics',
              updateTimeMs: 1700000025000,
            ),
          ],
          playlists: [
            Playlist(
              id: 'pl-cloud-only',
              name: 'Cloud Set',
              songs: const [SongRef(songId: 'song-cloud-only', isCustom: true)],
            ),
            Playlist(
              id: 'pl-legacy-same-id',
              name: 'Campfire',
              songs: const [
                SongRef(songId: 'pub-2', isCustom: false),
                SongRef(songId: 'pub-3', isCustom: false),
              ],
            ),
          ],
          favourites: const [
            SongRef(songId: 'pub-fav-cloud', isCustom: false),
          ],
          tweaks: const [
            SongTweak(
              songRef: SongRef(songId: 'pub-tweak-cloud', isCustom: false),
              capo: 3,
            ),
          ],
        );

        var cloudSongsJson = jsonEncode(
          PortableBackupService.exportCustomSongsPayload(initialCloud),
        );
        var cloudSettingsJson = jsonEncode(
          PortableBackupService.exportSettingsPayload(initialCloud),
        );
        var songsMd5 = 'songs-md5-v1';
        var settingsMd5 = 'settings-md5-v1';
        var songsUploadCount = 0;
        var settingsUploadCount = 0;

        final driveDio = Dio();
        driveDio.httpClientAdapter = _MockAdapter((opts) async {
          if (opts.path.contains('/upload/drive/v3/files/songs-file-1') &&
              opts.method == 'PATCH') {
            songsUploadCount++;
            cloudSongsJson = opts.data as String;
            songsMd5 = 'songs-md5-v${songsUploadCount + 1}';
            return (
              200,
              {
                'id': 'songs-file-1',
                'name': kDriveCustomSongsFilename,
                'mimeType': 'application/json',
                'md5Checksum': songsMd5,
              },
            );
          }
          if (opts.path.contains('/upload/drive/v3/files/settings-file-1') &&
              opts.method == 'PATCH') {
            settingsUploadCount++;
            cloudSettingsJson = opts.data as String;
            settingsMd5 = 'settings-md5-v${settingsUploadCount + 1}';
            return (
              200,
              {
                'id': 'settings-file-1',
                'name': kDriveSettingsFilename,
                'mimeType': 'application/json',
                'md5Checksum': settingsMd5,
              },
            );
          }
          if (opts.path.contains('/drive/v3/files/songs-file-1') &&
              opts.queryParameters['alt'] == 'media') {
            return (200, cloudSongsJson);
          }
          if (opts.path.contains('/drive/v3/files/settings-file-1') &&
              opts.queryParameters['alt'] == 'media') {
            return (200, cloudSettingsJson);
          }
          if (opts.path.contains('/drive/v3/files/songs-file-1')) {
            return (
              200,
              {
                'id': 'songs-file-1',
                'name': kDriveCustomSongsFilename,
                'mimeType': 'application/json',
                'md5Checksum': songsMd5,
                'trashed': false,
              },
            );
          }
          if (opts.path.contains('/drive/v3/files/settings-file-1')) {
            return (
              200,
              {
                'id': 'settings-file-1',
                'name': kDriveSettingsFilename,
                'mimeType': 'application/json',
                'md5Checksum': settingsMd5,
                'trashed': false,
              },
            );
          }
          if (opts.path.contains('/drive/v3/files') && opts.method == 'GET') {
            final q = (opts.queryParameters['q'] ?? '').toString();
            if (q.contains(kDriveRoleCustomSongs) ||
                q.contains(kDriveCustomSongsFilename)) {
              return (
                200,
                {
                  'files': [
                    {
                      'id': 'songs-file-1',
                      'name': kDriveCustomSongsFilename,
                      'mimeType': 'application/json',
                      'md5Checksum': songsMd5,
                      'trashed': false,
                    },
                  ],
                },
              );
            }
            if (q.contains(kDriveRoleSettingsBackup) ||
                q.contains(kDriveSettingsFilename)) {
              return (
                200,
                {
                  'files': [
                    {
                      'id': 'settings-file-1',
                      'name': kDriveSettingsFilename,
                      'mimeType': 'application/json',
                      'md5Checksum': settingsMd5,
                      'trashed': false,
                    },
                  ],
                },
              );
            }
            return (200, {'files': <Object?>[]});
          }
          return (404, {'error': 'unexpected ${opts.method} ${opts.path}'});
        });

        final backupService = PortableBackupService(
          userDataStore: userStore,
          catalogStore: DriftCatalogStore(db),
          identityService: DeviceIdentityService(kv),
        );
        final driveClient = DriveBackupClient(
          kv: kv,
          dio: driveDio,
          clientId: 'cid',
        );
        addTearDown(driveClient.dispose);

        // First sync: pulls both cloud files, merges both sides, and pushes both merged files.
        final first = await driveClient.syncWithDriveNow(
          backupService: backupService,
        );
        expect(first.pulled, isTrue);
        expect(first.pushed, isTrue);
        expect(first.upToDate, isFalse);
        expect(songsUploadCount, 1);
        expect(settingsUploadCount, 1);

        final localAfter = await userStore.exportSnapshot();
        final songsById = {for (final s in localAfter.customSongs) s.id: s};
        expect(songsById.keys, {
          'song-local-only',
          'song-cloud-only',
          'song-local-wins',
          'song-remote-wins',
        });

        // Both conflict directions preserve the losing edit in versionHistory!
        expect(songsById['song-local-wins']!.title, 'Shared Song (Local Newer)');
        expect(
          songsById['song-local-wins']!.versionHistory.map((h) => h.title),
          contains('Shared Song (Cloud Older)'),
        );
        expect(
          songsById['song-remote-wins']!.title,
          'Shared Song (Cloud Newer)',
        );
        expect(
          songsById['song-remote-wins']!.versionHistory.map((h) => h.title),
          contains('Shared Song (Local Older)'),
        );

        // Additive playlists, favorites, tweaks, and untimestamped playlist union.
        final plById = {for (final p in localAfter.playlists) p.id: p};
        expect(plById.keys, {
          'pl-local-only',
          'pl-cloud-only',
          'pl-legacy-same-id',
        });
        expect(
          plById['pl-legacy-same-id']!.songs.map((s) => s.songId).toList(),
          ['pub-1', 'pub-2', 'pub-3'],
        );
        expect(
          localAfter.favourites.map((f) => f.songId).toSet(),
          {'pub-fav-local', 'pub-fav-cloud'},
        );
        expect(
          localAfter.tweaks.map((t) => t.songRef.songId).toSet(),
          {'pub-tweak-local', 'pub-tweak-cloud'},
        );

        // Cloud custom-songs JSON received the full merged custom songs collection.
        final uploadedSongsMap = (jsonDecode(cloudSongsJson) as Map).map(
          (k, v) => MapEntry(k.toString(), v),
        );
        final uploadedSongsSnap = PortableBackupService.mergeCustomSongsPayload(
          UserDataSnapshot(),
          uploadedSongsMap,
        );
        expect(
          uploadedSongsSnap.customSongs.map((s) => s.id).toSet(),
          songsById.keys,
        );

        // Immediate second sync is a clean no-op (no redundant upload on either file).
        final second = await driveClient.syncWithDriveNow(
          backupService: backupService,
        );
        expect(second.upToDate, isTrue);
        expect(second.pulled, isFalse);
        expect(second.pushed, isFalse);
        expect(songsUploadCount, 1);
        expect(settingsUploadCount, 1);
      },
    );

    test(
      'concurrent first-sync creation merges newly appeared remote backup before uploading',
      () async {
        final db = SongbookDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final userStore = DriftUserDataStore(db);
        final kv = InMemorySecureKvStore();
        await kv.write('songbook.drive.access_token', 'tok');
        await kv.write(
          'songbook.drive.expires_at_ms',
          '${DateTime.now().millisecondsSinceEpoch + 3600000}',
        );

        await userStore.upsertCustomSong(
          CustomSong(
            id: 'device-b-song',
            title: 'Device B Song',
            content: '[G]From B',
            updateTimeMs: 1700000002000,
          ),
        );

        final deviceASnap = UserDataSnapshot(
          customSongs: [
            CustomSong(
              id: 'device-a-song',
              title: 'Device A Song',
              content: '[C]From A',
              updateTimeMs: 1700000001000,
            ),
          ],
        );
        var cloudJson = jsonEncode(deviceASnap.toJson());
        var searchCalls = 0;

        final driveDio = Dio();
        driveDio.httpClientAdapter = _MockAdapter((opts) async {
          if (opts.path.contains('/upload/drive/v3/files/backup-race') &&
              opts.method == 'PATCH') {
            cloudJson = opts.data as String;
            return (
              200,
              {
                'id': 'backup-race',
                'name': kDriveBackupFilename,
                'mimeType': 'application/json',
                'md5Checksum': 'md5-race-merged',
              },
            );
          }
          if (opts.path.contains('/drive/v3/files/backup-race') &&
              opts.queryParameters['alt'] == 'media') {
            return (200, cloudJson);
          }
          if (opts.path.contains('/drive/v3/files/backup-race')) {
            return (
              200,
              {
                'id': 'backup-race',
                'name': kDriveBackupFilename,
                'mimeType': 'application/json',
                'md5Checksum': 'md5-race-a',
                'trashed': false,
              },
            );
          }
          if (opts.path.contains('/drive/v3/files') && opts.method == 'GET') {
            final q = (opts.queryParameters['q'] ?? '').toString();
            if (q.contains('vnd.google-apps.folder')) {
              return (
                200,
                {
                  'files': [
                    {'id': 'folder-1', 'name': kDriveFolderName},
                  ],
                },
              );
            }
            searchCalls++;
            // First two searches (tag + folder fallback) see no file yet;
            // pre-upload re-check sees Device A's freshly created backup!
            if (searchCalls <= 2) {
              return (200, {'files': <Object?>[]});
            }
            return (
              200,
              {
                'files': [
                  {
                    'id': 'backup-race',
                    'name': kDriveBackupFilename,
                    'mimeType': 'application/json',
                    'md5Checksum': 'md5-race-a',
                    'trashed': false,
                  },
                ],
              },
            );
          }
          return (404, {'error': 'unexpected ${opts.method} ${opts.path}'});
        });

        final backupService = PortableBackupService(
          userDataStore: userStore,
          catalogStore: DriftCatalogStore(db),
          identityService: DeviceIdentityService(kv),
        );
        final driveClient = DriveBackupClient(
          kv: kv,
          dio: driveDio,
          clientId: 'cid',
        );
        addTearDown(driveClient.dispose);

        final res = await driveClient.syncWithDriveNow(
          backupService: backupService,
        );
        expect(res.pulled, isTrue);
        expect(res.pushed, isTrue);

        final mergedLocal = await userStore.getCustomSongs();
        expect(
          mergedLocal.map((s) => s.id).toSet(),
          {'device-a-song', 'device-b-song'},
        );
        final uploaded = UserDataSnapshot.fromJson(
          (jsonDecode(cloudJson) as Map).map((k, v) => MapEntry(k.toString(), v)),
        );
        expect(
          uploaded.customSongs.map((s) => s.id).toSet(),
          {'device-a-song', 'device-b-song'},
        );
      },
    );

    test(
      'My Songs customSongsOrdering syncs across devices using LWW timestamp and updates sync fingerprint',
      () {
        final olderLocal = UserDataSnapshot(
          settings: AppSettings(
            customSongsOrdering: CustomSongsOrdering.sortByTitle,
          ),
          crossTrackSyncState: CrossTrackSyncState(
            customSongsOrderingUpdatedAtMs: 1700000001000,
          ),
        );
        final newerRemote = UserDataSnapshot(
          settings: AppSettings(
            customSongsOrdering: CustomSongsOrdering.sortByLatest,
          ),
          crossTrackSyncState: CrossTrackSyncState(
            customSongsOrderingUpdatedAtMs: 1700000005000,
          ),
        );

        expect(
          PortableBackupService.computeSyncContentDigest(olderLocal),
          isNot(
            equals(
              PortableBackupService.computeSyncContentDigest(newerRemote),
            ),
          ),
        );

        final mergedToNewer = PortableBackupService.mergeSnapshots(
          olderLocal,
          newerRemote,
        );
        expect(
          mergedToNewer.settings.customSongsOrdering,
          CustomSongsOrdering.sortByLatest,
        );
        expect(
          mergedToNewer.crossTrackSyncState.customSongsOrderingUpdatedAtMs,
          1700000005000,
        );

        // Older remote does NOT overwrite newer local ordering.
        final mergedKeepLocal = PortableBackupService.mergeSnapshots(
          newerRemote,
          olderLocal,
        );
        expect(
          mergedKeepLocal.settings.customSongsOrdering,
          CustomSongsOrdering.sortByLatest,
        );
      },
    );
  });
}
