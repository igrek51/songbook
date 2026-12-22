import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_providers.dart';
import '../../core/models/models.dart';
import '../../core/storage/catalog_store.dart';
import '../../core/storage/device_identity_service.dart';
import '../../core/storage/migration/legacy_v1_migrator.dart';
import '../../core/storage/storage_providers.dart';
import '../../core/storage/user_data_store.dart';
import '../../platform/secure_kv.dart';

/// Build-time OAuth 2.0 client ID for optional 1-tap Google Drive sync.
/// When empty (for example in unsigned F-Droid builds), Drive UI stays hidden.
const String kGoogleDriveClientId = String.fromEnvironment(
  'GOOGLE_DRIVE_CLIENT_ID',
);

const String kGoogleDriveScope = 'https://www.googleapis.com/auth/drive.file';
const String kDriveFolderName = 'Songbook';
const String kDriveBackupFilename = 'songbook-backup-v2.json';
const String kDriveCustomSongsFilename = 'songbook-custom-songs.json';
const String kDriveSettingsFilename = 'songbook-settings.json';
const String kDriveRoleFolder = 'root_folder';
const String kDriveRoleUnifiedBackup = 'unified_backup';
const String kDriveRoleCustomSongs = 'custom_songs_sync';
const String kDriveRoleSettingsBackup = 'settings_backup';

enum DriveSyncScope { customSongs, settings, all }

@immutable
class DriveSyncResult {
  const DriveSyncResult({
    required this.pulled,
    required this.pushed,
    required this.customSongsCount,
    this.deletedSongsCount = 0,
    this.upToDate = false,
    this.syncedCustomSongs = true,
    this.syncedSettings = true,
  });

  final bool pulled;
  final bool pushed;
  final int customSongsCount;
  final int deletedSongsCount;
  final bool upToDate;
  final bool syncedCustomSongs;
  final bool syncedSettings;
}

@immutable
class BackupImportReport {
  const BackupImportReport({
    required this.customSongsCount,
    required this.playlistsCount,
    required this.favouritesCount,
    required this.tweaksCount,
    this.remappedLegacyCount = 0,
    this.warnings = const [],
  });

  final int customSongsCount;
  final int playlistsCount;
  final int favouritesCount;
  final int tweaksCount;
  final int remappedLegacyCount;
  final List<String> warnings;
}

/// Handles portable v2 JSON backup export/import (with LWW merge) and Android
/// v1 `.bak` composite backup migration with legacy song ID remapping.
class PortableBackupService {
  PortableBackupService({
    required this.userDataStore,
    required this.catalogStore,
    required this.identityService,
    LegacyV1Migrator? migrator,
  }) : _migrator = migrator ?? LegacyV1Migrator();

  final UserDataStore userDataStore;
  final CatalogStore catalogStore;
  final DeviceIdentityService identityService;
  final LegacyV1Migrator _migrator;

