import 'package:flutter/foundation.dart';

import 'enums.dart';

Map<String, Object?> _asMetadataMap(Object? raw) {
  if (raw is Map) {
    return Map<String, Object?>.unmodifiable(
      raw.map((k, v) => MapEntry(k.toString(), v)),
    );
  }
  return const <String, Object?>{};
}

/// Reference to either an official catalog song or a custom user song.
///
/// When migrated from Android v1, public song references originally stored
/// numeric SQLite IDs (e.g. `"42"`). Those are kept in [legacyPublicId] until
/// the v2 catalog maps them to UUIDs via `Song.legacyId`.
@immutable
class SongRef {
  const SongRef({
    required this.songId,
    required this.isCustom,
    this.legacyPublicId,
  });

  final String songId;
  final bool isCustom;
  final int? legacyPublicId;

  bool get needsLegacyRemap =>
      !isCustom && legacyPublicId != null && songId == legacyPublicId.toString();

  SongRef resolveToPublicUuid(String uuid) =>
      SongRef(songId: uuid, isCustom: false, legacyPublicId: legacyPublicId);

  String get storageKey => '${isCustom ? 'custom' : 'public'}:$songId';

  factory SongRef.fromJson(Map<String, Object?> json) {
    return SongRef(
      songId: (json['song_id'] as String?) ?? '',
      isCustom: (json['is_custom'] as bool?) ?? false,
      legacyPublicId: (json['legacy_public_id'] as num?)?.toInt(),
    );
  }

  Map<String, Object?> toJson() => {
    'song_id': songId,
    'is_custom': isCustom,
    if (legacyPublicId != null) 'legacy_public_id': legacyPublicId,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SongRef &&
          songId == other.songId &&
          isCustom == other.isCustom &&
          legacyPublicId == other.legacyPublicId;

  @override
  int get hashCode => Object.hash(songId, isCustom, legacyPublicId);
}

@immutable
class CustomSongSnapshot {
  CustomSongSnapshot({
    required this.savedAtMs,
    required this.title,
    required this.content,
    this.artist,
    this.chordsNotation,
    Map<String, Object?> metadata = const {},
  }) : metadata = Map<String, Object?>.unmodifiable(metadata);

  final int savedAtMs;
  final String title;
  final String? artist;
  final String content;
  final ChordsNotation? chordsNotation;
  final Map<String, Object?> metadata;

  factory CustomSongSnapshot.fromJson(Map<String, Object?> json) {
    return CustomSongSnapshot(
      savedAtMs: (json['saved_at_ms'] as num?)?.toInt() ?? 0,
      title: (json['title'] as String?) ?? '',
      artist: json['artist'] as String?,
      content: (json['content'] as String?) ?? '',
      chordsNotation: ChordsNotation.fromId(
        (json['chords_notation_id'] as num?)?.toInt(),
      ),
      metadata: _asMetadataMap(json['metadata']),
    );
  }

  Map<String, Object?> toJson() => {
    'saved_at_ms': savedAtMs,
    'title': title,
    'artist': artist,
    'content': content,
    'chords_notation_id': chordsNotation?.id,
    'metadata': metadata,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CustomSongSnapshot &&
          savedAtMs == other.savedAtMs &&
          title == other.title &&
          artist == other.artist &&
          content == other.content &&
          chordsNotation == other.chordsNotation &&
          mapEquals(metadata, other.metadata);

  @override
  int get hashCode =>
      Object.hash(savedAtMs, title, artist, content, chordsNotation);
}

@immutable
class CustomSong {
  CustomSong({
    required this.id,
    required this.title,
    this.artist,
    this.content = '',
    this.folder,
    this.versionNumber = 1,
    this.createTimeMs = 0,
    this.updateTimeMs = 0,
    this.chordsNotation,
    this.language,
    Map<String, Object?> metadata = const {},
    this.originalSongId,
    this.originalSongLegacyId,
    List<CustomSongSnapshot> versionHistory = const [],
  }) : metadata = Map<String, Object?>.unmodifiable(metadata),
       versionHistory = List<CustomSongSnapshot>.unmodifiable(versionHistory);

  final String id;
  final String title;
  final String? artist;
  final String content;
  final String? folder;
  final int versionNumber;
  final int createTimeMs;
  final int updateTimeMs;
  final ChordsNotation? chordsNotation;
  final String? language;
  final Map<String, Object?> metadata;
  final String? originalSongId;
  final int? originalSongLegacyId;
  final List<CustomSongSnapshot> versionHistory;

