import '../../models/enums.dart';
import '../syntax/major_scales.dart';

enum NoteModifier {
  sharp,
  natural,
  flat,
}

enum Note {
  c(0, NoteModifier.natural),
  cSharp(1, NoteModifier.sharp),
  d(2, NoteModifier.natural),
  dSharp(3, NoteModifier.sharp),
  e(4, NoteModifier.natural),
  f(5, NoteModifier.natural),
  fSharp(6, NoteModifier.sharp),
  g(7, NoteModifier.natural),
  gSharp(8, NoteModifier.sharp),
  a(9, NoteModifier.natural),
  aSharp(10, NoteModifier.sharp),
  b(11, NoteModifier.natural),

  dFlat(1, NoteModifier.flat),
  eFlat(3, NoteModifier.flat),
  gFlat(6, NoteModifier.flat),
  aFlat(8, NoteModifier.flat),
  bFlat(10, NoteModifier.flat),
  cFlat(11, NoteModifier.flat),
  eSharp(5, NoteModifier.sharp);

  const Note(this.noteIndex, this.modifier);

  final int noteIndex;
  final NoteModifier modifier;
}

Note indexToNote(
  int noteIndex, {
  MajorKey? key,
  NoteModifier? forceModifier,
}) {
  return switch (noteIndex) {
    0 => Note.c,
    1 => switch (forceModifier) {
      NoteModifier.sharp => Note.cSharp,
      NoteModifier.flat => Note.dFlat,
      _ => (key?.isFlatty ?? false) ? Note.dFlat : Note.cSharp,
    },
    2 => Note.d,
    3 => switch (forceModifier) {
      NoteModifier.sharp => Note.dSharp,
      NoteModifier.flat => Note.eFlat,
      _ => (key?.isSharpy ?? false) ? Note.dSharp : Note.eFlat,
    },
    4 => Note.e,
    5 => switch (forceModifier) {
      NoteModifier.sharp => Note.eSharp,
      NoteModifier.natural => Note.f,
      _ => key == MajorKey.fSharpMajor ? Note.eSharp : Note.f,
    },
    6 => switch (forceModifier) {
      NoteModifier.sharp => Note.fSharp,
      NoteModifier.flat => Note.gFlat,
      _ => (key?.isFlatty ?? false) ? Note.gFlat : Note.fSharp,
    },
    7 => Note.g,
    8 => switch (forceModifier) {
      NoteModifier.sharp => Note.gSharp,
      NoteModifier.flat => Note.aFlat,
      _ => (key?.isSharpy ?? false) ? Note.gSharp : Note.aFlat,
    },
    9 => Note.a,
    10 => switch (forceModifier) {
      NoteModifier.sharp => Note.aSharp,
      NoteModifier.flat => Note.bFlat,
      _ =>
        (key == MajorKey.bMajor || key == MajorKey.fSharpMajor)
            ? Note.aSharp
            : Note.bFlat,
    },
    11 => switch (forceModifier) {
      NoteModifier.flat => Note.cFlat,
      NoteModifier.natural => Note.b,
      _ => key == MajorKey.fSharpMajor ? Note.cFlat : Note.b,
    },
    _ => throw ArgumentError('Unknown note index $noteIndex'),
  };
}

Note convertToSharp(Note note, ChordsNotation notation) {
  return switch (note) {
    Note.dFlat => Note.cSharp,
    Note.eFlat => Note.dSharp,
    Note.gFlat => Note.fSharp,
    Note.aFlat => Note.gSharp,
    Note.bFlat => switch (notation) {
      ChordsNotation.german || ChordsNotation.germanIs => Note.bFlat,
      _ => Note.aSharp,
    },
    Note.cFlat => Note.b,
    _ => note,
  };
}