  Future<String> exportPortableBackupJson() async {
    final snapshot = await userDataStore.exportSnapshot();
    final payload = <String, Object?>{
      ...snapshot.toJson(),
      'app_version': '2.0.0',
      'exported_at': DateTime.now().toUtc().toIso8601String(),
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  static const Set<String> _recognizedV2Keys = {
    'schema_version',
    'custom_songs',
    'playlists',
    'favourites',
    'history',
    'tweaks',
    'settings',
    'cross_track_sync_state',
  };

  Future<BackupImportReport> importPortableBackupJson(
    String rawJson, {
    bool merge = true,
  }) async {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map) {
      throw const FormatException('Backup file must be a JSON object.');
    }
    final map = decoded.map((k, v) => MapEntry(k.toString(), v));
    final hasRecognizedKey = _recognizedV2Keys.any(map.containsKey);
    if (!hasRecognizedKey) {
      throw const FormatException(
        'Unrecognized backup format: expected Songbook v2 JSON backup.',
      );
    }
    for (final listKey in const [
      'custom_songs',
      'playlists',
      'favourites',
      'history',
      'tweaks',
    ]) {
      if (map[listKey] != null && map[listKey] is! List) {
        throw FormatException('Invalid "$listKey" section in backup file.');
      }
    }
    final incoming = UserDataSnapshot.fromJson(map);
    final preRemapped = await _remapSnapshotLegacyIds(incoming);
    final report = await _applySnapshot(preRemapped.snapshot, merge: merge);
    final postRemapped = await _remapLegacyIds();
    return BackupImportReport(
      customSongsCount: report.customSongsCount,
      playlistsCount: report.playlistsCount,
      favouritesCount: report.favouritesCount,
      tweaksCount: report.tweaksCount,
      remappedLegacyCount: preRemapped.remappedCount + postRemapped,
      warnings: report.warnings,
    );
  }

  Future<BackupImportReport> importLegacyV1Backup(
    String compositeBackupJson, {
    String? deviceFileJson,
    bool merge = true,
  }) async {
    final result = _migrator.migrateFromCompositeBackup(
      compositeBackupJson,
      deviceFileJson: deviceFileJson,
    );
    final preRemapped = await _remapSnapshotLegacyIds(result.snapshot);
    final report = await _applySnapshot(
      preRemapped.snapshot,
      merge: merge,
      warnings: result.report.warnings,
    );
    if (result.migratedDeviceId != null &&
        result.migratedDeviceId!.isNotEmpty) {
      await identityService.setDeviceId(result.migratedDeviceId!);
    }
    final postRemapped = await _remapLegacyIds();
    return BackupImportReport(
      customSongsCount: report.customSongsCount,
      playlistsCount: report.playlistsCount,
      favouritesCount: report.favouritesCount,
      tweaksCount: report.tweaksCount,
      remappedLegacyCount: preRemapped.remappedCount + postRemapped,
      warnings: report.warnings,
    );
  }

  Future<({UserDataSnapshot snapshot, int remappedCount})>
  _remapSnapshotLegacyIds(UserDataSnapshot snapshot) async {
    final legacyMap = await catalogStore.getLegacyIdToUuidMap();
    if (legacyMap.isEmpty) return (snapshot: snapshot, remappedCount: 0);
    var count = 0;

    SongRef remapRef(SongRef ref) {
      if (!ref.needsLegacyRemap) return ref;
      final uuid = legacyMap[ref.legacyPublicId!];
      if (uuid == null) return ref;
      count++;
      return ref.resolveToPublicUuid(uuid);
    }

    final mappedSongs = [
      for (final song in snapshot.customSongs)
        if (song.originalSongId == null &&
            song.originalSongLegacyId != null &&
            legacyMap[song.originalSongLegacyId!] != null)
          (() {
            count++;
            return song.copyWith(
              originalSongId: legacyMap[song.originalSongLegacyId!],
            );
          })()
        else
          song,
    ];
    final seenFavs = <String>{};
    final mappedFavs = <SongRef>[];
    for (final fav in snapshot.favourites) {
      final m = remapRef(fav);
      if (seenFavs.add(m.storageKey)) mappedFavs.add(m);
    }
    final mappedPlaylists = [
      for (final pl in snapshot.playlists)
        (() {
          final seen = <String>{};
          final songs = <SongRef>[];
          for (final ref in pl.songs) {
            final m = remapRef(ref);
            if (seen.add(m.storageKey)) songs.add(m);
          }
          return pl.copyWith(songs: songs);
        })(),
    ];
    final historyByKey = <String, HistoryEntry>{};
    for (final entry in snapshot.history) {
      if (entry.isArtist) {
        final prev = historyByKey[entry.storageKey];
        if (prev == null || entry.timestampMs > prev.timestampMs) {
          historyByKey[entry.storageKey] = entry;
        }
        continue;
      }
      final m = remapRef(entry.songRef);
      final next = HistoryEntry(songRef: m, timestampMs: entry.timestampMs);
      final prev = historyByKey[next.storageKey];
      if (prev == null || next.timestampMs > prev.timestampMs) {
        historyByKey[next.storageKey] = next;
      }
    }
    final tweaksByKey = <String, SongTweak>{};
    for (final tweak in snapshot.tweaks) {
      final m = remapRef(tweak.songRef);
      tweaksByKey[m.storageKey] = tweak.copyWith(songRef: m);
    }

    return (
      snapshot: UserDataSnapshot(
        schemaVersion: snapshot.schemaVersion,
        customSongs: mappedSongs,
        crossTrackSyncState: snapshot.crossTrackSyncState,
        favourites: mappedFavs,
        playlists: mappedPlaylists,
        history: historyByKey.values.toList(growable: false),
        tweaks: tweaksByKey.values.toList(growable: false),
        settings: snapshot.settings,
      ),
      remappedCount: count,
    );
  }

  Future<BackupImportReport> _applySnapshot(
    UserDataSnapshot incoming, {
    required bool merge,
    List<String> warnings = const [],
  }) async {
    if (!merge) {
      await userDataStore.importSnapshot(incoming, replace: true);
      return BackupImportReport(
        customSongsCount: incoming.customSongs.length,
        playlistsCount: incoming.playlists.length,
        favouritesCount: incoming.favourites.length,
        tweaksCount: incoming.tweaks.length,
        warnings: warnings,
      );
    }

    final existing = await userDataStore.exportSnapshot();
    final merged = mergeSnapshots(existing, incoming);
    await userDataStore.importSnapshot(merged, replace: true);
    return BackupImportReport(
      customSongsCount: incoming.customSongs.length,
      playlistsCount: incoming.playlists.length,
      favouritesCount: incoming.favourites.length,
      tweaksCount: incoming.tweaks.length,
      warnings: warnings,
    );
  }

  Future<int> _remapLegacyIds() async {
    final songs = await catalogStore.getAllSongs();
    final legacyMap = <int, String>{
      for (final song in songs)
        if (song.legacyId != null) song.legacyId!: song.id,
    };
    if (legacyMap.isEmpty) return 0;
    return userDataStore.remapLegacyPublicSongIds(legacyMap);
  }

  /// Last-Write-Wins per-item CRDT merge of [incoming] on top of [existing],
  /// honoring deletion tombstones for custom songs, playlists, favourites,
  /// tweaks, and folders, and automatically snapshotting overwritten local
  /// edits into version history.
  static UserDataSnapshot mergeSnapshots(
    UserDataSnapshot existing,
    UserDataSnapshot incoming, {
    int maxSnapshots = 10,
  }) {
    int tombstoneToMs(int ts) =>
        ts <= 0 ? 0 : (ts < 100000000000 ? ts * 1000 : ts);

    Map<String, int> mergeTombstoneMaps(
      Map<String, int> a,
      Map<String, int> b,
    ) {
      final out = Map<String, int>.of(a);
      for (final e in b.entries) {
        final prev = out[e.key];
        if (prev == null || tombstoneToMs(e.value) > tombstoneToMs(prev)) {
          out[e.key] = e.value;
        }
      }
      return out;
    }

    Map<String, int> mergeMsMaps(
      Map<String, int> a,
      Map<String, int> b,
    ) {
      final out = Map<String, int>.of(a);
      for (final e in b.entries) {
        final prev = out[e.key] ?? 0;
        if (e.value > prev) out[e.key] = e.value;
      }
      return out;
    }

    final localSongsById = <String, CustomSong>{
      for (final song in existing.customSongs) song.id: song,
    };
    final remoteSongsById = <String, CustomSong>{
      for (final song in incoming.customSongs) song.id: song,
    };

    final localTrash = existing.crossTrackSyncState.localTrash;
    final remoteTrash = incoming.crossTrackSyncState.localTrash;
    final allSongIds = <String>{
      ...localSongsById.keys,
      ...remoteSongsById.keys,
      ...localTrash.keys,
      ...remoteTrash.keys,
    };

    final mergedSongs = <CustomSong>[];
    final mergedTrash = <String, int>{};

    for (final id in allSongIds) {
      final local = localSongsById[id];
      final remote = remoteSongsById[id];
      final localDelRaw = localTrash[id];
      final remoteDelRaw = remoteTrash[id];
      final localDelMs = tombstoneToMs(localDelRaw ?? 0);
      final remoteDelMs = tombstoneToMs(remoteDelRaw ?? 0);
      final maxDelMs = localDelMs >= remoteDelMs ? localDelMs : remoteDelMs;

      final localAliveMs = local?.updateTimeMs ?? 0;
      final remoteAliveMs = remote?.updateTimeMs ?? 0;
      final maxAliveMs =
          localAliveMs >= remoteAliveMs ? localAliveMs : remoteAliveMs;

      if (maxDelMs > 0 && maxDelMs >= maxAliveMs) {
        mergedTrash[id] = localDelMs >= remoteDelMs && localDelRaw != null
            ? localDelRaw
            : (remoteDelRaw ?? maxDelMs);
        continue;
      }

      if (local != null && remote == null) {
        mergedSongs.add(local);
      } else if (remote != null && local == null) {
        mergedSongs.add(remote);
      } else if (local != null && remote != null) {
        final remoteWins = remoteAliveMs > localAliveMs;
        final isTie = remoteAliveMs == localAliveMs;
        final winner = remoteWins ? remote : local;
        final loser = remoteWins ? local : remote;
        final contentDiffers =
            local.content != remote.content ||
            local.title != remote.title ||
            (local.artist ?? '').trim() != (remote.artist ?? '').trim();

        final mergedHistory = _mergeSongVersionHistories(
          winner: winner,
          loser: loser,
          snapshotLoser: contentDiffers,
          maxSnapshots: maxSnapshots,
        );

        var resolved = winner.copyWith(versionHistory: mergedHistory);
        if (isTie) {
          final mergedFolder =
              (local.folder != null && local.folder!.trim().isNotEmpty)
              ? local.folder
              : remote.folder;
          if (mergedFolder != resolved.folder) {
            resolved = resolved.copyWith(folder: mergedFolder);
          }
        }
        mergedSongs.add(resolved);
      }
    }
    mergedSongs.sort((a, b) => a.id.compareTo(b.id));

    // LWW tombstone-aware favourites merge (newer re-favourite beats older tombstone).
    final mergedDeletedFavs = mergeTombstoneMaps(
      existing.crossTrackSyncState.deletedFavourites,
      incoming.crossTrackSyncState.deletedFavourites,
    );
    final mergedFavUpdatedAt = mergeMsMaps(
      existing.crossTrackSyncState.favouriteUpdatedAtMs,
      incoming.crossTrackSyncState.favouriteUpdatedAtMs,
    );
    final favByKey = <String, SongRef>{
      for (final ref in incoming.favourites) ref.storageKey: ref,
      for (final ref in existing.favourites) ref.storageKey: ref,
    };
    for (final key in mergedDeletedFavs.keys.toList()) {
      final delMs = tombstoneToMs(mergedDeletedFavs[key] ?? 0);
      final addedMs = mergedFavUpdatedAt[key] ?? 0;
      if (addedMs > delMs && favByKey.containsKey(key)) {
        mergedDeletedFavs.remove(key);
      } else if (delMs > 0) {
        favByKey.remove(key);
      }
    }

    // LWW tombstone-aware playlists merge (local wins ties; newer edit wins).
    final mergedDeletedPlaylists = mergeTombstoneMaps(
      existing.crossTrackSyncState.deletedPlaylists,
      incoming.crossTrackSyncState.deletedPlaylists,
    );
    final localPlTs = existing.crossTrackSyncState.playlistUpdatedAtMs;
    final remotePlTs = incoming.crossTrackSyncState.playlistUpdatedAtMs;
    final mergedPlUpdatedAt = mergeMsMaps(localPlTs, remotePlTs);
    final localPlById = <String, Playlist>{
      for (final pl in existing.playlists) pl.id: pl,
    };
    final remotePlById = <String, Playlist>{
      for (final pl in incoming.playlists) pl.id: pl,
    };
    final allPlaylistIds = <String>{
      ...localPlById.keys,
      ...remotePlById.keys,
    };
    final playlistsById = <String, Playlist>{};
    for (final pid in allPlaylistIds) {
      final localPl = localPlById[pid];
      final remotePl = remotePlById[pid];
      final lTs = localPlTs[pid] ?? 0;
      final rTs = remotePlTs[pid] ?? 0;
      final maxAliveTs = lTs >= rTs ? lTs : rTs;
      final delMs = tombstoneToMs(mergedDeletedPlaylists[pid] ?? 0);
      if (delMs > 0 && delMs >= maxAliveTs) {
        continue;
      }
      if (maxAliveTs > delMs) {
        mergedDeletedPlaylists.remove(pid);
      }
      if (localPl != null && remotePl == null) {
        playlistsById[pid] = localPl;
      } else if (remotePl != null && localPl == null) {
        playlistsById[pid] = remotePl;
      } else if (localPl != null && remotePl != null) {
        if (rTs > lTs) {
          playlistsById[pid] = remotePl;
        } else if (lTs > rTs) {
          playlistsById[pid] = localPl;
        } else {
          // Equal timestamps (including 0 == 0 on first sync / legacy data):
          // union songs from both sides so neither device loses songs.
          final seenSongKeys = <String>{};
          final unionSongs = <SongRef>[];
          for (final ref in [...localPl.songs, ...remotePl.songs]) {
            if (seenSongKeys.add(ref.storageKey)) {
              unionSongs.add(ref);
            }
          }
          final mergedName = localPl.name.trim().isNotEmpty
              ? localPl.name
              : remotePl.name;
          playlistsById[pid] = localPl.copyWith(
            name: mergedName,
            songs: unionSongs,
          );
        }
      }
    }

    final historyByKey = <String, HistoryEntry>{
      for (final h in existing.history) h.storageKey: h,
    };
    for (final h in incoming.history) {
      final current = historyByKey[h.storageKey];
      if (current == null || h.timestampMs > current.timestampMs) {
        historyByKey[h.storageKey] = h;
      }
    }
    final mergedHistory = historyByKey.values.toList()
      ..sort((a, b) => b.timestampMs.compareTo(a.timestampMs));

    // LWW tweaks merge (including reset-to-default tombstones via tweakUpdatedAtMs).
    final localTweakTs = existing.crossTrackSyncState.tweakUpdatedAtMs;
    final remoteTweakTs = incoming.crossTrackSyncState.tweakUpdatedAtMs;
    final mergedTweakUpdatedAt = mergeMsMaps(
      localTweakTs,
      remoteTweakTs,
    );
    final localTweaksByKey = <String, SongTweak>{
      for (final t in existing.tweaks) t.songRef.storageKey: t,
    };
    final remoteTweaksByKey = <String, SongTweak>{
      for (final t in incoming.tweaks) t.songRef.storageKey: t,
    };
    final allTweakKeys = <String>{
      ...localTweaksByKey.keys,
      ...remoteTweaksByKey.keys,
      ...mergedTweakUpdatedAt.keys,
    };
    final tweaksByKey = <String, SongTweak>{};
    for (final key in allTweakKeys) {
      final localT = localTweaksByKey[key];
      final remoteT = remoteTweaksByKey[key];
      final lTs = localTweakTs[key] ?? 0;
      final rTs = remoteTweakTs[key] ?? 0;
      SongTweak? winner;
      if (rTs > lTs) {
        winner = remoteT;
      } else if (lTs > rTs) {
        winner = localT;
      } else {
        winner = localT ?? remoteT;
      }
      if (winner != null && !winner.isDefault) {
        tweaksByKey[key] = winner;
      }
    }

    // LWW tombstone-aware custom folders merge.
    final mergedFolderUpdatedAt = mergeMsMaps(
      existing.crossTrackSyncState.folderUpdatedAtMs,
      incoming.crossTrackSyncState.folderUpdatedAtMs,
    );
    final mergedDeletedFolders = mergeTombstoneMaps(
      existing.crossTrackSyncState.deletedFolders,
      incoming.crossTrackSyncState.deletedFolders,
    );
    final activeFolders = <String>{
      for (final song in mergedSongs)
        if (song.folder != null && song.folder!.trim().isNotEmpty)
          song.folder!.trim(),
    };
    for (final folder in {
      ...existing.settings.customSongFolders,
      ...incoming.settings.customSongFolders,
    }) {
      final clean = folder.trim();
      if (clean.isEmpty) continue;
      final delMs = tombstoneToMs(mergedDeletedFolders[clean] ?? 0);
      final aliveMs = mergedFolderUpdatedAt[clean] ?? 0;
      if (activeFolders.contains(clean) || delMs == 0 || aliveMs > delMs) {
        activeFolders.add(clean);
        if (aliveMs > delMs) {
          mergedDeletedFolders.remove(clean);
        }
      }
    }

    final existingOrderingTs =
        existing.crossTrackSyncState.customSongsOrderingUpdatedAtMs;
    final incomingOrderingTs =
        incoming.crossTrackSyncState.customSongsOrderingUpdatedAtMs;
    final preferIncomingOrdering =
        incomingOrderingTs > existingOrderingTs ||
        (existingOrderingTs == 0 &&
            incomingOrderingTs == 0 &&
            existing.settings.customSongsOrdering ==
                CustomSongsOrdering.sortByTitle &&
            incoming.settings.customSongsOrdering !=
                CustomSongsOrdering.sortByTitle);
    final mergedCustomSongsOrdering = preferIncomingOrdering
        ? incoming.settings.customSongsOrdering
        : existing.settings.customSongsOrdering;
    final mergedCustomSongsOrderingTs = incomingOrderingTs > existingOrderingTs
        ? incomingOrderingTs
        : existingOrderingTs;

    return UserDataSnapshot(
      schemaVersion: incoming.schemaVersion,
      customSongs: mergedSongs,
      crossTrackSyncState: existing.crossTrackSyncState.copyWith(
        localTrash: mergedTrash,
        deletedPlaylists: mergedDeletedPlaylists,
        deletedFavourites: mergedDeletedFavs,
        favouriteUpdatedAtMs: mergedFavUpdatedAt,
        playlistUpdatedAtMs: mergedPlUpdatedAt,
        tweakUpdatedAtMs: mergedTweakUpdatedAt,
        folderUpdatedAtMs: mergedFolderUpdatedAt,
        deletedFolders: mergedDeletedFolders,
        customSongsOrderingUpdatedAtMs: mergedCustomSongsOrderingTs,
      ),
      favourites: favByKey.values.toList(growable: false),
      playlists: playlistsById.values.toList(growable: false),
      history: mergedHistory.take(50).toList(growable: false),
      tweaks: tweaksByKey.values.toList(growable: false),
      settings: existing.settings.copyWith(
        customSongsOrdering: mergedCustomSongsOrdering,
        customSongFolders: activeFolders.toList()..sort(),
        ratingPromptShown:
            existing.settings.ratingPromptShown ||
            incoming.settings.ratingPromptShown,
        ratingSongsOpenedCount:
            existing.settings.ratingSongsOpenedCount >=
                incoming.settings.ratingSongsOpenedCount
            ? existing.settings.ratingSongsOpenedCount
            : incoming.settings.ratingSongsOpenedCount,
        ratingMilestones:
            ({
              ...existing.settings.ratingMilestones,
              ...incoming.settings.ratingMilestones,
            }.toList()..sort()),
      ),
    );
  }

  static List<CustomSongSnapshot> _mergeSongVersionHistories({
    required CustomSong winner,
    required CustomSong loser,
    required bool snapshotLoser,
    required int maxSnapshots,
  }) {
    final seen = <String>{};
    final out = <CustomSongSnapshot>[];

    String snapKey(CustomSongSnapshot snap) =>
        '${snap.savedAtMs}|${snap.title}|${(snap.artist ?? '').trim()}|${snap.content}';

    void addIfNew(CustomSongSnapshot snap) {
      if (seen.add(snapKey(snap))) {
        out.add(snap);
      }
    }

    if (snapshotLoser) {
      addIfNew(
        CustomSongSnapshot(
          savedAtMs: loser.updateTimeMs,
          title: loser.title,
          artist: loser.artist,
          content: loser.content,
          chordsNotation: loser.chordsNotation,
          metadata: loser.metadata,
        ),
      );
    }

    final combined = <CustomSongSnapshot>[
      ...winner.versionHistory,
      ...loser.versionHistory,
    ]..sort((a, b) => b.savedAtMs.compareTo(a.savedAtMs));

    for (final snap in combined) {
      addIfNew(snap);
      if (out.length >= maxSnapshots) break;
    }
    return out.length > maxSnapshots ? out.sublist(0, maxSnapshots) : out;
  }

  /// Deterministic content digest over syncable library data (excluding
  /// device-local UI preferences and timestamps) so sync skips redundant uploads.
  static String computeSyncContentDigest(UserDataSnapshot snapshot) {
    final songs = List<CustomSong>.of(snapshot.customSongs)
      ..sort((a, b) => a.id.compareTo(b.id));
    final playlists = List<Playlist>.of(snapshot.playlists)
      ..sort((a, b) => a.id.compareTo(b.id));
    final favs = snapshot.favourites.map((f) => f.storageKey).toList()..sort();
    final tweaks = List<SongTweak>.of(snapshot.tweaks)
      ..sort((a, b) => a.songRef.storageKey.compareTo(b.songRef.storageKey));
    final sync = snapshot.crossTrackSyncState;
    Map<String, int> sortedMap(Map<String, int> m) {
      final keys = m.keys.toList()..sort();
      return {for (final k in keys) k: m[k]!};
    }

    final folders = List<String>.of(snapshot.settings.customSongFolders)
      ..sort();

    final canonical = jsonEncode(<String, Object?>{
      'songs': [
        for (final s in songs)
          {
            'id': s.id,
            'title': s.title,
            'artist': s.artist,
            'content': s.content,
            'folder': s.folder,
            'update_time_ms': s.updateTimeMs,
            'notation': s.chordsNotation?.id,
            'lang': s.language,
            'meta': s.metadata,
          },
      ],
      'playlists': [for (final p in playlists) p.toJson()],
      'favs': favs,
      'tweaks': [for (final t in tweaks) t.toJson()],
      'trash': sortedMap(sync.localTrash),
      'del_pl': sortedMap(sync.deletedPlaylists),
      'del_fav': sortedMap(sync.deletedFavourites),
      'fav_ts': sortedMap(sync.favouriteUpdatedAtMs),
      'pl_ts': sortedMap(sync.playlistUpdatedAtMs),
      'tweak_ts': sortedMap(sync.tweakUpdatedAtMs),
      'folder_ts': sortedMap(sync.folderUpdatedAtMs),
      'del_folders': sortedMap(sync.deletedFolders),
      'folders': folders,
      'custom_songs_ordering_id': snapshot.settings.customSongsOrdering.id,
      'custom_songs_ordering_ts': sync.customSongsOrderingUpdatedAtMs,
    });
    return sha256.convert(utf8.encode(canonical)).toString();
  }

  static Map<String, int> _parseIntMap(Object? raw) {
    final out = <String, int>{};
    if (raw is Map) {
      for (final entry in raw.entries) {
        final v = entry.value;
        if (v is num) {
          out[entry.key.toString()] = v.toInt();
        }
      }
    }
    return out;
  }

  static Map<String, int> _sortedIntMap(Map<String, int> m) {
    final keys = m.keys.toList()..sort();
    return {for (final k in keys) k: m[k]!};
  }

  /// Portable settings JSON with device-local fields and custom-song-domain
  /// fields stripped so `songbook-settings.json` tracks only settings backup.
  static Map<String, Object?> _portableSettingsMap(AppSettings settings) {
    final map = Map<String, Object?>.from(settings.toJson());
    map.remove('last_drive_backup_timestamp');
    map.remove('local_backup_folder_uri');
    map.remove('auto_backup_to_local_folder');
    map.remove('custom_song_folders');
    map.remove('custom_songs_ordering_id');
    return map;
  }

  /// Builds the `songbook-custom-songs.json` payload (custom songs, folders,
  /// custom songs ordering, and song/folder deletion tombstones).
  static Map<String, Object?> exportCustomSongsPayload(
    UserDataSnapshot snapshot,
  ) {
    final sync = snapshot.crossTrackSyncState;
    return <String, Object?>{
      'schema_version': snapshot.schemaVersion,
      'kind': 'custom_songs',
      'app_version': '2.0.0',
      'exported_at': DateTime.now().toUtc().toIso8601String(),
      'custom_songs': [for (final s in snapshot.customSongs) s.toJson()],
      'custom_song_folders': snapshot.settings.customSongFolders,
      'custom_songs_ordering_id': snapshot.settings.customSongsOrdering.id,
      'local_trash': sync.localTrash,
      'folder_updated_at_ms': sync.folderUpdatedAtMs,
      'deleted_folders': sync.deletedFolders,
      'custom_songs_ordering_updated_at_ms':
          sync.customSongsOrderingUpdatedAtMs,
    };
  }

  /// Deterministic content digest over the Custom Songs file domain.
  static String computeCustomSongsDigest(UserDataSnapshot snapshot) {
    final songs = List<CustomSong>.of(snapshot.customSongs)
      ..sort((a, b) => a.id.compareTo(b.id));
    final sync = snapshot.crossTrackSyncState;
    final folders = List<String>.of(snapshot.settings.customSongFolders)
      ..sort();
    final canonical = jsonEncode(<String, Object?>{
      'songs': [
        for (final s in songs)
          {
            'id': s.id,
            'title': s.title,
            'artist': s.artist,
            'content': s.content,
            'folder': s.folder,
            'update_time_ms': s.updateTimeMs,
            'notation': s.chordsNotation?.id,
            'lang': s.language,
            'meta': s.metadata,
          },
      ],
      'trash': _sortedIntMap(sync.localTrash),
      'folder_ts': _sortedIntMap(sync.folderUpdatedAtMs),
      'del_folders': _sortedIntMap(sync.deletedFolders),
      'folders': folders,
      'custom_songs_ordering_id': snapshot.settings.customSongsOrdering.id,
      'custom_songs_ordering_ts': sync.customSongsOrderingUpdatedAtMs,
    });
    return sha256.convert(utf8.encode(canonical)).toString();
  }

  /// Merges a parsed `songbook-custom-songs.json` payload into [local],
  /// updating ONLY custom songs, folders, ordering, and their tombstones.
  static UserDataSnapshot mergeCustomSongsPayload(
    UserDataSnapshot local,
    Map<String, Object?> remoteJson,
  ) {
    final rawSongs = remoteJson['custom_songs'];
    final remoteSongs = <CustomSong>[
      if (rawSongs is List)
        for (final entry in rawSongs)
          if (entry is Map)
            CustomSong.fromJson(
              entry.map((k, v) => MapEntry(k.toString(), v)),
            ),
    ];
    final rawFolders = remoteJson['custom_song_folders'];
    final remoteFolders = <String>[
      if (rawFolders is List)
        for (final f in rawFolders)
          if (f is String && f.trim().isNotEmpty) f.trim(),
    ];
    final remoteOrdering = CustomSongsOrdering.fromId(
      (remoteJson['custom_songs_ordering_id'] as num?)?.toInt(),
    );
    final rawSyncState = remoteJson['cross_track_sync_state'];
    final legacySyncMap = rawSyncState is Map
        ? rawSyncState.map((k, v) => MapEntry(k.toString(), v))
        : const <String, Object?>{};

    final incoming = UserDataSnapshot(
      schemaVersion:
          (remoteJson['schema_version'] as num?)?.toInt() ??
          local.schemaVersion,
      customSongs: remoteSongs,
      crossTrackSyncState: CrossTrackSyncState(
        localTrash: _parseIntMap(
          remoteJson['local_trash'] ?? legacySyncMap['local_trash'],
        ),
        folderUpdatedAtMs: _parseIntMap(
          remoteJson['folder_updated_at_ms'] ??
              legacySyncMap['folder_updated_at_ms'],
        ),
        deletedFolders: _parseIntMap(
          remoteJson['deleted_folders'] ?? legacySyncMap['deleted_folders'],
        ),
        customSongsOrderingUpdatedAtMs:
            ((remoteJson['custom_songs_ordering_updated_at_ms'] ??
                        legacySyncMap['custom_songs_ordering_updated_at_ms'])
                    as num?)
                ?.toInt() ??
            0,
      ),
      settings: AppSettings(
        customSongFolders: remoteFolders,
        customSongsOrdering: remoteOrdering,
      ),
    );

    final merged = mergeSnapshots(local, incoming);
    return UserDataSnapshot(
      schemaVersion: local.schemaVersion,
      customSongs: merged.customSongs,
      crossTrackSyncState: local.crossTrackSyncState.copyWith(
        localTrash: merged.crossTrackSyncState.localTrash,
        folderUpdatedAtMs: merged.crossTrackSyncState.folderUpdatedAtMs,
        deletedFolders: merged.crossTrackSyncState.deletedFolders,
        customSongsOrderingUpdatedAtMs:
            merged.crossTrackSyncState.customSongsOrderingUpdatedAtMs,
      ),
      favourites: local.favourites,
      playlists: local.playlists,
      history: local.history,
      tweaks: local.tweaks,
      settings: local.settings.copyWith(
        customSongFolders: merged.settings.customSongFolders,
        customSongsOrdering: merged.settings.customSongsOrdering,
      ),
    );
  }

  /// Builds the `songbook-settings.json` payload (preferences, playlists,
  /// favorites, per-song tweaks, history, and their sync metadata).
  static Map<String, Object?> exportSettingsPayload(
    UserDataSnapshot snapshot, {
    int settingsUpdatedAtMs = 0,
  }) {
    final sync = snapshot.crossTrackSyncState;
    return <String, Object?>{
      'schema_version': snapshot.schemaVersion,
      'kind': 'settings',
      'app_version': '2.0.0',
      'exported_at': DateTime.now().toUtc().toIso8601String(),
      'settings_updated_at_ms': settingsUpdatedAtMs,
      'settings': _portableSettingsMap(snapshot.settings),
      'playlists': [for (final p in snapshot.playlists) p.toJson()],
      'favourites': [for (final f in snapshot.favourites) f.toJson()],
      'tweaks': [for (final t in snapshot.tweaks) t.toJson()],
      'history': [for (final h in snapshot.history) h.toJson()],
      'deleted_playlists': sync.deletedPlaylists,
      'deleted_favourites': sync.deletedFavourites,
      'favourite_updated_at_ms': sync.favouriteUpdatedAtMs,
      'playlist_updated_at_ms': sync.playlistUpdatedAtMs,
      'tweak_updated_at_ms': sync.tweakUpdatedAtMs,
    };
  }

  /// Deterministic content digest over the Settings file domain (settings,
  /// playlists, favorites, tweaks, and their tombstones/timestamps).
  static String computeSettingsDigest(UserDataSnapshot snapshot) {
    final playlists = List<Playlist>.of(snapshot.playlists)
      ..sort((a, b) => a.id.compareTo(b.id));
    final favs = snapshot.favourites.map((f) => f.storageKey).toList()..sort();
    final tweaks = List<SongTweak>.of(snapshot.tweaks)
      ..sort((a, b) => a.songRef.storageKey.compareTo(b.songRef.storageKey));
    final sync = snapshot.crossTrackSyncState;
    final portableSettings = _portableSettingsMap(snapshot.settings);
    final sortedSettingsKeys = portableSettings.keys.toList()..sort();
    final canonicalSettings = <String, Object?>{
      for (final k in sortedSettingsKeys) k: portableSettings[k],
    };

    final canonical = jsonEncode(<String, Object?>{
      'settings': canonicalSettings,
      'playlists': [for (final p in playlists) p.toJson()],
      'favs': favs,
      'tweaks': [for (final t in tweaks) t.toJson()],
      'del_pl': _sortedIntMap(sync.deletedPlaylists),
      'del_fav': _sortedIntMap(sync.deletedFavourites),
      'fav_ts': _sortedIntMap(sync.favouriteUpdatedAtMs),
      'pl_ts': _sortedIntMap(sync.playlistUpdatedAtMs),
      'tweak_ts': _sortedIntMap(sync.tweakUpdatedAtMs),
    });
    return sha256.convert(utf8.encode(canonical)).toString();
  }

  /// Merges a parsed `songbook-settings.json` payload into [local], updating
  /// settings, playlists, favorites, tweaks, and history while keeping custom
  /// songs and custom song folders untouched.
  static UserDataSnapshot mergeSettingsPayload(
    UserDataSnapshot local,
    Map<String, Object?> remoteJson, {
    int localSettingsUpdatedAtMs = 0,
  }) {
    final rawSyncState = remoteJson['cross_track_sync_state'];
    final legacySyncMap = rawSyncState is Map
        ? rawSyncState.map((k, v) => MapEntry(k.toString(), v))
        : const <String, Object?>{};

    final rawPlaylists = remoteJson['playlists'];
    final remotePlaylists = <Playlist>[
      if (rawPlaylists is List)
        for (final entry in rawPlaylists)
          if (entry is Map)
            Playlist.fromJson(entry.map((k, v) => MapEntry(k.toString(), v))),
    ];
    final rawFavs = remoteJson['favourites'];
    final remoteFavs = <SongRef>[
      if (rawFavs is List)
        for (final entry in rawFavs)
          if (entry is Map)
            SongRef.fromJson(entry.map((k, v) => MapEntry(k.toString(), v))),
    ];
    final rawTweaks = remoteJson['tweaks'];
    final remoteTweaks = <SongTweak>[
      if (rawTweaks is List)
        for (final entry in rawTweaks)
          if (entry is Map)
            SongTweak.fromJson(entry.map((k, v) => MapEntry(k.toString(), v))),
    ];
    final rawHistory = remoteJson['history'];
    final remoteHistory = <HistoryEntry>[
      if (rawHistory is List)
        for (final entry in rawHistory)
          if (entry is Map)
            HistoryEntry.fromJson(
              entry.map((k, v) => MapEntry(k.toString(), v)),
            ),
    ];
    final rawSettings = remoteJson['settings'];
    final remoteSettings = rawSettings is Map
        ? AppSettings.fromJson(
            rawSettings.map((k, v) => MapEntry(k.toString(), v)),
          )
        : null;
    final remoteSettingsUpdatedAtMs =
        (remoteJson['settings_updated_at_ms'] as num?)?.toInt() ?? 0;

    final incoming = UserDataSnapshot(
      schemaVersion:
          (remoteJson['schema_version'] as num?)?.toInt() ??
          local.schemaVersion,
      favourites: remoteFavs,
      playlists: remotePlaylists,
      history: remoteHistory,
      tweaks: remoteTweaks,
      crossTrackSyncState: CrossTrackSyncState(
        deletedPlaylists: _parseIntMap(
          remoteJson['deleted_playlists'] ?? legacySyncMap['deleted_playlists'],
        ),
        deletedFavourites: _parseIntMap(
          remoteJson['deleted_favourites'] ??
              legacySyncMap['deleted_favourites'],
        ),
        favouriteUpdatedAtMs: _parseIntMap(
          remoteJson['favourite_updated_at_ms'] ??
              legacySyncMap['favourite_updated_at_ms'],
        ),
        playlistUpdatedAtMs: _parseIntMap(
          remoteJson['playlist_updated_at_ms'] ??
              legacySyncMap['playlist_updated_at_ms'],
        ),
        tweakUpdatedAtMs: _parseIntMap(
          remoteJson['tweak_updated_at_ms'] ??
              legacySyncMap['tweak_updated_at_ms'],
        ),
      ),
      settings: remoteSettings ?? AppSettings(),
    );

    final merged = mergeSnapshots(local, incoming);

    final preferRemotePrefs =
        remoteSettings != null &&
        (remoteSettingsUpdatedAtMs > localSettingsUpdatedAtMs ||
            localSettingsUpdatedAtMs == 0);
    final baseSettings = preferRemotePrefs ? remoteSettings : local.settings;
    final mergedSettings = baseSettings.copyWith(
      // Preserve custom-songs-domain fields from local.
      customSongFolders: local.settings.customSongFolders,
      customSongsOrdering: local.settings.customSongsOrdering,
      // Preserve device-local backup/sync controls & folder paths.
      lastDriveBackupTimestamp: local.settings.lastDriveBackupTimestamp,
      localBackupFolderUri: local.settings.localBackupFolderUri,
      autoBackupToLocalFolder: local.settings.autoBackupToLocalFolder,
      syncBackupAutomatically: local.settings.syncBackupAutomatically,
      keepCustomSongsInSync: local.settings.keepCustomSongsInSync,
      // Union rating milestones monotonically.
      ratingPromptShown: merged.settings.ratingPromptShown,
      ratingSongsOpenedCount: merged.settings.ratingSongsOpenedCount,
      ratingMilestones: merged.settings.ratingMilestones,
    );

    return UserDataSnapshot(
      schemaVersion: local.schemaVersion,
      customSongs: local.customSongs,
      crossTrackSyncState: local.crossTrackSyncState.copyWith(
        deletedPlaylists: merged.crossTrackSyncState.deletedPlaylists,
        deletedFavourites: merged.crossTrackSyncState.deletedFavourites,
        favouriteUpdatedAtMs: merged.crossTrackSyncState.favouriteUpdatedAtMs,
        playlistUpdatedAtMs: merged.crossTrackSyncState.playlistUpdatedAtMs,
        tweakUpdatedAtMs: merged.crossTrackSyncState.tweakUpdatedAtMs,
      ),
      favourites: merged.favourites,
      playlists: merged.playlists,
      history: merged.history,
      tweaks: merged.tweaks,
      settings: mergedSettings,
    );
  }
}

@immutable
class PkcePair {
  const PkcePair({required this.codeVerifier, required this.codeChallenge});

