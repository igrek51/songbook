import '../model/chord.dart';
import '../model/lyrics_model.dart';

class UniqueChordsFinder {
  const UniqueChordsFinder();

  Set<Chord> findUniqueSingleChordsInLyrics(LyricsModel lyrics) {
    final result = <Chord>{};
    for (final fragment in _allChordFragments(lyrics)) {
      if (fragment.type == ChordFragmentType.singleChord &&
          fragment.singleChord != null) {
        result.add(fragment.singleChord!);
      } else if (fragment.type == ChordFragmentType.compoundChord &&
          fragment.compoundChord != null) {
        result.add(fragment.compoundChord!.chord1);
      }
    }
    return result;
  }

  Set<int> findUniqueNotesInLyrics(LyricsModel lyrics) {
    return findUniqueSingleChordsInLyrics(
      lyrics,
    ).map((c) => c.noteIndex).toSet();
  }

  Set<String> findUniqueChordNamesInLyrics(LyricsModel lyrics) {
    final result = <String>{};
    for (final fragment in _allChordFragments(lyrics)) {
      if (fragment.type == ChordFragmentType.singleChord ||
          fragment.type == ChordFragmentType.compoundChord) {
        result.add(fragment.text);
      }
    }
    return result;
  }

  Iterable<ChordFragment> _allChordFragments(LyricsModel lyrics) sync* {
    for (final line in lyrics.lines) {
      if (line.isTab) continue;
      for (final lf in line.fragments) {
        if (lf.type == LyricsTextType.chords) {
          yield* lf.chordFragments;
        }
      }
    }
  }
}
