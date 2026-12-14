import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// Lightweight pure-Dart PDF text extractor for importing simple song/chord PDFs
/// (e.g. exported from Google Docs, Word, LibreOffice, or browsers) without
/// heavy native/iText dependencies.
///
/// Supports uncompressed and `/FlateDecode` content streams, `BT..ET` text
/// blocks, `Tj`/`TJ`/`'`/`"` operators, `Td`/`TD`/`T*`/`Tm` line positioning,
/// literal and hex strings, and `ToUnicode` CMap decoding (including Polish and
/// other Unicode diacritics).
abstract final class PdfTextExtractor {
  static bool isPdfBytes(Uint8List bytes) {
    if (bytes.length < 5) return false;
    // Allow small leading whitespace/BOM before %PDF-
    final limit = bytes.length < 1024 ? bytes.length - 5 : 1019;
    for (var i = 0; i <= limit; i++) {
      if (bytes[i] == 0x25 && // %
          bytes[i + 1] == 0x50 && // P
          bytes[i + 2] == 0x44 && // D
          bytes[i + 3] == 0x46 && // F
          bytes[i + 4] == 0x2D) {
        return true;
      }
    }
    return false;
  }

  /// Extracts readable text from [bytes], preserving line breaks and paragraph
  /// spacing where possible. Returns an empty string if no text operators are
  /// found (e.g. scanned image-only PDFs).
  static String extractText(Uint8List bytes) {
    if (bytes.isEmpty) return '';
    final rawLatin = latin1.decode(bytes, allowInvalid: true);
    final streams = _extractStreams(bytes, rawLatin);

    // First pass: collect ToUnicode CMap tables so custom font glyph codes map
    // back to real Unicode characters (diacritics, smart quotes, etc.).
    final cmap = <int, String>{};
    for (final s in streams) {
      if (s.contains('beginbfchar') || s.contains('beginbfrange')) {
        _parseToUnicodeCMap(s, cmap);
      }
    }

    // Second pass: extract text blocks from page content streams.
    final pages = <String>[];
    for (final s in streams) {
      if (!s.contains('BT') || !s.contains('ET')) continue;
      if (s.contains('beginbfchar') || s.contains('beginbfrange')) continue;
      final pageText = _extractTextFromContentStream(s, cmap);
      if (pageText.trim().isNotEmpty) {
        pages.add(pageText.trimRight());
      }
    }

    if (pages.isEmpty) return '';
    return pages.join('\n\n').replaceAll('\r\n', '\n').trim();
  }

  static List<String> _extractStreams(Uint8List bytes, String rawLatin) {
    final result = <String>[];
    final streamRegex = RegExp(r'stream\r?\n');
    var searchStart = 0;

    while (searchStart < rawLatin.length) {
      final match = streamRegex.firstMatch(rawLatin.substring(searchStart));
      if (match == null) break;

      final streamKeywordIndex = searchStart + match.start;
      final dataStart = searchStart + match.end;
      final endStreamIndex = rawLatin.indexOf('endstream', dataStart);
      if (endStreamIndex < 0) break;

      var dataEnd = endStreamIndex;
      if (dataEnd > dataStart && bytes[dataEnd - 1] == 0x0A) {
        dataEnd--;
        if (dataEnd > dataStart && bytes[dataEnd - 1] == 0x0D) {
          dataEnd--;
        }
      }

      final dictLookbackStart = (streamKeywordIndex - 512).clamp(
        0,
        streamKeywordIndex,
      );
      final dictSnippet = rawLatin.substring(
        dictLookbackStart,
        streamKeywordIndex,
      );

      final isImage = dictSnippet.contains('/Subtype /Image') ||
          dictSnippet.contains('/Subtype/Image');
      final isFlate = dictSnippet.contains('/FlateDecode');

      if (!isImage && dataEnd > dataStart) {
        final slice = bytes.sublist(dataStart, dataEnd);
        if (isFlate) {
          try {
            final inflated = const ZLibDecoder().decodeBytes(slice);
            result.add(latin1.decode(inflated, allowInvalid: true));
          } catch (_) {
            // Skip unreadable or non-text flate streams (e.g. embedded fonts).
          }
        } else if (!dictSnippet.contains('/Filter')) {
          result.add(latin1.decode(slice, allowInvalid: true));
        }
      }

      searchStart = endStreamIndex + 9;
    }

    return result;
  }

