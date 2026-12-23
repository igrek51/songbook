import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../../core/models/models.dart';
import 'legacy_share_codec.dart';

/// Supported decoded payload types inside an `SB1:` unified share string.
enum Sb1PayloadKind { publicSong, customSong, playlist }

/// A single entry inside a decoded `SB1:` playlist payload.
@immutable
class Sb1PlaylistItem {
  const Sb1PlaylistItem.publicSong({
    required this.catalogSongId,
    this.fallbackTitle,
    this.fallbackArtist,
  }) : isCustom = false,
       customSong = null;

  const Sb1PlaylistItem.customSong(Sb1CustomSongPayload song)
    : isCustom = true,
      catalogSongId = null,
      fallbackTitle = null,
      fallbackArtist = null,
      customSong = song;

  final bool isCustom;
  final String? catalogSongId;
  final String? fallbackTitle;
  final String? fallbackArtist;
  final Sb1CustomSongPayload? customSong;
}

/// Canonical custom song payload embedded in an `SB1:` share.
@immutable
class Sb1CustomSongPayload {
  const Sb1CustomSongPayload({
    required this.title,
    this.artist,
    required this.content,
    this.chordsNotation = ChordsNotation.english,
    this.language,
    this.metadata = const {},
  });

  final String title;
  final String? artist;
  final String content;
  final ChordsNotation chordsNotation;
  final String? language;
  final Map<String, Object?> metadata;

  String get contentHash => Sb1ShareCodec.hashCustomSongFields(
    title: title,
    artist: artist,
    content: content,
    chordsNotation: chordsNotation,
    language: language,
    metadata: metadata,
  );
}

/// Decoded `SB1:` payload (public song, custom song, or playlist).
@immutable
class Sb1DecodedPayload {
  const Sb1DecodedPayload.publicSong({
    required this.catalogSongId,
    this.fallbackTitle,
    this.fallbackArtist,
    required this.contentHash,
  }) : kind = Sb1PayloadKind.publicSong,
       customSong = null,
       playlistName = null,
       playlistItems = const [];

  const Sb1DecodedPayload.customSong({
    required Sb1CustomSongPayload song,
    required this.contentHash,
  }) : kind = Sb1PayloadKind.customSong,
       catalogSongId = null,
       fallbackTitle = null,
       fallbackArtist = null,
       customSong = song,
       playlistName = null,
       playlistItems = const [];

  const Sb1DecodedPayload.playlist({
    required String name,
    required List<Sb1PlaylistItem> items,
    required this.contentHash,
  }) : kind = Sb1PayloadKind.playlist,
       catalogSongId = null,
       fallbackTitle = null,
       fallbackArtist = null,
       customSong = null,
       playlistName = name,
       playlistItems = items;

  final Sb1PayloadKind kind;
  final String? catalogSongId;
  final String? fallbackTitle;
  final String? fallbackArtist;
  final Sb1CustomSongPayload? customSong;
  final String? playlistName;
  final List<Sb1PlaylistItem> playlistItems;
  final String contentHash;
}

/// Parsed user-supplied share input (Drive `/s2/`, inline `SB1:`, or legacy `/song?d=`).
@immutable
class ParsedShareInput {
  const ParsedShareInput({
    this.driveFileId,
    this.sb1Code,
    this.legacyEncodedData,
  });

  final String? driveFileId;
  final String? sb1Code;
  final String? legacyEncodedData;

  bool get isEmpty =>
      (driveFileId == null || driveFileId!.isEmpty) &&
      (sb1Code == null || sb1Code!.isEmpty) &&
      (legacyEncodedData == null || legacyEncodedData!.isEmpty);
}

/// Deterministic, self-contained `SB1:` share codec + content hashing.
///
/// Format: `SB1:` + unpadded URL-safe Base64 of zlib-compressed canonical UTF-8 JSON.
class Sb1ShareCodec {
  Sb1ShareCodec._();

  static const String prefix = 'SB1:';
  static const int formatVersion = 1;
  static final RegExp driveFileIdRegex = RegExp(r'^[A-Za-z0-9_-]{10,80}$');

  static const Set<String> _shareableMetaKeys = {
    'tempo_bpm',
    'metre',
    'strumming_pattern',
    'key',
    'capo',
    'author',
    'comment',
    'tabs',
  };

  /// Normalizes content-bearing metadata keys in deterministic sorted order.
  static Map<String, Object?> normalizeMetadata(Map<String, Object?> raw) {
    final sortedKeys = raw.keys
        .where((k) => _shareableMetaKeys.contains(k))
        .toList()
      ..sort();
    final out = <String, Object?>{};
    for (final key in sortedKeys) {
      final value = raw[key];
      if (value == null) continue;
      if (value is String) {
        final trimmed = value.trim();
        if (trimmed.isEmpty) continue;
        out[key] = trimmed;
      } else if (value is num || value is bool) {
        out[key] = value;
      }
    }
    return out;
  }