  int? get key {
    final raw = metadata['key'];
    if (raw is int && raw >= 0 && raw <= 11) return raw;
    if (raw is num && raw.truncateToDouble() == raw) {
      final val = raw.toInt();
      if (val >= 0 && val <= 11) return val;
    }
    return null;
  }

  int? get capo {
    final raw = metadata['capo'];
    if (raw is int && raw >= 1 && raw <= 12) return raw;
    if (raw is num && raw.truncateToDouble() == raw) {
      final val = raw.toInt();
      if (val >= 1 && val <= 12) return val;
    }
    return null;
  }

  String? get comment => metadata['comment'] as String?;
  String? get metre => metadata['metre'] as String?;
  String? get author => metadata['author'] as String?;
  String? get strummingPattern => metadata['strumming_pattern'] as String?;
  int? get tempoBpm => (metadata['tempo_bpm'] as num?)?.toInt();
  double? get scrollSpeed => (metadata['scroll_speed'] as num?)?.toDouble();
  double? get initialDelay => (metadata['initial_delay'] as num?)?.toDouble();

  String get displayName =>
      (artist != null && artist!.isNotEmpty) ? '$title - $artist' : title;

  CustomSong copyWith({
    String? id,
    String? title,
    String? artist,
    bool clearArtist = false,
    String? content,
    String? folder,
    bool clearFolder = false,
    int? versionNumber,
    int? createTimeMs,
    int? updateTimeMs,
    ChordsNotation? chordsNotation,
    String? language,
    Map<String, Object?>? metadata,
    String? originalSongId,
    int? originalSongLegacyId,
    List<CustomSongSnapshot>? versionHistory,
  }) {
    return CustomSong(
      id: id ?? this.id,
      title: title ?? this.title,
      artist: clearArtist ? null : (artist ?? this.artist),
      content: content ?? this.content,
      folder: clearFolder ? null : (folder ?? this.folder),
      versionNumber: versionNumber ?? this.versionNumber,
      createTimeMs: createTimeMs ?? this.createTimeMs,
      updateTimeMs: updateTimeMs ?? this.updateTimeMs,
      chordsNotation: chordsNotation ?? this.chordsNotation,
      language: language ?? this.language,
      metadata: metadata ?? this.metadata,
      originalSongId: originalSongId ?? this.originalSongId,
      originalSongLegacyId: originalSongLegacyId ?? this.originalSongLegacyId,
      versionHistory: versionHistory ?? this.versionHistory,
    );
  }

