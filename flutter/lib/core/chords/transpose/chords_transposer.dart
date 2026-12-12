import '../model/chord.dart';
import '../model/lyrics_model.dart';
import '../syntax/major_scales.dart';

class ChordsTransposer {
  const ChordsTransposer();

  LyricsModel transposeLyrics(LyricsModel lyrics, int transposition) {
    final cloned = lyrics.clone();
    if (transposition == 0) return cloned;

    for (final line in cloned.lines) {
      if (line.isTab) continue;
      for (final fragment in line.fragments) {
        for (final chordFragment in fragment.chordFragments) {
          _transposeChordFragment(chordFragment, transposition);
        }
      }
    }
    return cloned;
  }

  void _transposeChordFragment(ChordFragment fragment, int transposition) {
    switch (fragment.type) {
      case ChordFragmentType.singleChord:
        _transposeSingleChord(fragment.singleChord!, transposition);
      case ChordFragmentType.compoundChord:
        _transposeSingleChord(fragment.compoundChord!.chord1, transposition);
        _transposeSingleChord(fragment.compoundChord!.chord2, transposition);
      case ChordFragmentType.chordSplitter || ChordFragmentType.unknownChord:
        break;
    }
  }

  void _transposeSingleChord(Chord chord, int transposition) {
    chord.noteIndex = moveNote(chord.noteIndex, transposition);
  }
}
