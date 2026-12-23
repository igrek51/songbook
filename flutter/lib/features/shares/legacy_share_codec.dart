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

  static const int maxCompressedBytes = 2 * 1024 * 1024;
  static const int maxDecompressedBytes = 2 * 1024 * 1024;
  static const int maxEncodedChars = ((maxCompressedBytes + 2) ~/ 3) * 4;

  /// Streaming bounded zlib inflate that aborts immediately if decoded output
  /// exceeds [maxDecompressed] bytes on both native and web platforms.
  static Uint8List decodeZlibBounded(
    List<int> compressed, {
    int maxCompressed = maxCompressedBytes,
    int maxDecompressed = maxDecompressedBytes,
  }) {
    if (compressed.isEmpty) {
      throw const FormatException('Empty compressed share payload');
    }
    if (compressed.length > maxCompressed) {
      throw const FormatException('Shared song payload is too large');
    }
    final input = InputMemoryStream(
      compressed,
      byteOrder: ByteOrder.bigEndian,
    );
    final output = _BoundedOutputStream(maxDecompressed);
    _decodeZlibStreamBounded(input, output);
    return output.getBytes();
  }

  /// Streaming bounded gzip inflate (with zlib fallback for legacy inputs)
  /// that aborts immediately if decoded output exceeds [maxDecompressed] bytes
  /// on both native and web platforms.
  static Uint8List decodeGzipBounded(
    List<int> compressed, {
    int maxCompressed = maxCompressedBytes,
    int maxDecompressed = maxDecompressedBytes,
  }) {
    if (compressed.isEmpty) {
      throw const FormatException('Empty compressed share payload');
    }
    if (compressed.length > maxCompressed) {
      throw const FormatException('Shared song payload is too large');
    }
    final input = InputMemoryStream(
      compressed,
      byteOrder: ByteOrder.littleEndian,
    );
    final output = _BoundedOutputStream(maxDecompressed);
    var members = 0;
    while (!input.isEOS) {
      final startPos = input.position;
      if (!_readGzipHeader(input)) {
        if (members != 0) {
          throw const FormatException('Trailing data after gzip member');
        }
        input.position = startPos;
        input.byteOrder = ByteOrder.bigEndian;
        _decodeZlibStreamBounded(input, output);
        return output.getBytes();
      }
      final memberStart = output.length;
      final inflate = Inflate.lazy(input, output: output);
      while (inflate.inflateBlock()) {}
      if (input.length < 8) {
        throw const FormatException('Truncated gzip share payload');
      }
      final crc = input.readUint32();
      final size = input.readUint32();
      final memberBytes = output.subset(memberStart);
      if (memberBytes.length % 0x100000000 != size) {
        throw const FormatException('Gzip share payload length mismatch');
      }
      if (getCrc32(memberBytes) != crc) {
        throw const FormatException('Invalid gzip share payload checksum');
      }
      members++;
    }
    if (members == 0) {
      throw const FormatException('Empty gzip share payload');
    }
    return output.getBytes();
  }

  static void _decodeZlibStreamBounded(
    InputStream input,
    _BoundedOutputStream output,
  ) {
    if (input.length < 2) {
      throw const FormatException('Truncated zlib share payload');
    }
    final cmf = input.readByte();
    final flg = input.readByte();
    if ((cmf & 0x0f) != 8 || (cmf >> 4) > 7 || ((cmf * 256) + flg) % 31 != 0) {
      throw const FormatException('Invalid zlib share header');
    }
    if ((flg & 0x20) != 0) {
      throw const FormatException('Preset zlib dictionaries are unsupported');
    }
    final inflate = Inflate.lazy(input, output: output);
    while (inflate.inflateBlock()) {}
    if (input.length < 4) {
      throw const FormatException('Truncated zlib share checksum');
    }
    final adler =
        (input.readByte() << 24) |
        (input.readByte() << 16) |
        (input.readByte() << 8) |
        input.readByte();
    final bytes = output.getBytes();
    if (getAdler32(bytes) != adler) {
      throw const FormatException('Invalid zlib share checksum');
    }
  }

  static bool _readGzipHeader(InputStream input) {
    if (input.length < 10) return false;
    final sig = input.readUint16();
    if (sig != 0x8b1f) return false;
    final method = input.readByte();
    if (method != 8) return false;
    final flags = input.readByte();
    input.skip(6); // mtime (4) + xfl (1) + os (1)
    if ((flags & 0x04) != 0) {
      if (input.length < 2) return false;
      final extraLen = input.readUint16();
      if (input.length < extraLen) return false;
      input.skip(extraLen);
    }
    if ((flags & 0x08) != 0 && !_skipNullTerminated(input)) return false;
    if ((flags & 0x10) != 0 && !_skipNullTerminated(input)) return false;
    if ((flags & 0x02) != 0) {
      if (input.length < 2) return false;
      input.skip(2);
    }
    return true;
  }

  static bool _skipNullTerminated(InputStream input) {
    while (!input.isEOS) {
      if (input.readByte() == 0) return true;
    }
    return false;
  }

  static LegacySharedSong decode(String encoded) {
    final normalized = encoded
        .trim()
        .replaceAll('.', '+')
        .replaceAll('_', '/')
        .replaceAll('-', '=');
    if (normalized.length > maxEncodedChars) {
      throw const FormatException('Shared song payload is too large');
    }
    final padded = base64.normalize(normalized);
    final compressed = base64Decode(padded);
    final protoBytes = decodeGzipBounded(compressed);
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

class _BoundedOutputStream extends OutputStream {
  _BoundedOutputStream(this.maxLength)
    : _inner = OutputMemoryStream(),
      super(byteOrder: ByteOrder.littleEndian);

  final int maxLength;
  final OutputMemoryStream _inner;
  int _written = 0;

  void _reserve(int count) {
    if (count < 0 || count > maxLength - _written) {
      throw const FormatException('Shared song payload exceeds size limit');
    }
    _written += count;
  }

  @override
  int get length => _inner.length;

  @override
  void clear() {
    _written = 0;
    _inner.clear();
  }

  @override
  void flush() => _inner.flush();

  @override
  void writeByte(int value) {
    _reserve(1);
    _inner.writeByte(value);
  }

  @override
  void writeBytes(List<int> bytes, {int? length}) {
    final count = length ?? bytes.length;
    _reserve(count);
    _inner.writeBytes(bytes, length: count);
  }

  @override
  void writeRange(Uint8List bytes, int start, int end) {
    _reserve(end - start);
    _inner.writeRange(bytes, start, end);
  }

  @override
  void writeStream(InputStream stream) {
    _reserve(stream.length);
    _inner.writeStream(stream);
  }

  @override
  void writeBackReference(int distance, int count) {
    _reserve(count);
    _inner.writeBackReference(distance, count);
  }

  @override
  Uint8List subset(int start, [int? end]) => _inner.subset(start, end);
}
