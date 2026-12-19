import 'dart:math' as math;

import '../model/lyrics_model.dart';
import '../render/text_width_measurer.dart';

final RegExp _alignedWordSplitRegex = RegExp(r'(?<=[ .,\-:;?!)])');
final RegExp _breakableTailRegex = RegExp(r'[ .,\-:;?!)]$');
final RegExp _clausePunctuationRegex = RegExp(r'[,;:.!?]\s*$');

class _TextSegment {
  _TextSegment({
    required this.text,
    required this.type,
    required this.width,
  });

  final String text;
  final LyricsTextType type;
  final double width;
}

class _WordUnit {
  _WordUnit({
    required this.segments,
    required this.chords,
  });

  final List<_TextSegment> segments;
  final List<LyricsFragment> chords;

  String get fullText => segments.map((s) => s.text).join();
}

/// Arranges a [LyricsLine] in `ChordsDisplayStyle.chordsAlignedRight` mode.
///
/// Preserves the inline association between lyrics words and chords before
/// wrapping, so long lines break at natural word/clause boundaries with each
/// wrapped row carrying its own lyric segment, a wrap indicator (`↵`) placed
/// immediately after the wrapped lyric text, and its matching chords aligned
/// flush to the right edge.
class ChordsAlignedRightArranger {
  const ChordsAlignedRightArranger({
    required this.screenWRelative,
    required this.measurer,
    this.horizontalScroll = false,
  });

  final double screenWRelative;
  final TextWidthMeasurer measurer;
  final bool horizontalScroll;

  double get _textSpaceW => measurer.charWidth(LyricsTextType.regularText, ' ');
  double get _chordSpaceW => measurer.charWidth(LyricsTextType.chords, ' ');
  double get _rightMargin => _chordSpaceW;
  double get _minGap => _textSpaceW * 2.0;
  double get _wrapGap => _textSpaceW * 0.5;
  double get _wrapCharW =>
      measurer.charWidth(LyricsTextType.regularText, lineWrapperChar);
  double get _wrapTotalW => _wrapGap + _wrapCharW;

  List<LyricsLine> arrangeLine(LyricsLine line) {
    if (line.isTab) {
      var x = 0.0;
      for (final f in line.fragments) {
        f.x = x;
        x += f.width;
      }
      return [line];
    }

    final words = _tokenizeWordsWithChords(line.fragments);
    if (words.isEmpty) {
      // Either blank line or chords-only line.
      final chords = _extractNonEmptyChords(line.fragments);
      if (chords.isEmpty) {
        return [LyricsLine(primalIndex: line.primalIndex)];
      }
      return _arrangeChordsOnlyLine(chords, line.primalIndex);
    }

    final allChords = <LyricsFragment>[
      for (final w in words) ...w.chords,
    ];
    final fullTextW = _measureTextWidth(words, trimLeading: false);
    final fullChordsW = _measureChordsWidth(allChords);
    final fullNeeded =
        fullTextW +
        (allChords.isNotEmpty ? _minGap + fullChordsW + _rightMargin : 0.0);

    if (horizontalScroll || fullNeeded <= screenWRelative + 1e-6) {
      return [
        _buildRow(
          rowWords: words,
          rowChords: allChords,
          primalIndex: line.primalIndex,
          isContinuation: false,
          hasMore: false,
        ),
      ];
    }

    final result = <LyricsLine>[];
    var start = 0;
    while (start < words.length) {
      final isContinuation = start > 0;
      final maxFitEnd = _findMaxFitEnd(
        words,
        start: start,
        isContinuation: isContinuation,
      );

      if (maxFitEnd == null) {
        // Even a single word + its attached chords overflows the viewport.
        final singleWord = [words[start]];
        final singleChords = words[start].chords;
        final hasMore = start + 1 < words.length;
        final textW = _measureTextWidth(
          singleWord,
          trimLeading: isContinuation,
        );
        final chordsW = _measureChordsWidth(singleChords);
        final fitsTogether =
            singleChords.isEmpty ||
            textW +
                    (hasMore ? _wrapTotalW : 0.0) +
                    _minGap +
                    chordsW +
                    _rightMargin <=
                screenWRelative + 1e-6;
        if (fitsTogether) {
          result.add(
            _buildRow(
              rowWords: singleWord,
              rowChords: singleChords,
              primalIndex: line.primalIndex,
              isContinuation: isContinuation,
              hasMore: hasMore,
            ),
          );
        } else {
          result.add(
            _buildRow(
              rowWords: singleWord,
              rowChords: const [],
              primalIndex: line.primalIndex,
              isContinuation: isContinuation,
              hasMore: hasMore,
            ),
          );
          result.addAll(
            _arrangeChordsOnlyLine(singleChords, line.primalIndex),
          );
        }
        start += 1;
        continue;
      }

      var chosenEnd = maxFitEnd;
      if (chosenEnd < words.length) {
        chosenEnd = _refineBreakAtClausePunctuation(
          words,
          start: start,
          maxFitEnd: chosenEnd,
          isContinuation: isContinuation,
        );
      }

      final rowWords = words.sublist(start, chosenEnd);
      final rowChords = <LyricsFragment>[
        for (final w in rowWords) ...w.chords,
      ];
      result.add(
        _buildRow(
          rowWords: rowWords,
          rowChords: rowChords,
          primalIndex: line.primalIndex,
          isContinuation: isContinuation,
          hasMore: chosenEnd < words.length,
        ),
      );
      start = chosenEnd;
    }

    return result.isEmpty
        ? [LyricsLine(primalIndex: line.primalIndex)]
        : result;
  }

