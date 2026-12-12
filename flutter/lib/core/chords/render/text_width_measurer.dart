import '../model/lyrics_model.dart';

/// Pure-Dart text width measurement contract (widths are expressed in relative
/// `em` units, i.e. pixel width divided by `fontSizePx`).
///
/// Unit tests use [MonospaceTextMeasurer]; Flutter UI uses a `TextPainter`
/// implementation in Phase 5 without coupling `core/chords/` to Flutter UI.
abstract interface class TextWidthMeasurer {
  double charWidth(LyricsTextType type, String char);
  double stringWidth(LyricsTextType type, String text);
}

/// Deterministic 1-character = [unitWidth] measurer for pure-Dart unit tests.
class MonospaceTextMeasurer implements TextWidthMeasurer {
  const MonospaceTextMeasurer({this.unitWidth = 1.0});

  final double unitWidth;

  @override
  double charWidth(LyricsTextType type, String char) => unitWidth;

  @override
  double stringWidth(LyricsTextType type, String text) =>
      text.length * unitWidth;
}

/// Populates `width` on every [LyricsFragment] (and nested [ChordFragment]s)
/// using a [TextWidthMeasurer].
class LyricsInflater {
  const LyricsInflater(this.measurer);

  final TextWidthMeasurer measurer;

  LyricsModel inflateLyrics(LyricsModel lyrics) {
    final cloned = lyrics.clone();
    for (final line in cloned.lines) {
      for (final fragment in line.fragments) {
        fragment.width = measurer.stringWidth(fragment.type, fragment.text);
        var cfX = 0.0;
        for (final cf in fragment.chordFragments) {
          cf.x = cfX;
          cf.width = measurer.stringWidth(LyricsTextType.chords, cf.text);
          cfX += cf.width;
        }
      }
    }
    return cloned;
  }
}