  static String _normalizeLyrics(String content) =>
      content.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

  static Map<String, Object?> _customSongJsonMap({
    required String title,
    String? artist,
    required String content,
    ChordsNotation? chordsNotation,
    String? language,
    Map<String, Object?> metadata = const {},
  }) {
    final cleanTitle = title.trim();
    final cleanArtist = artist?.trim() ?? '';
    final cleanContent = _normalizeLyrics(content);
    final notationId = (chordsNotation ?? ChordsNotation.english).id;
    final cleanLang = language?.trim().toLowerCase() ?? '';
    final cleanMeta = normalizeMetadata(metadata);

    return <String, Object?>{
      't': 'cs',
      'ti': cleanTitle,
      if (cleanArtist.isNotEmpty) 'ar': cleanArtist,
      'cn': cleanContent,
      if (notationId != ChordsNotation.english.id) 'no': notationId,
      if (cleanLang.isNotEmpty) 'la': cleanLang,
      if (cleanMeta.isNotEmpty) 'm': cleanMeta,
    };
  }

  static Map<String, Object?> _publicSongJsonMap({
    required String songId,
    String? title,
    String? artist,
  }) {
    final cleanTitle = title?.trim() ?? '';
    final cleanArtist = artist?.trim() ?? '';
    return <String, Object?>{
      't': 'ps',
      'id': songId.trim(),
      if (cleanTitle.isNotEmpty) 'ti': cleanTitle,
      if (cleanArtist.isNotEmpty) 'ar': cleanArtist,
    };
  }

  /// Deterministic SHA-256 hex digest of a custom song's musical/text content
  /// (ignoring local UUID, folder, timestamps, and version history).
  static String hashCustomSongFields({
    required String title,
    String? artist,
    required String content,
    ChordsNotation? chordsNotation,
    String? language,
    Map<String, Object?> metadata = const {},
  }) {
    final canonical = jsonEncode(
      _customSongJsonMap(
        title: title,
        artist: artist,
        content: content,
        chordsNotation: chordsNotation,
        language: language,
        metadata: metadata,
      ),
    );
    return sha256.convert(utf8.encode(canonical)).toString();
  }

  static String hashCustomSong(CustomSong song) => hashCustomSongFields(
    title: song.title,
    artist: song.artist,
    content: song.content,
    chordsNotation: song.chordsNotation,
    language: song.language,
    metadata: song.metadata,
  );

  /// Deterministic SHA-256 hex digest of a playlist's name and ordered song
  /// identities (`ps:<catalogId>` or `cs:<customSongContentHash>`).
  static String hashPlaylistCanonical({
    required String name,
    required List<String> itemKeys,
  }) {
    final canonical = jsonEncode(<String, Object?>{
      't': 'pl',
      'n': name.trim(),
      'i': itemKeys,
    });
    return sha256.convert(utf8.encode(canonical)).toString();
  }

  /// Computes the canonical playlist content hash for a local [Playlist] by
  /// resolving custom songs to their content hashes and catalog songs to UUIDs.
  static String hashLocalPlaylist(
    Playlist playlist, {
    required Map<String, CustomSong> customById,
  }) {
    final keys = <String>[];
    for (final ref in playlist.songs) {
      if (ref.isCustom) {
        final custom = customById[ref.songId];
        if (custom == null) continue;
        keys.add('cs:${hashCustomSong(custom)}');
      } else {
        keys.add('ps:${ref.songId.trim()}');
      }
    }
    return hashPlaylistCanonical(name: playlist.name, itemKeys: keys);
  }

  /// Computes the deterministic SHA-256 hex hash of any encoded `SB1:` string.
  static String hashSb1Code(String sb1Code) =>
      sha256.convert(utf8.encode(sb1Code.trim())).toString();

  static String _encodeEnvelope(Map<String, Object?> envelope) {
    final jsonBytes = utf8.encode(jsonEncode(envelope));
    final compressed = const ZLibEncoder().encode(jsonBytes, level: 9);
    final b64 = base64UrlEncode(compressed).replaceAll('=', '');
    return '$prefix$b64';
  }

  /// Encodes an official catalog song reference into `SB1:...`.
  static ({String code, String contentHash}) encodePublicSong(Song song) {
    final envelope = <String, Object?>{
      'v': formatVersion,
      ..._publicSongJsonMap(
        songId: song.id,
        title: song.title,
        artist: song.artistsDisplay,
      ),
    };
    final code = _encodeEnvelope(envelope);
    final hash = sha256
        .convert(utf8.encode('ps:${song.id.trim()}'))
        .toString();
    return (code: code, contentHash: hash);
  }

