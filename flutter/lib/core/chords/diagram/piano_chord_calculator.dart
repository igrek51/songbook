import '../../models/enums.dart';
import '../model/chord.dart';
import '../parser/chord_parser.dart';

/// Calculated piano keyboard voicing ready for vector rendering.
class PianoVoicing {
  const PianoVoicing({
    required this.markedNotes,
    required this.octaves,
  });

  /// Semitone offsets starting at 0 = C.
  final Set<int> markedNotes;

  /// Number of octaves to display (1 or 2+).
  final int octaves;

  int get whiteKeysCount => octaves * 7 + 1;
  int get totalSemitones => octaves * 12 + 2;

  static int? noteIndexToWhiteIndex(int noteIndex) {
    final octave = noteIndex ~/ 12;
    return switch (noteIndex % 12) {
      0 => octave * 7 + 0, // C
      2 => octave * 7 + 1, // D
      4 => octave * 7 + 2, // E
      5 => octave * 7 + 3, // F
      7 => octave * 7 + 4, // G
      9 => octave * 7 + 5, // A
      11 => octave * 7 + 6, // B
      _ => null,
    };
  }

  static int? noteIndexToBlackIndex(int noteIndex) {
    final octave = noteIndex ~/ 12;
    return switch (noteIndex % 12) {
      1 => octave * 7 + 0, // C#
      3 => octave * 7 + 1, // D#
      6 => octave * 7 + 3, // F#
      8 => octave * 7 + 4, // G#
      10 => octave * 7 + 5, // A#
      _ => null,
    };
  }
}

/// Pure-Dart piano chord note calculator ported from legacy PianoChordDiagramBuilder.
abstract final class PianoChordCalculator {
  static const Map<String, List<int>> chordTypeSequences = {
    '': [0, 4, 7],
    'm': [0, 3, 7],
    '7': [0, 4, 7, 10],
    'm7': [0, 3, 7, 10],
    'maj7': [0, 4, 7, 11],
    '6': [0, 4, 7, 9],
    '5': [0, 7],
    'sus2': [0, 2, 7],
    'sus4': [0, 5, 7],
    'dim': [0, 3, 6],
    '0': [0, 3, 6],
    'aug': [0, 4, 8],
    '+': [0, 4, 8],
    'add2': [0, 2, 4, 7],
    'mM7': [0, 3, 7, 11],
    'mMaj7': [0, 3, 7, 11],
    'mmaj7': [0, 3, 7, 11],
    'm(M7)': [0, 3, 7, 11],
    'm6': [0, 3, 7, 9],
    '6/9': [0, 4, 7, 9, 14],
    '6add9': [0, 4, 7, 9, 14],
    '9': [0, 4, 7, 10, 14],
    'm9': [0, 3, 7, 10, 14],
    'maj9': [0, 4, 7, 11, 14],
    '11': [0, 4, 7, 10, 14, 17],
    'm11': [0, 3, 7, 10, 14, 17],
    '13': [0, 4, 7, 10, 14, 17, 21],
    'm13': [0, 3, 7, 10, 14, 17, 21],
    'maj13': [0, 4, 7, 11, 14, 21],
    'add9': [0, 4, 7, 14],
    'madd9': [0, 3, 7, 14],
    'add11': [0, 4, 7, 17],
    'add4': [0, 4, 5, 7],
    '7-5': [0, 4, 6, 10],
    '7b5': [0, 4, 6, 10],
    '7+5': [0, 4, 8, 10],
    '7#5': [0, 4, 8, 10],
    '7sus4': [0, 5, 7, 10],
    '9sus4': [0, 5, 7, 10, 14],
    'dim7': [0, 3, 6, 9],
    '07': [0, 3, 6, 9],
    'm7b5': [0, 3, 6, 10],
    'm7(b5)': [0, 3, 6, 10],
    'm7-b5': [0, 3, 6, 10],
    'aug7': [0, 4, 8, 10],
    '+7': [0, 4, 8, 10],
    '7+': [0, 4, 8, 10],
    'mM9': [0, 3, 7, 11, 14],
    'mMaj9': [0, 3, 7, 11, 14],
    'mmaj9': [0, 3, 7, 11, 14],
    'm6/9': [0, 3, 7, 9, 14],
    'm6add9': [0, 3, 7, 9, 14],
  };

  /// Deduplicated, clean suffixes used in the Chord Diagram Browser for Piano.
  static const List<String> canonicalBrowseSuffixes = [
    '',
    'm',
    '7',
    'm7',
    'maj7',
    'sus2',
    'sus4',
    '7sus4',
    'add9',
    'madd9',
    '6',
    'm6',
    '9',
    'm9',
    'maj9',
    'dim',
    'dim7',
    'm7b5',
    'aug',
    '5',
    'mMaj7',
    '11',
    '13',
  ];

  static bool hasDiagram(GeneralChord chord) {
    final suffix = _effectiveSuffix(chord);
    return chordTypeSequences.containsKey(suffix);
  }

  static PianoVoicing? calculate(
    String chordName, {
    ChordsNotation sourceNotation = ChordsNotation.english,
  }) {
    final parsed = ChordParser(sourceNotation).parseGeneralChord(
      chordName.trim(),
    );
    if (parsed == null) return null;
    return calculateFromChord(parsed);
  }

  static PianoVoicing? calculateFromChord(GeneralChord chord) {
    final baseNote = chord.baseChord.noteIndex;
    final suffix = _effectiveSuffix(chord);
    final sequence = chordTypeSequences[suffix];
    if (sequence == null) return null;

    var notes = <int>{
      for (final offset in sequence) baseNote + offset,
    };

    if (chord is CompoundChord && chord.splitter == '/') {
      final inverted = _applyInversion(notes, chord.chord2.noteIndex);
      if (inverted == null) return null;
      notes = inverted;
    }

    if (notes.isEmpty) return null;
    final maxNote = notes.reduce((a, b) => a > b ? a : b);
    final octaves = maxNote <= 12 ? 1 : ((maxNote - 1) ~/ 12) + 1;
    return PianoVoicing(
      markedNotes: Set<int>.unmodifiable(notes),
      octaves: octaves < 1 ? 1 : octaves,
    );
  }

  static String _effectiveSuffix(GeneralChord chord) {
    final suffix = chord.baseChord.suffix;
    return chord.baseChord.minor ? 'm$suffix' : suffix;
  }

  static Set<int>? _applyInversion(Set<int> notes, int bassNoteIndex) {
    final sorted = notes.toList()..sort();
    final targetMod = bassNoteIndex % 12;
    if (!sorted.any((n) => n % 12 == targetMod)) {
      // Allow non-chord bass tone below root (e.g. C/D).
      final bass = targetMod < sorted.first ? targetMod : targetMod - 12;
      final shift = bass < 0 ? 12 : 0;
      return {bass + shift, for (final n in sorted) n + shift};
    }

    final result = <int>{};
    var foundBass = false;
    for (final note in sorted) {
      if (note % 12 == targetMod) {
        result.add(note);
        foundBass = true;
      } else if (!foundBass) {
        result.add(note + 12);
      } else {
        result.add(note);
      }
    }
    return foundBass ? result : null;
  }
}
