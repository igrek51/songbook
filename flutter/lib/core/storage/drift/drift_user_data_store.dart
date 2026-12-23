import 'dart:convert';

import 'package:drift/drift.dart';

import '../../models/models.dart';
import '../user_data_store.dart';
import 'songbook_database.dart';

const String _settingsKey = 'app_settings';
const String _settingsBackupKey = 'app_settings_backup';
const String _crossTrackSyncKey = 'cross_track_sync_state';

class DriftUserDataStore implements UserDataStore {
  DriftUserDataStore(this._db);

  final SongbookDatabase _db;

  @override
  Future<List<CustomSong>> getCustomSongs() async {
    final rows = await _db.select(_db.customSongsTable).get();
    return [
      for (final row in rows)
        CustomSong.fromJson(_decodeMap(row.payloadJson)),
    ];
  }

  @override
  Future<CustomSong?> getCustomSongById(String id) async {
    final row = await (_db.select(
      _db.customSongsTable,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    if (row == null) return null;
    return CustomSong.fromJson(_decodeMap(row.payloadJson));
  }

  @override
  Future<void> upsertCustomSong(CustomSong song) async {
    await _db
        .into(_db.customSongsTable)
        .insertOnConflictUpdate(_customSongToCompanion(song));
  }

  @override
  Future<void> deleteCustomSong(String id) async {
    await (_db.delete(
      _db.customSongsTable,
    )..where((t) => t.id.equals(id))).go();
  }

  @override
  Future<CrossTrackSyncState> getCrossTrackSyncState() async {
    final row = await (_db.select(
      _db.keyValueStoreTable,
    )..where((t) => t.key.equals(_crossTrackSyncKey))).getSingleOrNull();
    if (row == null) return CrossTrackSyncState();
    return CrossTrackSyncState.fromJson(_decodeMap(row.valueJson));
  }

  @override
  Future<void> saveCrossTrackSyncState(CrossTrackSyncState state) async {
    await _db
        .into(_db.keyValueStoreTable)
        .insertOnConflictUpdate(
          KeyValueStoreTableCompanion.insert(
            key: _crossTrackSyncKey,
            valueJson: jsonEncode(state.toJson()),
          ),
        );
  }

  @override
  Future<List<SongRef>> getFavourites() async {
    final rows = await (_db.select(
      _db.favouritesTable,
    )..orderBy([(t) => OrderingTerm.asc(t.sortOrder)])).get();
    return [
      for (final row in rows)
        SongRef(
          songId: row.songId,
          isCustom: row.isCustom,
          legacyPublicId: row.legacyPublicId,
        ),
    ];
  }

  @override
  Future<void> setFavourite(SongRef ref, {required bool isFavourite}) async {
    await _db.transaction(() async {
      if (!isFavourite) {
        await (_db.delete(
          _db.favouritesTable,
        )..where((t) => t.storageKey.equals(ref.storageKey))).go();
        return;
      }
      final existingRows = await _db.select(_db.favouritesTable).get();
      final existing = existingRows
          .where((r) => r.storageKey == ref.storageKey)
          .firstOrNull;
      final maxOrder = existingRows.fold<int>(
        -1,
        (maxVal, row) => row.sortOrder > maxVal ? row.sortOrder : maxVal,
      );
      final nextOrder = existing?.sortOrder ?? (maxOrder + 1);
      await _db
          .into(_db.favouritesTable)
          .insertOnConflictUpdate(
            FavouritesTableCompanion.insert(
              storageKey: ref.storageKey,
              songId: ref.songId,
              isCustom: ref.isCustom,
              legacyPublicId: Value(ref.legacyPublicId),
              sortOrder: Value(nextOrder),
            ),
          );
    });
  }

  @override
  Future<List<Playlist>> getPlaylists() async {
    final rows = await (_db.select(
      _db.playlistsTable,
    )..orderBy([(t) => OrderingTerm.asc(t.sortOrder)])).get();
    return [
      for (final row in rows)
        Playlist(
          id: row.id,
          name: row.name,
          songs: _decodeSongRefs(row.songsJson),
        ),
    ];
  }

  @override
  Future<void> upsertPlaylist(Playlist playlist) async {
    await _db.transaction(() async {
      final allRows = await _db.select(_db.playlistsTable).get();
      final existing = allRows.where((r) => r.id == playlist.id).firstOrNull;
      final maxOrder = allRows.fold<int>(
        -1,
        (maxVal, row) => row.sortOrder > maxVal ? row.sortOrder : maxVal,
      );
      final sortOrder = existing?.sortOrder ?? (maxOrder + 1);
      await _db
          .into(_db.playlistsTable)
          .insertOnConflictUpdate(
            PlaylistsTableCompanion.insert(
              id: playlist.id,
              name: playlist.name,
              songsJson: jsonEncode([for (final s in playlist.songs) s.toJson()]),
              sortOrder: Value(sortOrder),
            ),
          );
    });
  }

  @override
  Future<void> deletePlaylist(String id) async {
    await (_db.delete(_db.playlistsTable)..where((t) => t.id.equals(id))).go();
  }

  @override
  Future<void> reorderPlaylists(List<String> orderedIds) async {
    await _db.transaction(() async {
      for (var i = 0; i < orderedIds.length; i++) {
        await (_db.update(_db.playlistsTable)
              ..where((t) => t.id.equals(orderedIds[i])))
            .write(PlaylistsTableCompanion(sortOrder: Value(i)));
      }
    });
  }

  @override
  Future<List<HistoryEntry>> getHistory() async {
    final rows = await (_db.select(
      _db.historyTable,
    )..orderBy([(t) => OrderingTerm.desc(t.timestampMs)])).get();
    return [
      for (final row in rows)
        if (row.storageKey.startsWith('artist:'))
          HistoryEntry.artist(
            artistName: row.songId,
            timestampMs: row.timestampMs,
          )
        else
          HistoryEntry(
            songRef: SongRef(
              songId: row.songId,
              isCustom: row.isCustom,
              legacyPublicId: row.legacyPublicId,
            ),
            timestampMs: row.timestampMs,
          ),
    ];
  }

  Future<void> _trimHistoryOverflow(int maxEntries) async {
    final all = await (_db.select(
      _db.historyTable,
    )..orderBy([(t) => OrderingTerm.desc(t.timestampMs)])).get();
    if (all.length > maxEntries) {
      final overflowKeys = all
          .skip(maxEntries)
          .map((e) => e.storageKey)
          .toList(growable: false);
      const chunkSize = 500;
      for (var i = 0; i < overflowKeys.length; i += chunkSize) {
        final end = (i + chunkSize < overflowKeys.length)
            ? i + chunkSize
            : overflowKeys.length;
        await (_db.delete(
          _db.historyTable,
        )..where((t) => t.storageKey.isIn(overflowKeys.sublist(i, end)))).go();
      }
    }
  }

  @override
  Future<void> recordSongOpen(
    SongRef ref,
    int timestampMs, {
    int maxEntries = 50,
  }) async {
    await _db.transaction(() async {
      await _db
          .into(_db.historyTable)
          .insertOnConflictUpdate(
            HistoryTableCompanion.insert(
              storageKey: ref.storageKey,
              songId: ref.songId,
              isCustom: ref.isCustom,
              legacyPublicId: Value(ref.legacyPublicId),
              timestampMs: timestampMs,
            ),
          );
      await _trimHistoryOverflow(maxEntries);
    });
  }

  @override
  Future<void> recordArtistOpen(
    String artistName,
    int timestampMs, {
    int maxEntries = 50,
  }) async {
    final clean = artistName.trim();
    if (clean.isEmpty) return;
    final entry = HistoryEntry.artist(
      artistName: clean,
      timestampMs: timestampMs,
    );
    await _db.transaction(() async {
      await _db
          .into(_db.historyTable)
          .insertOnConflictUpdate(
            HistoryTableCompanion.insert(
              storageKey: entry.storageKey,
              songId: clean,
              isCustom: false,
              legacyPublicId: const Value(null),
              timestampMs: timestampMs,
            ),
          );
      await _trimHistoryOverflow(maxEntries);
    });
  }

  @override
  Future<void> removeHistoryEntry(String storageKey) async {
    await (_db.delete(
      _db.historyTable,
    )..where((t) => t.storageKey.equals(storageKey))).go();
  }

  @override
  Future<void> clearHistory() async {
    await _db.delete(_db.historyTable).go();
  }

  @override
  Future<List<SongTweak>> getAllTweaks() async {
    final rows = await _db.select(_db.songTweaksTable).get();
    return [
      for (final row in rows)
        SongTweak(
          songRef: SongRef(
            songId: row.songId,
            isCustom: row.isCustom,
            legacyPublicId: row.legacyPublicId,
          ),
          transposition: row.transposition,
          capo: row.capo?.clamp(0, 12),
          autoscrollSpeed: row.autoscrollSpeed,
        ),
    ];
  }

  @override
  Future<SongTweak?> getTweak(SongRef ref) async {
    final row = await (_db.select(
      _db.songTweaksTable,
    )..where((t) => t.storageKey.equals(ref.storageKey))).getSingleOrNull();
    if (row == null) return null;
    return SongTweak(
      songRef: SongRef(
        songId: row.songId,
        isCustom: row.isCustom,
        legacyPublicId: row.legacyPublicId,
      ),
      transposition: row.transposition,
      capo: row.capo?.clamp(0, 12),
      autoscrollSpeed: row.autoscrollSpeed,
    );
  }

  @override
  Future<void> upsertTweak(SongTweak tweak) async {
    if (tweak.isDefault) {
      await deleteTweak(tweak.songRef);
      return;
    }
    final normalizedCapo = tweak.capo?.clamp(0, 12);
    await _db
        .into(_db.songTweaksTable)
        .insertOnConflictUpdate(
          SongTweaksTableCompanion.insert(
            storageKey: tweak.songRef.storageKey,
            songId: tweak.songRef.songId,
            isCustom: tweak.songRef.isCustom,
            legacyPublicId: Value(tweak.songRef.legacyPublicId),
            transposition: Value(tweak.transposition),
            capo: Value(normalizedCapo),
            autoscrollSpeed: Value(tweak.autoscrollSpeed),
          ),
        );
  }

  @override
  Future<void> deleteTweak(SongRef ref) async {
    await (_db.delete(
      _db.songTweaksTable,
    )..where((t) => t.storageKey.equals(ref.storageKey))).go();
  }

  @override
  Future<AppSettings> getSettings() async {
    for (final key in [_settingsKey, _settingsBackupKey]) {
      final row = await (_db.select(
        _db.keyValueStoreTable,
      )..where((t) => t.key.equals(key))).getSingleOrNull();
      if (row == null || row.valueJson.isEmpty) continue;
      try {
        return AppSettings.fromJson(_decodeMap(row.valueJson));
      } catch (_) {
        // Fall back to backup slot if primary slot is malformed.
      }
    }
    return AppSettings();
  }

  @override
  Future<void> saveSettings(AppSettings settings) async {
    final encoded = jsonEncode(settings.toJson());
    await _db.transaction(() async {
      await _db
          .into(_db.keyValueStoreTable)
          .insertOnConflictUpdate(
            KeyValueStoreTableCompanion.insert(
              key: _settingsKey,
              valueJson: encoded,
            ),
          );
      await _db
          .into(_db.keyValueStoreTable)
          .insertOnConflictUpdate(
            KeyValueStoreTableCompanion.insert(
              key: _settingsBackupKey,
              valueJson: encoded,
            ),
          );
    });
  }

  static int _tombstoneToMs(int ts) =>
      ts <= 0 ? 0 : (ts < 100000000000 ? ts * 1000 : ts);

  static Map<String, int> _mergeMaxTimestampMaps(
    Map<String, int> a,
    Map<String, int> b, {
    bool normalizeTombstone = false,
  }) {
    final out = Map<String, int>.of(a);
    int cmpVal(int v) => normalizeTombstone ? _tombstoneToMs(v) : v;
    for (final entry in b.entries) {
      final prev = out[entry.key];
      if (prev == null || cmpVal(entry.value) > cmpVal(prev)) {
        out[entry.key] = entry.value;
      }
    }
    return out;
  }

  /// Remaps `public:<legacyId>` keys inside a timestamp/tombstone map to
  /// `public:<uuid>` using [legacyIdToUuid], keeping the max timestamp on
  /// key collisions.
  static ({Map<String, int> map, int remappedCount, bool changed})
  remapLegacyPublicKeyTimestamps(
    Map<String, int> source,
    Map<int, String> legacyIdToUuid, {
    bool normalizeTombstone = false,
  }) {
    if (source.isEmpty || legacyIdToUuid.isEmpty) {
      return (map: source, remappedCount: 0, changed: false);
    }
    final out = <String, int>{};
    var remapped = 0;
    var changed = false;
    int cmpVal(int v) => normalizeTombstone ? _tombstoneToMs(v) : v;

    for (final entry in source.entries) {
      var key = entry.key;
      if (key.startsWith('public:')) {
        final rawId = key.substring('public:'.length);
        final legacyId = int.tryParse(rawId);
        if (legacyId != null && rawId == legacyId.toString()) {
          final uuid = legacyIdToUuid[legacyId];
          if (uuid != null) {
            key = 'public:$uuid';
            remapped++;
            changed = true;
          }
        }
      }
      final prev = out[key];
      if (prev == null || cmpVal(entry.value) > cmpVal(prev)) {
        out[key] = entry.value;
      }
    }
    return (map: out, remappedCount: remapped, changed: changed);
  }

  Future<UserDataSnapshot> _exportSnapshotInTx() async {
    return UserDataSnapshot(
      customSongs: await getCustomSongs(),
      crossTrackSyncState: await getCrossTrackSyncState(),
      favourites: await getFavourites(),
      playlists: await getPlaylists(),
      history: await getHistory(),
      tweaks: await getAllTweaks(),
      settings: await getSettings(),
    );
  }

  @override
  Future<UserDataSnapshot> exportSnapshot() {
    return _db.transaction(_exportSnapshotInTx);
  }

  /// Atomically reads the latest local snapshot, invokes [mergeFn], and writes
  /// back the merged snapshot inside a single database transaction when
  /// `shouldWrite` is true.
  Future<UserDataSnapshot> mergeAndImportSnapshot(
    ({UserDataSnapshot snapshot, bool shouldWrite}) Function(
      UserDataSnapshot latestLocal,
    )
    mergeFn,
  ) {
    return _db.transaction(() async {
      final latestLocal = await _exportSnapshotInTx();
      final result = mergeFn(latestLocal);
      if (result.shouldWrite) {
        await _importSnapshotInTx(result.snapshot, replace: true);
      }
      return result.snapshot;
    });
  }

  @override
  Future<void> importSnapshot(
    UserDataSnapshot snapshot, {
    bool replace = true,
  }) async {
    await _db.transaction(
      () => _importSnapshotInTx(snapshot, replace: replace),
    );
  }

  Future<void> _importSnapshotInTx(
    UserDataSnapshot snapshot, {
    required bool replace,
  }) async {
    if (replace) {
      await _db.delete(_db.customSongsTable).go();
      await _db.delete(_db.favouritesTable).go();
      await _db.delete(_db.playlistsTable).go();
      await _db.delete(_db.historyTable).go();
      await _db.delete(_db.songTweaksTable).go();
    }

    if (snapshot.customSongs.isNotEmpty) {
      await _db.batch((batch) {
        batch.insertAllOnConflictUpdate(
          _db.customSongsTable,
          snapshot.customSongs
              .map(_customSongToCompanion)
              .toList(growable: false),
        );
      });
    }

    if (replace) {
      await saveCrossTrackSyncState(snapshot.crossTrackSyncState);
    } else {
      final existingSync = await getCrossTrackSyncState();
      final incomingSync = snapshot.crossTrackSyncState;
      final maxOrderingTs =
          existingSync.customSongsOrderingUpdatedAtMs >=
              incomingSync.customSongsOrderingUpdatedAtMs
          ? existingSync.customSongsOrderingUpdatedAtMs
          : incomingSync.customSongsOrderingUpdatedAtMs;
      await saveCrossTrackSyncState(
        existingSync.copyWith(
          lastLocalHash: existingSync.lastLocalHash.isNotEmpty
              ? existingSync.lastLocalHash
              : incomingSync.lastLocalHash,
          lastRemoteHash: existingSync.lastRemoteHash.isNotEmpty
              ? existingSync.lastRemoteHash
              : incomingSync.lastRemoteHash,
          localIdToRemoteMap: {
            ...incomingSync.localIdToRemoteMap,
            ...existingSync.localIdToRemoteMap,
          },
          localTrash: _mergeMaxTimestampMaps(
            existingSync.localTrash,
            incomingSync.localTrash,
            normalizeTombstone: true,
          ),
          deletedPlaylists: _mergeMaxTimestampMaps(
            existingSync.deletedPlaylists,
            incomingSync.deletedPlaylists,
            normalizeTombstone: true,
          ),
          deletedFavourites: _mergeMaxTimestampMaps(
            existingSync.deletedFavourites,
            incomingSync.deletedFavourites,
            normalizeTombstone: true,
          ),
          favouriteUpdatedAtMs: _mergeMaxTimestampMaps(
            existingSync.favouriteUpdatedAtMs,
            incomingSync.favouriteUpdatedAtMs,
          ),
          playlistUpdatedAtMs: _mergeMaxTimestampMaps(
            existingSync.playlistUpdatedAtMs,
            incomingSync.playlistUpdatedAtMs,
          ),
          tweakUpdatedAtMs: _mergeMaxTimestampMaps(
            existingSync.tweakUpdatedAtMs,
            incomingSync.tweakUpdatedAtMs,
          ),
          folderUpdatedAtMs: _mergeMaxTimestampMaps(
            existingSync.folderUpdatedAtMs,
            incomingSync.folderUpdatedAtMs,
          ),
          deletedFolders: _mergeMaxTimestampMaps(
            existingSync.deletedFolders,
            incomingSync.deletedFolders,
            normalizeTombstone: true,
          ),
          customSongsOrderingUpdatedAtMs: maxOrderingTs,
        ),
      );
    }

    if (snapshot.favourites.isNotEmpty) {
      final favBaseOrder = replace
          ? 0
          : (await _db.select(_db.favouritesTable).get()).fold<int>(
                  -1,
                  (m, r) => r.sortOrder > m ? r.sortOrder : m,
                ) +
                1;
      await _db.batch((batch) {
        batch.insertAllOnConflictUpdate(_db.favouritesTable, [
          for (var i = 0; i < snapshot.favourites.length; i++)
            FavouritesTableCompanion.insert(
              storageKey: snapshot.favourites[i].storageKey,
              songId: snapshot.favourites[i].songId,
              isCustom: snapshot.favourites[i].isCustom,
              legacyPublicId: Value(snapshot.favourites[i].legacyPublicId),
              sortOrder: Value(favBaseOrder + i),
            ),
        ]);
      });
    }

    if (snapshot.playlists.isNotEmpty) {
      final plBaseOrder = replace
          ? 0
          : (await _db.select(_db.playlistsTable).get()).fold<int>(
                  -1,
                  (m, r) => r.sortOrder > m ? r.sortOrder : m,
                ) +
                1;
      await _db.batch((batch) {
        batch.insertAllOnConflictUpdate(_db.playlistsTable, [
          for (var i = 0; i < snapshot.playlists.length; i++)
            PlaylistsTableCompanion.insert(
              id: snapshot.playlists[i].id,
              name: snapshot.playlists[i].name,
              songsJson: jsonEncode([
                for (final s in snapshot.playlists[i].songs) s.toJson(),
              ]),
              sortOrder: Value(plBaseOrder + i),
            ),
        ]);
      });
    }

    if (snapshot.history.isNotEmpty) {
      final dedupedHistory = <String, HistoryEntry>{};
      for (final entry in snapshot.history) {
        final prev = dedupedHistory[entry.storageKey];
        if (prev == null || entry.timestampMs > prev.timestampMs) {
          dedupedHistory[entry.storageKey] = entry;
        }
      }
      final cappedHistory = dedupedHistory.values.toList()
        ..sort((a, b) => b.timestampMs.compareTo(a.timestampMs));
      await _db.batch((batch) {
        batch.insertAllOnConflictUpdate(_db.historyTable, [
          for (final entry in cappedHistory.take(50))
            HistoryTableCompanion.insert(
              storageKey: entry.storageKey,
              songId: entry.isArtist
                  ? entry.artistName!.trim()
                  : entry.songRef.songId,
              isCustom: entry.isArtist ? false : entry.songRef.isCustom,
              legacyPublicId: Value(
                entry.isArtist ? null : entry.songRef.legacyPublicId,
              ),
              timestampMs: entry.timestampMs,
            ),
        ]);
      });
    }

    if (snapshot.tweaks.isNotEmpty) {
      final nonDefaultTweaks = snapshot.tweaks
          .where((t) => !t.isDefault)
          .toList(growable: false);
      if (nonDefaultTweaks.isNotEmpty) {
        await _db.batch((batch) {
          batch.insertAllOnConflictUpdate(_db.songTweaksTable, [
            for (final tweak in nonDefaultTweaks)
              SongTweaksTableCompanion.insert(
                storageKey: tweak.songRef.storageKey,
                songId: tweak.songRef.songId,
                isCustom: tweak.songRef.isCustom,
                legacyPublicId: Value(tweak.songRef.legacyPublicId),
                transposition: Value(tweak.transposition),
                capo: Value(tweak.capo?.clamp(0, 12)),
                autoscrollSpeed: Value(tweak.autoscrollSpeed),
              ),
          ]);
        });
      }
    }

    if (replace) {
      await saveSettings(snapshot.settings);
    }
  }

  @override
  Future<int> remapLegacyPublicSongIds(Map<int, String> legacyIdToUuid) async {
    if (legacyIdToUuid.isEmpty) return 0;
    var remappedCount = 0;

    SongRef remapRef(SongRef ref) {
      if (!ref.needsLegacyRemap) return ref;
      final uuid = legacyIdToUuid[ref.legacyPublicId!];
      if (uuid == null) return ref;
      remappedCount++;
      return ref.resolveToPublicUuid(uuid);
    }

    await _db.transaction(() async {
      // 1. Custom songs originalSongLegacyId -> originalSongId
      final customSongs = await getCustomSongs();
      for (final song in customSongs) {
        if (song.originalSongId == null && song.originalSongLegacyId != null) {
          final uuid = legacyIdToUuid[song.originalSongLegacyId!];
          if (uuid != null) {
            remappedCount++;
            await upsertCustomSong(song.copyWith(originalSongId: uuid));
          }
        }
      }

      // 2. Favourites (deduplicate by storageKey, detect index-wise change)
      final favourites = await getFavourites();
      var favChanged = false;
      final seenFavKeys = <String>{};
      final dedupedFavs = <SongRef>[];
      for (final ref in favourites) {
        final mapped = remapRef(ref);
        if (mapped != ref) favChanged = true;
        if (seenFavKeys.add(mapped.storageKey)) {
          dedupedFavs.add(mapped);
        } else {
          favChanged = true;
        }
      }
      if (favChanged) {
        await _db.delete(_db.favouritesTable).go();
        await _db.batch((batch) {
          batch.insertAllOnConflictUpdate(_db.favouritesTable, [
            for (var i = 0; i < dedupedFavs.length; i++)
              FavouritesTableCompanion.insert(
                storageKey: dedupedFavs[i].storageKey,
                songId: dedupedFavs[i].songId,
                isCustom: dedupedFavs[i].isCustom,
                legacyPublicId: Value(dedupedFavs[i].legacyPublicId),
                sortOrder: Value(i),
              ),
          ]);
        });
      }

      // 3. Playlists (deduplicate remapped entries within each playlist)
      final playlists = await getPlaylists();
      for (final playlist in playlists) {
        var changed = false;
        final seenSongKeys = <String>{};
        final mappedSongs = <SongRef>[];
        for (final ref in playlist.songs) {
          final mapped = remapRef(ref);
          if (mapped != ref) changed = true;
          if (seenSongKeys.add(mapped.storageKey)) {
            mappedSongs.add(mapped);
          } else {
            changed = true;
          }
        }
        if (changed) {
          await upsertPlaylist(playlist.copyWith(songs: mappedSongs));
        }
      }

      // 4. History (deduplicate by storageKey keeping the newest timestamp)
      final history = await getHistory();
      var historyChanged = false;
      final historyByKey = <String, HistoryEntry>{};
      for (final entry in history) {
        final HistoryEntry candidate;
        if (entry.isArtist) {
          candidate = entry;
        } else {
          final mapped = remapRef(entry.songRef);
          if (mapped != entry.songRef) historyChanged = true;
          candidate = HistoryEntry(
            songRef: mapped,
            timestampMs: entry.timestampMs,
          );
        }
        final existing = historyByKey[candidate.storageKey];
        if (existing == null || candidate.timestampMs > existing.timestampMs) {
          historyByKey[candidate.storageKey] = candidate;
        }
      }
      if (historyChanged) {
        await _db.delete(_db.historyTable).go();
        await _db.batch((batch) {
          batch.insertAllOnConflictUpdate(_db.historyTable, [
            for (final entry in historyByKey.values)
              HistoryTableCompanion.insert(
                storageKey: entry.storageKey,
                songId: entry.isArtist
                    ? entry.artistName!.trim()
                    : entry.songRef.songId,
                isCustom: entry.isArtist ? false : entry.songRef.isCustom,
                legacyPublicId: Value(
                  entry.isArtist ? null : entry.songRef.legacyPublicId,
                ),
                timestampMs: entry.timestampMs,
              ),
          ]);
        });
      }

      // 5. Tweaks (prefer existing non-legacy v2 row over remapped v1 collision)
      final tweaks = await getAllTweaks();
      var tweaksChanged = false;
      final tweaksByKey = <String, ({SongTweak tweak, bool wasLegacy})>{};
      for (final tweak in tweaks) {
        final wasLegacy = tweak.songRef.needsLegacyRemap;
        final mapped = remapRef(tweak.songRef);
        if (mapped != tweak.songRef) tweaksChanged = true;
        final next = tweak.copyWith(songRef: mapped);
        final existing = tweaksByKey[mapped.storageKey];
        if (existing == null || (existing.wasLegacy && !wasLegacy)) {
          tweaksByKey[mapped.storageKey] = (tweak: next, wasLegacy: wasLegacy);
        }
      }
      if (tweaksChanged) {
        await _db.delete(_db.songTweaksTable).go();
        await _db.batch((batch) {
          batch.insertAllOnConflictUpdate(_db.songTweaksTable, [
            for (final item in tweaksByKey.values)
              SongTweaksTableCompanion.insert(
                storageKey: item.tweak.songRef.storageKey,
                songId: item.tweak.songRef.songId,
                isCustom: item.tweak.songRef.isCustom,
                legacyPublicId: Value(item.tweak.songRef.legacyPublicId),
                transposition: Value(item.tweak.transposition),
                capo: Value(item.tweak.capo?.clamp(0, 12)),
                autoscrollSpeed: Value(item.tweak.autoscrollSpeed),
              ),
          ]);
        });
      }

      // 6. Remap public:<legacyId> keys in tombstones & LWW timestamp maps.
      final syncState = await getCrossTrackSyncState();
      final remappedDelFavs = remapLegacyPublicKeyTimestamps(
        syncState.deletedFavourites,
        legacyIdToUuid,
        normalizeTombstone: true,
      );
      final remappedFavTs = remapLegacyPublicKeyTimestamps(
        syncState.favouriteUpdatedAtMs,
        legacyIdToUuid,
      );
      final remappedTweakTs = remapLegacyPublicKeyTimestamps(
        syncState.tweakUpdatedAtMs,
        legacyIdToUuid,
      );
      if (remappedDelFavs.changed ||
          remappedFavTs.changed ||
          remappedTweakTs.changed) {
        remappedCount +=
            remappedDelFavs.remappedCount +
            remappedFavTs.remappedCount +
            remappedTweakTs.remappedCount;
        await saveCrossTrackSyncState(
          syncState.copyWith(
            deletedFavourites: remappedDelFavs.map,
            favouriteUpdatedAtMs: remappedFavTs.map,
            tweakUpdatedAtMs: remappedTweakTs.map,
          ),
        );
      }
    });

    return remappedCount;
  }

  @override
  Future<String?> getMetadataValue(String key) async {
    final row = await (_db.select(
      _db.keyValueStoreTable,
    )..where((t) => t.key.equals(key))).getSingleOrNull();
    return row?.valueJson;
  }

  @override
  Future<void> setMetadataValue(String key, String? value) async {
    if (value == null) {
      await (_db.delete(
        _db.keyValueStoreTable,
      )..where((t) => t.key.equals(key))).go();
      return;
    }
    await _db
        .into(_db.keyValueStoreTable)
        .insertOnConflictUpdate(
          KeyValueStoreTableCompanion.insert(key: key, valueJson: value),
        );
  }

  CustomSongsTableCompanion _customSongToCompanion(CustomSong song) {
    return CustomSongsTableCompanion.insert(
      id: song.id,
      title: song.title,
      artist: Value(song.artist),
      folder: Value(song.folder),
      updateTimeMs: Value(song.updateTimeMs),
      payloadJson: jsonEncode(song.toJson()),
    );
  }

  static Map<String, Object?> _decodeMap(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is Map) {
      return decoded.map((k, v) => MapEntry(k.toString(), v));
    }
    throw const FormatException('Expected JSON object');
  }

  static List<SongRef> _decodeSongRefs(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is List) {
      return [
        for (final item in decoded)
          if (item is Map)
            SongRef.fromJson(item.map((k, v) => MapEntry(k.toString(), v))),
      ];
    }
    return const [];
  }
}