  /// Encodes a local [CustomSong] into `SB1:...` with its deterministic content hash.
  static ({String code, String contentHash}) encodeCustomSong(CustomSong song) {
    final map = _customSongJsonMap(
      title: song.title,
      artist: song.artist,
      content: song.content,
      chordsNotation: song.chordsNotation,
      language: song.language,
      metadata: song.metadata,
    );
    final envelope = <String, Object?>{'v': formatVersion, ...map};
    final code = _encodeEnvelope(envelope);
    final hash = hashCustomSong(song);
    return (code: code, contentHash: hash);
  }

  /// Encodes a [Playlist] (embedding custom songs and referencing catalog songs)
  /// into `SB1:...` with its deterministic content hash.
  static ({String code, String contentHash}) encodePlaylist(
    Playlist playlist, {
    required List<Song> publicSongs,
    required List<CustomSong> customSongs,
  }) {
    final publicById = {for (final s in publicSongs) s.id: s};
    final customById = {for (final c in customSongs) c.id: c};
    final encodedItems = <Map<String, Object?>>[];
    final hashKeys = <String>[];

    for (final songRef in playlist.songs) {
      if (songRef.isCustom) {
        final custom = customById[songRef.songId];
        if (custom == null) continue;
        encodedItems.add(
          _customSongJsonMap(
            title: custom.title,
            artist: custom.artist,
            content: custom.content,
            chordsNotation: custom.chordsNotation,
            language: custom.language,
            metadata: custom.metadata,
          ),
        );
        hashKeys.add('cs:${hashCustomSong(custom)}');
      } else {
        final pub = publicById[songRef.songId];
        if (pub == null) continue;
        encodedItems.add(
          _publicSongJsonMap(
            songId: pub.id,
            title: pub.title,
            artist: pub.artistsDisplay,
          ),
        );
        hashKeys.add('ps:${pub.id.trim()}');
      }
    }

    if (encodedItems.isEmpty) {
      throw StateError('Playlist has no shareable songs.');
    }

    final envelope = <String, Object?>{
      'v': formatVersion,
      't': 'pl',
      'n': playlist.name.trim(),
      'i': encodedItems,
    };
    final code = _encodeEnvelope(envelope);
    final hash = hashPlaylistCanonical(name: playlist.name, itemKeys: hashKeys);
    return (code: code, contentHash: hash);
  }

  static Sb1CustomSongPayload _parseCustomSongMap(Map<String, Object?> map) {
    final title = (map['ti'] as String?)?.trim() ?? '';
    final artist = (map['ar'] as String?)?.trim();
    final content = (map['cn'] as String?) ?? '';
    final notationId = (map['no'] as num?)?.toInt();
    final lang = (map['la'] as String?)?.trim();
    final rawMeta = map['m'];
    final meta = rawMeta is Map
        ? normalizeMetadata(
            rawMeta.map((k, v) => MapEntry(k.toString(), v)),
          )
        : const <String, Object?>{};
    return Sb1CustomSongPayload(
      title: title.isEmpty ? 'Shared Song' : title,
      artist: (artist == null || artist.isEmpty) ? null : artist,
      content: _normalizeLyrics(content),
      chordsNotation:
          ChordsNotation.fromId(notationId) ?? ChordsNotation.english,
      language: (lang == null || lang.isEmpty) ? null : lang,
      metadata: meta,
    );
  }

