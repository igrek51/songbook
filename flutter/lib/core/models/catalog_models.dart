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

int? _parseOfficialKey(Object? raw) {
  if (raw is int && raw >= 0 && raw <= 11) return raw;
  if (raw is num && raw.truncateToDouble() == raw) {
    final val = raw.toInt();
    if (val >= 0 && val <= 11) return val;
  }
  return null;
}

int? _parseOfficialCapo(Object? raw) {
  if (raw is int && raw >= 1 && raw <= 12) return raw;
  if (raw is num && raw.truncateToDouble() == raw) {
    final val = raw.toInt();
    if (val >= 1 && val <= 12) return val;
  }
  return null;
}

DateTime? _parseDateTime(Object? raw) {
  if (raw is String && raw.isNotEmpty) {
    return DateTime.tryParse(raw)?.toUtc();
  }
  return null;
}

@immutable
class Artist {
  const Artist({
    required this.id,
    required this.name,
    this.legacyId,
  });

  final String id;
  final String name;
  final int? legacyId;

  factory Artist.fromJson(Map<String, Object?> json) {
    return Artist(
      id: (json['id'] as String?) ?? '',
      name: (json['name'] as String?) ?? '',
      legacyId: (json['legacy_id'] as num?)?.toInt(),
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    if (legacyId != null) 'legacy_id': legacyId,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Artist &&
          id == other.id &&
          name == other.name &&
          legacyId == other.legacyId;

  @override
  int get hashCode => Object.hash(id, name, legacyId);
}

@immutable
class SongVersion {
  SongVersion({
    required this.id,
    required this.songId,
    required this.versionNumber,
    required this.content,
    this.legacyId,
    this.isDefault = false,
    this.language,
    Map<String, Object?> metadata = const {},
    this.createdAt,
    this.updatedAt,
  }) : metadata = Map<String, Object?>.unmodifiable(metadata);

  final String id;
  final int? legacyId;
  final String songId;
  final int versionNumber;
  final bool isDefault;
  final String? language;
  final String content;
  final Map<String, Object?> metadata;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  ChordsNotation? get chordsNotation {
    final raw = metadata['chords_notation'];
    if (raw is num) return ChordsNotation.fromId(raw.toInt());
    if (raw is String) return ChordsNotation.fromLegacyName(raw);
    return null;
  }

  String? get tabs => metadata['tabs'] as String?;
  int? get key => _parseOfficialKey(metadata['key']);
  int? get capo => _parseOfficialCapo(metadata['capo']);
  int? get tempoBpm => (metadata['tempo_bpm'] as num?)?.toInt();
  String? get strummingPattern => metadata['strumming_pattern'] as String?;
  String? get metre => metadata['metre'] as String?;
  double? get scrollSpeed => (metadata['scroll_speed'] as num?)?.toDouble();
  double? get initialDelay => (metadata['initial_delay'] as num?)?.toDouble();
  String? get difficulty => metadata['difficulty'] as String?;
  String? get tuning => metadata['tuning'] as String?;

  factory SongVersion.fromJson(
    Map<String, Object?> json, {
    String? parentSongId,
    String? defaultVersionId,
  }) {
    final id = (json['id'] as String?) ?? '';
    return SongVersion(
      id: id,
      legacyId: (json['legacy_id'] as num?)?.toInt(),
      songId: (json['song_id'] as String?) ?? parentSongId ?? '',
      versionNumber: (json['version_number'] as num?)?.toInt() ?? 1,
      isDefault:
          (json['is_default'] as bool?) ??
          (defaultVersionId != null && defaultVersionId == id),
      language: json['language'] as String?,
      content: (json['content'] as String?) ?? '',
      metadata: _asMetadataMap(json['metadata']),
      createdAt: _parseDateTime(json['created_at']),
      updatedAt: _parseDateTime(json['updated_at']),
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    if (legacyId != null) 'legacy_id': legacyId,
    'song_id': songId,
    'version_number': versionNumber,
    'is_default': isDefault,
    'language': language,
    'content': content,
    'metadata': metadata,
    'created_at': createdAt?.toUtc().toIso8601String(),
    'updated_at': updatedAt?.toUtc().toIso8601String(),
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SongVersion &&
          id == other.id &&
          legacyId == other.legacyId &&
          songId == other.songId &&
          versionNumber == other.versionNumber &&
          isDefault == other.isDefault &&
          language == other.language &&
          content == other.content &&
          mapEquals(metadata, other.metadata) &&
          createdAt == other.createdAt &&
          updatedAt == other.updatedAt;

  @override
  int get hashCode => Object.hash(
    id,
    legacyId,
    songId,
    versionNumber,
    isDefault,
    language,
    content,
    createdAt,
    updatedAt,
  );
}

@immutable
class Song {
  Song({
    required this.id,
    required this.title,
    this.legacyId,
    List<Artist> artists = const [],
    this.rank,
    Map<String, Object?> metadata = const {},
    this.defaultVersionId,
    List<SongVersion> versions = const [],
    this.createdAt,
    this.updatedAt,
  }) : artists = List<Artist>.unmodifiable(artists),
       metadata = Map<String, Object?>.unmodifiable(metadata),
       versions = List<SongVersion>.unmodifiable(versions);

  final String id;
  final int? legacyId;
  final String title;
  final List<Artist> artists;
  final double? rank;
  final Map<String, Object?> metadata;
  final String? defaultVersionId;
  final List<SongVersion> versions;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  String? get author => metadata['author'] as String?;
  String? get comment => metadata['comment'] as String?;
  int? get key => _parseOfficialKey(metadata['key']);
  int? get capo => _parseOfficialCapo(metadata['capo']);

  List<String> get tags {
    final raw = metadata['tags'];
    if (raw is List) {
      return raw.map((e) => e.toString()).toList(growable: false);
    }
    if (raw is String && raw.trim().isNotEmpty) {
      return raw
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList(growable: false);
    }
    return const [];
  }

  String get artistsDisplay => artists.map((a) => a.name).join(', ');

  SongVersion? get defaultVersion {
    if (versions.isEmpty) return null;
    if (defaultVersionId != null) {
      for (final version in versions) {
        if (version.id == defaultVersionId) return version;
      }
    }
    for (final version in versions) {
      if (version.isDefault) return version;
    }
    return versions.first;
  }

  factory Song.fromJson(Map<String, Object?> json) {
    final songId = (json['id'] as String?) ?? '';
    final defaultVerId = json['default_version_id'] as String?;
    final rawArtists = (json['artists'] as List<Object?>?) ?? const [];
    final rawVersions = (json['versions'] as List<Object?>?) ?? const [];

    return Song(
      id: songId,
      legacyId: (json['legacy_id'] as num?)?.toInt(),
      title: (json['title'] as String?) ?? '',
      artists: [
        for (final item in rawArtists)
          if (item is Map)
            Artist.fromJson(item.map((k, v) => MapEntry(k.toString(), v))),
      ],
      rank: (json['rank'] as num?)?.toDouble(),
      metadata: _asMetadataMap(json['metadata']),
      defaultVersionId: defaultVerId,
      versions: [
        for (final item in rawVersions)
          if (item is Map)
            SongVersion.fromJson(
              item.map((k, v) => MapEntry(k.toString(), v)),
              parentSongId: songId,
              defaultVersionId: defaultVerId,
            ),
      ],
      createdAt: _parseDateTime(json['created_at']),
      updatedAt: _parseDateTime(json['updated_at']),
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    if (legacyId != null) 'legacy_id': legacyId,
    'title': title,
    'artists': [for (final artist in artists) artist.toJson()],
    'rank': rank,
    'metadata': metadata,
    'default_version_id': defaultVersionId,
    'versions': [for (final version in versions) version.toJson()],
    'created_at': createdAt?.toUtc().toIso8601String(),
    'updated_at': updatedAt?.toUtc().toIso8601String(),
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Song &&
          id == other.id &&
          legacyId == other.legacyId &&
          title == other.title &&
          listEquals(artists, other.artists) &&
          rank == other.rank &&
          mapEquals(metadata, other.metadata) &&
          defaultVersionId == other.defaultVersionId &&
          listEquals(versions, other.versions) &&
          createdAt == other.createdAt &&
          updatedAt == other.updatedAt;

  @override
  int get hashCode => Object.hash(
    id,
    legacyId,
    title,
    rank,
    defaultVersionId,
    createdAt,
    updatedAt,
  );
}

@immutable
class CatalogSyncState {
  const CatalogSyncState({
    this.catalogVersion = 0,
    this.schemaVersion = 1,
    this.lastRevision = 0,
    this.updatedAt,
  });

  final int catalogVersion;
  final int schemaVersion;
  final int lastRevision;
  final DateTime? updatedAt;

  bool get isSeeded => lastRevision > 0 || catalogVersion > 0;

  CatalogSyncState copyWith({
    int? catalogVersion,
    int? schemaVersion,
    int? lastRevision,
    DateTime? updatedAt,
  }) {
    return CatalogSyncState(
      catalogVersion: catalogVersion ?? this.catalogVersion,
      schemaVersion: schemaVersion ?? this.schemaVersion,
      lastRevision: lastRevision ?? this.lastRevision,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  factory CatalogSyncState.fromJson(Map<String, Object?> json) {
    return CatalogSyncState(
      catalogVersion: (json['catalog_version'] as num?)?.toInt() ?? 0,
      schemaVersion: (json['schema_version'] as num?)?.toInt() ?? 1,
      lastRevision: (json['last_revision'] as num?)?.toInt() ?? 0,
      updatedAt: _parseDateTime(json['updated_at']),
    );
  }

  Map<String, Object?> toJson() => {
    'catalog_version': catalogVersion,
    'schema_version': schemaVersion,
    'last_revision': lastRevision,
    'updated_at': updatedAt?.toUtc().toIso8601String(),
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CatalogSyncState &&
          catalogVersion == other.catalogVersion &&
          schemaVersion == other.schemaVersion &&
          lastRevision == other.lastRevision &&
          updatedAt == other.updatedAt;

  @override
  int get hashCode =>
      Object.hash(catalogVersion, schemaVersion, lastRevision, updatedAt);
}

enum CatalogChangeType {
  songUpsert('song.upsert'),
  songDelete('song.delete'),
  artistUpsert('artist.upsert'),
  artistDelete('artist.delete'),
  catalogVersion('catalog.version');

  const CatalogChangeType(this.wireName);
  final String wireName;

  static CatalogChangeType? fromWireName(String? value) {
    for (final item in values) {
      if (item.wireName == value) return item;
    }
    return null;
  }
}

@immutable
class CatalogChangeEvent {
  CatalogChangeEvent({
    required this.revision,
    required this.type,
    required this.changedAt,
    required Map<String, Object?> data,
  }) : data = Map<String, Object?>.unmodifiable(data);

  final int revision;
  final CatalogChangeType type;
  final DateTime changedAt;
  final Map<String, Object?> data;
}
