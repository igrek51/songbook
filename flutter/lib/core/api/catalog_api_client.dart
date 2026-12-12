import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../models/catalog_models.dart';
import 'api_client.dart';
import 'api_exception.dart';

Map<String, Object?> _expectJsonObject(Object? raw, String context) {
  if (raw is Map) {
    return raw.map((k, v) => MapEntry(k.toString(), v));
  }
  throw ApiException(
    message: 'Unexpected response format for $context',
    code: 'invalid_response',
  );
}

@immutable
class CatalogManifest {
  const CatalogManifest({
    required this.catalogVersion,
    required this.schemaVersion,
    required this.revision,
    required this.songCount,
    required this.versionCount,
    required this.artistCount,
    this.updatedAt,
  });

  final int catalogVersion;
  final int schemaVersion;
  final int revision;
  final int songCount;
  final int versionCount;
  final int artistCount;
  final DateTime? updatedAt;

  factory CatalogManifest.fromJson(Map<String, Object?> json) {
    return CatalogManifest(
      catalogVersion: (json['catalog_version'] as num?)?.toInt() ?? 0,
      schemaVersion: (json['schema_version'] as num?)?.toInt() ?? 1,
      revision: (json['revision'] as num?)?.toInt() ?? 0,
      songCount: (json['song_count'] as num?)?.toInt() ?? 0,
      versionCount: (json['version_count'] as num?)?.toInt() ?? 0,
      artistCount: (json['artist_count'] as num?)?.toInt() ?? 0,
      updatedAt: json['updated_at'] is String
          ? DateTime.tryParse(json['updated_at']! as String)?.toUtc()
          : null,
    );
  }
}

@immutable
class CatalogSongsPage {
  CatalogSongsPage({
    required this.catalogVersion,
    required this.revision,
    required this.hasMore,
    this.nextCursor,
    List<Song> songs = const [],
  }) : songs = List<Song>.unmodifiable(songs);

  final int catalogVersion;
  final int revision;
  final bool hasMore;
  final String? nextCursor;
  final List<Song> songs;

  factory CatalogSongsPage.fromJson(Map<String, Object?> json) {
    final rawSongs = (json['songs'] as List<Object?>?) ?? const [];
    return CatalogSongsPage(
      catalogVersion: (json['catalog_version'] as num?)?.toInt() ?? 0,
      revision: (json['revision'] as num?)?.toInt() ?? 0,
      hasMore: (json['has_more'] as bool?) ?? false,
      nextCursor: json['next_cursor'] as String?,
      songs: [
        for (final item in rawSongs)
          if (item is Map)
            Song.fromJson(item.map((k, v) => MapEntry(k.toString(), v))),
      ],
    );
  }
}

@immutable
class CatalogChangesPage {
  CatalogChangesPage({
    required this.sinceRevision,
    required this.nextRevision,
    required this.hasMore,
    required this.catalogVersion,
    this.nextCursor,
    this.serverTime,
    List<CatalogChangeEvent> events = const [],
  }) : events = List<CatalogChangeEvent>.unmodifiable(events);

  final int sinceRevision;
  final int nextRevision;
  final bool hasMore;
  final String? nextCursor;
  final int catalogVersion;
  final DateTime? serverTime;
  final List<CatalogChangeEvent> events;

  factory CatalogChangesPage.fromJson(Map<String, Object?> json) {
    final rawEvents = (json['events'] as List<Object?>?) ?? const [];
    final parsedEvents = <CatalogChangeEvent>[];
    for (final item in rawEvents) {
      if (item is! Map) continue;
      final map = item.map((k, v) => MapEntry(k.toString(), v));
      final type = CatalogChangeType.fromWireName(map['type'] as String?);
      if (type == null) continue;
      final dataRaw = map['data'];
      final data = dataRaw is Map
          ? dataRaw.map((k, v) => MapEntry(k.toString(), v))
          : const <String, Object?>{};
      final changedAt = map['changed_at'] is String
          ? (DateTime.tryParse(map['changed_at']! as String)?.toUtc() ??
                DateTime.fromMillisecondsSinceEpoch(0, isUtc: true))
          : DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
      parsedEvents.add(
        CatalogChangeEvent(
          revision: (map['revision'] as num?)?.toInt() ?? 0,
          type: type,
          changedAt: changedAt,
          data: data,
        ),
      );
    }

    return CatalogChangesPage(
      sinceRevision: (json['since_revision'] as num?)?.toInt() ?? 0,
      nextRevision: (json['next_revision'] as num?)?.toInt() ?? 0,
      hasMore: (json['has_more'] as bool?) ?? false,
      nextCursor: json['next_cursor'] as String?,
      catalogVersion: (json['catalog_version'] as num?)?.toInt() ?? 0,
      serverTime: json['server_time'] is String
          ? DateTime.tryParse(json['server_time']! as String)?.toUtc()
          : null,
      events: parsedEvents,
    );
  }
}

@immutable
class CatalogArtistsPage {
  CatalogArtistsPage({
    required this.hasMore,
    this.nextCursor,
    List<Artist> artists = const [],
  }) : artists = List<Artist>.unmodifiable(artists);