  final String codeVerifier;
  final String codeChallenge;
}

@immutable
class DriveFileEntry {
  const DriveFileEntry({
    required this.id,
    required this.name,
    this.mimeType = 'text/plain',
    this.createdTime,
    this.modifiedTime,
    this.md5Checksum,
    this.trashed = false,
    this.appProperties = const {},
  });

  final String id;
  final String name;
  final String mimeType;
  final DateTime? createdTime;
  final DateTime? modifiedTime;
  final String? md5Checksum;
  final bool trashed;
  final Map<String, String> appProperties;

  factory DriveFileEntry.fromJson(Map<String, Object?> json) {
    final created = json['createdTime'] as String?;
    final mod = json['modifiedTime'] as String?;
    final rawProps = json['appProperties'];
    final props = <String, String>{};
    if (rawProps is Map) {
      for (final entry in rawProps.entries) {
        if (entry.value != null) {
          props[entry.key.toString()] = entry.value.toString();
        }
      }
    }
    return DriveFileEntry(
      id: (json['id'] as String?) ?? '',
      name: (json['name'] as String?) ?? '',
      mimeType: (json['mimeType'] as String?) ?? 'text/plain',
      createdTime: created == null ? null : DateTime.tryParse(created)?.toUtc(),
      modifiedTime: mod == null ? null : DateTime.tryParse(mod)?.toUtc(),
      md5Checksum: json['md5Checksum'] as String?,
      trashed: (json['trashed'] as bool?) ?? false,
      appProperties: Map<String, String>.unmodifiable(props),
    );
  }
}

@immutable
class DriveSharedResource {
  const DriveSharedResource({
    required this.fileId,
    required this.fileName,
    required this.shareType,
    required this.displayName,
    this.createdTime,
    this.modifiedTime,
  });

