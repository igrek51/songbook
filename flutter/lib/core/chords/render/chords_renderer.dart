import '../../models/enums.dart';
import '../model/lyrics_model.dart';
import '../syntax/major_scales.dart';

class ChordsRenderer {
  const ChordsRenderer({
    required this.toNotation,
    this.key,
    this.forceSharps = false,
  });

  final ChordsNotation toNotation;
  final MajorKey? key;
  final bool forceSharps;

  LyricsModel formatLyrics(
    LyricsModel lyrics, {
    bool originalModifiers = false,
  }) {
    for (final line in lyrics.lines) {
      if (line.isTab) continue;
      for (final fragment in line.fragments) {
        renderLyricsFragment(fragment, originalModifiers: originalModifiers);
      }
    }
    return lyrics;
  }

  void renderLyricsFragment(
    LyricsFragment lyricsFragment, {
    bool originalModifiers = false,
  }) {
    if (lyricsFragment.type != LyricsTextType.chords) return;
    for (final chordFragment in lyricsFragment.chordFragments) {
      _renderChordFragment(chordFragment, originalModifiers: originalModifiers);
    }
    lyricsFragment.text =
        lyricsFragment.chordFragments.map((c) => c.text).join();
  }

  void _renderChordFragment(
    ChordFragment chordFragment, {
    required bool originalModifiers,
  }) {
    switch (chordFragment.type) {
      case ChordFragmentType.singleChord:
        chordFragment.text = chordFragment.singleChord!.format(
          toNotation,
          key: key,
          originalModifiers: originalModifiers,
          forceSharps: forceSharps,
        );
      case ChordFragmentType.compoundChord:
        chordFragment.text = chordFragment.compoundChord!.format(
          toNotation,
          key: key,
          originalModifiers: originalModifiers,
          forceSharps: forceSharps,
        );
      case ChordFragmentType.chordSplitter || ChordFragmentType.unknownChord:
        break;
    }
  }
}
