import '../../models/enums.dart';
import '../detect/key_detector.dart';
import '../model/lyrics_model.dart';
import '../parser/chord_parser.dart';
import '../parser/lyrics_extractor.dart';
import 'chords_renderer.dart';

class ChordsNotationConverter {
  const ChordsNotationConverter({
    required this.fromNotation,
    required this.toNotation,
    this.forceSharps = false,
  });

  final ChordsNotation fromNotation;
  final ChordsNotation toNotation;
  final bool forceSharps;

  String convertLyrics(String input, {bool originalModifiers = false}) {
    final lyrics = const LyricsExtractor().parseLyrics(input);
    ChordParser(fromNotation).parseAndFillChords(lyrics);
    final key = const KeyDetector().detectKey(lyrics);
    ChordsRenderer(
      toNotation: toNotation,
      key: key,
      forceSharps: forceSharps,
    ).formatLyrics(lyrics, originalModifiers: originalModifiers);
    return lyrics.displayString();
  }

  String convertChordFragments(
    String chord, {
    bool originalModifiers = false,
  }) {
    final unknowns = <String>{};
    final chordFragments = ChordParser(
      fromNotation,
    ).parseSingleChordFragments(chord, unknowns);
    final lyricsFragment = LyricsFragment(
      text: chord,
      type: LyricsTextType.chords,
      chordFragments: chordFragments,
    );
    ChordsRenderer(
      toNotation: toNotation,
      forceSharps: forceSharps,
    ).renderLyricsFragment(
      lyricsFragment,
      originalModifiers: originalModifiers,
    );
    return lyricsFragment.text;
  }
}