  final String fileId;
  final String fileName;

  /// `'song'`, `'playlist'`, or `'unknown'`.
  final String shareType;
  final String displayName;
  final DateTime? createdTime;
  final DateTime? modifiedTime;

  String get shareUrl => 'https://songbook.igrek.dev/s2/$fileId';
}

/// Notification emitted by [DriveBackupClient] whenever Google Drive sign-in
/// state changes or an external OAuth callback fails.
class DriveAuthEvent {
  const DriveAuthEvent({required this.signedIn, this.error});

  final bool signedIn;
  final String? error;
}

/// Pure-Dart OAuth2 PKCE + Google Drive v3 REST client (100% FOSS, zero Play
/// Services SDK). Uses the restricted `drive.file` scope and stores files in a
/// visible `Songbook/` folder owned by the user.
class DriveBackupClient {
  DriveBackupClient({
    required this.kv,
    Dio? dio,
    this.apiDio,
    String clientId = kGoogleDriveClientId,
  }) : _dio =
           dio ??
           Dio(
             BaseOptions(
               connectTimeout: const Duration(seconds: 15),
               receiveTimeout: const Duration(seconds: 30),
             ),
           ),
       _clientId = clientId.trim();

  final StreamController<DriveAuthEvent> _authEventsController =
      StreamController<DriveAuthEvent>.broadcast();

  Stream<DriveAuthEvent> get authEvents => _authEventsController.stream;

  void notifyAuthError(String error) {
    if (!_authEventsController.isClosed) {
      _authEventsController.add(DriveAuthEvent(signedIn: false, error: error));
    }
  }

  void dispose() {
    if (!_authEventsController.isClosed) {
      unawaited(_authEventsController.close());
    }
  }

  static const String _accessTokenKey = 'songbook.drive.access_token';
  static const String _refreshTokenKey = 'songbook.drive.refresh_token';
  static const String _expiresAtKey = 'songbook.drive.expires_at_ms';
  static const String _accountEmailKey = 'songbook.drive.account_label';
  static const String _pendingVerifierKey = 'songbook.drive.pkce_verifier';
  static const String _pendingRedirectKey = 'songbook.drive.pkce_redirect';
  static const String _pendingStateKey = 'songbook.drive.pkce_state';
  static const String _cachedClientIdKey = 'songbook.drive.client_id';
  static const String _cachedFolderIdKey = 'songbook.drive.folder_id';
  static const String _cachedSharesFolderIdKey =
      'songbook.drive.shares_folder_id';
  static const String _cachedBackupFileIdKey = 'songbook.drive.backup_file_id';
  static const String _cachedCustomSongsFileIdKey =
      'songbook.drive.custom_songs_file_id';
  static const String _cachedSettingsFileIdKey =
      'songbook.drive.settings_file_id';
  static const String _lastSyncedMd5Key = 'songbook.drive.last_synced_md5';
  static const String _lastSyncedLocalDigestKey =
      'songbook.drive.last_synced_local_digest';
  static const String _lastSyncedCustomSongsMd5Key =
      'songbook.drive.custom_songs_md5';
  static const String _lastSyncedCustomSongsDigestKey =
      'songbook.drive.custom_songs_digest';
  static const String _lastSyncedSettingsMd5Key =
      'songbook.drive.settings_md5';
  static const String _lastSyncedSettingsDigestKey =
      'songbook.drive.settings_digest';
  static const String _localSettingsUpdatedAtKey =
      'songbook.drive.local_settings_updated_ms';
  static const String _sharesFolderName = 'Shares';
  static const String _roleSharesFolder = 'shares_folder';
  static const String _rolePublicShare = 'public_share';

  final SecureKvStore kv;
  final Dio _dio;
  final Dio? apiDio;
  String _clientId;
  bool _serverOAuthEnabled = false;
  Future<String>? _inFlightRefresh;

  String get clientId => _clientId;

  bool get isConfigured => _clientId.trim().isNotEmpty;

  Future<bool> hasPendingAuthorization() async {
    final verifier = await kv.read(_pendingVerifierKey);
    return verifier != null && verifier.trim().isNotEmpty;
  }

  /// Resolves the Google Drive OAuth client ID from build-time env, cached KV,
  /// or the stateless `/api/v2/drive/oauth/config` endpoint on `songbook.igrek.dev`.
  Future<bool> resolveConfiguration() async {
    if (_clientId.trim().isNotEmpty && (apiDio == null || _serverOAuthEnabled)) {
      return true;
    }
    final cached = await kv.read(_cachedClientIdKey);
    if (_clientId.trim().isEmpty && cached != null && cached.trim().isNotEmpty) {
      _clientId = cached.trim();
      _serverOAuthEnabled = apiDio != null;
    }
    if (apiDio != null) {
      try {
        final resp = await apiDio!.get<Object?>('/drive/oauth/config');
        if (resp.data is Map) {
          final map = resp.data! as Map;
          final enabled = map['enabled'] == true;
          final id = (map['client_id'] as String?)?.trim() ?? '';
          if (enabled && id.isNotEmpty) {
            if (_clientId.trim().isEmpty) {
              _clientId = id;
            }
            _serverOAuthEnabled = true;
            await kv.write(_cachedClientIdKey, _clientId);
            return true;
          }
        }
      } catch (_) {
        // Offline or server not configured yet.
      }
    }
    return isConfigured;
  }

  static PkcePair generatePkcePair({Random? random}) {
    final rng = random ?? Random.secure();
    final bytes = List<int>.generate(32, (_) => rng.nextInt(256));
    final verifier = base64UrlEncode(bytes).replaceAll('=', '');
    final digest = sha256.convert(ascii.encode(verifier));
    final challenge = base64UrlEncode(digest.bytes).replaceAll('=', '');
    return PkcePair(codeVerifier: verifier, codeChallenge: challenge);
  }

  Uri buildAuthorizationUri({
    required String redirectUri,
    required String codeChallenge,
    String? state,
  }) {
    return Uri.https('accounts.google.com', '/o/oauth2/v2/auth', {
      'client_id': clientId,
      'redirect_uri': redirectUri,
      'response_type': 'code',
      'scope': kGoogleDriveScope,
      'access_type': 'offline',
      'prompt': 'consent',
      'code_challenge': codeChallenge,
      'code_challenge_method': 'S256',
      if (state != null && state.isNotEmpty) 'state': state,
    });
  }

  /// Starts a PKCE authorization session by persisting the `code_verifier`,
  /// `redirect_uri`, and anti-CSRF `state` in [kv], then returning the OAuth URI.
  Future<Uri> beginAuthorization({
    required String redirectUri,
    Random? random,
  }) async {
    final pkce = generatePkcePair(random: random);
    final rng = random ?? Random.secure();
    final stateBytes = List<int>.generate(16, (_) => rng.nextInt(256));
    final state = base64UrlEncode(stateBytes).replaceAll('=', '');
    await kv.write(_pendingVerifierKey, pkce.codeVerifier);
    await kv.write(_pendingRedirectKey, redirectUri);
    await kv.write(_pendingStateKey, state);
    return buildAuthorizationUri(
      redirectUri: redirectUri,
      codeChallenge: pkce.codeChallenge,
      state: state,
    );
  }

