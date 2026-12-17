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

      // Simulated Google Drive cloud state shared by Device 1 and Device 2.
      String? storedDriveJson;
      var driveVersion = 0;
      var uploadCount = 0;
      const backupFileId = 'drive-file-moved-99';

      final driveDio = Dio();
      driveDio.httpClientAdapter = _MockAdapter((opts) async {
        final path = opts.uri.path;
        final q = opts.queryParameters['q']?.toString() ?? '';
        // Direct file metadata or media read
        if (path == '/drive/v3/files/$backupFileId' && opts.method == 'GET') {
          if (opts.queryParameters['alt'] == 'media') {
            return (200, storedDriveJson ?? '');
          }
          if (storedDriveJson == null) return (404, {'error': 'not found'});
          return (200, {
            'id': backupFileId,
            'name': 'Renamed_Backup.json',
            'md5Checksum': 'md5-v$driveVersion',
            'trashed': false,
          });
        }
        // Drive files list query (appProperties or name)
        if (path == '/drive/v3/files' && opts.method == 'GET') {
          if (q.contains(kDriveRoleUnifiedBackup) && storedDriveJson != null) {
            return (200, {
              'files': [
                {
                  'id': backupFileId,
                  'name': 'Renamed_Backup.json',
                  'md5Checksum': 'md5-v$driveVersion',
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
        // Multipart create backup file
        if (path == '/upload/drive/v3/files' && opts.method == 'POST') {
          uploadCount++;
          driveVersion++;
          final rawBody = opts.data.toString();
          final parts = rawBody.split('\r\n\r\n');
          storedDriveJson = parts.last.split('\r\n--songbook_drive_boundary_v2--').first;
          return (200, {
            'id': backupFileId,
            'name': kDriveBackupFilename,
            'md5Checksum': 'md5-v$driveVersion',
          });
        }
        // Media patch existing backup file
        if (path == '/upload/drive/v3/files/$backupFileId' &&
            opts.method == 'PATCH') {
          uploadCount++;
          driveVersion++;
          storedDriveJson = opts.data.toString();
          return (200, {
            'id': backupFileId,
            'name': 'Renamed_Backup.json',
            'md5Checksum': 'md5-v$driveVersion',
          });
        }
        throw StateError('Unexpected Drive call: ${opts.method} ${opts.uri}');
      });

      // Device 1: Sign in via stateless backend OAuth proxy & sync Song 1.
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
      expect(uploadCount, 1);

      // Immediate second sync on Device 1 with no edits must skip upload!
      final res1Again = await client1.syncWithDriveNow(backupService: backup1);
      expect(res1Again.upToDate, isTrue);
      expect(res1Again.pushed, isFalse);
      expect(uploadCount, 1);

      // Device 2 (fresh Web browser): finds moved/renamed file via appProperties,
      // pulls Phone Song, merges its own Web Song, and pushes merged result!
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
      final res2 = await client2.syncWithDriveNow(backupService: backup2);
      expect(res2.pulled, isTrue);
      expect(res2.pushed, isTrue);
      expect(res2.customSongsCount, 2);
      expect((await store2.getCustomSongs()).map((s) => s.id).toSet(), {
        'song-1',
        'song-2',
      });

      // Device 1 syncs again -> immediately receives Web Song without uploading!
      final res1Pull = await client1.syncWithDriveNow(backupService: backup1);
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
  });
}
