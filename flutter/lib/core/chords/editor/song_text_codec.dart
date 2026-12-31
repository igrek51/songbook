import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../../models/enums.dart';
import '../../models/user_models.dart';
import '../parser/chord_parser.dart';
import '../syntax/major_scales.dart';

/// Result of decoding raw bytes strictly as UTF-8 with malformed fallback.
class DecodedTextResult {
  const DecodedTextResult({
    required this.text,
    required this.hadInvalidUtf8,
  });

  final String text;
  final bool hadInvalidUtf8;
}

/// Extended `.txt` / `.cho` / `.chordpro` codec supporting Songbook v2
/// structured metadata headers (`{title}`, `{artist}`, `{chords_notation}`,
/// `{tempo_bpm}`, `{metre}`, `{strumming_pattern}`, `{language}`,
/// `{folder}`, `{comment}`) plus bulk `customsongs.json` codec.
abstract final class SongTextCodec {
  static final RegExp _directiveRegex = RegExp(
    r'^\s*\{([a-zA-Z0-9_-]+)\s*:\s*(.*?)\s*\}\s*$',
  );

  static const int maxZipEntries = 2000;
  static const int maxZipEntryBytes = 1024 * 1024;
  static const int maxZipTotalUncompressedBytes = 50 * 1024 * 1024;

  static String _sanitizeDirectiveValue(String raw) {
    return raw
        .replaceAll(RegExp(r'[\r\n]+'), ' ')
        .replaceAll('}', '')
        .trim();
  }

  /// Export a single [CustomSong] into a portable ChordPro-compatible text file.
  static String exportSongText(CustomSong song) {
    final buf = StringBuffer();
    buf.writeln('{title: ${_sanitizeDirectiveValue(song.title)}}');
    final artist = _sanitizeDirectiveValue(song.artist ?? '');
    if (artist.isNotEmpty) {
      buf.writeln('{artist: $artist}');
    }
    if (song.chordsNotation != null) {
      buf.writeln('{chords_notation: ${song.chordsNotation!.legacyName}}');
    }
    if (song.key != null) {
      buf.writeln('{key: ${song.key}}');
    }
    if (song.capo != null) {
      buf.writeln('{capo: ${song.capo}}');
    }
    if (song.tempoBpm != null && song.tempoBpm! > 0) {
      buf.writeln('{tempo_bpm: ${song.tempoBpm}}');
    }
    final metre = _sanitizeDirectiveValue(song.metre ?? '');
    if (metre.isNotEmpty) {
      buf.writeln('{metre: $metre}');
    }
    final strumming = _sanitizeDirectiveValue(song.strummingPattern ?? '');
    if (strumming.isNotEmpty) {
      buf.writeln('{strumming_pattern: $strumming}');
    }
    final language = _sanitizeDirectiveValue(song.language ?? '');
    if (language.isNotEmpty) {
      buf.writeln('{language: $language}');
    }
    final folder = _sanitizeDirectiveValue(song.folder ?? '');
    if (folder.isNotEmpty) {
      buf.writeln('{folder: $folder}');
    }
    final comment = _sanitizeDirectiveValue(song.comment ?? '');
    if (comment.isNotEmpty) {
      buf.writeln('{comment: $comment}');
    }
    final author = _sanitizeDirectiveValue(
      song.metadata['author']?.toString() ?? '',
    );
    if (author.isNotEmpty) {
      buf.writeln('{author: $author}');
    }
    buf.writeln();
    buf.write(song.content);
    if (song.content.isNotEmpty && !song.content.endsWith('\n')) {
      buf.writeln();
    }
    return buf.toString();
  }

