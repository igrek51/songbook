import 'dart:convert';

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
}
