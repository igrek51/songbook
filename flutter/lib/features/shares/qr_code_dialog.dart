import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/app_strings.dart';

@immutable
class _QrVersionSpec {
  const _QrVersionSpec({
    required this.version,
    required this.totalDataCodewords,
    required this.ecPerBlock,
    required this.group1Blocks,
    required this.group1DataCodewords,
    required this.group2Blocks,
    required this.group2DataCodewords,
    required this.alignmentCenters,
  });

  final int version;
  final int totalDataCodewords;
  final int ecPerBlock;
  final int group1Blocks;
  final int group1DataCodewords;
  final int group2Blocks;
  final int group2DataCodewords;
  final List<int> alignmentCenters;

  int get size => 17 + 4 * version;
  int get byteCountBitLength => version >= 10 ? 16 : 8;
  int get maxByteCapacity =>
      (totalDataCodewords * 8 - 4 - byteCountBitLength) ~/ 8;
}

/// Pure-Dart ISO/IEC 18004 QR Code matrix encoder supporting Byte mode,
/// Error Correction Level M, and automatic version selection (Versions 1..10,
/// up to 213 UTF-8 bytes).
@immutable
class QrMatrix {
  const QrMatrix._(
    this._modules, {
    required this.version,
    required this.size,
    required this.maskPattern,
  });

  static const int maxByteCapacity = 213;

  // Exact ISO/IEC 18004 ECC Level M parameters for Versions 1..10.
  static const List<_QrVersionSpec> _levelMSpecs = [
    _QrVersionSpec(
      version: 1,
      totalDataCodewords: 16,
      ecPerBlock: 10,
      group1Blocks: 1,
      group1DataCodewords: 16,
      group2Blocks: 0,
      group2DataCodewords: 0,
      alignmentCenters: [],
    ),
    _QrVersionSpec(
      version: 2,
      totalDataCodewords: 28,
      ecPerBlock: 16,
      group1Blocks: 1,
      group1DataCodewords: 28,
      group2Blocks: 0,
      group2DataCodewords: 0,
      alignmentCenters: [6, 18],
    ),
    _QrVersionSpec(
      version: 3,
      totalDataCodewords: 44,
      ecPerBlock: 26,
      group1Blocks: 1,
      group1DataCodewords: 44,
      group2Blocks: 0,
      group2DataCodewords: 0,
      alignmentCenters: [6, 22],
    ),
    _QrVersionSpec(
      version: 4,
      totalDataCodewords: 64,
      ecPerBlock: 18,
      group1Blocks: 2,
      group1DataCodewords: 32,
      group2Blocks: 0,
      group2DataCodewords: 0,
      alignmentCenters: [6, 26],
    ),
    _QrVersionSpec(
      version: 5,
      totalDataCodewords: 86,
      ecPerBlock: 24,
      group1Blocks: 2,
      group1DataCodewords: 43,
      group2Blocks: 0,
      group2DataCodewords: 0,
      alignmentCenters: [6, 30],
    ),
    _QrVersionSpec(
      version: 6,
      totalDataCodewords: 108,
      ecPerBlock: 16,
      group1Blocks: 4,
      group1DataCodewords: 27,
      group2Blocks: 0,
      group2DataCodewords: 0,
      alignmentCenters: [6, 34],
    ),
    _QrVersionSpec(
      version: 7,
      totalDataCodewords: 124,
      ecPerBlock: 18,
      group1Blocks: 4,
      group1DataCodewords: 31,
      group2Blocks: 0,
      group2DataCodewords: 0,
      alignmentCenters: [6, 22, 38],
    ),
    _QrVersionSpec(
      version: 8,
      totalDataCodewords: 154,
      ecPerBlock: 22,
      group1Blocks: 2,
      group1DataCodewords: 38,
      group2Blocks: 2,
      group2DataCodewords: 39,
      alignmentCenters: [6, 24, 42],
    ),
    _QrVersionSpec(
      version: 9,
      totalDataCodewords: 182,
      ecPerBlock: 22,
      group1Blocks: 3,
      group1DataCodewords: 36,
      group2Blocks: 2,
      group2DataCodewords: 37,
      alignmentCenters: [6, 26, 46],
    ),
    _QrVersionSpec(
      version: 10,
      totalDataCodewords: 216,
      ecPerBlock: 26,
      group1Blocks: 4,
      group1DataCodewords: 43,
      group2Blocks: 1,
      group2DataCodewords: 44,
      alignmentCenters: [6, 28, 50],
    ),
  ];