  /// Parse a `.txt` / `.cho` / `.chordpro` string into a [CustomSong].
  static CustomSong importSongText(
    String rawText, {
    required String id,
    String fallbackTitle = 'Imported Song',
    int? nowMs,
  }) {
    final normalized = rawText.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final lines = normalized.split('\n');

    String? title;
    String? artist;
    ChordsNotation? notation;
    String? language;
    String? folder;
    final metadata = <String, Object?>{};
    final contentLines = <String>[];

    var readingHeaders = true;
    for (final line in lines) {
      if (readingHeaders) {
        final match = _directiveRegex.firstMatch(line);
        if (match != null) {
          final name = match.group(1)!.toLowerCase();
          final value = match.group(2)!.trim();
          // Preserve `{section:tab}` as content rather than header.
          if (name == 'section') {
            readingHeaders = false;
            contentLines.add(line);
            continue;
          }
          switch (name) {
            case 'title' || 't':
              title = value;
            case 'artist' || 'subtitle' || 'st':
              artist = value;
            case 'chords_notation' || 'notation':
              notation =
                  ChordsNotation.fromLegacyName(value) ??
                  ChordsNotation.fromId(int.tryParse(value));
            case 'key':
              final parsedKey = _parseKeyDirective(value, notation);
              if (parsedKey != null) metadata['key'] = parsedKey;
            case 'capo':
              final capo = int.tryParse(value);
              if (capo != null && capo >= 1 && capo <= 12) {
                metadata['capo'] = capo;
              }
            case 'tempo_bpm' || 'tempo':
              final bpm = int.tryParse(value);
              if (bpm != null && bpm > 0) metadata['tempo_bpm'] = bpm;
            case 'metre' || 'time':
              if (value.isNotEmpty) metadata['metre'] = value;
            case 'strumming_pattern' || 'strumming':
              if (value.isNotEmpty) metadata['strumming_pattern'] = value;
            case 'language' || 'lang':
              language = value.toLowerCase();
            case 'folder' || 'category':
              if (value.isNotEmpty) folder = value;
            case 'comment' || 'c':
              if (value.isNotEmpty) metadata['comment'] = value;
            case 'author':
              if (value.isNotEmpty) metadata['author'] = value;
            default:
              // Unknown header -> keep as lyrics content if non-header.
              readingHeaders = false;
              contentLines.add(line);
          }
          continue;
        }
        if (line.trim().isEmpty && contentLines.isEmpty) {
          continue;
        }
        readingHeaders = false;
      }
      contentLines.add(line);
    }

    final ts = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    final body = contentLines.join('\n').trimRight();
    return CustomSong(
      id: id,
      title: (title != null && title.isNotEmpty) ? title : fallbackTitle,
      artist: artist != null && artist.isNotEmpty ? artist : null,
      content: body,
      folder: folder,
      createTimeMs: ts,
      updateTimeMs: ts,
      chordsNotation: notation ?? ChordsNotation.english,
      language: language,
      metadata: metadata,
    );
  }