  /// Decodes an `SB1:...` string back into a structured [Sb1DecodedPayload].
  static Sb1DecodedPayload decode(String raw) {
    final trimmed = raw.trim();
    if (!trimmed.startsWith(prefix)) {
      throw const FormatException('Share payload does not start with SB1:');
    }
    final b64 = trimmed.substring(prefix.length).trim();
    if (b64.isEmpty) {
      throw const FormatException('Empty SB1 share payload');
    }
    if (b64.length > LegacyShareCodec.maxEncodedChars) {
      throw const FormatException('SB1 share payload is too large');
    }
    final padded = base64Url.normalize(b64);
    final compressed = base64Url.decode(padded);
    final rawBytes = LegacyShareCodec.decodeZlibBounded(compressed);
    final decoded = jsonDecode(utf8.decode(rawBytes));
    if (decoded is! Map) {
      throw const FormatException('Invalid SB1 JSON object');
    }
    final map = decoded.map((k, v) => MapEntry(k.toString(), v));
    final version = (map['v'] as num?)?.toInt() ?? 0;
    if (version != formatVersion) {
      throw FormatException('Unsupported SB1 share version: $version');
    }
    final type = (map['t'] as String?) ?? '';
    switch (type) {
      case 'ps':
        final songId = (map['id'] as String?)?.trim() ?? '';
        if (songId.isEmpty) {
          throw const FormatException('Missing catalog song ID in SB1 payload');
        }
        return Sb1DecodedPayload.publicSong(
          catalogSongId: songId,
          fallbackTitle: (map['ti'] as String?)?.trim(),
          fallbackArtist: (map['ar'] as String?)?.trim(),
          contentHash: sha256.convert(utf8.encode('ps:$songId')).toString(),
        );
      case 'cs':
        final song = _parseCustomSongMap(map);
        return Sb1DecodedPayload.customSong(
          song: song,
          contentHash: song.contentHash,
        );
      case 'pl':
        final name = ((map['n'] as String?)?.trim() ?? '');
        final rawItems = map['i'];
        if (rawItems is! List) {
          throw const FormatException('Missing playlist items in SB1 payload');
        }
        final items = <Sb1PlaylistItem>[];
        final hashKeys = <String>[];
        for (final entry in rawItems) {
          if (entry is! Map) continue;
          final em = entry.map((k, v) => MapEntry(k.toString(), v));
          final et = (em['t'] as String?) ?? '';
          if (et == 'ps') {
            final id = (em['id'] as String?)?.trim() ?? '';
            if (id.isEmpty) continue;
            items.add(
              Sb1PlaylistItem.publicSong(
                catalogSongId: id,
                fallbackTitle: (em['ti'] as String?)?.trim(),
                fallbackArtist: (em['ar'] as String?)?.trim(),
              ),
            );
            hashKeys.add('ps:$id');
          } else if (et == 'cs') {
            final custom = _parseCustomSongMap(em);
            items.add(Sb1PlaylistItem.customSong(custom));
            hashKeys.add('cs:${custom.contentHash}');
          }
        }
        final resolvedName = name.isEmpty ? 'Shared Playlist' : name;
        return Sb1DecodedPayload.playlist(
          name: resolvedName,
          items: items,
          contentHash: hashPlaylistCanonical(
            name: resolvedName,
            itemKeys: hashKeys,
          ),
        );
      default:
        throw FormatException('Unsupported SB1 payload type: $type');
    }
  }

  /// Extracts an `SB1:...` code, Google Drive `/s2/<fileId>`, or legacy `/song?d=`
  /// parameter from any pasted URL or raw share code.
  static ParsedShareInput parseShareInput(String rawInput) {
    final trimmed = rawInput.trim();
    if (trimmed.isEmpty) return const ParsedShareInput();

    if (trimmed.startsWith(prefix)) {
      return ParsedShareInput(sb1Code: trimmed);
    }

    final uri = Uri.tryParse(trimmed);
    if (uri == null) return const ParsedShareInput();

    // Check fragment first: e.g. https://songbook.igrek.dev/s#SB1:...
    final frag = uri.fragment.trim();
    if (frag.startsWith(prefix)) {
      return ParsedShareInput(sb1Code: frag);
    }

    // Check `/app/#/s?d=SB1:...` or `/app/#/s2/<fileId>` or `/app/#/s#SB1:...`
    if (frag.isNotEmpty) {
      final hashIdx = frag.indexOf('#$prefix');
      if (hashIdx >= 0) {
        return ParsedShareInput(sb1Code: frag.substring(hashIdx + 1).trim());
      }
      final normalizedFrag = frag.startsWith('/') ? frag : '/$frag';
      final fragUri = Uri.tryParse('https://songbook.igrek.dev$normalizedFrag');
      if (fragUri != null) {
        final fromFrag = _parseShareUri(fragUri);
        if (!fromFrag.isEmpty) return fromFrag;
      }
    }

    return _parseShareUri(uri);
  }

  static ParsedShareInput _parseShareUri(Uri uri) {
    final dParam = uri.queryParameters['d']?.trim();
    if (dParam != null && dParam.startsWith(prefix)) {
      return ParsedShareInput(sb1Code: dParam);
    }

    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (uri.scheme == 'songbook' &&
        uri.host.isNotEmpty &&
        const {'s', 's2', 'song'}.contains(uri.host)) {
      segments.insert(0, uri.host);
    }
    if (segments.isNotEmpty && segments.first == 'app') {
      segments.removeAt(0);
    }

    if (segments.length >= 2 &&
        segments[0] == 's2' &&
        driveFileIdRegex.hasMatch(segments[1])) {
      return ParsedShareInput(driveFileId: segments[1]);
    }

    final legacyParam = LegacyShareCodec.extractEncodedParam(uri);
    if (legacyParam != null && legacyParam.isNotEmpty) {
      return ParsedShareInput(legacyEncodedData: legacyParam);
    }

    return const ParsedShareInput();
  }
}
