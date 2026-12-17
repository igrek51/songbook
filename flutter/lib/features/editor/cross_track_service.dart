import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/api/api_providers.dart';
import '../../core/models/models.dart';
import '../../core/storage/storage_providers.dart';
import '../../core/storage/user_data_store.dart';

const String _crossTrackSessionKey = 'crosstrack_session_id';

/// Single custom song representation used by `/api/v2/editor` (integer Unix seconds).
@immutable
class CrossTrackRemoteSong {
  const CrossTrackRemoteSong({
    required this.id,
    required this.updateTimestampSec,
    required this.title,
    this.artist,
    required this.content,
    this.chordsNotationId,
  });

  final String id;
  final int updateTimestampSec;
  final String title;
  final String? artist;
  final String content;
  final int? chordsNotationId;

  factory CrossTrackRemoteSong.fromJson(Map<String, Object?> json) {
    return CrossTrackRemoteSong(
      id: (json['id'] ?? '').toString(),
      updateTimestampSec: (json['update_timestamp'] as num?)?.toInt() ?? 0,
      title: (json['title'] as String?) ?? '',
      artist: json['artist'] as String?,
      content: (json['content'] as String?) ?? '',
      chordsNotationId: (json['chords_notation_id'] as num?)?.toInt(),
    );
  }

  factory CrossTrackRemoteSong.fromCustomSong(CustomSong song) {
    return CrossTrackRemoteSong(
      id: song.id,
      updateTimestampSec: song.updateTimeMs ~/ 1000,
      title: song.title,
      artist: song.artist,
      content: song.content,
      chordsNotationId: song.chordsNotation?.id ?? ChordsNotation.english.id,
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'update_timestamp': updateTimestampSec,
    'title': title,
    if (artist != null && artist!.isNotEmpty) 'artist': artist,
    'content': content,
    if (chordsNotationId != null) 'chords_notation_id': chordsNotationId,
  };
}

@immutable
class CrossTrackSessionHeader {
  const CrossTrackSessionHeader({
    required this.sessionId,
    required this.sessionHash,
    this.songUpdateTimestamps = const {},
    this.deletedSongs = const {},
  });

  final String sessionId;
  final String sessionHash;
  final Map<String, int> songUpdateTimestamps;
  final Map<String, int> deletedSongs;

  factory CrossTrackSessionHeader.fromJson(Map<String, Object?> json) {
    final headers = (json['song_headers'] as List<Object?>?) ?? const [];
    final deleted = (json['deleted_songs'] as List<Object?>?) ?? const [];
    return CrossTrackSessionHeader(
      sessionId: (json['session_id'] ?? '').toString(),
      sessionHash: (json['session_hash'] as String?) ?? '',
      songUpdateTimestamps: {
        for (final item in headers)
          if (item is Map && item['song_id'] != null)
            item['song_id'].toString():
                (item['update_timestamp'] as num?)?.toInt() ?? 0,
      },
      deletedSongs: {
        for (final item in deleted)
          if (item is Map && item['song_id'] != null)
            item['song_id'].toString():
                (item['delete_timestamp'] as num?)?.toInt() ?? 0,
      },
    );
  }
}

@immutable
class CrossTrackSessionPayload {
  const CrossTrackSessionPayload({
    required this.id,
    required this.currentHash,
    required this.songs,
  });

  final String id;
  final String currentHash;
  final List<CrossTrackRemoteSong> songs;

  factory CrossTrackSessionPayload.fromJson(Map<String, Object?> json) {
    final rawSongs = (json['songs'] as List<Object?>?) ?? const [];
    return CrossTrackSessionPayload(
      id: (json['id'] ?? '').toString(),
      currentHash: (json['current_hash'] as String?) ?? '',
      songs: [
        for (final item in rawSongs)
          if (item is Map)
            CrossTrackRemoteSong.fromJson(
              item.map((k, v) => MapEntry(k.toString(), v)),
            ),
      ],
    );
  }
}

/// Output of deterministic Last-Write-Wins CRDT reconciliation between local
/// custom songs/tombstones and a remote `/api/v2/editor` session.
@immutable
class CrossTrackReconciliation {
  const CrossTrackReconciliation({
    required this.mergedSongs,
    required this.deletedIds,
    required this.nextTrash,
    required this.pulledCount,
    required this.pushedCount,
    required this.needsPush,
  });