  final int version;
  final int size;
  final int maskPattern;
  final List<bool> _modules;

  bool isDark(int row, int col) {
    assert(row >= 0 && row < size && col >= 0 && col < size);
    return _modules[row * size + col];
  }

  /// Encodes UTF-8 [text] into a Version 1..10 QR Code (Byte mode, ECC Level M).
  /// Throws [ArgumentError] if [text] exceeds [maxByteCapacity] UTF-8 bytes.
  factory QrMatrix.encode(String text) {
    final bytes = utf8.encode(text);
    final spec = _selectVersion(bytes.length);
    final dataCodewords = _buildDataCodewords(bytes, spec);
    final interleaved = _interleaveBlocks(dataCodewords, spec);

    final size = spec.size;
    final baseModules = List<bool>.filled(size * size, false);
    final isFunction = List<bool>.filled(size * size, false);

    _placeFunctionPatterns(spec, baseModules, isFunction);
    _placeDataBits(size, interleaved, baseModules, isFunction);

    List<bool>? bestModules;
    var bestMask = 0;
    var bestPenalty = 1 << 30;

    for (var mask = 0; mask < 8; mask++) {
      final candidate = List<bool>.of(baseModules);
      for (var r = 0; r < size; r++) {
        for (var c = 0; c < size; c++) {
          final idx = r * size + c;
          if (!isFunction[idx] && _matchesMask(mask, r, c)) {
            candidate[idx] = !candidate[idx];
          }
        }
      }
      _writeFormatInfo(size, mask, candidate);
      final penalty = _computePenalty(size, candidate);
      if (penalty < bestPenalty) {
        bestPenalty = penalty;
        bestMask = mask;
        bestModules = candidate;
      }
    }

    return QrMatrix._(
      List<bool>.unmodifiable(bestModules!),
      version: spec.version,
      size: size,
      maskPattern: bestMask,
    );
  }

  static _QrVersionSpec _selectVersion(int byteCount) {
    for (final spec in _levelMSpecs) {
      if (byteCount <= spec.maxByteCapacity) {
        return spec;
      }
    }
    throw ArgumentError.value(
      byteCount,
      'text',
      'Payload exceeds QR Version 10 Level M capacity ($maxByteCapacity bytes).',
    );
  }

  static List<int> _buildDataCodewords(List<int> bytes, _QrVersionSpec spec) {
    final bits = <int>[];
    void appendBits(int value, int count) {
      for (var i = count - 1; i >= 0; i--) {
        bits.add((value >> i) & 1);
      }
    }

    // Mode indicator: Byte mode = 0100.
    appendBits(0x4, 4);
    // Character count indicator (8 bits for V1..V9, 16 bits for V10).
    appendBits(bytes.length, spec.byteCountBitLength);
    // UTF-8 payload bytes.
    for (final b in bytes) {
      appendBits(b, 8);
    }

    final capacityBits = spec.totalDataCodewords * 8;
    // Terminator (up to 4 zero bits).
    final terminatorLen = (capacityBits - bits.length).clamp(0, 4);
    appendBits(0, terminatorLen);

    // Pad to next byte boundary.
    while (bits.length % 8 != 0) {
      bits.add(0);
    }

    // Pack into codewords.
    final codewords = <int>[];
    for (var i = 0; i < bits.length; i += 8) {
      var byte = 0;
      for (var b = 0; b < 8; b++) {
        byte = (byte << 1) | bits[i + b];
      }
      codewords.add(byte);
    }

    // Pad alternating 0xEC and 0x11 codewords to fill version data capacity.
    var padToggle = true;
    while (codewords.length < spec.totalDataCodewords) {
      codewords.add(padToggle ? 0xEC : 0x11);
      padToggle = !padToggle;
    }
    return codewords;
  }

