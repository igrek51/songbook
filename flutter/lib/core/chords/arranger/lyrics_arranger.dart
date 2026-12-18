import '../../models/enums.dart';
import '../detect/key_detector.dart';
import '../detect/unique_chords_finder.dart';
import '../model/lyrics_model.dart';
import '../parser/chord_parser.dart';
import '../parser/lyrics_extractor.dart';
import '../render/chords_renderer.dart';
import '../render/text_width_measurer.dart';
import '../syntax/major_scales.dart';
import '../transpose/chords_transposer.dart';
import 'chords_above_arranger.dart';
import 'word_wrapper.dart';

class LyricsArranger {
  LyricsArranger({
    required this.displayStyle,
    required this.screenWRelative,
    required this.measurer,
    this.horizontalScroll = false,
  }) : _lineWrapper = LineWrapper(
         screenWRelative: screenWRelative,
         measurer: measurer,
         horizontalScroll: horizontalScroll,
       );

  final ChordsDisplayStyle displayStyle;
  final double screenWRelative;
  final TextWidthMeasurer measurer;
  final bool horizontalScroll;
  final LineWrapper _lineWrapper;

  LyricsModel arrangeModel(LyricsModel model) {
    final cloned = model.clone();
    final lines = <LyricsLine>[];

    if (displayStyle == ChordsDisplayStyle.chordsAbove) {
      final aboveArranger = ChordsAboveArranger(
        screenWRelative: screenWRelative,
        measurer: measurer,
        horizontalScroll: horizontalScroll,
      );
      for (final line in cloned.lines) {
        lines.addAll(aboveArranger.arrangeLine(line));
      }
    } else {
      for (final line in cloned.lines) {
        lines.addAll(_arrangeLine(line));
      }
    }
    return LyricsModel(lines: lines);
  }

  List<LyricsLine> _arrangeLine(LyricsLine line) {
    if (line.isTab) {
      if (displayStyle == ChordsDisplayStyle.lyricsOnly) {
        return const [];
      }
      _calculateXPositions(line.fragments);
      return [line];
    }

    final fragments = _preProcessFragments(line.fragments);
    _addInlineChordsPadding(fragments);
    _calculateXPositions(fragments);

    final wrapped = _lineWrapper.wrapLine(
      LyricsLine(fragments: fragments, primalIndex: line.primalIndex),
    );
    return wrapped.map(_postProcessLine).toList();
  }

  List<LyricsFragment> _preProcessFragments(List<LyricsFragment> fragments) {
    switch (displayStyle) {
      case ChordsDisplayStyle.chordsOnly:
        return fragments.where((f) => f.type == LyricsTextType.chords).toList();
      case ChordsDisplayStyle.lyricsOnly:
        return fragments
            .where((f) => f.type == LyricsTextType.regularText)
            .toList();
      case ChordsDisplayStyle.chordsAlignedRight:
        final chords = fragments
            .where((f) => f.type == LyricsTextType.chords)
            .toList();
        final texts = fragments
            .where(
              (f) =>
                  f.type == LyricsTextType.regularText ||
                  f.type == LyricsTextType.comment,
            )
            .toList();
        if (chords.every((f) => f.text.trim().isEmpty)) {
          return texts;
        }
        return [...texts, ...chords, _chordSpaceFragment()];
      case ChordsDisplayStyle.chordsInline || ChordsDisplayStyle.chordsAbove:
        return List<LyricsFragment>.of(fragments);
    }
  }

  LyricsLine _postProcessLine(LyricsLine line) {
    if (displayStyle == ChordsDisplayStyle.chordsAlignedRight) {
      _alignChordsRight(line);
    }
    final fragments = <LyricsFragment>[];
    for (final f in line.fragments) {
      f.text = f.text.trimRight();
      if (f.text.trim().isNotEmpty) {
        fragments.add(f);
      }
    }
    return LyricsLine(
      fragments: fragments,
      primalIndex: line.primalIndex,
      isTab: line.isTab,
    );
  }

  void _calculateXPositions(List<LyricsFragment> fragments) {
    var x = 0.0;
    for (final fragment in fragments) {
      fragment.x = x;
      x += fragment.width;
    }
  }

  void _alignChordsRight(LyricsLine line) {
    final chords = line.fragments
        .where((f) => f.type == LyricsTextType.chords)
        .toList();
    if (chords.isEmpty) return;
    final lastChord = chords.last;
    final moveRightBy = screenWRelative - (lastChord.x + lastChord.width);
    if (moveRightBy <= 0) return;
    for (final chordFragment in chords) {
      chordFragment.x += moveRightBy;
    }
  }