  final List<CustomSong> mergedSongs;
  final Set<String> deletedIds;
  final Map<String, int> nextTrash;
  final int pulledCount;
  final int pushedCount;
  final bool needsPush;
}

/// Pure LWW CRDT reconciliation for CrossTrack custom songs & tombstones.
CrossTrackReconciliation reconcileCrossTrack({
  required List<CustomSong> localSongs,
  required List<CrossTrackRemoteSong> remoteSongs,
  Map<String, int> localTrash = const {},
  Map<String, int> remoteDeleted = const {},
  int maxSnapshots = 10,
}) {
  final localById = {for (final s in localSongs) s.id: s};
  final remoteById = {for (final s in remoteSongs) s.id: s};
  final allIds = <String>{
    ...localById.keys,
    ...remoteById.keys,
    ...localTrash.keys,
    ...remoteDeleted.keys,
  };

  final merged = <CustomSong>[];
  final deletedIds = <String>{};
  final nextTrash = <String, int>{};
  var pulled = 0;
  var pushed = 0;
  var needsPush = false;

  int toSec(int ts) => ts <= 0 ? -1 : (ts >= 1000000000000 ? ts ~/ 1000 : ts);

  for (final id in allIds) {
    final local = localById[id];
    final remote = remoteById[id];
    final localDelRaw = localTrash[id];
    final remoteDelRaw = remoteDeleted[id];

    final localAliveTs = local != null ? local.updateTimeMs ~/ 1000 : -1;
    final remoteAliveTs = remote != null ? remote.updateTimestampSec : -1;
    final localDelSec = localDelRaw != null ? toSec(localDelRaw) : -1;
    final remoteDelSec = remoteDelRaw != null ? toSec(remoteDelRaw) : -1;
    final bestDelTs = localDelSec >= remoteDelSec ? localDelSec : remoteDelSec;

    final bestAliveTs =
        localAliveTs >= remoteAliveTs ? localAliveTs : remoteAliveTs;

    if (bestDelTs >= 0 && bestDelTs >= bestAliveTs) {
      // Deletion wins (LWW, including same-second delete ties).
      nextTrash[id] = localDelSec >= remoteDelSec && localDelRaw != null
          ? localDelRaw
          : (remoteDelRaw ?? bestDelTs);
      if (local != null) deletedIds.add(id);
      if (remote != null) needsPush = true;
      continue;
    }

    if (local == null && remote != null) {
      // New song pulled from remote.
      final tsMs = remote.updateTimestampSec * 1000;
      merged.add(
        CustomSong(
          id: remote.id,
          title: remote.title,
          artist: remote.artist,
          content: remote.content,
          createTimeMs: tsMs,
          updateTimeMs: tsMs,
          chordsNotation:
              ChordsNotation.fromId(remote.chordsNotationId) ??
              ChordsNotation.english,
        ),
      );
      pulled++;
      continue;
    }

    if (local != null && remote == null) {
      // Local-only song to push.
      merged.add(local);
      pushed++;
      needsPush = true;
      continue;
    }

    if (local != null && remote != null) {
      if (remoteAliveTs > localAliveTs) {
        // Remote edit is newer -> pull and snapshot previous local version if changed.
        final contentChanged =
            local.content != remote.content || local.title != remote.title;
        final history = List<CustomSongSnapshot>.of(local.versionHistory);
        if (contentChanged) {
          history.insert(
            0,
            CustomSongSnapshot(
              savedAtMs: local.updateTimeMs,
              title: local.title,
              artist: local.artist,
              content: local.content,
              chordsNotation: local.chordsNotation,
              metadata: local.metadata,
            ),
          );
          if (history.length > maxSnapshots) {
            history.removeRange(maxSnapshots, history.length);
          }
        }
        merged.add(
          local.copyWith(
            title: remote.title,
            artist: remote.artist,
            clearArtist: remote.artist == null || remote.artist!.isEmpty,
            content: remote.content,
            updateTimeMs: remote.updateTimestampSec * 1000,
            chordsNotation:
                ChordsNotation.fromId(remote.chordsNotationId) ??
                local.chordsNotation,
            versionHistory: history,
          ),
        );
        pulled++;
      } else {
        // Local is newer or equal -> keep local and push if strictly newer or content differs.
        merged.add(local);
        if (localAliveTs > remoteAliveTs ||
            local.content != remote.content ||
            local.title != remote.title ||
            (local.artist ?? '').trim() != (remote.artist ?? '').trim()) {
          pushed++;
          needsPush = true;
        }
      }
    }
  }

  return CrossTrackReconciliation(
    mergedSongs: merged,
    deletedIds: deletedIds,
    nextTrash: nextTrash,
    pulledCount: pulled,
    pushedCount: pushed,
    needsPush: needsPush,
  );
}

/// API v2 `/api/v2/editor` client and LWW CRDT sync coordinator for CrossTrack.
class CrossTrackService {
  CrossTrackService({
    required this.dio,
    required this.userStore,
    required this.getDeviceId,
    required this.readSavedSessionId,
    required this.writeSavedSessionId,
  });

