import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../../core/api/api_providers.dart';
import '../../core/models/models.dart';

@immutable
class ShareCreated {
  const ShareCreated({
    required this.id,
    required this.shortId,
    required this.type,
    required this.url,
    this.createdAt,
    this.expiresAt,
  });

  final String id;
  final String shortId;
  final String type;
  final String url;
  final DateTime? createdAt;
  final DateTime? expiresAt;

  factory ShareCreated.fromJson(Map<String, Object?> json) {
    final shortId = (json['short_id'] ?? '').toString();
    return ShareCreated(
      id: (json['id'] ?? '').toString(),
      shortId: shortId,
      type: (json['type'] ?? 'song').toString(),
      url:
          (json['url'] as String?) ??
          'https://songbook.igrek.dev/s/$shortId',
      createdAt: DateTime.tryParse((json['created_at'] as String?) ?? ''),
      expiresAt: DateTime.tryParse((json['expires_at'] as String?) ?? ''),
    );
  }
}

@immutable
class SharedSongData {
  const SharedSongData({
    required this.title,
    this.artistDisplay = '',
    required this.content,
    this.chordsNotation = ChordsNotation.english,
    this.language,
    this.key,
    this.metadata = const {},
    this.shortId,
    this.expiresAt,
    this.catalogSongId,
  });

  final String title;
  final String artistDisplay;
  final String content;
  final ChordsNotation chordsNotation;
  final String? language;
  final String? key;
  final Map<String, Object?> metadata;
  final String? shortId;
  final DateTime? expiresAt;
  final String? catalogSongId;

  String? get strummingPattern => metadata['strumming_pattern'] as String?;
  int? get tempoBpm => (metadata['tempo_bpm'] as num?)?.toInt();
  String? get metre => metadata['metre'] as String?;
  String? get tabs => metadata['tabs'] as String?;

  CustomSong toCustomSong({required String id, int? nowMs}) {
    final ts = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    return CustomSong(
      id: id,
      title: title,
      artist: artistDisplay.isEmpty ? null : artistDisplay,
      content: content,
      createTimeMs: ts,
      updateTimeMs: ts,
      chordsNotation: chordsNotation,
      language: language,
      key: key,
      metadata: metadata,
      originalSongId: catalogSongId,
    );
  }

  factory SharedSongData.fromPortableSongJson(
    Map<String, Object?> songJson, {
    String? shortId,
    DateTime? expiresAt,
    String? catalogSongId,
  }) {
    final rawArtists = (songJson['artists'] as List<Object?>?) ?? const [];
    final artistNames = <String>[
      for (final a in rawArtists)
        if (a is Map && (a['name'] as String?)?.trim().isNotEmpty == true)
          (a['name'] as String).trim(),
    ];

    final rawVersions = (songJson['versions'] as List<Object?>?) ?? const [];
    Map<String, Object?>? primaryVer;
    for (final v in rawVersions) {
      if (v is Map) {
        final vm = v.map((k, val) => MapEntry(k.toString(), val));
        primaryVer ??= vm;
        if (vm['is_default'] == true) {
          primaryVer = vm;
          break;
        }
      }
    }

    final songMeta = songJson['metadata'] is Map
        ? (songJson['metadata'] as Map).map(
            (k, v) => MapEntry(k.toString(), v),
          )
        : const <String, Object?>{};
    final verMeta = primaryVer?['metadata'] is Map
        ? (primaryVer!['metadata'] as Map).map(
            (k, v) => MapEntry(k.toString(), v),
          )
        : const <String, Object?>{};
    final mergedMeta = <String, Object?>{...songMeta, ...verMeta};

    final notationId =
        (verMeta['chords_notation'] as num?)?.toInt() ??
        (verMeta['chords_notation_id'] as num?)?.toInt() ??
        (songJson['chords_notation_id'] as num?)?.toInt();

    return SharedSongData(
      title: (songJson['title'] as String?) ?? 'Shared Song',
      artistDisplay: artistNames.join(', '),
      content:
          (primaryVer?['content'] as String?) ??
          (songJson['content'] as String?) ??
          '',
      chordsNotation: ChordsNotation.fromId(notationId) ?? ChordsNotation.english,
      language: primaryVer?['language'] as String?,
      key: primaryVer?['key'] as String?,
      metadata: mergedMeta,
      shortId: shortId,
      expiresAt: expiresAt,
      catalogSongId: catalogSongId,
    );
  }
}