  /// Export all custom songs as pretty JSON compatible with `customsongs.json`.
  static String exportBulkJson(List<CustomSong> songs) {
    final payload = {
      'schema_version': 2,
      'songs': [for (final s in songs) s.toJson()],
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  /// Parse bulk JSON (`{"songs": [...]}` or plain list `[...]`).
  static List<CustomSong> importBulkJson(String rawJson) {
    final decoded = jsonDecode(rawJson);
    final List<Object?> rawList;
    if (decoded is List) {
      rawList = decoded;
    } else if (decoded is Map && decoded['songs'] is List) {
      rawList = decoded['songs'] as List<Object?>;
    } else {
      throw const FormatException('Expected a JSON array or {"songs": [...]}');
    }

    return [
      for (final item in rawList)
        if (item is Map)
          CustomSong.fromJson(item.map((k, v) => MapEntry(k.toString(), v))),
    ];
  }

  static final RegExp _unsafeFilenameChars = RegExp(
    r'[<>:"/\\|?*\x00-\x1F\x7F]+',
  );
  static final RegExp _windowsReservedNames = RegExp(
    r'^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])$',
    caseSensitive: false,
  );
  static const Set<String> _supportedZipTextExtensions = {
    '.txt',
    '.cho',
    '.chordpro',
    '.chopro',
    '.crd',
  };

  /// Sanitizes a single filename component (without extension) so it is safe
  /// across Windows, macOS, Linux, Android, and FAT32/exFAT filesystems.
  static String sanitizeFilenamePart(String raw) {
    var cleaned = raw
        .replaceAll(_unsafeFilenameChars, ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    // Strip leading/trailing dots & spaces (disallowed on Windows / hidden on Unix).
    cleaned = cleaned.replaceAll(RegExp(r'^[.\s]+|[.\s]+$'), '');
    if (cleaned.length > 120) {
      cleaned = cleaned.substring(0, 120).trimRight();
      cleaned = cleaned.replaceAll(RegExp(r'[.\s]+$'), '');
    }
    if (cleaned.isEmpty) return '';
    if (_windowsReservedNames.hasMatch(cleaned)) {
      cleaned = '${cleaned}_song';
    }
    return cleaned;
  }

  /// Builds an OS-safe `.txt` filename in `"Artist - Title.txt"` format
  /// (falling back to `"Title.txt"` when no artist is set).
  static String suggestedSongFilename(CustomSong song) {
    final artist = sanitizeFilenamePart(song.artist ?? '');
    final title = sanitizeFilenamePart(song.title);
    final base = switch ((artist.isNotEmpty, title.isNotEmpty)) {
      (true, true) => sanitizeFilenamePart('$artist - $title'),
      (false, true) => title,
      (true, false) => artist,
      (false, false) => 'song',
    };
    return '${base.isEmpty ? 'song' : base}.txt';
  }

  /// Returns `true` when [bytes] starts with a standard PKZIP signature.
  static bool isZipBytes(Uint8List bytes) {
    if (bytes.length < 4) return false;
    return bytes[0] == 0x50 &&
        bytes[1] == 0x4B &&
        ((bytes[2] == 0x03 && bytes[3] == 0x04) ||
            (bytes[2] == 0x05 && bytes[3] == 0x06) ||
            (bytes[2] == 0x07 && bytes[3] == 0x08));
  }

  /// Exports [songs] as a `.zip` archive containing one UTF-8 `.txt` file per
  /// song (with embedded `{title}`, `{artist}`, and metadata headers) named
  /// `"Artist - Title.txt"` (deduplicated with ` (2)`, ` (3)`, ... if needed).
  static Uint8List exportSongsZip(List<CustomSong> songs) {
    final archive = Archive();
    final usedNamesLower = <String>{};

    for (final song in songs) {
      final rawName = suggestedSongFilename(song);
      final dotIdx = rawName.lastIndexOf('.');
      final stem = dotIdx > 0 ? rawName.substring(0, dotIdx) : rawName;
      final ext = dotIdx > 0 ? rawName.substring(dotIdx) : '.txt';

      var filename = rawName;
      var suffix = 2;
      while (!usedNamesLower.add(filename.toLowerCase())) {
        filename = '$stem ($suffix)$ext';
        suffix++;
      }

      final bytes = utf8.encode(exportSongText(song));
      archive.addFile(ArchiveFile(filename, bytes.length, bytes));
    }

    final encoded = ZipEncoder().encode(archive);
    return Uint8List.fromList(encoded);
  }

  /// Decodes [bytes] strictly as UTF-8, falling back to `allowMalformed: true`
  /// and setting [DecodedTextResult.hadInvalidUtf8] when invalid bytes exist.
  static DecodedTextResult decodeUtf8WithWarning(List<int> bytes) {
    try {
      return DecodedTextResult(
        text: utf8.decode(bytes),
        hadInvalidUtf8: false,
      );
    } on FormatException {
      return DecodedTextResult(
        text: utf8.decode(bytes, allowMalformed: true),
        hadInvalidUtf8: true,
      );
    }
  }

  /// Imports all `.txt` / `.cho` / `.chordpro` song files from a `.zip` archive.
  ///
  /// Falls back to `"Artist - Title"` from each file's basename when `{title}`
  /// or `{artist}` directives are absent, and skips macOS `__MACOSX`/`._*`
  /// metadata entries. Invalid UTF-8 entry basenames are appended to
  /// [invalidUtf8Files] when provided.
  static List<CustomSong> importSongsZip(
    Uint8List zipBytes, {
    required String Function() idGenerator,
    String? fallbackFolder,
    int? nowMs,
    List<String>? invalidUtf8Files,
  }) {
    final archive = ZipDecoder().decodeBytes(zipBytes);
    if (archive.length > maxZipEntries) {
      throw const FormatException(
        'ZIP archive exceeds maximum allowed entry count ($maxZipEntries).',
      );
    }
    final songs = <CustomSong>[];
    final baseTs = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    var totalUncompressedBytes = 0;

    for (final entry in archive) {
      if (!entry.isFile) continue;
      final normalizedPath = entry.name.replaceAll('\\', '/');
      final parts = normalizedPath
          .split('/')
          .where((p) => p.isNotEmpty)
          .toList();
      if (parts.isEmpty) continue;
      if (parts.any((p) => p == '__MACOSX' || p.startsWith('.'))) continue;

      final basename = parts.last;
      final dotIdx = basename.lastIndexOf('.');
      if (dotIdx <= 0) continue;
      final ext = basename.substring(dotIdx).toLowerCase();
      if (!_supportedZipTextExtensions.contains(ext)) continue;

      if (entry.size < 0 || entry.size > maxZipEntryBytes) {
        throw FormatException(
          'ZIP entry "${entry.name}" exceeds maximum allowed size ($maxZipEntryBytes bytes).',
        );
      }
      if (totalUncompressedBytes + entry.size > maxZipTotalUncompressedBytes) {
        throw const FormatException(
          'ZIP archive exceeds maximum total uncompressed size (50 MB).',
        );
      }

      final bytes = entry.content;
      if (bytes.length > maxZipEntryBytes) {
        throw FormatException(
          'ZIP entry "${entry.name}" exceeds maximum allowed size ($maxZipEntryBytes bytes).',
        );
      }
      totalUncompressedBytes += bytes.length;
      if (totalUncompressedBytes > maxZipTotalUncompressedBytes) {
        throw const FormatException(
          'ZIP archive exceeds maximum total uncompressed size (50 MB).',
        );
      }

      final decoded = decodeUtf8WithWarning(bytes);
      if (decoded.hadInvalidUtf8) {
        invalidUtf8Files?.add(basename);
      }
      var text = decoded.text;
      if (text.startsWith('\uFEFF')) {
        text = text.substring(1);
      }
      if (text.trim().isEmpty) continue;

      final (fallbackArtist, fallbackTitle) = _parseArtistTitleFromBasename(
        basename.substring(0, dotIdx),
      );
      final subfolder = parts.length >= 2 ? parts[parts.length - 2].trim() : null;

      var parsed = importSongText(
        text,
        id: idGenerator(),
        fallbackTitle: fallbackTitle,
        nowMs: baseTs + songs.length,
      );
      if ((parsed.artist == null || parsed.artist!.trim().isEmpty) &&
          fallbackArtist != null &&
          fallbackArtist.isNotEmpty) {
        parsed = parsed.copyWith(artist: fallbackArtist);
      }
      if (parsed.folder == null || parsed.folder!.trim().isEmpty) {
        final targetFolder = (fallbackFolder != null && fallbackFolder.isNotEmpty)
            ? fallbackFolder
            : (subfolder != null && subfolder.isNotEmpty ? subfolder : null);
        if (targetFolder != null) {
          parsed = parsed.copyWith(folder: targetFolder);
        }
      }
      songs.add(parsed);
    }

    return songs;
  }

  static (String?, String) _parseArtistTitleFromBasename(String stem) {
    final cleaned = stem.trim();
    if (cleaned.isEmpty) return (null, 'Imported Song');
    final separatorIdx = cleaned.indexOf(' - ');
    if (separatorIdx > 0 && separatorIdx + 3 < cleaned.length) {
      final artist = cleaned.substring(0, separatorIdx).trim();
      final title = cleaned.substring(separatorIdx + 3).trim();
      if (artist.isNotEmpty && title.isNotEmpty) {
        return (artist, title);
      }
    }
    return (null, cleaned);
  }

  static int? _parseKeyDirective(String raw, ChordsNotation? notation) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final asInt = int.tryParse(trimmed);
    if (asInt != null && asInt >= 0 && asInt <= 11) {
      return asInt;
    }
    final firstToken = trimmed.split(RegExp(r'[\s/]+')).first.trim();
    if (firstToken.isEmpty) return null;
    final notations = <ChordsNotation>[
      ?notation,
      ChordsNotation.english,
      ChordsNotation.german,
    ];
    for (final n in notations) {
      final parsed = ChordParser(n).parseGeneralChord(firstToken);
      final chord = parsed?.baseChord;
      if (chord != null) {
        return chord.minor
            ? moveNote(chord.noteIndex, 3)
            : moveNote(chord.noteIndex, 0);
      }
    }
    return null;
  }
}
