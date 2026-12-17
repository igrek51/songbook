import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';

import '../../core/models/enums.dart';
import '../../core/models/user_models.dart';

/// Decoded payload of a legacy Android v1 `/song?d=<encoded>` self-contained share.
@immutable
class LegacySharedSong {
  const LegacySharedSong({
    required this.title,
    required this.content,
    this.artist,
    this.chordsNotation = ChordsNotation.english,
  });

  final String title;
  final String content;
  final String? artist;
  final ChordsNotation chordsNotation;

  CustomSong toCustomSong({required String id, int? nowMs}) {
    final ts = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    return CustomSong(
      id: id,
      title: title,
      artist: artist,
      content: content,
      createTimeMs: ts,
      updateTimeMs: ts,
      chordsNotation: chordsNotation,
    );
  }
}

/// Zero-dependency codec for legacy Android v1 `/song?d=...` links:
/// custom URL-safe Base64 (`.` -> `+`, `_` -> `/`, `-` -> `=`) + GZIP + proto3
/// `SharedSongDto { string title = 1; string content = 2; string customCategory = 3; int64 chordsNotation = 4; }`.
abstract final class LegacyShareCodec {
  /// Extract the encoded `d` parameter from a direct or wrapped legacy URL.
  static String? extractEncodedParam(Uri uri) {
    final direct = uri.queryParameters['d'];
    if (direct != null && direct.trim().isNotEmpty) {
      return direct.trim();
    }
    final wrappedLink = uri.queryParameters['link'];
    if (wrappedLink != null && wrappedLink.isNotEmpty) {
      final inner = Uri.tryParse(wrappedLink);
      final innerD = inner?.queryParameters['d'];
      if (innerD != null && innerD.trim().isNotEmpty) {
        return innerD.trim();
      }
    }
    return null;
  }

  static const int _maxDecompressedBytes = 2 * 1024 * 1024;

  static LegacySharedSong decode(String encoded) {
    final normalized = encoded
        .trim()
        .replaceAll('.', '+')
        .replaceAll('_', '/')
        .replaceAll('-', '=');
    final padded = base64.normalize(normalized);
    final compressed = base64Decode(padded);
    if (compressed.length > _maxDecompressedBytes) {
      throw const FormatException('Shared song payload is too large');
    }
    final decodedBytes = const GZipDecoder().decodeBytes(compressed);
    if (decodedBytes.length > _maxDecompressedBytes) {
      throw const FormatException('Shared song payload exceeds size limit');
    }
    final protoBytes = Uint8List.fromList(decodedBytes);
    return _decodeProto(protoBytes);
  }

  /// Encoder primarily used in tests to verify round-trip compatibility with v1.
  static String encode(LegacySharedSong song) {
    final proto = _encodeProto(song);
    final compressed = const GZipEncoder().encode(proto);
    return base64Encode(compressed)
        .replaceAll('+', '.')
        .replaceAll('/', '_')
        .replaceAll('=', '-');
  }

  static LegacySharedSong _decodeProto(Uint8List bytes) {
    var offset = 0;
    var title = '';
    var content = '';
    String? artist;
    var notation = ChordsNotation.english;

    int readVarint() {
      var result = 0;
      var shift = 0;
      while (offset < bytes.length) {
        final b = bytes[offset++];
        result |= (b & 0x7F) << shift;
        if ((b & 0x80) == 0) return result;
        shift += 7;
        if (shift > 63) {
          throw const FormatException('Malformed protobuf varint');
        }
      }
      throw const FormatException('Unexpected end of protobuf varint');
    }

    while (offset < bytes.length) {
      final tag = readVarint();
      final fieldNumber = tag >> 3;
      final wireType = tag & 0x07;

      if (wireType == 2) {
        // Length-delimited (UTF-8 string)
        final length = readVarint();
        if (length < 0 || length > bytes.length - offset) {
          throw const FormatException('Truncated protobuf length-delimited field');
        }
        final value = utf8.decode(bytes.sublist(offset, offset + length));
        offset += length;
        switch (fieldNumber) {
          case 1:
            title = value;
          case 2:
            content = value;
          case 3:
            if (value.trim().isNotEmpty) artist = value.trim();
        }
      } else if (wireType == 0) {
        final val = readVarint();
        if (fieldNumber == 4) {
          notation = ChordsNotation.fromId(val) ?? ChordsNotation.english;
        }
      } else if (wireType == 1) {
        if (bytes.length - offset < 8) {
          throw const FormatException('Truncated protobuf 64-bit field');
        }
        offset += 8;
      } else if (wireType == 5) {
        if (bytes.length - offset < 4) {
          throw const FormatException('Truncated protobuf 32-bit field');
        }
        offset += 4;
      } else {
        throw FormatException('Unsupported protobuf wire type $wireType');
      }
    }

    if (title.isEmpty && content.isEmpty) {
      throw const FormatException('Empty legacy shared song payload');
    }

    return LegacySharedSong(
      title: title.isEmpty ? 'Shared Song' : title,
      content: content,
      artist: artist,
      chordsNotation: notation,
    );
  }

  static Uint8List _encodeProto(LegacySharedSong song) {
    final out = BytesBuilder(copy: false);

    void writeVarint(int value) {
      var v = value;
      while (v > 0x7F) {
        out.addByte((v & 0x7F) | 0x80);
        v >>= 7;
      }
      out.addByte(v & 0x7F);
    }

    void writeString(int fieldNumber, String value) {
      final encoded = utf8.encode(value);
      writeVarint((fieldNumber << 3) | 2);
      writeVarint(encoded.length);
      out.add(encoded);
    }

    if (song.title.isNotEmpty) writeString(1, song.title);
    if (song.content.isNotEmpty) writeString(2, song.content);
    if (song.artist != null && song.artist!.isNotEmpty) {
      writeString(3, song.artist!);
    }
    writeVarint((4 << 3) | 0);
    writeVarint(song.chordsNotation.id);
    return out.toBytes();
  }
}