@immutable
class ResolvedPlaylistEntry {
  const ResolvedPlaylistEntry({
    required this.type,
    this.song,
    this.shortId,
    this.unavailable = false,
  });

  final String type; // 'catalog' | 'shared_song'
  final SharedSongData? song;
  final String? shortId;
  final bool unavailable;

  factory ResolvedPlaylistEntry.fromJson(Map<String, Object?> json) {
    final type = (json['type'] ?? 'shared_song').toString();
    final unavailable = json['unavailable'] == true;
    final rawSong = json['song'];
    SharedSongData? parsedSong;
    if (!unavailable && rawSong is Map) {
      final songMap = rawSong.map((k, v) => MapEntry(k.toString(), v));
      // Shared song wrapper may contain nested 'song' or be direct portable song.
      final inner = songMap['song'] is Map
          ? (songMap['song'] as Map).map((k, v) => MapEntry(k.toString(), v))
          : songMap;
      parsedSong = SharedSongData.fromPortableSongJson(
        inner,
        shortId: (json['short_id'] ?? songMap['short_id'])?.toString(),
        catalogSongId: type == 'catalog' ? (inner['id'] as String?) : null,
      );
    }

    return ResolvedPlaylistEntry(
      type: type,
      song: parsedSong,
      shortId: json['short_id']?.toString(),
      unavailable: unavailable || parsedSong == null,
    );
  }
}

@immutable
class ResolvedSharedPlaylist {
  const ResolvedSharedPlaylist({
    required this.shortId,
    required this.name,
    required this.entries,
    this.createdAt,
    this.expiresAt,
  });

  final String shortId;
  final String name;
  final List<ResolvedPlaylistEntry> entries;
  final DateTime? createdAt;
  final DateTime? expiresAt;

  factory ResolvedSharedPlaylist.fromJson(Map<String, Object?> json) {
    final rawEntries = (json['entries'] as List<Object?>?) ?? const [];
    return ResolvedSharedPlaylist(
      shortId: (json['short_id'] ?? '').toString(),
      name: (json['name'] as String?) ?? 'Shared Playlist',
      createdAt: DateTime.tryParse((json['created_at'] as String?) ?? ''),
      expiresAt: DateTime.tryParse((json['expires_at'] as String?) ?? ''),
      entries: [
        for (final item in rawEntries)
          if (item is Map)
            ResolvedPlaylistEntry.fromJson(
              item.map((k, v) => MapEntry(k.toString(), v)),
            ),
      ],
    );
  }
}

@immutable
class ShareResolution {
  const ShareResolution({
    required this.type,
    this.song,
    this.playlist,
  });

  final String type; // 'song' | 'playlist'
  final SharedSongData? song;
  final ResolvedSharedPlaylist? playlist;

  bool get isPlaylist => type == 'playlist' && playlist != null;
  bool get isSong => type == 'song' && song != null;

  factory ShareResolution.fromJson(Map<String, Object?> json) {
    final type = (json['type'] ?? 'song').toString();
    final rawSong = json['song'];
    final rawPlaylist = json['playlist'];

    SharedSongData? parsedSong;
    if (rawSong is Map) {
      final wrapper = rawSong.map((k, v) => MapEntry(k.toString(), v));
      final inner = wrapper['song'] is Map
          ? (wrapper['song'] as Map).map((k, v) => MapEntry(k.toString(), v))
          : wrapper;
      parsedSong = SharedSongData.fromPortableSongJson(
        inner,
        shortId: wrapper['short_id']?.toString(),
        expiresAt: DateTime.tryParse((wrapper['expires_at'] as String?) ?? ''),
      );
    }

    ResolvedSharedPlaylist? parsedPlaylist;
    if (rawPlaylist is Map) {
      parsedPlaylist = ResolvedSharedPlaylist.fromJson(
        rawPlaylist.map((k, v) => MapEntry(k.toString(), v)),
      );
    }

    return ShareResolution(
      type: type,
      song: parsedSong,
      playlist: parsedPlaylist,
    );
  }
}

/// API v2 `/api/v2/shares` client for unified 30-day short links.
class ShareService {
  ShareService(this.dio);

  final Dio dio;

  Map<String, Object?> _asMap(Object? data) {
    if (data is Map) {
      return data.map((k, v) => MapEntry(k.toString(), v));
    }
    return const {};
  }