  static List<int> _interleaveBlocks(
    List<int> dataCodewords,
    _QrVersionSpec spec,
  ) {
    final generator = _rsGeneratorPoly(spec.ecPerBlock);
    final dataBlocks = <List<int>>[];
    final ecBlocks = <List<int>>[];

    var offset = 0;
    for (var b = 0; b < spec.group1Blocks; b++) {
      final block = dataCodewords.sublist(
        offset,
        offset + spec.group1DataCodewords,
      );
      offset += spec.group1DataCodewords;
      dataBlocks.add(block);
      ecBlocks.add(_rsComputeEc(block, spec.ecPerBlock, generator));
    }
    for (var b = 0; b < spec.group2Blocks; b++) {
      final block = dataCodewords.sublist(
        offset,
        offset + spec.group2DataCodewords,
      );
      offset += spec.group2DataCodewords;
      dataBlocks.add(block);
      ecBlocks.add(_rsComputeEc(block, spec.ecPerBlock, generator));
    }

    final maxDataLen = spec.group2Blocks > 0
        ? spec.group2DataCodewords
        : spec.group1DataCodewords;
    final interleaved = <int>[];
    for (var i = 0; i < maxDataLen; i++) {
      for (final block in dataBlocks) {
        if (i < block.length) {
          interleaved.add(block[i]);
        }
      }
    }
    for (var i = 0; i < spec.ecPerBlock; i++) {
      for (final ec in ecBlocks) {
        interleaved.add(ec[i]);
      }
    }
    return interleaved;
  }

  static int _gfMul(int a, int b) {
    var x = a;
    var y = b;
    var result = 0;
    for (var i = 0; i < 8; i++) {
      if ((y & 1) != 0) result ^= x;
      final carry = (x & 0x80) != 0;
      x = (x << 1) & 0xff;
      if (carry) x ^= 0x1d; // Primitive polynomial 0x11d.
      y >>= 1;
    }
    return result;
  }

  static List<int> _rsGeneratorPoly(int ecCount) {
    var poly = <int>[1];
    var root = 1;
    for (var i = 0; i < ecCount; i++) {
      final next = List<int>.filled(poly.length + 1, 0);
      for (var j = 0; j < poly.length; j++) {
        next[j] ^= poly[j];
        next[j + 1] ^= _gfMul(poly[j], root);
      }
      poly = next;
      root = _gfMul(root, 2);
    }
    return poly;
  }

  static List<int> _rsComputeEc(
    List<int> data,
    int ecCount,
    List<int> generator,
  ) {
    final rem = List<int>.filled(ecCount, 0);
    for (final byte in data) {
      final factor = byte ^ rem[0];
      for (var i = 0; i < ecCount - 1; i++) {
        rem[i] = rem[i + 1] ^ _gfMul(generator[i + 1], factor);
      }
      rem[ecCount - 1] = _gfMul(generator[ecCount], factor);
    }
    return rem;
  }

