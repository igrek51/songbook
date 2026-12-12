import '../../models/enums.dart';
import '../syntax/chord_names.dart';
import '../syntax/major_scales.dart';
import 'note.dart';

sealed class GeneralChord {
  const GeneralChord();

  String format(
    ChordsNotation notation, {
    MajorKey? key,
    bool originalModifiers = false,
    bool forceSharps = false,
  });

  Chord get baseChord;

  GeneralChord clone();
}

/// Single chord with one root note, e.g. `Cm`, `F#maj7`, `Bbm`.
class Chord extends GeneralChord {
  Chord({
    required this.noteIndex,
    this.minor = false,
    this.suffix = '',
    this.originalModifier = NoteModifier.natural,
  });

  int noteIndex;
  final bool minor;
  final String suffix;
  final NoteModifier originalModifier;

  @override
  String format(
    ChordsNotation notation, {
    MajorKey? key,
    bool originalModifiers = false,
    bool forceSharps = false,
  }) {
    final forceModifier = originalModifiers ? originalModifier : null;
    var note = indexToNote(
      noteIndex,
      key: key,
      forceModifier: forceModifier,
    );
    if (forceSharps) {
      note = convertToSharp(note, notation);
    }
    final baseNote = ChordNames.formatNoteName(notation, note, minor: minor);
    return baseNote + suffix;
  }

  @override
  Chord get baseChord => this;

  @override
  Chord clone() => Chord(
    noteIndex: noteIndex,
    minor: minor,
    suffix: suffix,
    originalModifier: originalModifier,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Chord &&
          noteIndex == other.noteIndex &&
          minor == other.minor &&
          suffix == other.suffix &&
          originalModifier == other.originalModifier;

  @override
  int get hashCode => Object.hash(noteIndex, minor, suffix, originalModifier);

  @override
  String toString() =>
      'Chord(noteIndex=$noteIndex, minor=$minor, suffix=$suffix, mod=$originalModifier)';
}

/// Compound slash chord composed of two single chords, e.g. `Cadd9/G`.
class CompoundChord extends GeneralChord {
  CompoundChord({
    required this.chord1,
    required this.splitter,
    required this.chord2,
  });

  final Chord chord1;
  final String splitter;
  final Chord chord2;

  @override
  String format(
    ChordsNotation notation, {
    MajorKey? key,
    bool originalModifiers = false,
    bool forceSharps = false,
  }) {
    final first = chord1.format(
      notation,
      key: key,
      originalModifiers: originalModifiers,
      forceSharps: forceSharps,
    );
    final second = chord2.format(
      notation,
      key: key,
      originalModifiers: originalModifiers,
      forceSharps: forceSharps,
    );
    return '$first$splitter$second';
  }

  @override
  Chord get baseChord => chord1;

  @override
  CompoundChord clone() => CompoundChord(
    chord1: chord1.clone(),
    splitter: splitter,
    chord2: chord2.clone(),
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CompoundChord &&
          chord1 == other.chord1 &&
          splitter == other.splitter &&
          chord2 == other.chord2;

  @override
  int get hashCode => Object.hash(chord1, splitter, chord2);

  @override
  String toString() => 'CompoundChord($chord1$splitter$chord2)';
}
