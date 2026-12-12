import '../model/lyrics_model.dart';
import '../syntax/major_scales.dart';
import 'unique_chords_finder.dart';

class KeyDetector {
  const KeyDetector();

  static final Map<MajorKey, Set<int>> _majorKeyNoteIndexes = {
    for (final key in MajorKey.values)
      key: key.notes.map((n) => n.noteIndex).toSet(),
  };

  MajorKey detectKey(LyricsModel lyrics) {
    final scores = detectKeyScores(lyrics);
    MajorKey bestKey = MajorKey.cMajor;
    var bestScore = scores[bestKey]!;
    for (final entry in scores.entries) {
      if (entry.value > bestScore) {
        bestScore = entry.value;
        bestKey = entry.key;
      }
    }
    return bestKey;
  }

  Map<MajorKey, int> detectKeyScores(LyricsModel lyrics) {
    final uniqueChords = const UniqueChordsFinder()
        .findUniqueSingleChordsInLyrics(lyrics);
    final uniqueNotes = uniqueChords.map((c) => c.noteIndex).toSet();
    final majorNotes = uniqueChords
        .where((c) => !c.minor)
        .map((c) => c.noteIndex)
        .toSet();
    final minorNotes = uniqueChords
        .where((c) => c.minor)
        .map((c) => c.noteIndex)
        .toSet();

    return {
      for (final key in MajorKey.values)
        key: _assessKeyMatchScore(key, uniqueNotes, majorNotes, minorNotes),
    };
  }

  int _assessKeyMatchScore(
    MajorKey key,
    Set<int> uniqueNotes,
    Set<int> majorChordNotes,
    Set<int> minorChordNotes,
  ) {
    final keyNotes = _majorKeyNoteIndexes[key]!;
    final intersectionCount = keyNotes.intersection(uniqueNotes).length;
    final notesIntersectionScore =
        (2 * intersectionCount - uniqueNotes.length) * 1000;

    final hasTonic = majorChordNotes.contains(key.tonic) ? 1 : 0;
    final hasSubmediant = minorChordNotes.contains(key.submediant) ? 1 : 0;
    final hasDominant = majorChordNotes.contains(key.dominant) ? 1 : 0;
    final hasSubdominant = majorChordNotes.contains(key.subdominant) ? 1 : 0;
    final hasMediant = minorChordNotes.contains(key.mediant) ? 1 : 0;
    final hasSupertonic = minorChordNotes.contains(key.supertonic) ? 1 : 0;

    final scaleDegreeScore =
        hasTonic * 500 +
        hasSubmediant * 450 +
        hasDominant * 150 +
        hasSubdominant * 50 +
        hasMediant * 10 +
        hasSupertonic * 10;

    final sharpnessScore = -key.sharpness.abs();
    return notesIntersectionScore + scaleDegreeScore + sharpnessScore;
  }
}
