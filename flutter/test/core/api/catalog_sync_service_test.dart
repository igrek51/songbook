import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:songbook/core/api/api_client.dart';
import 'package:songbook/core/api/catalog_api_client.dart';
import 'package:songbook/core/api/catalog_sync_service.dart';
import 'package:songbook/core/models/models.dart';
import 'package:songbook/core/storage/device_identity_service.dart';
import 'package:songbook/core/storage/drift/drift_catalog_store.dart';
import 'package:songbook/core/storage/drift/drift_user_data_store.dart';
import 'package:songbook/core/storage/drift/songbook_database.dart';
import 'package:songbook/platform/secure_kv.dart';

class _RouterHttpAdapter implements HttpClientAdapter {
  _RouterHttpAdapter(this.handler);

  final ResponseBody Function(RequestOptions options) handler;
  final List<String> visitedPaths = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    visitedPaths.add(options.uri.toString());
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(Object payload, {int statusCode = 200}) {
  return ResponseBody.fromString(
    jsonEncode(payload),
    statusCode,
    headers: const {
      Headers.contentTypeHeader: ['application/json; charset=utf-8'],
    },
  );
}

Map<String, Object?> _songJson({
  required String id,
  required int legacyId,
  required String title,
  required String artistId,
  required String artistName,
}) {
  return {
    'id': id,
    'legacy_id': legacyId,
    'title': title,
    'artists': [
      {'id': artistId, 'name': artistName},
    ],
    'rank': 4.5,
    'metadata': {'tags': ['rock']},
    'default_version_id': 'ver-$id',
    'versions': [
      {
        'id': 'ver-$id',
        'legacy_id': legacyId,
        'version_number': 1,
        'language': 'en',
        'key': 'G',
        'content': '[G]Test lyrics',
        'metadata': {'chords_notation': 3},
      },
    ],
  };
}

void main() {
  late SongbookDatabase db;
  late DriftCatalogStore catalogStore;
  late DriftUserDataStore userStore;
  late DeviceIdentityService identity;

  setUp(() {
    db = SongbookDatabase(NativeDatabase.memory());
    catalogStore = DriftCatalogStore(db);
    userStore = DriftUserDataStore(db);
    identity = DeviceIdentityService(InMemorySecureKvStore());
  });

  tearDown(() async {
    await db.close();
  });

  test('first sync runs paginated snapshot + trailing changes + legacy remap', () async {
    await userStore.setFavourite(
      const SongRef(songId: '653', isCustom: false, legacyPublicId: 653),
      isFavourite: true,
    );

    final adapter = _RouterHttpAdapter((options) {
      final path = options.path;
      final q = options.queryParameters;

      if (path == '/catalog/manifest') {
        return _json({
          'catalog_version': 92,
          'schema_version': 5,
          'revision': 102,
          'song_count': 3,
          'version_count': 3,
          'artist_count': 2,
          'updated_at': '2026-12-12T10:00:00Z',
        });
      }
      if (path == '/catalog/songs') {
        if (q['cursor'] == null) {
          return _json({
            'catalog_version': 92,
            'revision': 100,
            'has_more': true,
            'next_cursor': 'page2',
            'songs': [
              _songJson(
                id: 'uuid-1',
                legacyId: 653,
                title: 'Wish You Were Here',
                artistId: 'art-1',
                artistName: 'Pink Floyd',
              ),
            ],
          });
        }
        return _json({
          'catalog_version': 92,
          'revision': 101,
          'has_more': false,
          'next_cursor': null,
          'songs': [
            _songJson(
              id: 'uuid-2',
              legacyId: 42,
              title: 'Stairway to Heaven',
              artistId: 'art-2',
              artistName: 'Led Zeppelin',
            ),
          ],
        });
      }
      if (path == '/catalog/changes') {
        // Must drain since page-1 snapshot revision (100), catching rev 101..102!
        expect(q['since_revision'], 100);
        return _json({
          'since_revision': 100,
          'next_revision': 102,
          'has_more': false,
          'next_cursor': null,
          'catalog_version': 92,
          'server_time': '2026-12-12T10:00:05Z',
          'events': [
            {
              'revision': 102,
              'type': 'song.upsert',
              'changed_at': '2026-12-12T10:00:02Z',
              'data': _songJson(
                id: 'uuid-3',
                legacyId: 77,
                title: 'Added Mid-Snapshot',
                artistId: 'art-1',
                artistName: 'Pink Floyd',
              ),
            },
          ],
        });
      }
      throw StateError('Unexpected path: $path');
    });

    final syncService = CatalogSyncService(
      api: CatalogApiClient(
        createSongbookDio(
          identityService: identity,
          httpClientAdapter: adapter,
        ),
      ),
      catalogStore: catalogStore,
      userDataStore: userStore,
      snapshotPageSize: 1,
    );

    final result = await syncService.sync();
    expect(result.mode, CatalogSyncMode.fullSnapshot);
    expect(result.syncState.lastRevision, 102);
    expect(result.appliedEventsCount, 1);
    expect(result.remappedLegacyIdsCount, 1);

    final songs = await catalogStore.getAllSongs();
    expect(songs.map((s) => s.id), containsAll(['uuid-1', 'uuid-2', 'uuid-3']));
    expect((await userStore.getFavourites()).single.songId, 'uuid-1');

    // Second sync at same manifest revision short-circuits after manifest only.
    adapter.visitedPaths.clear();
    final upToDate = await syncService.sync();
    expect(upToDate.mode, CatalogSyncMode.upToDate);
    expect(adapter.visitedPaths.length, 1);
  });

  test('incremental multi-page change replay applies upserts, deletes, and version bump', () async {
    await catalogStore.replaceFullCatalog(
      songs: [
        Song.fromJson(
          _songJson(
            id: 'uuid-1',
            legacyId: 1,
            title: 'Old Title',
            artistId: 'art-1',
            artistName: 'Old Artist',
          ),
        ),
        Song.fromJson(
          _songJson(
            id: 'uuid-delete-me',
            legacyId: 2,
            title: 'Soon Deleted',
            artistId: 'art-1',
            artistName: 'Old Artist',
          ),
        ),
      ],
      artists: const [Artist(id: 'art-1', name: 'Old Artist')],
      syncState: const CatalogSyncState(
        catalogVersion: 92,
        schemaVersion: 5,
        lastRevision: 50,
      ),
    );

    final adapter = _RouterHttpAdapter((options) {
      if (options.path == '/catalog/manifest') {
        return _json({
          'catalog_version': 93,
          'schema_version': 5,
          'revision': 54,
          'song_count': 2,
          'version_count': 2,
          'artist_count': 1,
        });
      }
      if (options.path == '/catalog/changes') {
        // since_revision must stay 50 across both cursor pages.
        expect(options.queryParameters['since_revision'], 50);
        if (options.queryParameters['cursor'] == null) {
          return _json({
            'since_revision': 50,
            'next_revision': 52,
            'has_more': true,
            'next_cursor': 'chg-p2',
            'catalog_version': 92,
            'events': [
              {
                'revision': 51,
                'type': 'artist.upsert',
                'changed_at': '2026-12-12T10:01:00Z',
                'data': {'id': 'art-1', 'name': 'Renamed Artist'},
              },
              {
                'revision': 52,
                'type': 'song.upsert',
                'changed_at': '2026-12-12T10:01:01Z',
                'data': _songJson(
                  id: 'uuid-1',
                  legacyId: 1,
                  title: 'Updated Title',
                  artistId: 'art-1',
                  artistName: 'Renamed Artist',
                ),
              },
            ],
          });
        }
        return _json({
          'since_revision': 50,
          'next_revision': 54,
          'has_more': false,
          'next_cursor': null,
          'catalog_version': 93,
          'events': [
            {
              'revision': 53,
              'type': 'song.delete',
              'changed_at': '2026-12-12T10:01:02Z',
              'data': {'id': 'uuid-delete-me'},
            },
            {
              'revision': 54,
              'type': 'catalog.version',
              'changed_at': '2026-12-12T10:01:03Z',
              'data': {'version': 93, 'previous_version': 92},
            },
          ],
        });
      }
      throw StateError('Unexpected path: ${options.path}');
    });

    final syncService = CatalogSyncService(
      api: CatalogApiClient(
        createSongbookDio(
          identityService: identity,
          httpClientAdapter: adapter,
        ),
      ),
      catalogStore: catalogStore,
      userDataStore: userStore,
    );

    final result = await syncService.sync();
    expect(result.mode, CatalogSyncMode.incremental);
    expect(result.appliedEventsCount, 4);
    expect(result.syncState.lastRevision, 54);
    expect(result.syncState.catalogVersion, 93);

    expect(await catalogStore.getSongById('uuid-delete-me'), isNull);
    final updated = await catalogStore.getSongById('uuid-1');
    expect(updated?.title, 'Updated Title');
    expect(updated?.artistsDisplay, 'Renamed Artist');
    expect((await catalogStore.getAllArtists()).single.name, 'Renamed Artist');
  });

  test('recovers from 410 resync_required without deleting custom songs or playlists', () async {
    await userStore.upsertCustomSong(
      CustomSong(id: 'custom-keep', title: 'My Original Song'),
    );
    await userStore.upsertPlaylist(
      Playlist(
        id: 'pl-keep',
        name: 'Keep Me',
        songs: const [SongRef(songId: 'custom-keep', isCustom: true)],
      ),
    );
    await catalogStore.replaceFullCatalog(
      songs: [
        Song.fromJson(
          _songJson(
            id: 'stale-uuid',
            legacyId: 1,
            title: 'Stale',
            artistId: 'art-old',
            artistName: 'Old',
          ),
        ),
      ],
      artists: const [Artist(id: 'art-old', name: 'Old')],
      syncState: const CatalogSyncState(
        catalogVersion: 80,
        schemaVersion: 5,
        lastRevision: 5,
      ),
    );

    final adapter = _RouterHttpAdapter((options) {
      if (options.path == '/catalog/manifest') {
        return _json({
          'catalog_version': 92,
          'schema_version': 5,
          'revision': 500,
          'song_count': 1,
          'version_count': 1,
          'artist_count': 1,
        });
      }
      if (options.path == '/catalog/changes') {
        if (options.queryParameters['since_revision'] == 5) {
          return _json(
            {
              'error': 'Change history pruned',
              'type': 'ResyncRequired',
              'code': 'resync_required',
            },
            statusCode: 410,
          );
        }
        return _json({
          'since_revision': 500,
          'next_revision': 500,
          'has_more': false,
          'next_cursor': null,
          'catalog_version': 92,
          'events': const <Object?>[],
        });
      }
      if (options.path == '/catalog/songs') {
        return _json({
          'catalog_version': 92,
          'revision': 500,
          'has_more': false,
          'next_cursor': null,
          'songs': [
            _songJson(
              id: 'fresh-uuid',
              legacyId: 99,
              title: 'Fresh Song',
              artistId: 'art-fresh',
              artistName: 'Fresh Band',
            ),
          ],
        });
      }
      throw StateError('Unexpected path: ${options.path}');
    });

    final syncService = CatalogSyncService(
      api: CatalogApiClient(
        createSongbookDio(
          identityService: identity,
          httpClientAdapter: adapter,
        ),
      ),
      catalogStore: catalogStore,
      userDataStore: userStore,
    );

    final result = await syncService.sync();
    expect(result.mode, CatalogSyncMode.resyncAfter410);
    expect(result.syncState.lastRevision, 500);
    expect(await catalogStore.getSongById('stale-uuid'), isNull);
    expect((await catalogStore.getSongById('fresh-uuid'))?.title, 'Fresh Song');

    // User data is completely preserved!
    expect((await userStore.getCustomSongs()).single.id, 'custom-keep');
    expect((await userStore.getPlaylists()).single.id, 'pl-keep');
  });
}