  /// Completes a pending PKCE session from a redirect callback [callbackUri]
  /// containing `?code=...&state=...`. Returns `true` if tokens were stored.
  Future<bool> completeAuthorizationCallback(Uri callbackUri) async {
    final code = callbackUri.queryParameters['code']?.trim();
    if (code == null || code.isEmpty) return false;
    final expectedState = await kv.read(_pendingStateKey);
    final returnedState = callbackUri.queryParameters['state']?.trim();
    if (expectedState != null &&
        expectedState.isNotEmpty &&
        returnedState != expectedState) {
      throw const FormatException('OAuth state mismatch');
    }
    return completeAuthorizationWithCode(code);
  }

  /// Exchanges a raw authorization [code] (or full redirect URL containing
  /// `?code=...`) using the persisted PKCE `code_verifier`.
  Future<bool> completeAuthorizationWithCode(String rawInput) async {
    final trimmed = rawInput.trim();
    if (trimmed.isEmpty) return false;
    String code = trimmed;
    final parsedUri = Uri.tryParse(trimmed);
    if (parsedUri != null && parsedUri.queryParameters.containsKey('code')) {
      code = parsedUri.queryParameters['code']!.trim();
    }
    final verifier = await kv.read(_pendingVerifierKey);
    final redirectUri = await kv.read(_pendingRedirectKey);
    if (verifier == null ||
        verifier.isEmpty ||
        redirectUri == null ||
        redirectUri.isEmpty) {
      throw const FormatException('No pending Google sign-in session found');
    }
    await exchangeAuthorizationCode(
      code: code,
      redirectUri: redirectUri,
      codeVerifier: verifier,
    );
    await kv.delete(_pendingVerifierKey);
    await kv.delete(_pendingRedirectKey);
    await kv.delete(_pendingStateKey);
    if (!_authEventsController.isClosed) {
      _authEventsController.add(const DriveAuthEvent(signedIn: true));
    }
    return true;
  }

  /// Clears any pending PKCE authorization state when the user cancels sign-in.
  Future<void> cancelPendingAuthorization() async {
    await kv.delete(_pendingVerifierKey);
    await kv.delete(_pendingRedirectKey);
    await kv.delete(_pendingStateKey);
  }

  /// Records when local app settings were edited so two-way settings sync can
  /// resolve preference conflicts via Last-Write-Wins.
  Future<void> markLocalSettingsModified([int? timestampMs]) async {
    final ts = timestampMs ?? DateTime.now().millisecondsSinceEpoch;
    await kv.write(_localSettingsUpdatedAtKey, '$ts');
  }