  void _addInlineChordsPadding(List<LyricsFragment> fragments) {
    final textSpaceWidth = measurer.charWidth(LyricsTextType.regularText, ' ');
    for (var i = 0; i < fragments.length; i++) {
      final current = fragments[i];
      if (current.type != LyricsTextType.chords) continue;
      final previous = i > 0 ? fragments[i - 1] : null;
      final next = i + 1 < fragments.length ? fragments[i + 1] : null;
      _padInlineChord(previous, current, next, textSpaceWidth);
    }
  }

  void _padInlineChord(
    LyricsFragment? previous,
    LyricsFragment current,
    LyricsFragment? next,
    double textSpaceWidth,
  ) {
    if (_touches(previous, current) &&
        _touches(current, next) &&
        previous?.type == LyricsTextType.regularText &&
        next?.type == LyricsTextType.regularText) {
      return;
    }

    if (_touches(previous, current)) {
      previous!.text = '${previous.text} ';
      previous.width += textSpaceWidth;
    }
    if (_touches(current, next)) {
      next!.text = ' ${next.text}';
      next.width += textSpaceWidth;
    }
  }

  static bool _touches(LyricsFragment? left, LyricsFragment? right) {
    if (left == null || right == null) return false;
    return !left.text.endsWith(' ') && !right.text.startsWith(' ');
  }

  LyricsFragment _chordSpaceFragment() {
    final w = measurer.charWidth(LyricsTextType.chords, ' ');
    return LyricsFragment(text: ' ', type: LyricsTextType.chords, width: w);
  }
}

class ArrangedLyricsResult {
  const ArrangedLyricsResult({
    required this.arranged,
    required this.transposed,
    required this.detectedKey,
    this.isOfficialKey = false,
    required this.uniqueChordNames,
    required this.unknownChords,
  });

  final LyricsModel arranged;
  final LyricsModel transposed;
  final MajorKey detectedKey;
  final bool isOfficialKey;
  final Set<String> uniqueChordNames;
  final Set<String> unknownChords;
}

/// Pure-Dart end-to-end lyrics processing pipeline:
/// Extract -> Parse -> Transpose -> Detect Key -> Render -> Inflate -> Arrange.
class LyricsPipeline {
  const LyricsPipeline();

  ArrangedLyricsResult process({
    required String content,
    required ChordsNotation sourceNotation,
    required ChordsNotation targetNotation,
    required ChordsDisplayStyle displayStyle,
    required double screenWRelative,
    required TextWidthMeasurer measurer,
    String? separateTabs,
    int transposition = 0,
    int? officialKey,
    bool forceSharps = false,
    bool trimWhitespaces = true,
    bool horizontalScroll = false,
  }) {
    final extracted = LyricsExtractor(
      trimWhitespaces: trimWhitespaces,
    ).parseLyrics(content, separateTabs: separateTabs);

    final unknowns = ChordParser(sourceNotation).parseAndFillChords(extracted);
    final transposed = const ChordsTransposer().transposeLyrics(
      extracted,
      transposition,
    );
    final hasOfficialKey =
        officialKey != null && officialKey >= 0 && officialKey <= 11;
    final effectiveKey = hasOfficialKey
        ? MajorKey.fromTonic(moveNote(officialKey, transposition))
        : const KeyDetector().detectKey(transposed);

    final keepOriginalModifiers =
        transposition == 0 && sourceNotation == targetNotation;

    ChordsRenderer(
      toNotation: targetNotation,
      key: effectiveKey,
      forceSharps: forceSharps,
    ).formatLyrics(
      transposed,
      originalModifiers: keepOriginalModifiers,
    );

    final uniqueChords = const UniqueChordsFinder()
        .findUniqueChordNamesInLyrics(transposed);

    final inflated = LyricsInflater(measurer).inflateLyrics(transposed);
    final arranged = LyricsArranger(
      displayStyle: displayStyle,
      screenWRelative: screenWRelative,
      measurer: measurer,
      horizontalScroll: horizontalScroll,
    ).arrangeModel(inflated);

    return ArrangedLyricsResult(
      arranged: arranged,
      transposed: transposed,
      detectedKey: effectiveKey,
      isOfficialKey: hasOfficialKey,
      uniqueChordNames: uniqueChords,
      unknownChords: unknowns,
    );
  }
}
