import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../../models/enums.dart';
import '../../models/user_models.dart';

/// Extended `.txt` / `.cho` / `.chordpro` codec supporting Songbook v2
/// structured metadata headers (`{title}`, `{artist}`, `{chords_notation}`,
/// `{key}`, `{tempo_bpm}`, `{metre}`, `{strumming_pattern}`, `{language}`,
/// `{capo}`, `{folder}`, `{comment}`) plus bulk `customsongs.json` codec.
abstract final class SongTextCodec {
  static final RegExp _directiveRegex = RegExp(
    r'^\s*\{([a-zA-Z0-9_-]+)\s*:\s*(.*?)\s*\}\s*$',
  );

  /// Export a single [CustomSong] into a portable ChordPro-compatible text file.
  static String exportSongText(CustomSong song) {
    final buf = StringBuffer();
    buf.writeln('{title: ${song.title}}');
    if (song.artist != null && song.artist!.trim().isNotEmpty) {
      buf.writeln('{artist: ${song.artist!.trim()}}');
    }
    if (song.chordsNotation != null) {
      buf.writeln('{chords_notation: ${song.chordsNotation!.legacyName}}');
    }
    if (song.key != null && song.key!.trim().isNotEmpty) {
      buf.writeln('{key: ${song.key!.trim()}}');
    }
    if (song.tempoBpm != null && song.tempoBpm! > 0) {
      buf.writeln('{tempo_bpm: ${song.tempoBpm}}');
    }
    if (song.metre != null && song.metre!.trim().isNotEmpty) {
      buf.writeln('{metre: ${song.metre!.trim()}}');
    }
    if (song.strummingPattern != null &&
        song.strummingPattern!.trim().isNotEmpty) {
      buf.writeln('{strumming_pattern: ${song.strummingPattern!.trim()}}');
    }
    if (song.language != null && song.language!.trim().isNotEmpty) {
      buf.writeln('{language: ${song.language!.trim()}}');
    }
    final capo = (song.metadata['capo'] as num?)?.toInt();
    if (capo != null && capo > 0) {
      buf.writeln('{capo: $capo}');
    }
    if (song.folder != null && song.folder!.trim().isNotEmpty) {
      buf.writeln('{folder: ${song.folder!.trim()}}');
    }
    if (song.comment != null && song.comment!.trim().isNotEmpty) {
      buf.writeln('{comment: ${song.comment!.trim()}}');
    }
    final author = song.metadata['author']?.toString().trim();
    if (author != null && author.isNotEmpty) {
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
    String? key;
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
              key = value;
            case 'tempo_bpm' || 'tempo':
              final bpm = int.tryParse(value);
              if (bpm != null && bpm > 0) metadata['tempo_bpm'] = bpm;
            case 'metre' || 'time':
              if (value.isNotEmpty) metadata['metre'] = value;
            case 'strumming_pattern' || 'strumming':
              if (value.isNotEmpty) metadata['strumming_pattern'] = value;
            case 'language' || 'lang':
              language = value.toLowerCase();
            case 'capo':
              final capo = int.tryParse(value);
              if (capo != null && capo > 0) metadata['capo'] = capo;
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
      key: key,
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

  /// Imports all `.txt` / `.cho` / `.chordpro` song files from a `.zip` archive.
  ///
  /// Falls back to `"Artist - Title"` from each file's basename when `{title}`
  /// or `{artist}` directives are absent, and skips macOS `__MACOSX`/`._*`
  /// metadata entries.
  static List<CustomSong> importSongsZip(
    Uint8List zipBytes, {
    required String Function() idGenerator,
    String? fallbackFolder,
    int? nowMs,
  }) {
    final archive = ZipDecoder().decodeBytes(zipBytes);
    final songs = <CustomSong>[];
    final baseTs = nowMs ?? DateTime.now().millisecondsSinceEpoch;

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

      var text = utf8.decode(entry.content, allowMalformed: true);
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
}