  final Dio dio;
  final UserDataStore userStore;
  final Future<String> Function() getDeviceId;
  final Future<String?> Function() readSavedSessionId;
  final Future<void> Function(String? sessionId) writeSavedSessionId;

  DateTime? _lastAutoSyncAt;
  bool _autoSyncInFlight = false;
  Future<CrossTrackReconciliation>? _inFlightSync;
  static const _uuid = Uuid();

  static String normalizeSessionInput(String raw) {
    final trimmed = raw.trim();
    final parsed = Uri.tryParse(trimmed);
    if (parsed != null) {
      final qp = parsed.queryParameters['crosstrack']?.trim();
      if (qp != null && qp.isNotEmpty) return qp;
      if (parsed.fragment.isNotEmpty) {
        final fragUri = Uri.tryParse(
          'https://songbook.igrek.dev${parsed.fragment.startsWith('/') ? parsed.fragment : '/${parsed.fragment}'}',
        );
        final fragQp = fragUri?.queryParameters['crosstrack']?.trim();
        if (fragQp != null && fragQp.isNotEmpty) return fragQp;
      }
    }
    return trimmed;
  }

  Map<String, Object?> _asMap(Object? data) {
    if (data is Map) {
      return data.map((k, v) => MapEntry(k.toString(), v));
    }
    return const {};
  }

  Future<String?> getActiveSessionId() => readSavedSessionId();

  Future<String> createOrReuseSession() async {
    // Use an ephemeral guest session UUID rather than exposing the device's
    // permanent `X-Songbook-Device-Id` inside shareable CrossTrack links.
    final guestSessionSeed = _uuid.v4().replaceAll('-', '').toLowerCase();
    final data = await runApiRequest(() async {
      final resp = await dio.post<Object?>(
        '/editor/session',
        data: {'device_id': guestSessionSeed},
      );
      return _asMap(resp.data);
    });
    final sessionId = (data['id'] ?? guestSessionSeed).toString();
    await writeSavedSessionId(sessionId);
    return sessionId;
  }

  Future<void> joinSession(String sessionId) async {
    final clean = normalizeSessionInput(sessionId);
    if (clean.isEmpty) return;
    await writeSavedSessionId(clean);
  }

  Future<void> leaveSession() async {
    await writeSavedSessionId(null);
  }

  Future<CrossTrackSessionHeader> fetchHeader(String sessionId) async {
    final encoded = Uri.encodeComponent(sessionId);
    final data = await runApiRequest(() async {
      final resp = await dio.get<Object?>('/editor/session/$encoded/header');
      return _asMap(resp.data);
    });
    return CrossTrackSessionHeader.fromJson(data);
  }

  Future<CrossTrackSessionPayload> fetchSession(String sessionId) async {
    final encoded = Uri.encodeComponent(sessionId);
    final data = await runApiRequest(() async {
      final resp = await dio.get<Object?>('/editor/session/$encoded');
      return _asMap(resp.data);
    });
    return CrossTrackSessionPayload.fromJson(data);
  }

  Future<CrossTrackReconciliation> syncNow({
    String? explicitSessionId,
    bool recreateOnNotFound = true,
  }) async {
    final existing = _inFlightSync;
    if (existing != null) {
      try {
        await existing;
      } catch (_) {}
    }
    final future = _runSyncNow(
      explicitSessionId: explicitSessionId,
      recreateOnNotFound: recreateOnNotFound,
    );
    _inFlightSync = future;
    try {
      return await future;
    } finally {
      if (identical(_inFlightSync, future)) {
        _inFlightSync = null;
      }
    }
  }