  static void _placeFunctionPatterns(
    _QrVersionSpec spec,
    List<bool> modules,
    List<bool> isFunction,
  ) {
    final size = spec.size;

    void setFn(int r, int c, bool dark) {
      final idx = r * size + c;
      isFunction[idx] = true;
      modules[idx] = dark;
    }

    // 1. Finder patterns + white separators at top-left, top-right, bottom-left.
    void placeFinder(int top, int left) {
      for (var dr = -1; dr <= 7; dr++) {
        for (var dc = -1; dc <= 7; dc++) {
          final r = top + dr;
          final c = left + dc;
          if (r < 0 || r >= size || c < 0 || c >= size) continue;
          final dark =
              dr >= 0 &&
              dr <= 6 &&
              dc >= 0 &&
              dc <= 6 &&
              (dr == 0 ||
                  dr == 6 ||
                  dc == 0 ||
                  dc == 6 ||
                  (dr >= 2 && dr <= 4 && dc >= 2 && dc <= 4));
          setFn(r, c, dark);
        }
      }
    }

    placeFinder(0, 0);
    placeFinder(0, size - 7);
    placeFinder(size - 7, 0);

    // 2. Timing patterns (row 6 and column 6).
    for (var i = 8; i < size - 8; i++) {
      final dark = i.isEven;
      setFn(6, i, dark);
      setFn(i, 6, dark);
    }

    // 3. Alignment patterns (Versions 2..10).
    for (final rCenter in spec.alignmentCenters) {
      for (final cCenter in spec.alignmentCenters) {
        final overlapsFinder =
            (rCenter <= 8 && cCenter <= 8) ||
            (rCenter <= 8 && cCenter >= size - 8) ||
            (rCenter >= size - 8 && cCenter <= 8);
        if (overlapsFinder) continue;
        for (var dr = -2; dr <= 2; dr++) {
          for (var dc = -2; dc <= 2; dc++) {
            final dark =
                dr.abs() == 2 || dc.abs() == 2 || (dr == 0 && dc == 0);
            setFn(rCenter + dr, cCenter + dc, dark);
          }
        }
      }
    }

    // 4. Reserve Format Information regions (written per candidate mask later).
    for (var i = 0; i <= 8; i++) {
      if (i != 6) {
        isFunction[8 * size + i] = true;
        isFunction[i * size + 8] = true;
      }
    }
    for (var i = size - 8; i < size; i++) {
      isFunction[8 * size + i] = true;
    }
    for (var i = size - 7; i < size; i++) {
      isFunction[i * size + 8] = true;
    }

    // 5. Dark module at (4 * version + 9, 8).
    setFn(4 * spec.version + 9, 8, true);

    // 6. Version Information bits (18-bit Golay BCH) for Versions 7..10.
    if (spec.version >= 7) {
      var rem = spec.version << 12;
      for (var i = 17; i >= 12; i--) {
        if ((rem & (1 << i)) != 0) {
          rem ^= 0x1F25 << (i - 12);
        }
      }
      final versionBits = (spec.version << 12) | rem;
      for (var i = 0; i < 18; i++) {
        final dark = ((versionBits >> i) & 1) != 0;
        final a = size - 11 + (i % 3);
        final b = i ~/ 3;
        setFn(a, b, dark);
        setFn(b, a, dark);
      }
    }
  }

  static void _placeDataBits(
    int size,
    List<int> codewords,
    List<bool> modules,
    List<bool> isFunction,
  ) {
    final totalBits = codewords.length * 8;
    var bitIndex = 0;
    var upward = true;

    for (var col = size - 1; col >= 1; col -= 2) {
      if (col == 6) col = 5; // Skip vertical timing column.
      for (var step = 0; step < size; step++) {
        final row = upward ? (size - 1 - step) : step;
        for (var dx = 0; dx < 2; dx++) {
          final c = col - dx;
          final idx = row * size + c;
          if (isFunction[idx]) continue;
          var dark = false;
          if (bitIndex < totalBits) {
            final byte = codewords[bitIndex >> 3];
            dark = ((byte >> (7 - (bitIndex & 7))) & 1) != 0;
            bitIndex++;
          }
          modules[idx] = dark;
        }
      }
      upward = !upward;
    }
  }

  static bool _matchesMask(int mask, int r, int c) {
    return switch (mask) {
      0 => (r + c) % 2 == 0,
      1 => r % 2 == 0,
      2 => c % 3 == 0,
      3 => (r + c) % 3 == 0,
      4 => ((r ~/ 2) + (c ~/ 3)) % 2 == 0,
      5 => ((r * c) % 2) + ((r * c) % 3) == 0,
      6 => (((r * c) % 2) + ((r * c) % 3)) % 2 == 0,
      7 => (((r + c) % 2) + ((r * c) % 3)) % 2 == 0,
      _ => false,
    };
  }

