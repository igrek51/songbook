import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:songbook/core/models/models.dart';
import 'package:songbook/core/storage/drift/drift_user_data_store.dart';
import 'package:songbook/core/storage/drift/songbook_database.dart';
import 'package:songbook/features/editor/cross_track_service.dart';

class _MockEditorAdapter implements HttpClientAdapter {
  _MockEditorAdapter(this.handler);

  final Future<(int, Map<String, Object?>)> Function(RequestOptions options)
  handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final (status, body) = await handler(options);
    return ResponseBody.fromString(
      jsonEncode(body),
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
  group('reconcileCrossTrack LWW CRDT', () {
    test('resolves newer remote edits, preserves version history, pushes newer local edits, and propagates tombstones', () {
      final localSongs = [
        CustomSong(
          id: 'song-remote-wins',
          title: 'Old Local Title',
          content: '[C]Old local',
          folder: 'Acoustic',
          updateTimeMs: 1000 * 1000,
        ),
        CustomSong(
          id: 'song-local-wins',
          title: 'Fresh Local Title',
          content: '[G]Fresh local',
          updateTimeMs: 3000 * 1000,
        ),
        CustomSong(
          id: 'song-deleted-remotely',
          title: 'To Be Deleted',
          content: '[Am]Bye',
          updateTimeMs: 1000 * 1000,
        ),
        CustomSong(
          id: 'song-local-only',
          title: 'Brand New Local',
          content: '[D]New',
          updateTimeMs: 2500 * 1000,
        ),
      ];

      final remoteSongs = [
        const CrossTrackRemoteSong(
          id: 'song-remote-wins',
          updateTimestampSec: 2000,
          title: 'New Remote Title',
          content: '[C]Updated on web',
          chordsNotationId: 3,
        ),
        const CrossTrackRemoteSong(
          id: 'song-local-wins',
          updateTimestampSec: 1500,
          title: 'Stale Remote Title',
          content: '[G]Stale',
          chordsNotationId: 3,
        ),
        const CrossTrackRemoteSong(
          id: 'song-deleted-locally',
          updateTimestampSec: 1200,
          title: 'Locally Trashed',
          content: '[E]Gone',
          chordsNotationId: 3,
        ),
        const CrossTrackRemoteSong(
          id: 'song-remote-only',
          updateTimestampSec: 2200,
          title: 'Created On Desktop',
          content: '[Em]Desktop',
          chordsNotationId: 3,
        ),
      ];

      final result = reconcileCrossTrack(
        localSongs: localSongs,
        remoteSongs: remoteSongs,
        localTrash: const {'song-deleted-locally': 2500},
        remoteDeleted: const {'song-deleted-remotely': 1800},
      );

      final byId = {for (final s in result.mergedSongs) s.id: s};
      expect(byId.keys, {
        'song-remote-wins',
        'song-local-wins',
        'song-local-only',
        'song-remote-only',
      });
      // Remote winner preserved local folder and snapshotted old version.
      expect(byId['song-remote-wins']!.title, 'New Remote Title');
      expect(byId['song-remote-wins']!.folder, 'Acoustic');
      expect(byId['song-remote-wins']!.versionHistory.single.title, 'Old Local Title');
      // Local winner kept local edits.
      expect(byId['song-local-wins']!.title, 'Fresh Local Title');
      // Remote deletion removed song locally.
      expect(result.deletedIds, {'song-deleted-remotely'});
      // Both tombstones persisted.
      expect(result.nextTrash['song-deleted-locally'], 2500);
      expect(result.nextTrash['song-deleted-remotely'], 1800);
      expect(result.needsPush, isTrue);
    });

    test('triggers push when only artist changes at equal timestamp', () {
      final result = reconcileCrossTrack(
        localSongs: [
          CustomSong(
            id: 'song-1',
            title: 'Same Title',
            artist: 'Corrected Artist',
            content: '[G]Same lyrics',
            updateTimeMs: 2000 * 1000,
          ),
        ],
        remoteSongs: const [
          CrossTrackRemoteSong(
            id: 'song-1',
            updateTimestampSec: 2000,
            title: 'Same Title',
            artist: 'Old Artist',
            content: '[G]Same lyrics',
            chordsNotationId: 3,
          ),
        ],
        localTrash: const {},
        remoteDeleted: const {},
      );

      expect(result.needsPush, isTrue);
      expect(result.pushedCount, 1);
      expect(result.mergedSongs.single.artist, 'Corrected Artist');
    });
  });

  group('CrossTrackService HTTP sync', () {
    test('recreates expired 404 session and pushes local custom songs cleanly', () async {
      final db = SongbookDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final userStore = DriftUserDataStore(db);

      await userStore.upsertCustomSong(
        CustomSong(
          id: 'local-1',
          title: 'Campfire Blues',
          content: '[E]Woke up this morning',
          updateTimeMs: 1700000000000,
          chordsNotation: ChordsNotation.english,
        ),
      );

      String? savedSession = 'expired-session';
      var pushedCount = 0;

      final dio = Dio(BaseOptions(baseUrl: 'https://songbook.igrek.dev/api/v2'));
      dio.httpClientAdapter = _MockEditorAdapter((opts) async {
        if (opts.path == '/editor/session/expired-session/header') {
          return (404, {'code': 'not_found', 'detail': 'Session expired'});
        }
        if (opts.path == '/editor/session' && opts.method == 'POST') {
          return (200, {
            'id': 'fresh-session-123',
            'create_timestamp': 1700000010,
            'update_timestamp': 1700000010,
          });
        }
        if (opts.path == '/editor/session/fresh-session-123/push') {
          final body = opts.data as Map<String, Object?>;
          pushedCount = (body['songs'] as List).length;
          return (200, {'current_hash': 'hash-after-push'});
        }
        throw StateError('Unexpected request: ${opts.method} ${opts.path}');
      });

      final service = CrossTrackService(
        dio: dio,
        userStore: userStore,
        getDeviceId: () async => 'dev-123',
        readSavedSessionId: () async => savedSession,
        writeSavedSessionId: (id) async => savedSession = id,
      );

      final result = await service.syncNow();
      expect(savedSession, 'fresh-session-123');
      expect(pushedCount, 1);
      expect(result.pushedCount, 1);
      expect(
        (await userStore.getCrossTrackSyncState()).lastRemoteHash,
        'hash-after-push',
      );
    });

    test('fetches fresh header session_hash when push returns empty body', () async {
      final db = SongbookDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final userStore = DriftUserDataStore(db);

      await userStore.upsertCustomSong(
        CustomSong(
          id: 'local-2',
          title: 'Acoustic Drift',
          content: '[C]Drifting',
          updateTimeMs: 1700000100000,
          chordsNotation: ChordsNotation.english,
        ),
      );

      String? savedSession = 'sess-1';
      var headerCalls = 0;

      final dio = Dio(BaseOptions(baseUrl: 'https://songbook.igrek.dev/api/v2'));
      dio.httpClientAdapter = _MockEditorAdapter((opts) async {
        if (opts.path == '/editor/session/sess-1/header') {
          headerCalls++;
          return (200, {
            'session_id': 'sess-1',
            'session_hash': headerCalls == 1 ? 'hash-before' : 'hash-from-header',
            'deleted_songs': <Object?>[],
          });
        }
        if (opts.path == '/editor/session/sess-1' && opts.method == 'GET') {
          return (200, {
            'id': 'sess-1',
            'current_hash': 'hash-before',
            'songs': <Object?>[],
          });
        }
        if (opts.path == '/editor/session/sess-1/push') {
          return (200, const <String, Object?>{});
        }
        throw StateError('Unexpected request: ${opts.method} ${opts.path}');
      });

      final service = CrossTrackService(
        dio: dio,
        userStore: userStore,
        getDeviceId: () async => 'dev-123',
        readSavedSessionId: () async => savedSession,
        writeSavedSessionId: (id) async => savedSession = id,
      );

      final result = await service.syncNow();
      expect(result.pushedCount, 1);
      expect(headerCalls, 2);
      expect(
        (await userStore.getCrossTrackSyncState()).lastRemoteHash,
        'hash-from-header',
      );
    });
  });
}