  factory CustomSong.fromJson(Map<String, Object?> json) {
    final rawHistory = (json['version_history'] as List<Object?>?) ?? const [];
    return CustomSong(
      id: (json['id'] as String?) ?? '',
      title: (json['title'] as String?) ?? '',
      artist: json['artist'] as String?,
      content: (json['content'] as String?) ?? '',
      folder: json['folder'] as String?,
      versionNumber: (json['version_number'] as num?)?.toInt() ?? 1,
      createTimeMs: (json['create_time_ms'] as num?)?.toInt() ?? 0,
      updateTimeMs: (json['update_time_ms'] as num?)?.toInt() ?? 0,
      chordsNotation: ChordsNotation.fromId(
        (json['chords_notation_id'] as num?)?.toInt(),
      ),
      language: json['language'] as String?,
      metadata: _asMetadataMap(json['metadata']),
      originalSongId: json['original_song_id'] as String?,
      originalSongLegacyId: (json['original_song_legacy_id'] as num?)?.toInt(),
      versionHistory: [
        for (final item in rawHistory)
          if (item is Map)
            CustomSongSnapshot.fromJson(
              item.map((k, v) => MapEntry(k.toString(), v)),
            ),
      ],
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'artist': artist,
    'content': content,
    'folder': folder,
    'version_number': versionNumber,
    'create_time_ms': createTimeMs,
    'update_time_ms': updateTimeMs,
    'chords_notation_id': chordsNotation?.id,
    'language': language,
    'metadata': metadata,
    'original_song_id': originalSongId,
    'original_song_legacy_id': originalSongLegacyId,
    'version_history': [for (final snap in versionHistory) snap.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CustomSong &&
          id == other.id &&
          title == other.title &&
          artist == other.artist &&
          content == other.content &&
          folder == other.folder &&
          versionNumber == other.versionNumber &&
          createTimeMs == other.createTimeMs &&
          updateTimeMs == other.updateTimeMs &&
          chordsNotation == other.chordsNotation &&
          language == other.language &&
          mapEquals(metadata, other.metadata) &&
          originalSongId == other.originalSongId &&
          originalSongLegacyId == other.originalSongLegacyId &&
          listEquals(versionHistory, other.versionHistory);

  @override
  int get hashCode => Object.hash(
    id,
    title,
    artist,
    content,
    folder,
    versionNumber,
    createTimeMs,
    updateTimeMs,
    chordsNotation,
    language,
    originalSongId,
    originalSongLegacyId,
  );
}

@immutable
class CrossTrackSyncState {
  CrossTrackSyncState({
    this.lastLocalHash = '',
    this.lastRemoteHash = '',
    Map<String, String> localIdToRemoteMap = const {},
    Map<String, int> localTrash = const {},
    Map<String, int> deletedPlaylists = const {},
    Map<String, int> deletedFavourites = const {},
    Map<String, int> favouriteUpdatedAtMs = const {},
    Map<String, int> playlistUpdatedAtMs = const {},
    Map<String, int> tweakUpdatedAtMs = const {},
    Map<String, int> folderUpdatedAtMs = const {},
    Map<String, int> deletedFolders = const {},
    this.customSongsOrderingUpdatedAtMs = 0,
  }) : localIdToRemoteMap = Map<String, String>.unmodifiable(
         localIdToRemoteMap,
       ),
       localTrash = Map<String, int>.unmodifiable(localTrash),
       deletedPlaylists = Map<String, int>.unmodifiable(deletedPlaylists),
       deletedFavourites = Map<String, int>.unmodifiable(deletedFavourites),
       favouriteUpdatedAtMs = Map<String, int>.unmodifiable(
         favouriteUpdatedAtMs,
       ),
       playlistUpdatedAtMs = Map<String, int>.unmodifiable(playlistUpdatedAtMs),
       tweakUpdatedAtMs = Map<String, int>.unmodifiable(tweakUpdatedAtMs),
       folderUpdatedAtMs = Map<String, int>.unmodifiable(folderUpdatedAtMs),
       deletedFolders = Map<String, int>.unmodifiable(deletedFolders);

  final String lastLocalHash;
  final String lastRemoteHash;
  final Map<String, String> localIdToRemoteMap;
  final Map<String, int> localTrash;
  final Map<String, int> deletedPlaylists;
  final Map<String, int> deletedFavourites;
  final Map<String, int> favouriteUpdatedAtMs;
  final Map<String, int> playlistUpdatedAtMs;
  final Map<String, int> tweakUpdatedAtMs;
  final Map<String, int> folderUpdatedAtMs;
  final Map<String, int> deletedFolders;
  final int customSongsOrderingUpdatedAtMs;

  CrossTrackSyncState copyWith({
    String? lastLocalHash,
    String? lastRemoteHash,
    Map<String, String>? localIdToRemoteMap,
    Map<String, int>? localTrash,
    Map<String, int>? deletedPlaylists,
    Map<String, int>? deletedFavourites,
    Map<String, int>? favouriteUpdatedAtMs,
    Map<String, int>? playlistUpdatedAtMs,
    Map<String, int>? tweakUpdatedAtMs,
    Map<String, int>? folderUpdatedAtMs,
    Map<String, int>? deletedFolders,
    int? customSongsOrderingUpdatedAtMs,
  }) {
    return CrossTrackSyncState(
      lastLocalHash: lastLocalHash ?? this.lastLocalHash,
      lastRemoteHash: lastRemoteHash ?? this.lastRemoteHash,
      localIdToRemoteMap: localIdToRemoteMap ?? this.localIdToRemoteMap,
      localTrash: localTrash ?? this.localTrash,
      deletedPlaylists: deletedPlaylists ?? this.deletedPlaylists,
      deletedFavourites: deletedFavourites ?? this.deletedFavourites,
      favouriteUpdatedAtMs: favouriteUpdatedAtMs ?? this.favouriteUpdatedAtMs,
      playlistUpdatedAtMs: playlistUpdatedAtMs ?? this.playlistUpdatedAtMs,
      tweakUpdatedAtMs: tweakUpdatedAtMs ?? this.tweakUpdatedAtMs,
      folderUpdatedAtMs: folderUpdatedAtMs ?? this.folderUpdatedAtMs,
      deletedFolders: deletedFolders ?? this.deletedFolders,
      customSongsOrderingUpdatedAtMs:
          customSongsOrderingUpdatedAtMs ?? this.customSongsOrderingUpdatedAtMs,
    );
  }

  static Map<String, int> _parseIntMap(Object? raw) {
    if (raw is! Map) return const {};
    return raw.map((k, v) => MapEntry(k.toString(), (v as num?)?.toInt() ?? 0));
  }

  factory CrossTrackSyncState.fromJson(Map<String, Object?> json) {
    final rawMap = json['local_id_to_remote_map'];
    return CrossTrackSyncState(
      lastLocalHash: (json['last_local_hash'] as String?) ?? '',
      lastRemoteHash: (json['last_remote_hash'] as String?) ?? '',
      localIdToRemoteMap: rawMap is Map
          ? rawMap.map((k, v) => MapEntry(k.toString(), v.toString()))
          : const {},
      localTrash: _parseIntMap(json['local_trash']),
      deletedPlaylists: _parseIntMap(json['deleted_playlists']),
      deletedFavourites: _parseIntMap(json['deleted_favourites']),
      favouriteUpdatedAtMs: _parseIntMap(json['favourite_updated_at_ms']),
      playlistUpdatedAtMs: _parseIntMap(json['playlist_updated_at_ms']),
      tweakUpdatedAtMs: _parseIntMap(json['tweak_updated_at_ms']),
      folderUpdatedAtMs: _parseIntMap(json['folder_updated_at_ms']),
      deletedFolders: _parseIntMap(json['deleted_folders']),
      customSongsOrderingUpdatedAtMs:
          (json['custom_songs_ordering_updated_at_ms'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, Object?> toJson() => {
    'last_local_hash': lastLocalHash,
    'last_remote_hash': lastRemoteHash,
    'local_id_to_remote_map': localIdToRemoteMap,
    'local_trash': localTrash,
    'deleted_playlists': deletedPlaylists,
    'deleted_favourites': deletedFavourites,
    'favourite_updated_at_ms': favouriteUpdatedAtMs,
    'playlist_updated_at_ms': playlistUpdatedAtMs,
    'tweak_updated_at_ms': tweakUpdatedAtMs,
    'folder_updated_at_ms': folderUpdatedAtMs,
    'deleted_folders': deletedFolders,
    'custom_songs_ordering_updated_at_ms': customSongsOrderingUpdatedAtMs,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CrossTrackSyncState &&
          lastLocalHash == other.lastLocalHash &&
          lastRemoteHash == other.lastRemoteHash &&
          mapEquals(localIdToRemoteMap, other.localIdToRemoteMap) &&
          mapEquals(localTrash, other.localTrash) &&
          mapEquals(deletedPlaylists, other.deletedPlaylists) &&
          mapEquals(deletedFavourites, other.deletedFavourites) &&
          mapEquals(favouriteUpdatedAtMs, other.favouriteUpdatedAtMs) &&
          mapEquals(playlistUpdatedAtMs, other.playlistUpdatedAtMs) &&
          mapEquals(tweakUpdatedAtMs, other.tweakUpdatedAtMs) &&
          mapEquals(folderUpdatedAtMs, other.folderUpdatedAtMs) &&
          mapEquals(deletedFolders, other.deletedFolders) &&
          customSongsOrderingUpdatedAtMs ==
              other.customSongsOrderingUpdatedAtMs;

  @override
  int get hashCode => Object.hash(lastLocalHash, lastRemoteHash);
}

@immutable
class Playlist {
  Playlist({
    required this.id,
    required this.name,
    List<SongRef> songs = const [],
  }) : songs = List<SongRef>.unmodifiable(songs);

  final String id;
  final String name;
  final List<SongRef> songs;

  Playlist copyWith({String? id, String? name, List<SongRef>? songs}) {
    return Playlist(
      id: id ?? this.id,
      name: name ?? this.name,
      songs: songs ?? this.songs,
    );
  }

  factory Playlist.fromJson(Map<String, Object?> json) {
    final rawSongs = (json['songs'] as List<Object?>?) ?? const [];
    return Playlist(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] as String?) ?? '',
      songs: [
        for (final item in rawSongs)
          if (item is Map)
            SongRef.fromJson(item.map((k, v) => MapEntry(k.toString(), v))),
      ],
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'songs': [for (final s in songs) s.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Playlist &&
          id == other.id &&
          name == other.name &&
          listEquals(songs, other.songs);

  @override
  int get hashCode => Object.hash(id, name, songs.length);
}

@immutable
class HistoryEntry {
  const HistoryEntry({
    required this.songRef,
    required this.timestampMs,
    this.artistName,
  });

  const HistoryEntry.artist({
    required String this.artistName,
    required this.timestampMs,
  }) : songRef = const SongRef(songId: '', isCustom: false);

  final SongRef songRef;
  final String? artistName;
  final int timestampMs;

  bool get isArtist => artistName != null && artistName!.trim().isNotEmpty;

  String get storageKey =>
      isArtist ? 'artist:${artistName!.trim().toLowerCase()}' : songRef.storageKey;

  factory HistoryEntry.fromJson(Map<String, Object?> json) {
    final rawArtist = (json['artist_name'] as String?)?.trim();
    final ts = (json['timestamp_ms'] as num?)?.toInt() ?? 0;
    if (rawArtist != null && rawArtist.isNotEmpty) {
      return HistoryEntry.artist(artistName: rawArtist, timestampMs: ts);
    }
    final refMap = json['song_ref'];
    return HistoryEntry(
      songRef: refMap is Map
          ? SongRef.fromJson(refMap.map((k, v) => MapEntry(k.toString(), v)))
          : const SongRef(songId: '', isCustom: false),
      timestampMs: ts,
    );
  }

  Map<String, Object?> toJson() => isArtist
      ? {'artist_name': artistName!.trim(), 'timestamp_ms': timestampMs}
      : {'song_ref': songRef.toJson(), 'timestamp_ms': timestampMs};

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HistoryEntry &&
          songRef == other.songRef &&
          artistName == other.artistName &&
          timestampMs == other.timestampMs;

  @override
  int get hashCode => Object.hash(songRef, artistName, timestampMs);
}

@immutable
class SongTweak {
  const SongTweak({
    required this.songRef,
    this.transposition = 0,
    this.capo,
    this.autoscrollSpeed,
  });

  final SongRef songRef;
  final int transposition;
  final int? capo;
  final double? autoscrollSpeed;

  /// `capo == null` means no user preference (use song metadata default if set).
  /// `capo == 0` explicitly disables capo (overriding a song metadata capo).
  /// `capo == 1..12` sets a user-preferred capo fret.
  bool get isDefault =>
      transposition == 0 && capo == null && autoscrollSpeed == null;

  SongTweak copyWith({
    SongRef? songRef,
    int? transposition,
    int? capo,
    bool clearCapo = false,
    double? autoscrollSpeed,
    bool clearAutoscrollSpeed = false,
  }) {
    return SongTweak(
      songRef: songRef ?? this.songRef,
      transposition: transposition ?? this.transposition,
      capo: clearCapo ? null : (capo ?? this.capo),
      autoscrollSpeed: clearAutoscrollSpeed
          ? null
          : (autoscrollSpeed ?? this.autoscrollSpeed),
    );
  }

  factory SongTweak.fromJson(Map<String, Object?> json) {
    final refMap = json['song_ref'];
    final rawCapo = (json['capo'] as num?)?.toInt();
    return SongTweak(
      songRef: refMap is Map
          ? SongRef.fromJson(refMap.map((k, v) => MapEntry(k.toString(), v)))
          : const SongRef(songId: '', isCustom: false),
      transposition: (json['transposition'] as num?)?.toInt() ?? 0,
      capo: rawCapo?.clamp(0, 12),
      autoscrollSpeed: (json['autoscroll_speed'] as num?)?.toDouble(),
    );
  }

  Map<String, Object?> toJson() => {
    'song_ref': songRef.toJson(),
    'transposition': transposition,
    if (capo != null) 'capo': capo,
    if (autoscrollSpeed != null) 'autoscroll_speed': autoscrollSpeed,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SongTweak &&
          songRef == other.songRef &&
          transposition == other.transposition &&
          capo == other.capo &&
          autoscrollSpeed == other.autoscrollSpeed;

  @override
  int get hashCode =>
      Object.hash(songRef, transposition, capo, autoscrollSpeed);
}