  List<LyricsFragment> _extractNonEmptyChords(List<LyricsFragment> fragments) {
    final result = <LyricsFragment>[];
    for (final f in fragments) {
      if (f.type != LyricsTextType.chords) continue;
      final trimmed = f.text.trim();
      if (trimmed.isEmpty) continue;
      result.add(
        LyricsFragment(
          text: trimmed,
          type: LyricsTextType.chords,
          width: measurer.stringWidth(LyricsTextType.chords, trimmed),
        ),
      );
    }
    return result;
  }

  List<_WordUnit> _tokenizeWordsWithChords(List<LyricsFragment> fragments) {
    final words = <_WordUnit>[];
    final pendingChords = <LyricsFragment>[];

    for (final f in fragments) {
      if (f.type == LyricsTextType.chords) {
        final trimmed = f.text.trim();
        if (trimmed.isNotEmpty) {
          pendingChords.add(
            LyricsFragment(
              text: trimmed,
              type: LyricsTextType.chords,
              width: measurer.stringWidth(LyricsTextType.chords, trimmed),
            ),
          );
        }
        continue;
      }
      if (f.type != LyricsTextType.regularText &&
          f.type != LyricsTextType.comment) {
        continue;
      }
      if (f.text.isEmpty) continue;

      for (final part in f.text.split(_alignedWordSplitRegex)) {
        if (part.isEmpty) continue;
        final w = measurer.stringWidth(f.type, part);
        if (part.trim().isEmpty) {
          if (words.isNotEmpty) {
            words.last.segments.add(
              _TextSegment(text: part, type: f.type, width: w),
            );
          }
          continue;
        }

        final attachToPrevious =
            words.isNotEmpty && !_breakableTailRegex.hasMatch(words.last.fullText);
        if (attachToPrevious) {
          words.last.segments.add(
            _TextSegment(text: part, type: f.type, width: w),
          );
          if (pendingChords.isNotEmpty) {
            words.last.chords.addAll(pendingChords);
            pendingChords.clear();
          }
        } else {
          words.add(
            _WordUnit(
              segments: [_TextSegment(text: part, type: f.type, width: w)],
              chords: List<LyricsFragment>.of(pendingChords),
            ),
          );
          pendingChords.clear();
        }
      }
    }

    if (pendingChords.isNotEmpty && words.isNotEmpty) {
      words.last.chords.addAll(pendingChords);
    }
    return words;
  }