  static void _parseToUnicodeCMap(String stream, Map<int, String> out) {
    final bfCharBlock = RegExp(
      r'beginbfchar([\s\S]*?)endbfchar',
      multiLine: true,
    );
    final hexPair = RegExp(r'<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>');
    for (final m in bfCharBlock.allMatches(stream)) {
      final body = m.group(1) ?? '';
      for (final pair in hexPair.allMatches(body)) {
        final src = int.tryParse(pair.group(1)!, radix: 16);
        final dst = _decodeHexToUnicode(pair.group(2)!);
        if (src != null && dst.isNotEmpty) {
          out[src] = dst;
        }
      }
    }

    final bfRangeBlock = RegExp(
      r'beginbfrange([\s\S]*?)endbfrange',
      multiLine: true,
    );
    final rangeEntry = RegExp(
      r'<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>',
    );
    for (final m in bfRangeBlock.allMatches(stream)) {
      final body = m.group(1) ?? '';
      for (final entry in rangeEntry.allMatches(body)) {
        final start = int.tryParse(entry.group(1)!, radix: 16);
        final end = int.tryParse(entry.group(2)!, radix: 16);
        final dstStart = int.tryParse(entry.group(3)!, radix: 16);
        if (start == null || end == null || dstStart == null) continue;
        final count = (end - start).clamp(0, 512);
        for (var i = 0; i <= count; i++) {
          out[start + i] = String.fromCharCode(dstStart + i);
        }
      }
    }
  }

  static String _extractTextFromContentStream(
    String stream,
    Map<int, String> cmap,
  ) {
    final out = StringBuffer();
    final btEtRegex = RegExp(r'\bBT\b([\s\S]*?)\bET\b');

    double? lastY;
    var leading = 14.0;

    for (final match in btEtRegex.allMatches(stream)) {
      final block = match.group(1) ?? '';
      final tokens = _tokenizePdfBlock(block);
      final operands = <Object>[];
      var curY = 0.0;
      var hasPos = false;

      void emitLineBreak({double dy = 0}) {
        if (out.isEmpty) return;
        final text = out.toString();
        if (!text.endsWith('\n')) {
          out.write('\n');
        }
        if (dy.abs() > leading * 1.7 && !text.endsWith('\n\n')) {
          out.write('\n');
        }
      }

      for (final tok in tokens) {
        if (tok is _PdfOp) {
          switch (tok.name) {
            case 'TL':
              if (operands.isNotEmpty && operands.last is num) {
                final v = (operands.last as num).toDouble().abs();
                if (v > 0) leading = v;
              }
            case 'Td' || 'TD':
              if (operands.length >= 2 &&
                  operands[operands.length - 2] is num &&
                  operands.last is num) {
                final tx = (operands[operands.length - 2] as num).toDouble();
                final ty = (operands.last as num).toDouble();
                if (tok.name == 'TD' && ty != 0) leading = ty.abs();
                curY += ty;
                if (ty.abs() > 0.5) {
                  emitLineBreak(dy: ty);
                } else if (tx > 4 && out.isNotEmpty) {
                  final s = out.toString();
                  if (!s.endsWith(' ') && !s.endsWith('\n')) {
                    out.write(' ');
                  }
                }
                hasPos = true;
              }
            case 'Tm':
              if (operands.length >= 6 && operands.last is num) {
                final newY = (operands.last as num).toDouble();
                if (lastY != null && (newY - lastY).abs() > 1.0) {
                  emitLineBreak(dy: newY - lastY);
                }
                curY = newY;
                lastY = newY;
                hasPos = true;
              }
            case 'T*':
              curY -= leading;
              emitLineBreak(dy: leading);
              hasPos = true;
            case 'Tj':
              if (operands.isNotEmpty && operands.last is _PdfStr) {
                out.write(_decodePdfStr(operands.last as _PdfStr, cmap));
              }
            case "'":
              emitLineBreak(dy: leading);
              if (operands.isNotEmpty && operands.last is _PdfStr) {
                out.write(_decodePdfStr(operands.last as _PdfStr, cmap));
              }
            case '"':
              emitLineBreak(dy: leading);
              if (operands.isNotEmpty && operands.last is _PdfStr) {
                out.write(_decodePdfStr(operands.last as _PdfStr, cmap));
              }
            case 'TJ':
              if (operands.isNotEmpty && operands.last is List<Object>) {
                for (final item in operands.last as List<Object>) {
                  if (item is _PdfStr) {
                    out.write(_decodePdfStr(item, cmap));
                  } else if (item is num && item < -140) {
                    out.write(' ');
                  }
                }
              }
          }
          operands.clear();
        } else {
          operands.add(tok);
        }
      }
      if (hasPos) {
        lastY = curY;
      }
      if (out.isNotEmpty && !out.toString().endsWith('\n')) {
        out.write('\n');
      }
    }

    return out.toString();
  }

