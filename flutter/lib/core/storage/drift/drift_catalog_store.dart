import 'dart:convert';

import 'package:drift/drift.dart';

import '../../models/catalog_models.dart';
import '../catalog_store.dart';
import 'songbook_database.dart';

const String _syncStateKey = 'catalog_sync_state';

class DriftCatalogStore implements CatalogStore {
  DriftCatalogStore(this._db);

  final SongbookDatabase _db;

  @override
  Future<CatalogSyncState> getSyncState() async {
    final row = await (_db.select(
      _db.keyValueStoreTable,
    )..where((t) => t.key.equals(_syncStateKey))).getSingleOrNull();
    if (row == null) return const CatalogSyncState();
    final decoded = jsonDecode(row.valueJson);
    if (decoded is Map) {
      return CatalogSyncState.fromJson(
        decoded.map((k, v) => MapEntry(k.toString(), v)),
      );
    }
    return const CatalogSyncState();
  }

  @override
  Future<void> saveSyncState(CatalogSyncState state) async {
    await _db
        .into(_db.keyValueStoreTable)
        .insertOnConflictUpdate(
          KeyValueStoreTableCompanion.insert(
            key: _syncStateKey,
            valueJson: jsonEncode(state.toJson()),
          ),
        );
  }

  @override
  Future<List<Song>> getAllSongs() async {
    final rows = await _db.select(_db.catalogSongs).get();
    return rows.map(_rowToSong).toList(growable: false);
  }