  int? _findMaxFitEnd(
    List<_WordUnit> words, {
    required int start,
    required bool isContinuation,
  }) {
    int? bestEnd;
    for (var end = start + 1; end <= words.length; end++) {
      final hasMore = end < words.length;
      if (_rowFits(
        words.sublist(start, end),
        trimLeading: isContinuation,
        hasMore: hasMore,
      )) {
        bestEnd = end;
      } else {
        break;
      }
    }
    return bestEnd;
  }

  /// When a line wraps into 2 rows, prefer breaking cleanly right after a
  /// clause punctuation mark (such as `,` or `;`) if the remaining words and
  /// their chords still fit on a single second row, so we don't strand a
  /// single trailing word and its chord on the next row.
  int _refineBreakAtClausePunctuation(
    List<_WordUnit> words, {
    required int start,
    required int maxFitEnd,
    required bool isContinuation,
  }) {
    for (var candidate = maxFitEnd; candidate > start; candidate--) {
      final lastWord = words[candidate - 1];
      if (!_clausePunctuationRegex.hasMatch(lastWord.fullText)) continue;

      final prefixWords = words.sublist(start, candidate);
      final prefixTextW = _measureTextWidth(
        prefixWords,
        trimLeading: isContinuation,
      );
      if (prefixTextW < screenWRelative * 0.35) {
        // Avoid breaking too early on a short opening interjection like "Oh,".
        continue;
      }

      final suffixWords = words.sublist(candidate);
      if (_rowFits(suffixWords, trimLeading: true, hasMore: false)) {
        return candidate;
      }
    }
    return maxFitEnd;
  }

  bool _rowFits(
    List<_WordUnit> rowWords, {
    required bool trimLeading,
    required bool hasMore,
  }) {
    final textW = _measureTextWidth(rowWords, trimLeading: trimLeading);
    final rowChords = <LyricsFragment>[
      for (final w in rowWords) ...w.chords,
    ];
    final chordsW = _measureChordsWidth(rowChords);
    final needed =
        textW +
        (hasMore ? _wrapTotalW : 0.0) +
        (rowChords.isNotEmpty ? _minGap + chordsW + _rightMargin : 0.0);
    return needed <= screenWRelative + 1e-6;
  }

  List<_TextSegment> _normalizedTextSegments(
    List<_WordUnit> rowWords, {
    required bool trimLeading,
  }) {
    final flat = <_TextSegment>[
      for (final w in rowWords) ...w.segments,
    ];
    if (flat.isEmpty) return const [];

    if (trimLeading) {
      while (flat.isNotEmpty && flat.first.text.trim().isEmpty) {
        flat.removeAt(0);
      }
      if (flat.isNotEmpty) {
        final trimmed = flat.first.text.trimLeft();
        if (trimmed != flat.first.text) {
          flat[0] = _TextSegment(
            text: trimmed,
            type: flat.first.type,
            width: measurer.stringWidth(flat.first.type, trimmed),
          );
        }
      }
    }

    while (flat.isNotEmpty && flat.last.text.trim().isEmpty) {
      flat.removeLast();
    }
    if (flat.isNotEmpty) {
      final trimmed = flat.last.text.trimRight();
      if (trimmed != flat.last.text) {
        flat[flat.length - 1] = _TextSegment(
          text: trimmed,
          type: flat.last.type,
          width: measurer.stringWidth(flat.last.type, trimmed),
        );
      }
    }
    return flat;
  }

  double _measureTextWidth(
    List<_WordUnit> rowWords, {
    required bool trimLeading,
  }) {
    final segments = _normalizedTextSegments(
      rowWords,
      trimLeading: trimLeading,
    );
    var total = 0.0;
    for (final seg in segments) {
      total += seg.width;
    }
    return total;
  }