  static List<Object> _tokenizePdfBlock(String block) {
    final tokens = <Object>[];
    var i = 0;
    final len = block.length;

    while (i < len) {
      final ch = block.codeUnitAt(i);
      if (ch <= 0x20) {
        i++;
        continue;
      }
      if (ch == 0x25) {
        // Comment to end of line
        while (i < len && block.codeUnitAt(i) != 0x0A) {
          i++;
        }
        continue;
      }
      if (ch == 0x28) {
        // Literal string (...)
        final (str, nextIdx) = _readLiteralString(block, i);
        tokens.add(_PdfStr(str, isHex: false));
        i = nextIdx;
        continue;
      }
      if (ch == 0x3C) {
        if (i + 1 < len && block.codeUnitAt(i + 1) == 0x3C) {
          i += 2;
          continue;
        }
        // Hex string <...>
        final end = block.indexOf('>', i + 1);
        if (end < 0) break;
        tokens.add(_PdfStr(block.substring(i + 1, end), isHex: true));
        i = end + 1;
        continue;
      }
      if (ch == 0x5B) {
        // Array [...]
        final (arr, nextIdx) = _readArray(block, i);
        tokens.add(arr);
        i = nextIdx;
        continue;
      }
      if (ch == 0x2F) {
        // Name /Font
        final start = i;
        i++;
        while (i < len && !_isDelimiter(block.codeUnitAt(i))) {
          i++;
        }
        tokens.add(block.substring(start, i));
        continue;
      }
      // Number or operator
      final start = i;
      while (i < len && !_isDelimiter(block.codeUnitAt(i))) {
        i++;
      }
      final word = block.substring(start, i);
      final parsedNum = double.tryParse(word);
      if (parsedNum != null) {
        tokens.add(parsedNum);
      } else if (word.isNotEmpty) {
        tokens.add(_PdfOp(word));
      }
    }

    return tokens;
  }

  static (String, int) _readLiteralString(String s, int start) {
    final buf = StringBuffer();
    var i = start + 1;
    var depth = 1;
    while (i < s.length && depth > 0) {
      final ch = s[i];
      if (ch == r'\' && i + 1 < s.length) {
        final next = s[i + 1];
        switch (next) {
          case 'n':
            buf.write('\n');
            i += 2;
          case 'r':
            buf.write('\r');
            i += 2;
          case 't':
            buf.write('\t');
            i += 2;
          case 'b':
            buf.write('\b');
            i += 2;
          case 'f':
            buf.write('\f');
            i += 2;
          case '(' || ')' || r'\':
            buf.write(next);
            i += 2;
          case '\r' || '\n':
            i += 2;
            if (next == '\r' && i < s.length && s[i] == '\n') i++;
          default:
            // Octal escape \ddd
            if (next.codeUnitAt(0) >= 0x30 && next.codeUnitAt(0) <= 0x37) {
              var oct = next;
              i += 2;
              for (var k = 0; k < 2 && i < s.length; k++) {
                final c = s.codeUnitAt(i);
                if (c >= 0x30 && c <= 0x37) {
                  oct += s[i];
                  i++;
                } else {
                  break;
                }
              }
              buf.writeCharCode(int.parse(oct, radix: 8));
            } else {
              buf.write(next);
              i += 2;
            }
        }
      } else if (ch == '(') {
        depth++;
        buf.write(ch);
        i++;
      } else if (ch == ')') {
        depth--;
        if (depth > 0) buf.write(ch);
        i++;
      } else {
        buf.write(ch);
        i++;
      }
    }
    return (buf.toString(), i);
  }