  @override
  Future<Song?> getSongById(String id) async {
    final row = await (_db.select(
      _db.catalogSongs,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    return row == null ? null : _rowToSong(row);
  }

  @override
  Future<String?> findSongIdByLegacyId(int legacyId) async {
    final row = await (_db.select(_db.catalogSongs)
          ..where((t) => t.legacyId.equals(legacyId))
          ..limit(1))
        .getSingleOrNull();
    return row?.id;
  }

  @override
  Future<Map<int, String>> getLegacyIdToUuidMap() async {
    final rows = await (_db.select(
      _db.catalogSongs,
    )..where((t) => t.legacyId.isNotNull())).get();
    return {
      for (final row in rows)
        if (row.legacyId != null) row.legacyId!: row.id,
    };
  }

  @override
  Future<List<Artist>> getAllArtists() async {
    final rows = await (_db.select(
      _db.catalogArtists,
    )..orderBy([(t) => OrderingTerm.asc(t.name)])).get();
    return [
      for (final row in rows)
        Artist(id: row.id, legacyId: row.legacyId, name: row.name),
    ];
  }

  @override
  Future<void> upsertSongs(List<Song> songs) async {
    if (songs.isEmpty) return;
    await _db.batch((batch) {
      batch.insertAllOnConflictUpdate(
        _db.catalogSongs,
        songs.map(_songToCompanion).toList(growable: false),
      );
    });
  }

  @override
  Future<void> deleteSong(String id) async {
    await (_db.delete(_db.catalogSongs)..where((t) => t.id.equals(id))).go();
  }

  @override
  Future<void> upsertArtists(List<Artist> artists) async {
    if (artists.isEmpty) return;
    await _db.batch((batch) {
      batch.insertAllOnConflictUpdate(
        _db.catalogArtists,
        artists.map(_artistToCompanion).toList(growable: false),
      );
    });
  }

  @override
  Future<void> deleteArtist(String id) async {
    await (_db.delete(_db.catalogArtists)..where((t) => t.id.equals(id))).go();
  }

  @override
  Future<void> replaceFullCatalog({
    required List<Song> songs,
    required List<Artist> artists,
    required CatalogSyncState syncState,
  }) async {
    await _db.transaction(() async {
      await _db.delete(_db.catalogSongs).go();
      await _db.delete(_db.catalogArtists).go();
      if (songs.isNotEmpty) {
        await _db.batch((batch) {
          batch.insertAllOnConflictUpdate(
            _db.catalogSongs,
            songs.map(_songToCompanion).toList(growable: false),
          );
        });
      }
      if (artists.isNotEmpty) {
        await _db.batch((batch) {
          batch.insertAllOnConflictUpdate(
            _db.catalogArtists,
            artists.map(_artistToCompanion).toList(growable: false),
          );
        });
      }
      await saveSyncState(syncState);
    });
  }

  @override
  Future<void> applyChangeEvents({
    required List<CatalogChangeEvent> events,
    required CatalogSyncState nextSyncState,
  }) async {
    await _db.transaction(() async {
      final ordered = List<CatalogChangeEvent>.of(events)
        ..sort((a, b) => a.revision.compareTo(b.revision));

      var resolvedSyncState = nextSyncState;
      for (final event in ordered) {
        switch (event.type) {
          case CatalogChangeType.songUpsert:
            final song = Song.fromJson(event.data);
            await _db
                .into(_db.catalogSongs)
                .insertOnConflictUpdate(_songToCompanion(song));
            if (song.artists.isNotEmpty) {
              await _db.batch((batch) {
                batch.insertAllOnConflictUpdate(
                  _db.catalogArtists,
                  song.artists.map(_artistToCompanion).toList(growable: false),
                );
              });
            }
          case CatalogChangeType.songDelete:
            final id = event.data['id'] as String?;
            if (id != null && id.isNotEmpty) {
              await deleteSong(id);
            }
          case CatalogChangeType.artistUpsert:
            final artist = Artist.fromJson(event.data);
            await _db
                .into(_db.catalogArtists)
                .insertOnConflictUpdate(_artistToCompanion(artist));
            // Keep denormalized song artist names in sync with renamed artists.
            final matchingRows = await (_db.select(
              _db.catalogSongs,
            )..where((t) => t.artistsJson.contains(artist.id))).get();
            for (final row in matchingRows) {
              final song = _rowToSong(row);
              var updatedAny = false;
              final nextArtists = [
                for (final a in song.artists)
                  if (a.id == artist.id)
                    (() {
                      if (a.name != artist.name ||
                          a.legacyId != artist.legacyId) {
                        updatedAny = true;
                      }
                      return artist;
                    })()
                  else
                    a,
              ];
              if (updatedAny) {
                await (_db.update(_db.catalogSongs)
                      ..where((t) => t.id.equals(row.id)))
                    .write(
                      CatalogSongsCompanion(
                        artistsJson: Value(
                          jsonEncode([for (final a in nextArtists) a.toJson()]),
                        ),
                      ),
                    );
              }
            }
          case CatalogChangeType.artistDelete:
            final id = event.data['id'] as String?;
            if (id != null && id.isNotEmpty) {
              await deleteArtist(id);
            }
          case CatalogChangeType.catalogVersion:
            final version = (event.data['version'] as num?)?.toInt();
            if (version != null) {
              resolvedSyncState = resolvedSyncState.copyWith(
                catalogVersion: version,
                updatedAt: event.changedAt,
              );
            }
        }
      }
      await saveSyncState(resolvedSyncState);
    });
  }

  CatalogSongsCompanion _songToCompanion(Song song) {
    return CatalogSongsCompanion.insert(
      id: song.id,
      legacyId: Value(song.legacyId),
      title: song.title,
      rank: Value(song.rank),
      defaultVersionId: Value(song.defaultVersionId),
      artistsJson: jsonEncode([for (final a in song.artists) a.toJson()]),
      metadataJson: jsonEncode(song.metadata),
      versionsJson: jsonEncode([for (final v in song.versions) v.toJson()]),
      createdAtIso: Value(song.createdAt?.toUtc().toIso8601String()),
      updatedAtIso: Value(song.updatedAt?.toUtc().toIso8601String()),
    );
  }

  CatalogArtistsCompanion _artistToCompanion(Artist artist) {
    return CatalogArtistsCompanion.insert(
      id: artist.id,
      legacyId: Value(artist.legacyId),
      name: artist.name,
    );
  }

  Song _rowToSong(CatalogSong row) {
    final artistsRaw = jsonDecode(row.artistsJson);
    final metadataRaw = jsonDecode(row.metadataJson);
    final versionsRaw = jsonDecode(row.versionsJson);

    return Song(
      id: row.id,
      legacyId: row.legacyId,
      title: row.title,
      rank: row.rank,
      defaultVersionId: row.defaultVersionId,
      artists: artistsRaw is List
          ? [
              for (final item in artistsRaw)
                if (item is Map)
                  Artist.fromJson(
                    item.map((k, v) => MapEntry(k.toString(), v)),
                  ),
            ]
          : const [],
      metadata: metadataRaw is Map
          ? metadataRaw.map((k, v) => MapEntry(k.toString(), v))
          : const {},
      versions: versionsRaw is List
          ? [
              for (final item in versionsRaw)
                if (item is Map)
                  SongVersion.fromJson(
                    item.map((k, v) => MapEntry(k.toString(), v)),
                    parentSongId: row.id,
                    defaultVersionId: row.defaultVersionId,
                  ),
            ]
          : const [],
      createdAt: row.createdAtIso == null
          ? null
          : DateTime.tryParse(row.createdAtIso!)?.toUtc(),
      updatedAt: row.updatedAtIso == null
          ? null
          : DateTime.tryParse(row.updatedAtIso!)?.toUtc(),
    );
  }
}
