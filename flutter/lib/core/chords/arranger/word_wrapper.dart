import 'dart:math' as math;

import '../model/lyrics_model.dart';
import '../render/text_width_measurer.dart';

class Word {
  Word({
    required this.text,
    required this.type,
    this.x = 0.0,
    this.width = 0.0,
  });

  String text;
  final LyricsTextType type;
  double x;
  double width;

  double get end => x + width;

  @override
  String toString() => '($text,x=$x,w=$width)';
}

final RegExp _wordSplitRegex = RegExp(r'(?<=[ .,\-:;?!)])');

List<LyricsLine> _nonEmptyLines(List<LyricsLine> lines, int primalIndex) {
  final filtered = lines.where((l) => !l.isBlank).toList();
  return filtered.isEmpty
      ? <LyricsLine>[LyricsLine(primalIndex: primalIndex)]
      : filtered;
}

List<LyricsLine> _clearBlanksOnEnd(List<LyricsLine> lines) {
  final copy = List<LyricsLine>.of(lines);
  while (copy.isNotEmpty && copy.last.isBlank) {
    copy.removeLast();
  }
  return copy;
}

List<LyricsLine> _zipUneven(List<LyricsLine> above, List<LyricsLine> below) {
  final result = <LyricsLine>[];
  final minLen = math.min(above.length, below.length);
  for (var i = 0; i < minLen; i++) {
    result
      ..add(above[i])
      ..add(below[i]);
  }
  if (above.length > minLen) {
    result.addAll(above.sublist(minLen));
  }
  if (below.length > minLen) {
    result.addAll(below.sublist(minLen));
  }
  return result;
}

double _lineEnd(LyricsLine line) {
  if (line.fragments.isEmpty) return 0.0;
  final last = line.fragments.last;
  return last.x + last.width;
}

double _wordsEnd(List<Word> words) => words.isEmpty ? 0.0 : words.last.end;

List<Word> _fragmentsToWords(
  List<LyricsFragment> fragments,
  TextWidthMeasurer measurer,
) {
  final words = <Word>[];
  for (final fragment in fragments) {
    if (fragment.text.trim().isEmpty) continue;
    var baseX = fragment.x;
    for (final part in fragment.text.split(_wordSplitRegex)) {
      if (part.isEmpty) continue;
      final width = measurer.stringWidth(fragment.type, part);
      words.add(Word(text: part, type: fragment.type, x: baseX, width: width));
      baseX += width;
    }
  }
  return words;
}

List<LyricsFragment> _wordsToFragments(List<Word> words) {
  final joined = <Word>[];
  for (final segment in words) {
    if (joined.isNotEmpty &&
        joined.last.type == segment.type &&
        (joined.last.end - segment.x).abs() < 1e-4) {
      joined.last.text += segment.text;
      joined.last.width += segment.width;
    } else {
      joined.add(
        Word(
          text: segment.text,
          type: segment.type,
          x: segment.x,
          width: segment.width,
        ),
      );
    }
  }
  return [
    for (final w in joined)
      LyricsFragment(text: w.text, type: w.type, x: w.x, width: w.width),
  ];
}

List<LyricsLine> _wordGroupsToLines(
  List<List<Word>> groups,
  int primalIndex,
) {
  return [
    for (final group in groups)
      LyricsLine(
        fragments: _wordsToFragments(group),
        primalIndex: primalIndex,
      ),
  ];
}

LyricsFragment createLineWrapperFragment(
  double screenWRelative,
  TextWidthMeasurer measurer,
) {
  final w = measurer.charWidth(LyricsTextType.regularText, lineWrapperChar);
  return LyricsFragment(
    text: lineWrapperChar,
    type: LyricsTextType.lineWrapper,
    x: screenWRelative - w,
    width: w,
  );
}

List<LyricsLine> _addLineWrappers(
  List<LyricsLine> lines,
  double screenWRelative,
  TextWidthMeasurer measurer,
) {
  return [
    for (var i = 0; i < lines.length; i++)
      if (i < lines.length - 1 && !lines[i].isBlank)
        LyricsLine(
          fragments: [
            ...lines[i].fragments,
            createLineWrapperFragment(screenWRelative, measurer),
          ],
          primalIndex: lines[i].primalIndex,
        )
      else
        lines[i],
  ];
}

(List<Word>, List<Word>, List<Word>) _splitByXLimit(
  List<Word> words,
  double xLimit,
) {
  final before = <Word>[];
  final middle = <Word>[];
  final after = <Word>[];
  for (final w in words) {
    if (w.x <= xLimit && w.end <= xLimit) {
      before.add(w);
    } else if (w.x <= xLimit && w.end > xLimit) {
      middle.add(w);
    } else {
      after.add(w);
    }
  }
  return (before, middle, after);
}

void _alignToLeft(List<Word> words, double moveBy) {
  for (final w in words) {
    w.x -= moveBy;
  }
}