  Future<ShareCreated> shareCustomSong(
    CustomSong song, {
    int expiresInDays = 30,
  }) async {
    final payload = {
      'song': {
        'title': song.title,
        'artists': [
          if (song.artist != null && song.artist!.trim().isNotEmpty)
            {'name': song.artist!.trim()},
        ],
        'metadata': {
          if (song.author != null) 'author': song.author,
          if (song.comment != null) 'comment': song.comment,
        },
        'versions': [
          {
            'version_number': song.versionNumber,
            if (song.language != null) 'language': song.language,
            if (song.key != null) 'key': song.key,
            'content': song.content,
            'metadata': {
              'chords_notation':
                  (song.chordsNotation ?? ChordsNotation.english).id,
              if (song.tempoBpm != null) 'tempo_bpm': song.tempoBpm,
              if (song.metre != null) 'metre': song.metre,
              if (song.strummingPattern != null)
                'strumming_pattern': song.strummingPattern,
              if (song.metadata['capo'] != null) 'capo': song.metadata['capo'],
            },
          },
        ],
      },
      'expires_in_days': expiresInDays.clamp(1, 30),
    };

    final data = await runApiRequest(() async {
      final resp = await dio.post<Object?>('/shares/songs', data: payload);
      return _asMap(resp.data);
    });
    return ShareCreated.fromJson(data);
  }

  Future<ShareCreated> sharePublicSong(
    Song song, {
    SongVersion? version,
    int expiresInDays = 30,
  }) async {
    final ver = version ?? song.defaultVersion;
    final payload = {
      'song': {
        'title': song.title,
        'artists': [for (final a in song.artists) {'name': a.name}],
        'metadata': song.metadata,
        'versions': [
          if (ver != null)
            {
              'version_number': ver.versionNumber,
              if (ver.language != null) 'language': ver.language,
              if (ver.key != null) 'key': ver.key,
              'content': ver.content,
              'metadata': ver.metadata,
            },
        ],
      },
      'expires_in_days': expiresInDays.clamp(1, 30),
    };

    final data = await runApiRequest(() async {
      final resp = await dio.post<Object?>('/shares/songs', data: payload);
      return _asMap(resp.data);
    });
    return ShareCreated.fromJson(data);
  }

  /// Share a playlist by uploading any referenced custom songs once and
  /// referencing official catalog songs by UUID.
  Future<ShareCreated> sharePlaylist(
    Playlist playlist, {
    required List<Song> publicSongs,
    required List<CustomSong> customSongs,
    int expiresInDays = 30,
  }) async {
    final publicById = {for (final s in publicSongs) s.id: s};
    final customById = {for (final c in customSongs) c.id: c};
    final uploadedCustomShortIds = <String, String>{};
    final entries = <Map<String, Object?>>[];

    for (final songRef in playlist.songs) {
      if (songRef.isCustom) {
        final custom = customById[songRef.songId];
        if (custom == null) continue;
        var shortId = uploadedCustomShortIds[custom.id];
        if (shortId == null) {
          final created = await shareCustomSong(
            custom,
            expiresInDays: expiresInDays,
          );
          shortId = created.shortId;
          uploadedCustomShortIds[custom.id] = shortId;
        }
        entries.add({'type': 'shared_song', 'short_id': shortId});
      } else {
        final pub = publicById[songRef.songId];
        if (pub == null) continue;
        entries.add({'type': 'catalog', 'song_id': pub.id});
      }
    }

    if (entries.isEmpty) {
      throw StateError('Playlist has no shareable songs.');
    }

    final data = await runApiRequest(() async {
      final resp = await dio.post<Object?>(
        '/shares/playlists',
        data: {
          'name': playlist.name,
          'entries': entries,
          'expires_in_days': expiresInDays.clamp(1, 30),
        },
      );
      return _asMap(resp.data);
    });
    return ShareCreated.fromJson(data);
  }

  Future<ShareResolution> resolveShare(String shortId) async {
    final encoded = Uri.encodeComponent(shortId);
    final data = await runApiRequest(() async {
      final resp = await dio.get<Object?>('/shares/$encoded');
      return _asMap(resp.data);
    });
    return ShareResolution.fromJson(data);
  }
}

final shareServiceProvider = Provider<ShareService>((ref) {
  return ShareService(ref.watch(songbookDioProvider));
});