  /// Runs a daily automatic Drive sync if enabled, signed in, and not yet
  /// synced today. Never throws.
  Future<bool> performDailyAutoBackupIfDue({
    required PortableBackupService backupService,
    required AppSettings settings,
    required Future<void> Function(AppSettings next) onSettingsUpdated,
  }) async {
    final syncSongs = settings.keepCustomSongsInSync;
    final syncSettings = settings.syncBackupAutomatically;
    if (!syncSongs && !syncSettings) return false;
    if (!await isSignedIn()) return false;
    await resolveConfiguration();
    if (!isConfigured) return false;
    final now = DateTime.now();
    if (settings.lastDriveBackupTimestamp > 0) {
      final last = DateTime.fromMillisecondsSinceEpoch(
        settings.lastDriveBackupTimestamp,
      );
      if (last.year == now.year &&
          last.month == now.month &&
          last.day == now.day) {
        return false;
      }
    }
    final scope = syncSongs && syncSettings
        ? DriveSyncScope.all
        : (syncSongs ? DriveSyncScope.customSongs : DriveSyncScope.settings);
    try {
      await syncWithDriveNow(
        backupService: backupService,
        settings: settings,
        onSettingsUpdated: onSettingsUpdated,
        scope: scope,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  static Map<String, Object?>? _parseRemoteJsonMap(String rawRemote) {
    final trimmed = rawRemote.trim();
    if (trimmed.isEmpty) return null;
    final decoded = jsonDecode(trimmed);
    if (decoded is! Map) {
      throw const FormatException(
        'Remote Google Drive backup is not a valid JSON object.',
      );
    }
    return decoded.map((k, v) => MapEntry(k.toString(), v));
  }

  static bool _hasCustomSongHistoryDiff(
    UserDataSnapshot before,
    UserDataSnapshot after,
  ) {
    final beforeHistById = <String, List<CustomSongSnapshot>>{
      for (final s in before.customSongs) s.id: s.versionHistory,
    };
    for (final s in after.customSongs) {
      final prev = beforeHistById[s.id];
      if (prev == null || !listEquals(prev, s.versionHistory)) {
        return true;
      }
    }
    return false;
  }

  static bool _hasHistoryDiff(
    UserDataSnapshot before,
    UserDataSnapshot after,
  ) {
    if (before.history.length != after.history.length) return true;
    for (var i = 0; i < before.history.length; i++) {
      if (before.history[i] != after.history[i]) return true;
    }
    return false;
  }

  Future<({bool pulled, bool pushed, UserDataSnapshot merged})>
  _syncCustomSongsFile({
    required PortableBackupService backupService,
    required bool forcePull,
  }) async {
    var remoteMeta = await findCustomSongsFile();
    final lastSyncedMd5 = await kv.read(_lastSyncedCustomSongsMd5Key);
    final lastSyncedLocalDigest = await kv.read(_lastSyncedCustomSongsDigestKey);
    final remoteChanged =
        remoteMeta != null &&
        (forcePull ||
            lastSyncedMd5 == null ||
            remoteMeta.md5Checksum == null ||
            remoteMeta.md5Checksum != lastSyncedMd5);

    Map<String, Object?>? remoteMap;
    String? remoteDigest;
    if (remoteMeta != null && remoteChanged) {
      final rawRemote = await readDriveFile(remoteMeta.id);
      remoteMap = _parseRemoteJsonMap(rawRemote);
      if (remoteMap != null) {
        remoteDigest = PortableBackupService.computeCustomSongsDigest(
          PortableBackupService.mergeCustomSongsPayload(
            UserDataSnapshot(),
            remoteMap,
          ),
        );
      }
    }

    final localFresh = await backupService.userDataStore.exportSnapshot();
    final localFreshDigest = PortableBackupService.computeCustomSongsDigest(
      localFresh,
    );

    var merged = localFresh;
    var pulled = false;
    if (remoteMap != null) {
      merged = PortableBackupService.mergeCustomSongsPayload(
        localFresh,
        remoteMap,
      );
      final mergedDigestAfterPull =
          PortableBackupService.computeCustomSongsDigest(merged);
      final localChanged =
          mergedDigestAfterPull != localFreshDigest ||
          _hasCustomSongHistoryDiff(localFresh, merged);
      if (localChanged) {
        await backupService.userDataStore.importSnapshot(merged, replace: true);
        pulled = true;
      }
    }

    var mergedDigest = PortableBackupService.computeCustomSongsDigest(merged);
    var needsPush =
        remoteMeta == null ||
        (remoteDigest != null && mergedDigest != remoteDigest) ||
        (remoteDigest == null && lastSyncedLocalDigest != mergedDigest);

    var pushed = false;
    String? finalMd5 = remoteMeta?.md5Checksum;

    if (needsPush) {
      DriveFileEntry? latestMeta;
      if (remoteMeta == null) {
        latestMeta = await findCustomSongsFile();
      } else if (remoteMeta.md5Checksum != null) {
        latestMeta = await _withAuthorizedRetry(
          (token) => _fetchFileMeta(remoteMeta!.id, token),
        );
      }

      final remoteAppearedOrChanged =
          latestMeta != null &&
          (remoteMeta == null ||
              (latestMeta.md5Checksum != null &&
                  latestMeta.md5Checksum != remoteMeta.md5Checksum));

      if (remoteAppearedOrChanged) {
        remoteMeta = latestMeta;
        final latestRaw = await readDriveFile(latestMeta.id);
        final latestMap = _parseRemoteJsonMap(latestRaw);
        if (latestMap != null) {
          final latestRemoteDigest =
              PortableBackupService.computeCustomSongsDigest(
                PortableBackupService.mergeCustomSongsPayload(
                  UserDataSnapshot(),
                  latestMap,
                ),
              );
          final latestLocal =
              await backupService.userDataStore.exportSnapshot();
          final latestLocalDigest =
              PortableBackupService.computeCustomSongsDigest(latestLocal);
          merged = PortableBackupService.mergeCustomSongsPayload(
            latestLocal,
            latestMap,
          );
          mergedDigest = PortableBackupService.computeCustomSongsDigest(merged);
          if (mergedDigest != latestLocalDigest ||
              _hasCustomSongHistoryDiff(latestLocal, merged)) {
            await backupService.userDataStore.importSnapshot(
              merged,
              replace: true,
            );
            pulled = true;
          }
          finalMd5 = latestMeta.md5Checksum;
          needsPush = mergedDigest != latestRemoteDigest;
        }
      }
    }

    if (needsPush) {
      final exportJson = const JsonEncoder.withIndent('  ').convert(
        PortableBackupService.exportCustomSongsPayload(merged),
      );
      final uploaded = await uploadCustomSongsJsonWithMeta(exportJson);
      finalMd5 = uploaded.md5Checksum;
      pushed = true;
    }

    if (finalMd5 != null && finalMd5.isNotEmpty) {
      await kv.write(_lastSyncedCustomSongsMd5Key, finalMd5);
    }
    await kv.write(_lastSyncedCustomSongsDigestKey, mergedDigest);
    return (pulled: pulled, pushed: pushed, merged: merged);
  }

  Future<({bool pulled, bool pushed, UserDataSnapshot merged})>
  _syncSettingsFile({
    required PortableBackupService backupService,
    required bool forcePull,
  }) async {
    var remoteMeta = await findSettingsFile();
    final lastSyncedMd5 = await kv.read(_lastSyncedSettingsMd5Key);
    final lastSyncedLocalDigest = await kv.read(_lastSyncedSettingsDigestKey);
    final localSettingsUpdatedAtMs =
        int.tryParse(await kv.read(_localSettingsUpdatedAtKey) ?? '') ?? 0;
    final remoteChanged =
        remoteMeta != null &&
        (forcePull ||
            lastSyncedMd5 == null ||
            remoteMeta.md5Checksum == null ||
            remoteMeta.md5Checksum != lastSyncedMd5);

    Map<String, Object?>? remoteMap;
    String? remoteDigest;
    int remoteSettingsTs = 0;
    if (remoteMeta != null && remoteChanged) {
      final rawRemote = await readDriveFile(remoteMeta.id);
      remoteMap = _parseRemoteJsonMap(rawRemote);
      if (remoteMap != null) {
        remoteSettingsTs =
            (remoteMap['settings_updated_at_ms'] as num?)?.toInt() ?? 0;
        remoteDigest = PortableBackupService.computeSettingsDigest(
          PortableBackupService.mergeSettingsPayload(
            UserDataSnapshot(),
            remoteMap,
            localSettingsUpdatedAtMs: 0,
          ),
        );
      }
    }

    final localFresh = await backupService.userDataStore.exportSnapshot();
    final localFreshDigest = PortableBackupService.computeSettingsDigest(
      localFresh,
    );

    var merged = localFresh;
    var pulled = false;
    if (remoteMap != null) {
      merged = PortableBackupService.mergeSettingsPayload(
        localFresh,
        remoteMap,
        localSettingsUpdatedAtMs: localSettingsUpdatedAtMs,
      );
      final mergedDigestAfterPull =
          PortableBackupService.computeSettingsDigest(merged);
      final localChanged =
          mergedDigestAfterPull != localFreshDigest ||
          _hasHistoryDiff(localFresh, merged);
      if (localChanged) {
        await backupService.userDataStore.importSnapshot(merged, replace: true);
        pulled = true;
      }
      if (remoteSettingsTs > localSettingsUpdatedAtMs) {
        await kv.write(_localSettingsUpdatedAtKey, '$remoteSettingsTs');
      }
    }

    var mergedDigest = PortableBackupService.computeSettingsDigest(merged);
    var needsPush =
        remoteMeta == null ||
        (remoteDigest != null && mergedDigest != remoteDigest) ||
        (remoteDigest == null && lastSyncedLocalDigest != mergedDigest);

    var pushed = false;
    String? finalMd5 = remoteMeta?.md5Checksum;

    if (needsPush) {
      DriveFileEntry? latestMeta;
      if (remoteMeta == null) {
        latestMeta = await findSettingsFile();
      } else if (remoteMeta.md5Checksum != null) {
        latestMeta = await _withAuthorizedRetry(
          (token) => _fetchFileMeta(remoteMeta!.id, token),
        );
      }

      final remoteAppearedOrChanged =
          latestMeta != null &&
          (remoteMeta == null ||
              (latestMeta.md5Checksum != null &&
                  latestMeta.md5Checksum != remoteMeta.md5Checksum));

      if (remoteAppearedOrChanged) {
        remoteMeta = latestMeta;
        final latestRaw = await readDriveFile(latestMeta.id);
        final latestMap = _parseRemoteJsonMap(latestRaw);
        if (latestMap != null) {
          final latestRemoteTs =
              (latestMap['settings_updated_at_ms'] as num?)?.toInt() ?? 0;
          final latestRemoteDigest =
              PortableBackupService.computeSettingsDigest(
                PortableBackupService.mergeSettingsPayload(
                  UserDataSnapshot(),
                  latestMap,
                  localSettingsUpdatedAtMs: 0,
                ),
              );
          final latestLocal =
              await backupService.userDataStore.exportSnapshot();
          final latestLocalDigest =
              PortableBackupService.computeSettingsDigest(latestLocal);
          final latestLocalSettingsTs =
              int.tryParse(await kv.read(_localSettingsUpdatedAtKey) ?? '') ??
              0;
          merged = PortableBackupService.mergeSettingsPayload(
            latestLocal,
            latestMap,
            localSettingsUpdatedAtMs: latestLocalSettingsTs,
          );
          mergedDigest = PortableBackupService.computeSettingsDigest(merged);
          if (mergedDigest != latestLocalDigest ||
              _hasHistoryDiff(latestLocal, merged)) {
            await backupService.userDataStore.importSnapshot(
              merged,
              replace: true,
            );
            pulled = true;
          }
          if (latestRemoteTs > latestLocalSettingsTs) {
            await kv.write(_localSettingsUpdatedAtKey, '$latestRemoteTs');
          }
          finalMd5 = latestMeta.md5Checksum;
          needsPush = mergedDigest != latestRemoteDigest;
        }
      }
    }

    if (needsPush) {
      var effectiveSettingsTs =
          int.tryParse(await kv.read(_localSettingsUpdatedAtKey) ?? '') ?? 0;
      if (effectiveSettingsTs == 0) {
        effectiveSettingsTs = DateTime.now().millisecondsSinceEpoch;
        await kv.write(_localSettingsUpdatedAtKey, '$effectiveSettingsTs');
      }
      final exportJson = const JsonEncoder.withIndent('  ').convert(
        PortableBackupService.exportSettingsPayload(
          merged,
          settingsUpdatedAtMs: effectiveSettingsTs,
        ),
      );
      final uploaded = await uploadSettingsJsonWithMeta(exportJson);
      finalMd5 = uploaded.md5Checksum;
      pushed = true;
    }

    if (finalMd5 != null && finalMd5.isNotEmpty) {
      await kv.write(_lastSyncedSettingsMd5Key, finalMd5);
    }
    await kv.write(_lastSyncedSettingsDigestKey, mergedDigest);
    return (pulled: pulled, pushed: pushed, merged: merged);
  }

  /// Two-way Google Drive sync split into two files inside `Songbook/`:
  /// - `songbook-custom-songs.json` (custom songs, folders, ordering, tombstones)
  /// - `songbook-settings.json` (settings, playlists, favorites, tweaks, history)
  Future<DriveSyncResult> syncWithDriveNow({
    required PortableBackupService backupService,
    AppSettings? settings,
    Future<void> Function(AppSettings next)? onSettingsUpdated,
    bool forcePull = false,
    DriveSyncScope scope = DriveSyncScope.all,
  }) async {
    await resolveConfiguration();
    var pulled = false;
    var pushed = false;
    final syncSongs =
        scope == DriveSyncScope.customSongs || scope == DriveSyncScope.all;
    final syncSettings =
        scope == DriveSyncScope.settings || scope == DriveSyncScope.all;

    UserDataSnapshot? latestMerged;
    if (syncSongs) {
      final res = await _syncCustomSongsFile(
        backupService: backupService,
        forcePull: forcePull,
      );
      pulled = pulled || res.pulled;
      pushed = pushed || res.pushed;
      latestMerged = res.merged;
    }
    if (syncSettings) {
      final res = await _syncSettingsFile(
        backupService: backupService,
        forcePull: forcePull,
      );
      pulled = pulled || res.pulled;
      pushed = pushed || res.pushed;
      latestMerged = res.merged;
    }

    latestMerged ??= await backupService.userDataStore.exportSnapshot();

    if (onSettingsUpdated != null) {
      final latestSettings = await backupService.userDataStore.getSettings();
      await onSettingsUpdated(
        latestSettings.copyWith(
          lastDriveBackupTimestamp: DateTime.now().millisecondsSinceEpoch,
        ),
      );
    }

    return DriveSyncResult(
      pulled: pulled,
      pushed: pushed,
      customSongsCount: latestMerged.customSongs.length,
      deletedSongsCount: latestMerged.crossTrackSyncState.localTrash.length,
      upToDate: !pulled && !pushed,
      syncedCustomSongs: syncSongs,
      syncedSettings: syncSettings,
    );
  }

  /// Pulls and merges both `songbook-custom-songs.json` and
  /// `songbook-settings.json` from Google Drive (whichever exist) without
  /// pushing local edits back. Returns `null` if neither file exists on Drive.
  Future<BackupImportReport?> restoreFromDrive({
    required PortableBackupService backupService,
  }) async {
    await resolveConfiguration();
    final songsFile = await findCustomSongsFile();
    final settingsFile = await findSettingsFile();
    if (songsFile == null && settingsFile == null) {
      return null;
    }
    var merged = await backupService.userDataStore.exportSnapshot();
    if (songsFile != null) {
      final rawSongs = await readDriveFile(songsFile.id);
      final map = _parseRemoteJsonMap(rawSongs);
      if (map != null) {
        merged = PortableBackupService.mergeCustomSongsPayload(merged, map);
      }
    }
    if (settingsFile != null) {
      final rawSettings = await readDriveFile(settingsFile.id);
      final map = _parseRemoteJsonMap(rawSettings);
      if (map != null) {
        final localSettingsTs =
            int.tryParse(await kv.read(_localSettingsUpdatedAtKey) ?? '') ?? 0;
        merged = PortableBackupService.mergeSettingsPayload(
          merged,
          map,
          localSettingsUpdatedAtMs: localSettingsTs,
        );
      }
    }
    await backupService.userDataStore.importSnapshot(merged, replace: true);
    return BackupImportReport(
      customSongsCount: merged.customSongs.length,
      playlistsCount: merged.playlists.length,
      favouritesCount: merged.favourites.length,
      tweaksCount: merged.tweaks.length,
    );
  }

  /// Searches the signed-in user's Google Drive for a legacy Songbook v1
  /// composite backup (`songbook-backup.bak`). Returns `null` if not signed in
  /// or no legacy v1 backup exists.
  Future<DriveFileEntry?> findLegacyV1DriveBackup() async {
    if (!await isSignedIn()) return null;
    try {
      return await _withAuthorizedRetry((token) async {
        final resp = await _dio.get<Object?>(
          'https://www.googleapis.com/drive/v3/files',
          queryParameters: const <String, Object?>{
            'q': "name = 'songbook-backup.bak' and trashed = false",
            'spaces': 'drive',
            'orderBy': 'modifiedTime desc',
            'pageSize': 1,
            'fields': 'files(id,name,mimeType,modifiedTime,md5Checksum)',
          },
          options: _authOptions(token),
        );
        if (resp.data is Map) {
          final files = (resp.data! as Map)['files'];
          if (files is List && files.isNotEmpty && files.first is Map) {
            return DriveFileEntry.fromJson(
              (files.first as Map).map((k, v) => MapEntry(k.toString(), v)),
            );
          }
        }
        return null;
      });
    } catch (_) {
      return null;
    }
  }

  Future<void> exchangeAuthorizationCode({
    required String code,
    required String redirectUri,
    required String codeVerifier,
  }) async {
    await resolveConfiguration();
    if (apiDio != null && _serverOAuthEnabled) {
      final response = await apiDio!.post<Object?>(
        '/drive/oauth/exchange',
        data: <String, Object?>{
          'code': code.trim(),
          'code_verifier': codeVerifier,
          'redirect_uri': redirectUri,
        },
      );
      await _saveTokenResponse(response.data);
      return;
    }
    final response = await _dio.post<Object?>(
      'https://oauth2.googleapis.com/token',
      data: <String, Object?>{
        'client_id': clientId,
        'code': code.trim(),
        'code_verifier': codeVerifier,
        'redirect_uri': redirectUri,
        'grant_type': 'authorization_code',
      },
      options: Options(contentType: Headers.formUrlEncodedContentType),
    );
    await _saveTokenResponse(response.data);
  }

  Future<void> storeAccessTokenDirectly({
    required String accessToken,
    String? refreshToken,
    int expiresInSeconds = 3600,
    String? accountLabel,
  }) async {
    final expiresAtMs =
        DateTime.now().millisecondsSinceEpoch + expiresInSeconds * 1000;
    await kv.write(_accessTokenKey, accessToken.trim());
    await kv.write(_expiresAtKey, '$expiresAtMs');
    if (refreshToken != null && refreshToken.trim().isNotEmpty) {
      await kv.write(_refreshTokenKey, refreshToken.trim());
    }
    if (accountLabel != null && accountLabel.trim().isNotEmpty) {
      await kv.write(_accountEmailKey, accountLabel.trim());
    }
  }

  Future<void> _saveTokenResponse(Object? raw) async {
    if (raw is! Map) {
      throw const FormatException('Unexpected OAuth token response');
    }
    final accessToken = raw['access_token'] as String?;
    if (accessToken == null || accessToken.isEmpty) {
      throw const FormatException('Missing access_token in OAuth response');
    }
    final expiresIn = (raw['expires_in'] as num?)?.toInt() ?? 3600;
    final refreshToken = raw['refresh_token'] as String?;
    await storeAccessTokenDirectly(
      accessToken: accessToken,
      refreshToken: refreshToken,
      expiresInSeconds: expiresIn,
    );
  }

  Future<bool> isSignedIn() async {
    final access = await kv.read(_accessTokenKey);
    final refresh = await kv.read(_refreshTokenKey);
    return (access != null && access.isNotEmpty) ||
        (refresh != null && refresh.isNotEmpty);
  }

  Future<String?> getAccountLabel() => kv.read(_accountEmailKey);

  Future<void> signOut() async {
    await kv.delete(_accessTokenKey);
    await kv.delete(_refreshTokenKey);
    await kv.delete(_expiresAtKey);
    await kv.delete(_accountEmailKey);
    await kv.delete(_cachedFolderIdKey);
    await kv.delete(_cachedSharesFolderIdKey);
    await kv.delete(_cachedBackupFileIdKey);
    await kv.delete(_cachedCustomSongsFileIdKey);
    await kv.delete(_cachedSettingsFileIdKey);
    await kv.delete(_lastSyncedMd5Key);
    await kv.delete(_lastSyncedLocalDigestKey);
    await kv.delete(_lastSyncedCustomSongsMd5Key);
    await kv.delete(_lastSyncedCustomSongsDigestKey);
    await kv.delete(_lastSyncedSettingsMd5Key);
    await kv.delete(_lastSyncedSettingsDigestKey);
    await kv.delete(_localSettingsUpdatedAtKey);
    if (!_authEventsController.isClosed) {
      _authEventsController.add(const DriveAuthEvent(signedIn: false));
    }
  }

  static bool _isInvalidGrantError(DioException e) {
    final status = e.response?.statusCode;
    if (status != 400 && status != 401) return false;
    final body = e.response?.data?.toString().toLowerCase() ?? '';
    return body.contains('invalid_grant') || body.contains('revoked');
  }

  Future<String> _requireAccessToken({bool forceRefresh = false}) async {
    final access = await kv.read(_accessTokenKey);
    final expiresRaw = await kv.read(_expiresAtKey);
    final expiresAt = int.tryParse(expiresRaw ?? '') ?? 0;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (!forceRefresh &&
        access != null &&
        access.isNotEmpty &&
        (expiresAt == 0 || nowMs < expiresAt - 60000)) {
      return access;
    }

    final refresh = await kv.read(_refreshTokenKey);
    if (refresh != null && refresh.isNotEmpty) {
      return _inFlightRefresh ??= _refreshAccessToken(refresh).whenComplete(() {
        _inFlightRefresh = null;
      });
    }

    if (!forceRefresh &&
        access != null &&
        access.isNotEmpty &&
        (expiresAt == 0 || nowMs < expiresAt)) {
      return access;
    }
    throw StateError('Google Drive session expired. Please sign in again.');
  }

  Future<String> _refreshAccessToken(String refreshToken) async {
    await resolveConfiguration();
    try {
      if (apiDio != null && _serverOAuthEnabled) {
        final response = await apiDio!.post<Object?>(
          '/drive/oauth/refresh',
          data: <String, Object?>{'refresh_token': refreshToken},
        );
        await _saveTokenResponse(response.data);
      } else if (isConfigured) {
        final response = await _dio.post<Object?>(
          'https://oauth2.googleapis.com/token',
          data: <String, Object?>{
            'client_id': clientId,
            'refresh_token': refreshToken,
            'grant_type': 'refresh_token',
          },
          options: Options(contentType: Headers.formUrlEncodedContentType),
        );
        await _saveTokenResponse(response.data);
      } else {
        throw StateError('Google Drive OAuth is not configured.');
      }
    } on DioException catch (e) {
      if (_isInvalidGrantError(e)) {
        await signOut();
      }
      rethrow;
    }
    final refreshed = await kv.read(_accessTokenKey);
    if (refreshed != null && refreshed.isNotEmpty) {
      return refreshed;
    }
    throw StateError('Could not refresh Google Drive access token.');
  }

  Future<T> _withAuthorizedRetry<T>(
    Future<T> Function(String token) action,
  ) async {
    final token = await _requireAccessToken();
    try {
      return await action(token);
    } on DioException catch (e) {
      if (e.response?.statusCode == 401) {
        final refresh = await kv.read(_refreshTokenKey);
        if (refresh != null && refresh.isNotEmpty) {
          final nextToken = await _requireAccessToken(forceRefresh: true);
          return action(nextToken);
        }
      }
      rethrow;
    }
  }

  Options _authOptions(String token, {String? contentType}) {
    return Options(
      headers: <String, Object?>{'Authorization': 'Bearer $token'},
      contentType: contentType,
    );
  }

  Future<DriveFileEntry?> _fetchFileMeta(String fileId, String token) async {
    try {
      final resp = await _dio.get<Object?>(
        'https://www.googleapis.com/drive/v3/files/$fileId',
        queryParameters: const <String, Object?>{
          'fields': 'id,name,mimeType,modifiedTime,md5Checksum,trashed',
        },
        options: _authOptions(token),
      );
      if (resp.data is Map) {
        final entry = DriveFileEntry.fromJson(
          (resp.data! as Map).map((k, v) => MapEntry(k.toString(), v)),
        );
        if (!entry.trashed && entry.id.isNotEmpty) return entry;
      }
    } on DioException catch (e) {
      if (e.response?.statusCode == 401) rethrow;
      // Cached file may have been deleted or revoked; fall back to search.
    } catch (_) {
      // Cached file may have been deleted or revoked; fall back to search.
    }
    return null;
  }

  /// Finds the user's Songbook folder even if moved or renamed, using cached ID
  /// -> `appProperties` role tag -> legacy name lookup, or creates a new one.
  Future<String> findOrCreateSongbookFolder() =>
      _withAuthorizedRetry(_findOrCreateSongbookFolderWithToken);

  Future<String> _findOrCreateSongbookFolderWithToken(String token) async {

    // 1. Cached folder ID (resilient to moves and renames)
    final cachedId = await kv.read(_cachedFolderIdKey);
    if (cachedId != null && cachedId.isNotEmpty) {
      final meta = await _fetchFileMeta(cachedId, token);
      if (meta != null) return meta.id;
    }

    // 2. appProperties role tag lookup (works on brand-new devices even after move/rename)
    final taggedResp = await _dio.get<Object?>(
      'https://www.googleapis.com/drive/v3/files',
      queryParameters: const <String, Object?>{
        'q':
            "mimeType = 'application/vnd.google-apps.folder' and appProperties has { key='songbook_role' and value='$kDriveRoleFolder' } and trashed = false",
        'fields': 'files(id,name,modifiedTime)',
        'orderBy': 'modifiedTime desc',
        'spaces': 'drive',
      },
      options: _authOptions(token),
    );
    final tagged = _extractFiles(taggedResp.data);
    if (tagged.isNotEmpty) {
      await kv.write(_cachedFolderIdKey, tagged.first.id);
      return tagged.first.id;
    }

    // 3. Fallback by folder name (for existing Songbook/ folders created earlier)
    final listResp = await _dio.get<Object?>(
      'https://www.googleapis.com/drive/v3/files',
      queryParameters: const <String, Object?>{
        'q':
            "mimeType = 'application/vnd.google-apps.folder' and name = '$kDriveFolderName' and trashed = false",
        'fields': 'files(id,name,modifiedTime)',
        'orderBy': 'modifiedTime desc',
        'spaces': 'drive',
      },
      options: _authOptions(token),
    );
    final files = _extractFiles(listResp.data);
    if (files.isNotEmpty) {
      await kv.write(_cachedFolderIdKey, files.first.id);
      return files.first.id;
    }

    // 4. Create new Songbook/ folder stamped with appProperties
    final createResp = await _dio.post<Object?>(
      'https://www.googleapis.com/drive/v3/files',
      data: const <String, Object?>{
        'name': kDriveFolderName,
        'mimeType': 'application/vnd.google-apps.folder',
        'appProperties': {'songbook_role': kDriveRoleFolder},
      },
      options: _authOptions(token, contentType: Headers.jsonContentType),
    );
    if (createResp.data is Map) {
      final id = (createResp.data! as Map)['id'] as String?;
      if (id != null && id.isNotEmpty) {
        await kv.write(_cachedFolderIdKey, id);
        return id;
      }
    }
    throw StateError('Could not create Songbook folder on Google Drive.');
  }

  /// Locates `songbook-custom-songs.json` regardless of moves or renames using
  /// cached ID -> `appProperties` role tag -> folder/name lookup.
  Future<DriveFileEntry?> findCustomSongsFile() => _withAuthorizedRetry(
    (token) => _findRoleFileWithToken(
      token,
      filename: kDriveCustomSongsFilename,
      role: kDriveRoleCustomSongs,
      cachedFileIdKey: _cachedCustomSongsFileIdKey,
    ),
  );

  /// Locates `songbook-settings.json` regardless of moves or renames using
  /// cached ID -> `appProperties` role tag -> folder/name lookup.
  Future<DriveFileEntry?> findSettingsFile() => _withAuthorizedRetry(
    (token) => _findRoleFileWithToken(
      token,
      filename: kDriveSettingsFilename,
      role: kDriveRoleSettingsBackup,
      cachedFileIdKey: _cachedSettingsFileIdKey,
    ),
  );

  /// Locates the unified `songbook-backup-v2.json` file regardless of moves or
  /// renames using cached ID -> `appProperties` tag -> legacy folder/name lookup.
  Future<DriveFileEntry?> findUnifiedBackupFile({
    String filename = kDriveBackupFilename,
  }) => _withAuthorizedRetry(
    (token) => _findRoleFileWithToken(
      token,
      filename: filename,
      role: kDriveRoleUnifiedBackup,
      cachedFileIdKey: _cachedBackupFileIdKey,
    ),
  );

  Future<DriveFileEntry?> _findRoleFileWithToken(
    String token, {
    required String filename,
    required String role,
    required String cachedFileIdKey,
  }) async {
    // 1. Cached file ID
    final cachedFileId = await kv.read(cachedFileIdKey);
    if (cachedFileId != null && cachedFileId.isNotEmpty) {
      final meta = await _fetchFileMeta(cachedFileId, token);
      if (meta != null) return meta;
    }

    // 2. appProperties tag search anywhere in Drive
    final taggedResp = await _dio.get<Object?>(
      'https://www.googleapis.com/drive/v3/files',
      queryParameters: <String, Object?>{
        'q':
            "appProperties has { key='songbook_role' and value='$role' } and trashed = false",
        'fields': 'files(id,name,modifiedTime,md5Checksum)',
        'orderBy': 'modifiedTime desc',
      },
      options: _authOptions(token),
    );
    final tagged = _extractFiles(taggedResp.data)
        .where((f) => f.mimeType != 'application/vnd.google-apps.folder')
        .toList();
    if (tagged.isNotEmpty) {
      await kv.write(cachedFileIdKey, tagged.first.id);
      return tagged.first;
    }

    // 3. Fallback inside Songbook/ folder by filename
    final folderId = await _findOrCreateSongbookFolderWithToken(token);
    final listResp = await _dio.get<Object?>(
      'https://www.googleapis.com/drive/v3/files',
      queryParameters: <String, Object?>{
        'q':
            "'$folderId' in parents and name = '$filename' and trashed = false",
        'fields': 'files(id,name,modifiedTime,md5Checksum)',
        'orderBy': 'modifiedTime desc',
      },
      options: _authOptions(token),
    );
    final files = _extractFiles(listResp.data);
    if (files.isEmpty) return null;
    await kv.write(cachedFileIdKey, files.first.id);
    return files.first;
  }

  Future<DriveFileEntry> uploadCustomSongsJsonWithMeta(String jsonContent) =>
      _withAuthorizedRetry(
        (token) => _uploadRoleFileWithToken(
          token,
          jsonContent,
          filename: kDriveCustomSongsFilename,
          role: kDriveRoleCustomSongs,
          cachedFileIdKey: _cachedCustomSongsFileIdKey,
        ),
      );

  Future<DriveFileEntry> uploadSettingsJsonWithMeta(String jsonContent) =>
      _withAuthorizedRetry(
        (token) => _uploadRoleFileWithToken(
          token,
          jsonContent,
          filename: kDriveSettingsFilename,
          role: kDriveRoleSettingsBackup,
          cachedFileIdKey: _cachedSettingsFileIdKey,
        ),
      );

  Future<String> uploadBackupJson(
    String jsonContent, {
    String filename = kDriveBackupFilename,
  }) async {
    final meta = await uploadBackupJsonWithMeta(
      jsonContent,
      filename: filename,
    );
    return meta.id;
  }

  Future<DriveFileEntry> uploadBackupJsonWithMeta(
    String jsonContent, {
    String filename = kDriveBackupFilename,
  }) => _withAuthorizedRetry(
    (token) => _uploadRoleFileWithToken(
      token,
      jsonContent,
      filename: filename,
      role: kDriveRoleUnifiedBackup,
      cachedFileIdKey: _cachedBackupFileIdKey,
    ),
  );

  Future<DriveFileEntry> _uploadRoleFileWithToken(
    String token,
    String jsonContent, {
    required String filename,
    required String role,
    required String cachedFileIdKey,
  }) async {
    final existing = await _findRoleFileWithToken(
      token,
      filename: filename,
      role: role,
      cachedFileIdKey: cachedFileIdKey,
    );

    if (existing != null) {
      final patchResp = await _dio.patch<Object?>(
        'https://www.googleapis.com/upload/drive/v3/files/${existing.id}',
        queryParameters: const <String, Object?>{
          'uploadType': 'media',
          'fields': 'id,name,modifiedTime,md5Checksum',
        },
        data: jsonContent,
        options: _authOptions(token, contentType: 'application/json'),
      );
      if (patchResp.data is Map) {
        final updated = DriveFileEntry.fromJson(
          (patchResp.data! as Map).map((k, v) => MapEntry(k.toString(), v)),
        );
        if (updated.id.isNotEmpty) {
          await kv.write(cachedFileIdKey, updated.id);
          return updated;
        }
      }
      return existing;
    }

    final folderId = await _findOrCreateSongbookFolderWithToken(token);
    const boundary = 'songbook_drive_boundary_v2';
    final metadata = jsonEncode(<String, Object?>{
      'name': filename,
      'parents': [folderId],
      'mimeType': 'application/json',
      'appProperties': {'songbook_role': role},
    });
    final body =
        '--$boundary\r\n'
        'Content-Type: application/json; charset=UTF-8\r\n\r\n'
        '$metadata\r\n'
        '--$boundary\r\n'
        'Content-Type: application/json; charset=UTF-8\r\n\r\n'
        '$jsonContent\r\n'
        '--$boundary--';

    final createResp = await _dio.post<Object?>(
      'https://www.googleapis.com/upload/drive/v3/files',
      queryParameters: const <String, Object?>{
        'uploadType': 'multipart',
        'fields': 'id,name,modifiedTime,md5Checksum',
      },
      data: body,
      options: _authOptions(
        token,
        contentType: 'multipart/related; boundary=$boundary',
      ),
    );
    if (createResp.data is Map) {
      final created = DriveFileEntry.fromJson(
        (createResp.data! as Map).map((k, v) => MapEntry(k.toString(), v)),
      );
      if (created.id.isNotEmpty) {
        await kv.write(cachedFileIdKey, created.id);
      }
      return created;
    }
    return DriveFileEntry(id: '', name: filename);
  }

  Future<String?> downloadBackupJson({
    String filename = kDriveBackupFilename,
  }) async {
    final existing = await findUnifiedBackupFile(filename: filename);
    if (existing == null) return null;
    return readDriveFile(existing.id);
  }

  Future<List<DriveFileEntry>> listDriveSongs() => _withAuthorizedRetry((
    token,
  ) async {
    final folderId = await _findOrCreateSongbookFolderWithToken(token);
    final listResp = await _dio.get<Object?>(
      'https://www.googleapis.com/drive/v3/files',
      queryParameters: <String, Object?>{
        'q':
            "'$folderId' in parents and mimeType != 'application/vnd.google-apps.folder' and trashed = false",
        'fields': 'files(id,name,mimeType,modifiedTime)',
        'orderBy': 'modifiedTime desc',
      },
      options: _authOptions(token),
    );
    return _extractFiles(listResp.data)
        .where(
          (f) =>
              f.name.endsWith('.txt') ||
              f.name.endsWith('.cho') ||
              f.name.endsWith('.chordpro'),
        )
        .toList(growable: false);
  });

  Future<String> readDriveFile(String fileId) =>
      _withAuthorizedRetry((token) async {
        final resp = await _dio.get<Object?>(
          'https://www.googleapis.com/drive/v3/files/$fileId',
          queryParameters: const <String, Object?>{'alt': 'media'},
          options: Options(
            headers: <String, Object?>{'Authorization': 'Bearer $token'},
            responseType: ResponseType.plain,
          ),
        );
        final data = resp.data;
        if (data == null) return '';
        if (data is String) return data;
        if (data is Map || data is List) return jsonEncode(data);
        return data.toString();
      });

  Future<DriveFileEntry?> getDriveFileMetadata(String fileId) =>
      _withAuthorizedRetry((token) => _fetchFileMeta(fileId, token));

  Future<void> saveDriveFileInPlace(String fileId, String content) =>
      _withAuthorizedRetry((token) async {
        await _dio.patch<Object?>(
          'https://www.googleapis.com/upload/drive/v3/files/$fileId',
          queryParameters: const <String, Object?>{'uploadType': 'media'},
          data: content,
          options: _authOptions(
            token,
            contentType: 'text/plain; charset=UTF-8',
          ),
        );
      });

  Future<String> createDriveSongFile({
    required String filename,
    required String content,
  }) => _withAuthorizedRetry((token) async {
    final folderId = await _findOrCreateSongbookFolderWithToken(token);
    const boundary = 'songbook_drive_song_boundary_v2';
    final metadata = jsonEncode(<String, Object?>{
      'name': filename,
      'parents': [folderId],
      'mimeType': 'text/plain',
    });
    final body =
        '--$boundary\r\n'
        'Content-Type: application/json; charset=UTF-8\r\n\r\n'
        '$metadata\r\n'
        '--$boundary\r\n'
        'Content-Type: text/plain; charset=UTF-8\r\n\r\n'
        '$content\r\n'
        '--$boundary--';

    final createResp = await _dio.post<Object?>(
      'https://www.googleapis.com/upload/drive/v3/files',
      queryParameters: const <String, Object?>{'uploadType': 'multipart'},
      data: body,
      options: _authOptions(
        token,
        contentType: 'multipart/related; boundary=$boundary',
      ),
    );
    if (createResp.data is Map) {
      return ((createResp.data! as Map)['id'] as String?) ?? '';
    }
    return '';
  });

  Future<String> _findOrCreateSharesFolderWithToken(String token) async {
    final cachedId = await kv.read(_cachedSharesFolderIdKey);
    if (cachedId != null && cachedId.isNotEmpty) {
      final meta = await _fetchFileMeta(cachedId, token);
      if (meta != null) return meta.id;
    }

    final taggedResp = await _dio.get<Object?>(
      'https://www.googleapis.com/drive/v3/files',
      queryParameters: const <String, Object?>{
        'q':
            "mimeType = 'application/vnd.google-apps.folder' and appProperties has { key='songbook_role' and value='$_roleSharesFolder' } and trashed = false",
        'fields': 'files(id,name,modifiedTime)',
        'orderBy': 'modifiedTime desc',
        'spaces': 'drive',
      },
      options: _authOptions(token),
    );
    final tagged = _extractFiles(taggedResp.data);
    if (tagged.isNotEmpty) {
      await kv.write(_cachedSharesFolderIdKey, tagged.first.id);
      return tagged.first.id;
    }

    final rootFolderId = await _findOrCreateSongbookFolderWithToken(token);
    final listResp = await _dio.get<Object?>(
      'https://www.googleapis.com/drive/v3/files',
      queryParameters: <String, Object?>{
        'q':
            "'$rootFolderId' in parents and mimeType = 'application/vnd.google-apps.folder' and name = '$_sharesFolderName' and trashed = false",
        'fields': 'files(id,name,modifiedTime)',
        'orderBy': 'modifiedTime desc',
        'spaces': 'drive',
      },
      options: _authOptions(token),
    );
    final existing = _extractFiles(listResp.data);
    if (existing.isNotEmpty) {
      await kv.write(_cachedSharesFolderIdKey, existing.first.id);
      return existing.first.id;
    }

    final createResp = await _dio.post<Object?>(
      'https://www.googleapis.com/drive/v3/files',
      data: <String, Object?>{
        'name': _sharesFolderName,
        'parents': [rootFolderId],
        'mimeType': 'application/vnd.google-apps.folder',
        'appProperties': const {'songbook_role': _roleSharesFolder},
      },
      options: _authOptions(token, contentType: Headers.jsonContentType),
    );
    if (createResp.data is Map) {
      final id = (createResp.data! as Map)['id'] as String?;
      if (id != null && id.isNotEmpty) {
        await kv.write(_cachedSharesFolderIdKey, id);
        return id;
      }
    }
    throw StateError('Could not create Songbook/Shares folder on Google Drive.');
  }

  Future<void> _ensureAnyoneReaderPermission(String fileId, String token) async {
    await _dio.post<Object?>(
      'https://www.googleapis.com/drive/v3/files/$fileId/permissions',
      data: const <String, Object?>{'role': 'reader', 'type': 'anyone'},
      options: _authOptions(token, contentType: Headers.jsonContentType),
    );
  }

  static String _truncateUtf8Bytes(String input, int maxBytes) {
    final trimmed = input.trim();
    if (utf8.encode(trimmed).length <= maxBytes) return trimmed;
    final buf = StringBuffer();
    var bytes = 0;
    for (final rune in trimmed.runes) {
      final char = String.fromCharCode(rune);
      final charBytes = utf8.encode(char).length;
      if (bytes + charBytes > maxBytes) break;
      buf.write(char);
      bytes += charBytes;
    }
    return buf.toString().trim();
  }

  /// Uploads an `SB1:` payload into `Songbook/Shares/` with `anyone`/`reader`
  /// permission, or reuses an existing Drive share file with matching
  /// deterministic [contentHash] so unchanged shares always return the same ID.
  Future<String> uploadOrReusePublicShare({
    required String sb1Payload,
    required String contentHash,
    String? filenameHint,
    String? shareType,
    String? displayName,
  }) => _withAuthorizedRetry((token) async {
    final safeHash = contentHash.replaceAll(RegExp(r'[^a-fA-F0-9]'), '');
    if (safeHash.isNotEmpty) {
      final searchResp = await _dio.get<Object?>(
        'https://www.googleapis.com/drive/v3/files',
        queryParameters: <String, Object?>{
          'q':
              "appProperties has { key='songbook_share_hash' and value='$safeHash' } and trashed = false",
          'fields': 'files(id,name,modifiedTime)',
          'orderBy': 'modifiedTime desc',
          'spaces': 'drive',
        },
        options: _authOptions(token),
      );
      final existing = _extractFiles(searchResp.data)
          .where((f) => f.mimeType != 'application/vnd.google-apps.folder')
          .toList();
      if (existing.isNotEmpty && existing.first.id.isNotEmpty) {
        final existingId = existing.first.id;
        await _ensureAnyoneReaderPermission(existingId, token);
        return existingId;
      }
    }

    final sharesFolderId = await _findOrCreateSharesFolderWithToken(token);
    final shortHash = safeHash.length >= 12 ? safeHash.substring(0, 12) : safeHash;
    final cleanHint = (filenameHint ?? '')
        .replaceAll(RegExp(r'[^A-Za-z0-9 _-]+'), '')
        .trim()
        .replaceAll(RegExp(r'\s+'), '_');
    final prefix = cleanHint.isEmpty
        ? 'share'
        : (cleanHint.length > 32 ? cleanHint.substring(0, 32) : cleanHint);
    final filename = '${prefix}_$shortHash.sb1';
    final safeType = (shareType ?? '').trim();
    final safeDisplayName = _truncateUtf8Bytes(
      displayName ?? filenameHint ?? '',
      90,
    );

    const boundary = 'songbook_drive_share_boundary_v2';
    final metadata = jsonEncode(<String, Object?>{
      'name': filename,
      'parents': [sharesFolderId],
      'mimeType': 'text/plain',
      'appProperties': <String, String>{
        'songbook_role': _rolePublicShare,
        if (safeHash.isNotEmpty) 'songbook_share_hash': safeHash,
        if (safeType.isNotEmpty) 'songbook_share_type': safeType,
        if (safeDisplayName.isNotEmpty) 'songbook_share_name': safeDisplayName,
      },
    });
    final body =
        '--$boundary\r\n'
        'Content-Type: application/json; charset=UTF-8\r\n\r\n'
        '$metadata\r\n'
        '--$boundary\r\n'
        'Content-Type: text/plain; charset=UTF-8\r\n\r\n'
        '$sb1Payload\r\n'
        '--$boundary--';

    final createResp = await _dio.post<Object?>(
      'https://www.googleapis.com/upload/drive/v3/files',
      queryParameters: const <String, Object?>{
        'uploadType': 'multipart',
        'fields': 'id,name',
      },
      data: body,
      options: _authOptions(
        token,
        contentType: 'multipart/related; boundary=$boundary',
      ),
    );
    final fileId = createResp.data is Map
        ? ((createResp.data! as Map)['id'] as String?) ?? ''
        : '';
    if (fileId.isEmpty) {
      throw StateError('Google Drive did not return a file ID for shared item.');
    }

    try {
      await _ensureAnyoneReaderPermission(fileId, token);
    } catch (_) {
      // Best-effort cleanup if the user's Workspace blocks public link sharing.
      try {
        await _dio.delete<Object?>(
          'https://www.googleapis.com/drive/v3/files/$fileId',
          options: _authOptions(token),
        );
      } catch (_) {}
      rethrow;
    }

    return fileId;
  });

  /// Lists all public share files previously created by Songbook in Google Drive,
  /// ordered newest-first by creation time.
  Future<List<DriveFileEntry>> listPublicShareFiles() => _withAuthorizedRetry((
    token,
  ) async {
    final resp = await _dio.get<Object?>(
      'https://www.googleapis.com/drive/v3/files',
      queryParameters: const <String, Object?>{
        'q':
            "appProperties has { key='songbook_role' and value='$_rolePublicShare' } and trashed = false",
        'fields':
            'files(id,name,mimeType,createdTime,modifiedTime,appProperties)',
        'orderBy': 'createdTime desc',
        'spaces': 'drive',
      },
      options: _authOptions(token),
    );
    return _extractFiles(resp.data)
        .where((f) => f.mimeType != 'application/vnd.google-apps.folder')
        .toList(growable: false);
  });

  /// Permanently deletes a shared file from Google Drive, immediately revoking
  /// public access for anyone holding the `/s2/<fileId>` link.
  Future<void> revokePublicShare(String fileId) => _withAuthorizedRetry((
    token,
  ) async {
    await _dio.delete<Object?>(
      'https://www.googleapis.com/drive/v3/files/${Uri.encodeComponent(fileId)}',
      options: _authOptions(token),
    );
  });

  List<DriveFileEntry> _extractFiles(Object? raw) {
    if (raw is! Map) return const [];
    final list = raw['files'];
    if (list is! List) return const [];
    return [
      for (final item in list)
        if (item is Map)
          DriveFileEntry.fromJson(
            item.map((k, v) => MapEntry(k.toString(), v)),
          ),
    ];
  }
}

final portableBackupServiceProvider = Provider<PortableBackupService>((ref) {
  return PortableBackupService(
    userDataStore: ref.watch(userDataStoreProvider),
    catalogStore: ref.watch(catalogStoreProvider),
    identityService: ref.watch(deviceIdentityServiceProvider),
  );
});

final driveBackupClientProvider = Provider<DriveBackupClient>((ref) {
  final client = DriveBackupClient(
    kv: ref.watch(secureKvStoreProvider),
    apiDio: ref.watch(songbookDioProvider),
  );
  ref.onDispose(client.dispose);
  return client;
});