class LineWrapper {
  const LineWrapper({
    required this.screenWRelative,
    required this.measurer,
    this.horizontalScroll = false,
  });

  final double screenWRelative;
  final TextWidthMeasurer measurer;
  final bool horizontalScroll;

  List<LyricsLine> wrapLine(LyricsLine line) {
    if (line.isTab) return [line];
    if (_lineEnd(line) <= screenWRelative || horizontalScroll) {
      return _nonEmptyLines([line], line.primalIndex);
    }

    final words = _fragmentsToWords(line.fragments, measurer);
    final wrappedWords = wrapWords(words);

    final lines = _wordGroupsToLines(wrappedWords, line.primalIndex);
    final cleaned = _clearBlanksOnEnd(lines);
    final withWrappers = _addLineWrappers(cleaned, screenWRelative, measurer);
    return _nonEmptyLines(withWrappers, line.primalIndex);
  }

  List<List<Word>> wrapWords(List<Word> words) {
    if (words.isEmpty) return const [];
    if (_wordsEnd(words) <= screenWRelative) return [words];

    final (before, middle, after) = _splitByXLimit(words, screenWRelative);
    final toWrap = [...middle, ...after];
    if (toWrap.isEmpty) return [words];

    final moveBy = toWrap.first.x;
    if (moveBy <= 0.0) return [words];

    _alignToLeft(toWrap, moveBy);
    return [before, ...wrapWords(toWrap)];
  }
}

class DoubleLineWrapper {
  DoubleLineWrapper({
    required this.screenWRelative,
    required this.measurer,
    this.horizontalScroll = false,
  }) : _singleLineWrapper = LineWrapper(
         screenWRelative: screenWRelative,
         measurer: measurer,
       );

  final double screenWRelative;
  final TextWidthMeasurer measurer;
  final bool horizontalScroll;
  final LineWrapper _singleLineWrapper;

  List<LyricsLine> wrapDoubleLine({
    required LyricsLine chords,
    required LyricsLine texts,
  }) {
    if (horizontalScroll ||
        (_lineEnd(texts) <= screenWRelative &&
            _lineEnd(chords) <= screenWRelative)) {
      return _nonEmptyLines([chords, texts], texts.primalIndex);
    }

    final chordWords = _fragmentsToWords(chords.fragments, measurer);
    final textWords = _fragmentsToWords(texts.fragments, measurer);

    final (wrappedChordWords, wrappedTextWords) = _wrapDoubleWords(
      chordWords,
      textWords,
    );

    final chordLines = _addLineWrappers(
      _clearBlanksOnEnd(_wordGroupsToLines(wrappedChordWords, texts.primalIndex)),
      screenWRelative,
      measurer,
    );
    final textLines = _addLineWrappers(
      _clearBlanksOnEnd(_wordGroupsToLines(wrappedTextWords, texts.primalIndex)),
      screenWRelative,
      measurer,
    );

    final zipped = _zipUneven(chordLines, textLines);
    return _nonEmptyLines(zipped, texts.primalIndex);
  }

  (List<List<Word>>, List<List<Word>>) _wrapDoubleWords(
    List<Word> chords,
    List<Word> texts,
  ) {
    final chordsFit = _wordsEnd(chords) <= screenWRelative;
    final textsFit = _wordsEnd(texts) <= screenWRelative;
    if (chordsFit && textsFit) {
      return ([chords], [texts]);
    }
    if (chordsFit || textsFit) {
      return (
        _singleLineWrapper.wrapWords(chords),
        _singleLineWrapper.wrapWords(texts),
      );
    }

    final (beforeC, middleC, afterC) = _splitByXLimit(chords, screenWRelative);
    final (beforeT, middleT, afterT) = _splitByXLimit(texts, screenWRelative);

    final toWrapC = [...middleC, ...afterC];
    final toWrapT = [...middleT, ...afterT];

    if (toWrapC.isEmpty) {
      return ([chords], _singleLineWrapper.wrapWords(texts));
    }
    if (toWrapT.isEmpty) {
      return (_singleLineWrapper.wrapWords(chords), [texts]);
    }

    final moveByC = toWrapC.first.x;
    final moveByT = toWrapT.first.x;

    if (moveByC <= 0.0) {
      return ([chords], _singleLineWrapper.wrapWords(texts));
    }
    if (moveByT <= 0.0) {
      return (_singleLineWrapper.wrapWords(chords), [texts]);
    }

    final moveBy = math.min(moveByC, moveByT);
    if (moveBy <= 0.0) {
      return (
        _singleLineWrapper.wrapWords(chords),
        _singleLineWrapper.wrapWords(texts),
      );
    }

    _alignToLeft(toWrapC, moveBy);
    _alignToLeft(toWrapT, moveBy);

    final (nextC, nextT) = _wrapDoubleWords(toWrapC, toWrapT);
    return ([beforeC, ...nextC], [beforeT, ...nextT]);
  }
}