  static (List<Object>, int) _readArray(String s, int start) {
    final list = <Object>[];
    var i = start + 1;
    while (i < s.length) {
      final ch = s.codeUnitAt(i);
      if (ch <= 0x20) {
        i++;
        continue;
      }
      if (ch == 0x5D) {
        return (list, i + 1);
      }
      if (ch == 0x28) {
        final (str, nextIdx) = _readLiteralString(s, i);
        list.add(_PdfStr(str, isHex: false));
        i = nextIdx;
        continue;
      }
      if (ch == 0x3C) {
        final end = s.indexOf('>', i + 1);
        if (end < 0) return (list, s.length);
        list.add(_PdfStr(s.substring(i + 1, end), isHex: true));
        i = end + 1;
        continue;
      }
      final tokStart = i;
      while (i < s.length && !_isDelimiter(s.codeUnitAt(i))) {
        i++;
      }
      final word = s.substring(tokStart, i);
      final numVal = double.tryParse(word);
      if (numVal != null) {
        list.add(numVal);
      }
    }
    return (list, i);
  }

  static bool _isDelimiter(int code) {
    return code <= 0x20 ||
        code == 0x28 || // (
        code == 0x29 || // )
        code == 0x3C || // <
        code == 0x3E || // >
        code == 0x5B || // [
        code == 0x5D || // ]
        code == 0x2F || // /
        code == 0x25; // %
  }

  static String _decodePdfStr(_PdfStr s, Map<int, String> cmap) {
    if (s.isHex) {
      final cleaned = s.raw.replaceAll(RegExp(r'\s+'), '');
      if (cleaned.isEmpty) return '';
      final padded = cleaned.length.isOdd ? '${cleaned}0' : cleaned;

      // UTF-16BE BOM
      if (padded.length >= 4 &&
          padded.substring(0, 4).toUpperCase() == 'FEFF') {
        return _decodeHexToUnicode(padded.substring(4));
      }

      // Try 2-byte CMap first when length is even multiple of 4 and CMap has entries.
      if (cmap.isNotEmpty && padded.length % 4 == 0) {
        final buf = StringBuffer();
        var mapped = 0;
        for (var i = 0; i < padded.length; i += 4) {
          final code = int.tryParse(padded.substring(i, i + 4), radix: 16);
          if (code != null && cmap.containsKey(code)) {
            buf.write(cmap[code]);
            mapped++;
          } else if (code != null) {
            buf.writeCharCode(code);
          }
        }
        if (mapped > 0) return buf.toString();
      }

      final buf = StringBuffer();
      for (var i = 0; i < padded.length; i += 2) {
        final code = int.tryParse(padded.substring(i, i + 2), radix: 16);
        if (code == null) continue;
        buf.write(cmap[code] ?? String.fromCharCode(code));
      }
      return buf.toString();
    }

    if (cmap.isEmpty) return s.raw;
    final buf = StringBuffer();
    for (var i = 0; i < s.raw.length; i++) {
      final code = s.raw.codeUnitAt(i);
      buf.write(cmap[code] ?? s.raw[i]);
    }
    return buf.toString();
  }

  static String _decodeHexToUnicode(String hex) {
    final clean = hex.replaceAll(RegExp(r'\s+'), '');
    if (clean.isEmpty) return '';
    final padded = clean.length.isOdd ? '${clean}0' : clean;
    final buf = StringBuffer();
    if (padded.length >= 4 && padded.length % 4 == 0) {
      for (var i = 0; i < padded.length; i += 4) {
        final cp = int.tryParse(padded.substring(i, i + 4), radix: 16);
        if (cp != null && cp > 0) buf.writeCharCode(cp);
      }
    } else {
      for (var i = 0; i < padded.length; i += 2) {
        final cp = int.tryParse(padded.substring(i, i + 2), radix: 16);
        if (cp != null && cp > 0) buf.writeCharCode(cp);
      }
    }
    return buf.toString();
  }
}

class _PdfOp {
  const _PdfOp(this.name);
  final String name;
}

class _PdfStr {
  const _PdfStr(this.raw, {required this.isHex});
  final String raw;
  final bool isHex;
}