  static void _writeFormatInfo(int size, int mask, List<bool> modules) {
    // ECC Level M format indicator is 00, so 5-bit data = (0 << 3) | mask.
    final data = mask & 0x7;
    var rem = data << 10;
    for (var i = 14; i >= 10; i--) {
      if ((rem & (1 << i)) != 0) {
        rem ^= 0x537 << (i - 10);
      }
    }
    final bits = ((data << 10) | rem) ^ 0x5412;

    bool bitAt(int pos) => ((bits >> pos) & 1) != 0;

    // Copy 1 (around top-left finder): bits 14..0.
    const topLeftCoords = <(int, int)>[
      (8, 0),
      (8, 1),
      (8, 2),
      (8, 3),
      (8, 4),
      (8, 5),
      (8, 7),
      (8, 8),
      (7, 8),
      (5, 8),
      (4, 8),
      (3, 8),
      (2, 8),
      (1, 8),
      (0, 8),
    ];
    for (var i = 0; i < 15; i++) {
      final (r, c) = topLeftCoords[i];
      modules[r * size + c] = bitAt(14 - i);
    }

    // Copy 2 (bottom-left col 8 for bits 14..8, top-right row 8 for bits 7..0).
    for (var i = 0; i < 7; i++) {
      modules[(size - 1 - i) * size + 8] = bitAt(14 - i);
    }
    for (var i = 0; i < 8; i++) {
      modules[8 * size + (size - 8 + i)] = bitAt(7 - i);
    }
  }

  static int _computePenalty(int size, List<bool> modules) {
    var penalty = 0;

    // Rule 1: 5+ consecutive same-color modules in any row or column.
    for (var r = 0; r < size; r++) {
      var runColor = modules[r * size];
      var runLen = 1;
      for (var c = 1; c < size; c++) {
        final color = modules[r * size + c];
        if (color == runColor) {
          runLen++;
        } else {
          if (runLen >= 5) penalty += 3 + (runLen - 5);
          runColor = color;
          runLen = 1;
        }
      }
      if (runLen >= 5) penalty += 3 + (runLen - 5);
    }
    for (var c = 0; c < size; c++) {
      var runColor = modules[c];
      var runLen = 1;
      for (var r = 1; r < size; r++) {
        final color = modules[r * size + c];
        if (color == runColor) {
          runLen++;
        } else {
          if (runLen >= 5) penalty += 3 + (runLen - 5);
          runColor = color;
          runLen = 1;
        }
      }
      if (runLen >= 5) penalty += 3 + (runLen - 5);
    }

    // Rule 2: 2x2 blocks of same color.
    for (var r = 0; r < size - 1; r++) {
      for (var c = 0; c < size - 1; c++) {
        final v = modules[r * size + c];
        if (v == modules[r * size + c + 1] &&
            v == modules[(r + 1) * size + c] &&
            v == modules[(r + 1) * size + c + 1]) {
          penalty += 3;
        }
      }
    }

    // Rule 3: Finder-like 1:1:3:1:1 patterns with 4-module light quiet zone.
    bool matchesPatternAt(bool Function(int offset) at) {
      final p1 =
          at(0) &&
          !at(1) &&
          at(2) &&
          at(3) &&
          at(4) &&
          !at(5) &&
          at(6) &&
          !at(7) &&
          !at(8) &&
          !at(9) &&
          !at(10);
      if (p1) return true;
      return !at(0) &&
          !at(1) &&
          !at(2) &&
          !at(3) &&
          at(4) &&
          !at(5) &&
          at(6) &&
          at(7) &&
          at(8) &&
          !at(9) &&
          at(10);
    }

    for (var r = 0; r < size; r++) {
      final rowBase = r * size;
      for (var c = 0; c <= size - 11; c++) {
        if (matchesPatternAt((k) => modules[rowBase + c + k])) {
          penalty += 40;
        }
      }
    }
    for (var c = 0; c < size; c++) {
      for (var r = 0; r <= size - 11; r++) {
        if (matchesPatternAt((k) => modules[(r + k) * size + c])) {
          penalty += 40;
        }
      }
    }

    // Rule 4: Dark-to-light ratio balance around 50%.
    var darkCount = 0;
    for (final m in modules) {
      if (m) darkCount++;
    }
    final total = size * size;
    final percent = (darkCount * 100.0) / total;
    final k = ((percent - 50.0).abs() / 5.0).floor();
    penalty += k * 10;

    return penalty;
  }
}

