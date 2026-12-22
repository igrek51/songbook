import 'package:flutter/foundation.dart';

import '../models/models.dart';

/// Complete portable snapshot of all user-owned Songbook data (used for
/// portable JSON backups, v1 migration, and atomic import/restore).
@immutable
class UserDataSnapshot {
  UserDataSnapshot({
    this.schemaVersion = 2,
    List<CustomSong> customSongs = const [],
    CrossTrackSyncState? crossTrackSyncState,
    List<SongRef> favourites = const [],
    List<Playlist> playlists = const [],
    List<HistoryEntry> history = const [],
    List<SongTweak> tweaks = const [],
    AppSettings? settings,
  }) : customSongs = List<CustomSong>.unmodifiable(customSongs),
       crossTrackSyncState = crossTrackSyncState ?? CrossTrackSyncState(),
       favourites = List<SongRef>.unmodifiable(favourites),
       playlists = List<Playlist>.unmodifiable(playlists),
       history = List<HistoryEntry>.unmodifiable(history),
       tweaks = List<SongTweak>.unmodifiable(tweaks),
       settings = settings ?? AppSettings();

  final int schemaVersion;
  final List<CustomSong> customSongs;
  final CrossTrackSyncState crossTrackSyncState;
  final List<SongRef> favourites;
  final List<Playlist> playlists;
  final List<HistoryEntry> history;
  final List<SongTweak> tweaks;
  final AppSettings settings;

  factory UserDataSnapshot.fromJson(Map<String, Object?> json) {
    final rawSongs = (json['custom_songs'] as List<Object?>?) ?? const [];
    final rawFavs = (json['favourites'] as List<Object?>?) ?? const [];
    final rawPlaylists = (json['playlists'] as List<Object?>?) ?? const [];
    final rawHistory = (json['history'] as List<Object?>?) ?? const [];
    final rawTweaks = (json['tweaks'] as List<Object?>?) ?? const [];
    final rawSync = json['cross_track_sync_state'];
    final rawSettings = json['settings'];

    return UserDataSnapshot(
      schemaVersion: (json['schema_version'] as num?)?.toInt() ?? 2,
      customSongs: [
        for (final item in rawSongs)
          if (item is Map)
            CustomSong.fromJson(item.map((k, v) => MapEntry(k.toString(), v))),
      ],
      crossTrackSyncState: rawSync is Map
          ? CrossTrackSyncState.fromJson(
              rawSync.map((k, v) => MapEntry(k.toString(), v)),
            )
          : CrossTrackSyncState(),
      favourites: [
        for (final item in rawFavs)
          if (item is Map)
            SongRef.fromJson(item.map((k, v) => MapEntry(k.toString(), v))),
      ],
      playlists: [
        for (final item in rawPlaylists)
          if (item is Map)
            Playlist.fromJson(item.map((k, v) => MapEntry(k.toString(), v))),
      ],
      history: [
        for (final item in rawHistory)
          if (item is Map)
            HistoryEntry.fromJson(
              item.map((k, v) => MapEntry(k.toString(), v)),
            ),
      ],
      tweaks: [
        for (final item in rawTweaks)
          if (item is Map)
            SongTweak.fromJson(item.map((k, v) => MapEntry(k.toString(), v))),
      ],
      settings: rawSettings is Map
          ? AppSettings.fromJson(
              rawSettings.map((k, v) => MapEntry(k.toString(), v)),
            )
          : AppSettings(),
    );
  }

  Map<String, Object?> toJson() => {
    'schema_version': schemaVersion,
    'custom_songs': [for (final s in customSongs) s.toJson()],
    'cross_track_sync_state': crossTrackSyncState.toJson(),
    'favourites': [for (final f in favourites) f.toJson()],
    'playlists': [for (final p in playlists) p.toJson()],
    'history': [for (final h in history) h.toJson()],
    'tweaks': [for (final t in tweaks) t.toJson()],
    'settings': settings.toJson(),
  };
}

/// Storage contract for all user-owned data (custom songs, favourites,
/// playlists, open history, per-song tweaks, settings, and CrossTrack state).
abstract interface class UserDataStore {
  Future<List<CustomSong>> getCustomSongs();
  Future<CustomSong?> getCustomSongById(String id);
  Future<void> upsertCustomSong(CustomSong song);
  Future<void> deleteCustomSong(String id);

  Future<CrossTrackSyncState> getCrossTrackSyncState();
  Future<void> saveCrossTrackSyncState(CrossTrackSyncState state);

  Future<List<SongRef>> getFavourites();
  Future<void> setFavourite(SongRef ref, {required bool isFavourite});

  Future<List<Playlist>> getPlaylists();
  Future<void> upsertPlaylist(Playlist playlist);
  Future<void> deletePlaylist(String id);
  Future<void> reorderPlaylists(List<String> orderedIds);

  Future<List<HistoryEntry>> getHistory();
  Future<void> recordSongOpen(SongRef ref, int timestampMs, {int maxEntries = 50});
  Future<void> recordArtistOpen(
    String artistName,
    int timestampMs, {
    int maxEntries = 50,
  });
  Future<void> removeHistoryEntry(String storageKey);
  Future<void> clearHistory();

  Future<List<SongTweak>> getAllTweaks();
  Future<SongTweak?> getTweak(SongRef ref);
  Future<void> upsertTweak(SongTweak tweak);
  Future<void> deleteTweak(SongRef ref);

  Future<AppSettings> getSettings();
  Future<void> saveSettings(AppSettings settings);

  Future<UserDataSnapshot> exportSnapshot();
  Future<void> importSnapshot(UserDataSnapshot snapshot, {bool replace = true});

  /// Resolves any migrated legacy numeric public song IDs into API v2 UUIDs
  /// using [legacyIdToUuid]. Returns the number of remapped references.
  Future<int> remapLegacyPublicSongIds(Map<int, String> legacyIdToUuid);

  /// Reads an internal key-value metadata string stored in Drift.
  Future<String?> getMetadataValue(String key);

  /// Persists (or deletes when [value] is null) an internal metadata string in Drift.
  Future<void> setMetadataValue(String key, String? value);
}