  Future<CrossTrackReconciliation> _runSyncNow({
    String? explicitSessionId,
    required bool recreateOnNotFound,
  }) async {
    var sessionId = explicitSessionId != null
        ? normalizeSessionInput(explicitSessionId)
        : await readSavedSessionId();
    sessionId ??= await createOrReuseSession();

    CrossTrackSessionHeader header;
    CrossTrackSessionPayload payload;
    try {
      header = await fetchHeader(sessionId);
      payload = await fetchSession(sessionId);
    } on ApiException catch (e) {
      if (e.statusCode == 404 && recreateOnNotFound) {
        // Session expired (>24h) -> recreate fresh session and push local songs.
        sessionId = await createOrReuseSession();
        header = CrossTrackSessionHeader(sessionId: sessionId, sessionHash: '');
        payload = CrossTrackSessionPayload(
          id: sessionId,
          currentHash: '',
          songs: const [],
        );
      } else {
        rethrow;
      }
    }

    final localSongs = await userStore.getCustomSongs();
    final syncState = await userStore.getCrossTrackSyncState();

    final reconciliation = reconcileCrossTrack(
      localSongs: localSongs,
      remoteSongs: payload.songs,
      localTrash: syncState.localTrash,
      remoteDeleted: header.deletedSongs,
    );

    // Apply deletions and pulled updates to local Drift store.
    for (final deletedId in reconciliation.deletedIds) {
      await userStore.deleteCustomSong(deletedId);
    }
    for (final song in reconciliation.mergedSongs) {
      await userStore.upsertCustomSong(song);
    }

    // Push reconciled alive set back if local changes or local tombstones need propagation.
    var latestHash = payload.currentHash;
    if (reconciliation.needsPush) {
      final encoded = Uri.encodeComponent(sessionId);
      final pushResp = await runApiRequest(() async {
        final resp = await dio.post<Object?>(
          '/editor/session/$encoded/push',
          data: {
            'songs': [
              for (final s in reconciliation.mergedSongs)
                CrossTrackRemoteSong.fromCustomSong(s).toJson(),
            ],
          },
        );
        return _asMap(resp.data);
      });
      latestHash = (pushResp['current_hash'] as String?) ?? '';
      if (latestHash.isEmpty) {
        try {
          final freshHeader = await fetchHeader(sessionId);
          latestHash = freshHeader.sessionHash;
        } catch (_) {
          latestHash = payload.currentHash;
        }
      }
    }

    // Preserve playlists, favourites, tweaks, and folder tombstones/timestamps.
    final latestSyncState = await userStore.getCrossTrackSyncState();
    await userStore.saveCrossTrackSyncState(
      latestSyncState.copyWith(
        lastLocalHash: latestHash,
        lastRemoteHash: latestHash,
        localIdToRemoteMap: {
          for (final s in reconciliation.mergedSongs) s.id: s.id,
        },
        localTrash: reconciliation.nextTrash,
      ),
    );

    return reconciliation;
  }

  /// Runs a throttled background CrossTrack sync when an active session exists
  /// and `keepCustomSongsInSync` is enabled. Never throws.
  Future<CrossTrackReconciliation?> syncIfAutoEnabled({
    required bool keepInSync,
    Duration throttle = const Duration(seconds: 10),
    bool ignoreThrottle = false,
  }) async {
    if (!keepInSync || _autoSyncInFlight) return null;
    final sessionId = await readSavedSessionId();
    if (sessionId == null || sessionId.trim().isEmpty) return null;
    final now = DateTime.now();
    if (!ignoreThrottle &&
        _lastAutoSyncAt != null &&
        now.difference(_lastAutoSyncAt!) < throttle) {
      return null;
    }
    _autoSyncInFlight = true;
    _lastAutoSyncAt = now;
    try {
      return await syncNow(explicitSessionId: sessionId);
    } catch (_) {
      return null;
    } finally {
      _autoSyncInFlight = false;
    }
  }
}

final crossTrackServiceProvider = Provider<CrossTrackService>((ref) {
  final dio = ref.watch(songbookDioProvider);
  final userStore = ref.watch(userDataStoreProvider);
  final identity = ref.watch(deviceIdentityServiceProvider);
  final kv = ref.watch(secureKvStoreProvider);

  return CrossTrackService(
    dio: dio,
    userStore: userStore,
    getDeviceId: identity.getOrCreateDeviceId,
    readSavedSessionId: () => kv.read(_crossTrackSessionKey),
    writeSavedSessionId: (id) async {
      if (id == null || id.isEmpty) {
        await kv.delete(_crossTrackSessionKey);
      } else {
        await kv.write(_crossTrackSessionKey, id);
      }
    },
  );
});