/// Renders a scannable, high-contrast QR code on a pure-white rounded card
/// with a spec-compliant quiet zone so phone cameras read it reliably even in
/// dark or pure-black (AMOLED) themes.
class QrCodeWidget extends StatelessWidget {
  const QrCodeWidget({
    super.key,
    required this.data,
    this.size = 220,
    this.quietZoneModules = 4,
    this.borderRadius = 16,
  });

  final String data;
  final double size;
  final int quietZoneModules;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final matrix = QrMatrix.encode(data);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(
          color: Theme.of(context).colorScheme.outlineVariant,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: CustomPaint(
        size: Size.square(size),
        painter: _QrCodePainter(
          data: data,
          matrix: matrix,
          quietZoneModules: quietZoneModules,
        ),
      ),
    );
  }
}

class _QrCodePainter extends CustomPainter {
  const _QrCodePainter({
    required this.data,
    required this.matrix,
    required this.quietZoneModules,
  });

  final String data;
  final QrMatrix matrix;
  final int quietZoneModules;

  @override
  void paint(Canvas canvas, Size size) {
    final bgPaint = Paint()..color = Colors.white;
    canvas.drawRect(Offset.zero & size, bgPaint);

    final totalModules = matrix.size + quietZoneModules * 2;
    final drawExtent = size.shortestSide;
    final step = drawExtent / totalModules;
    final originX = (size.width - drawExtent) / 2 + quietZoneModules * step;
    final originY = (size.height - drawExtent) / 2 + quietZoneModules * step;

    final darkPaint = Paint()
      ..color = Colors.black
      ..isAntiAlias = false;

    for (var r = 0; r < matrix.size; r++) {
      final top = originY + r * step;
      final bottom = originY + (r + 1) * step;
      for (var c = 0; c < matrix.size; c++) {
        if (!matrix.isDark(r, c)) continue;
        final left = originX + c * step;
        final right = originX + (c + 1) * step;
        canvas.drawRect(Rect.fromLTRB(left, top, right, bottom), darkPaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _QrCodePainter oldDelegate) {
    return oldDelegate.data != data ||
        oldDelegate.quietZoneModules != quietZoneModules;
  }
}

/// Displays a modal dialog containing a scannable QR code, the encoded link or
/// code text, and a one-tap Copy action.
Future<void> showQrCodeDialog(
  BuildContext context, {
  required String title,
  required String data,
  String? subtitle,
}) async {
  await showDialog<void>(
    context: context,
    builder: (dialogContext) {
      final s = AppStrings.of(dialogContext);
      final theme = Theme.of(dialogContext);
      final colorScheme = theme.colorScheme;
      final canEncode = utf8.encode(data).length <= QrMatrix.maxByteCapacity;

      return AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (subtitle != null && subtitle.trim().isNotEmpty) ...[
                Text(
                  subtitle,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 14),
              ],
              if (canEncode)
                QrCodeWidget(data: data, size: 224)
              else
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Text(
                    s.t(
                      'This link is too long to display as a QR code.',
                      'Ten link jest zbyt długi, aby wyświetlić go jako kod QR.',
                    ),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colorScheme.error,
                    ),
                  ),
                ),
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: colorScheme.outlineVariant),
                ),
                child: SelectableText(
                  data,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: 'RobotoMono',
                    fontSize: 12.5,
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(s.closeLabel),
          ),
          FilledButton.icon(
            onPressed: () {
              unawaited(Clipboard.setData(ClipboardData(text: data)));
              Navigator.of(dialogContext).pop();
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      s.t('Copied to clipboard', 'Skopiowano do schowka'),
                    ),
                  ),
                );
              }
            },
            icon: const Icon(Icons.copy, size: 18),
            label: Text(s.copyLabel),
          ),
        ],
      );
    },
  );
}
