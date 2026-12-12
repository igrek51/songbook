import '../model/lyrics_model.dart';
import '../render/text_width_measurer.dart';
import 'word_wrapper.dart';

class ChordsAboveArranger {
  ChordsAboveArranger({
    required double screenWRelative,
    required this.measurer,
    bool horizontalScroll = false,
  }) : _doubleLineWrapper = DoubleLineWrapper(
         screenWRelative: screenWRelative,
         measurer: measurer,
         horizontalScroll: horizontalScroll,
       );

  final TextWidthMeasurer measurer;
  final DoubleLineWrapper _doubleLineWrapper;

  List<LyricsLine> arrangeLine(LyricsLine line) {
    if (line.isTab) {
      var x = 0.0;
      for (final f in line.fragments) {
        f.x = x;
        x += f.width;
      }
      return [line];
    }

    _calculateXPositions(line.fragments);

    final chords = LyricsLine(
      fragments: line.fragments
          .where((f) => f.type == LyricsTextType.chords)
          .toList(),
      primalIndex: line.primalIndex,
    );
    final texts = LyricsLine(
      fragments: line.fragments
          .where(
            (f) =>
                f.type == LyricsTextType.regularText ||
                f.type == LyricsTextType.comment,
          )
          .toList(),
      primalIndex: line.primalIndex,
    );

    _preventChordsOverlapping(chords.fragments, texts.fragments);
    _alignSingleChordsLeft(chords.fragments, texts.fragments);

    final lines = _doubleLineWrapper.wrapDoubleLine(
      chords: chords,
      texts: texts,
    );
    return lines.map(_postProcessLine).toList();
  }

  void _alignSingleChordsLeft(
    List<LyricsFragment> chords,
    List<LyricsFragment> texts,
  ) {
    final regularTexts = texts
        .where(
          (f) =>
              f.type == LyricsTextType.regularText && f.text.trim().isNotEmpty,
        )
        .toList();
    if (chords.length != 1 || regularTexts.isEmpty) return;

    final lastText = regularTexts.last;
    final textEnd = lastText.x + lastText.width;
    final firstChord = chords.first;
    if (textEnd <= firstChord.x) {
      firstChord.x = 0.0;
    }
  }

  LyricsLine _postProcessLine(LyricsLine line) {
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
      if (fragment.type == LyricsTextType.regularText ||
          fragment.type == LyricsTextType.comment) {
        x += fragment.width;
      }
    }
  }

  void _preventChordsOverlapping(
    List<LyricsFragment> chords,
    List<LyricsFragment> texts,
  ) {
    for (var i = 1; i < chords.length; i++) {
      final chord = chords[i];
      final previousChord = chords[i - 1];
      final spaceWidth = measurer.charWidth(chord.type, ' ');
      final overlappedBy =
          previousChord.x + previousChord.width - chord.x + spaceWidth;
      if (overlappedBy > 0) {
        final splitPoint = chord.x;
        for (final fragment in texts) {
          if (fragment.x >= splitPoint) {
            fragment.x += overlappedBy;
          }
        }
        for (final fragment in chords) {
          if (fragment.x > splitPoint) {
            fragment.x += overlappedBy;
          }
        }
        chord.x += overlappedBy;
      }
    }
  }
}