  final bool hasMore;
  final String? nextCursor;
  final List<Artist> artists;

  factory CatalogArtistsPage.fromJson(Map<String, Object?> json) {
    final rawArtists = (json['artists'] as List<Object?>?) ?? const [];
    return CatalogArtistsPage(
      hasMore: (json['has_more'] as bool?) ?? false,
      nextCursor: json['next_cursor'] as String?,
      artists: [
        for (final item in rawArtists)
          if (item is Map)
            Artist.fromJson(item.map((k, v) => MapEntry(k.toString(), v))),
      ],
    );
  }
}

@immutable
class CatalogFacetCount {
  const CatalogFacetCount({
    required this.key,
    required this.count,
    this.label,
  });

  final String key;
  final String? label;
  final int count;
}

@immutable
class CatalogFacets {
  CatalogFacets({
    List<CatalogFacetCount> languages = const [],
    List<CatalogFacetCount> artists = const [],
    List<CatalogFacetCount> tags = const [],
    List<CatalogFacetCount> keys = const [],
  }) : languages = List<CatalogFacetCount>.unmodifiable(languages),
       artists = List<CatalogFacetCount>.unmodifiable(artists),
       tags = List<CatalogFacetCount>.unmodifiable(tags),
       keys = List<CatalogFacetCount>.unmodifiable(keys);

  final List<CatalogFacetCount> languages;
  final List<CatalogFacetCount> artists;
  final List<CatalogFacetCount> tags;
  final List<CatalogFacetCount> keys;

  factory CatalogFacets.fromJson(Map<String, Object?> json) {
    List<CatalogFacetCount> parseList(
      Object? raw, {
      required String keyField,
      String? labelField,
    }) {
      if (raw is! List) return const [];
      return [
        for (final item in raw)
          if (item is Map)
            CatalogFacetCount(
              key: (item[keyField] ?? '').toString(),
              label: labelField == null ? null : item[labelField]?.toString(),
              count: (item['count'] as num?)?.toInt() ?? 0,
            ),
      ];
    }

    return CatalogFacets(
      languages: parseList(json['languages'], keyField: 'code'),
      artists: parseList(json['artists'], keyField: 'id', labelField: 'name'),
      tags: parseList(json['tags'], keyField: 'name'),
      keys: parseList(json['keys'], keyField: 'name'),
    );
  }
}

class CatalogApiClient {
  const CatalogApiClient(this._dio);

  final Dio _dio;

  Future<CatalogManifest> getManifest() => runApiRequest(() async {
    final response = await _dio.get<Object?>('/catalog/manifest');
    return CatalogManifest.fromJson(
      _expectJsonObject(response.data, 'catalog/manifest'),
    );
  });

  Future<CatalogSongsPage> getSongsPage({
    int limit = 200,
    String? cursor,
    String? language,
    String? query,
    String? key,
    bool? hasTabs,
    bool? hasStrumming,
    String? sort,
  }) => runApiRequest(() async {
    final params = <String, Object?>{
      'limit': limit,
      if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
      if (language != null && language.isNotEmpty) 'language': language,
      if (query != null && query.isNotEmpty) 'q': query,
      if (key != null && key.isNotEmpty) 'key': key,
      'has_tabs': ?hasTabs,
      'has_strumming': ?hasStrumming,
      if (sort != null && sort.isNotEmpty) 'sort': sort,
    };
    final response = await _dio.get<Object?>(
      '/catalog/songs',
      queryParameters: params,
    );
    return CatalogSongsPage.fromJson(
      _expectJsonObject(response.data, 'catalog/songs'),
    );
  });

  Future<Song> getSongById(String songId) => runApiRequest(() async {
    final response = await _dio.get<Object?>('/catalog/songs/$songId');
    return Song.fromJson(
      _expectJsonObject(response.data, 'catalog/songs/$songId'),
    );
  });

  Future<CatalogChangesPage> getChangesPage({
    required int sinceRevision,
    int limit = 500,
    String? cursor,
  }) => runApiRequest(() async {
    final params = <String, Object?>{
      'since_revision': sinceRevision,
      'limit': limit,
      if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
    };
    final response = await _dio.get<Object?>(
      '/catalog/changes',
      queryParameters: params,
    );
    return CatalogChangesPage.fromJson(
      _expectJsonObject(response.data, 'catalog/changes'),
    );
  });

  Future<CatalogArtistsPage> getArtistsPage({
    int limit = 500,
    String? cursor,
    String? query,
  }) => runApiRequest(() async {
    final params = <String, Object?>{
      'limit': limit,
      if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
      if (query != null && query.isNotEmpty) 'q': query,
    };
    final response = await _dio.get<Object?>(
      '/catalog/artists',
      queryParameters: params,
    );
    return CatalogArtistsPage.fromJson(
      _expectJsonObject(response.data, 'catalog/artists'),
    );
  });

  Future<CatalogFacets> getFacets() => runApiRequest(() async {
    final response = await _dio.get<Object?>('/catalog/facets');
    return CatalogFacets.fromJson(
      _expectJsonObject(response.data, 'catalog/facets'),
    );
  });
}