  double _measureChordsWidth(List<LyricsFragment> chords) {
    if (chords.isEmpty) return 0.0;
    var total = 0.0;
    for (var i = 0; i < chords.length; i++) {
      if (i > 0) total += _chordSpaceW;
      total += chords[i].width;
    }
    return total;
  }

  LyricsLine _buildRow({
    required List<_WordUnit> rowWords,
    required List<LyricsFragment> rowChords,
    required int primalIndex,
    required bool isContinuation,
    required bool hasMore,
  }) {
    final segments = _normalizedTextSegments(
      rowWords,
      trimLeading: isContinuation,
    );
    final fragments = <LyricsFragment>[];
    var x = 0.0;
    for (final seg in segments) {
      if (fragments.isNotEmpty && fragments.last.type == seg.type) {
        final mergedText = fragments.last.text + seg.text;
        fragments.last.text = mergedText;
        fragments.last.width += seg.width;
      } else {
        fragments.add(
          LyricsFragment(
            text: seg.text,
            type: seg.type,
            x: x,
            width: seg.width,
          ),
        );
      }
      x += seg.width;
    }

    final textEndX = x;
    var contentEndX = textEndX;

    if (hasMore && fragments.isNotEmpty) {
      final wrapX = textEndX + _wrapGap;
      fragments.add(
        LyricsFragment(
          text: lineWrapperChar,
          type: LyricsTextType.lineWrapper,
          x: wrapX,
          width: _wrapCharW,
        ),
      );
      contentEndX = wrapX + _wrapCharW;
    }

    if (rowChords.isNotEmpty) {
      final chordsW = _measureChordsWidth(rowChords);
      final minChordStart = fragments.isEmpty ? 0.0 : contentEndX + _minGap;
      final rightAlignedStart = screenWRelative - _rightMargin - chordsW;
      var chordX = math.max(minChordStart, rightAlignedStart);
      for (var i = 0; i < rowChords.length; i++) {
        if (i > 0) chordX += _chordSpaceW;
        final c = rowChords[i];
        fragments.add(
          LyricsFragment(
            text: c.text,
            type: LyricsTextType.chords,
            x: chordX,
            width: c.width,
          ),
        );
        chordX += c.width;
      }
    }

    return LyricsLine(
      fragments: fragments,
      primalIndex: primalIndex,
    );
  }

  List<LyricsLine> _arrangeChordsOnlyLine(
    List<LyricsFragment> chords,
    int primalIndex,
  ) {
    final maxRowW = math.max(0.0, screenWRelative - _rightMargin);
    final rows = <List<LyricsFragment>>[];
    if (horizontalScroll) {
      rows.add(chords);
    } else {
      var current = <LyricsFragment>[];
      var currentW = 0.0;
      for (final c in chords) {
        final nextW = current.isEmpty ? c.width : currentW + _chordSpaceW + c.width;
        if (current.isNotEmpty && nextW > maxRowW + 1e-6) {
          rows.add(current);
          current = [c];
          currentW = c.width;
        } else {
          current.add(c);
          currentW = nextW;
        }
      }
      if (current.isNotEmpty) {
        rows.add(current);
      }
    }

    final lines = <LyricsLine>[];
    for (final row in rows) {
      final rowW = _measureChordsWidth(row);
      var chordX = math.max(0.0, screenWRelative - _rightMargin - rowW);
      final frags = <LyricsFragment>[];
      for (var i = 0; i < row.length; i++) {
        if (i > 0) chordX += _chordSpaceW;
        final c = row[i];
        frags.add(
          LyricsFragment(
            text: c.text,
            type: LyricsTextType.chords,
            x: chordX,
            width: c.width,
          ),
        );
        chordX += c.width;
      }
      lines.add(LyricsLine(fragments: frags, primalIndex: primalIndex));
    }
    return lines;
  }
}
