import '../model/note.dart';

enum MajorKey {
  cMajor(Note.c, Note.a, {Note.c, Note.d, Note.e, Note.f, Note.g, Note.a, Note.b}, 0),
  gMajor(Note.g, Note.e, {Note.c, Note.d, Note.e, Note.fSharp, Note.g, Note.a, Note.b}, 1),
  dMajor(Note.d, Note.b, {Note.cSharp, Note.d, Note.e, Note.fSharp, Note.g, Note.a, Note.b}, 2),
  aMajor(Note.a, Note.fSharp, {Note.cSharp, Note.d, Note.e, Note.fSharp, Note.gSharp, Note.a, Note.b}, 3),
  eMajor(Note.e, Note.cSharp, {Note.cSharp, Note.dSharp, Note.e, Note.fSharp, Note.gSharp, Note.a, Note.b}, 4),
  bMajor(Note.b, Note.gSharp, {Note.cSharp, Note.dSharp, Note.e, Note.fSharp, Note.gSharp, Note.aSharp, Note.b}, 5),
  fSharpMajor(Note.fSharp, Note.dSharp, {Note.cSharp, Note.dSharp, Note.eSharp, Note.fSharp, Note.gSharp, Note.aSharp, Note.b}, 6),
  dFlatMajor(Note.dFlat, Note.bFlat, {Note.c, Note.dFlat, Note.eFlat, Note.f, Note.gFlat, Note.aFlat, Note.bFlat}, -5),
  aFlatMajor(Note.aFlat, Note.f, {Note.c, Note.dFlat, Note.eFlat, Note.f, Note.g, Note.aFlat, Note.bFlat}, -4),
  eFlatMajor(Note.eFlat, Note.c, {Note.c, Note.d, Note.eFlat, Note.f, Note.g, Note.aFlat, Note.bFlat}, -3),
  bFlatMajor(Note.bFlat, Note.g, {Note.c, Note.d, Note.eFlat, Note.f, Note.g, Note.a, Note.bFlat}, -2),
  fMajor(Note.f, Note.d, {Note.c, Note.d, Note.e, Note.f, Note.g, Note.a, Note.bFlat}, -1);

  const MajorKey(
    this.baseMajorNote,
    this.baseMinorNote,
    this.notes,
    this.sharpness,
  );

  final Note baseMajorNote;
  final Note baseMinorNote;
  final Set<Note> notes;
  final int sharpness;

  bool get isSharpy => sharpness > 0;
  bool get isFlatty => sharpness < 0;

  int get tonic => baseMajorNote.noteIndex;
  int get supertonic => moveNote(baseMajorNote.noteIndex, 2);
  int get mediant => moveNote(baseMajorNote.noteIndex, 4);
  int get subdominant => moveNote(baseMajorNote.noteIndex, 5);
  int get dominant => moveNote(baseMajorNote.noteIndex, 7);
  int get submediant => moveNote(baseMajorNote.noteIndex, 9);
  int get subtonic => moveNote(baseMajorNote.noteIndex, 11);
}

int moveNote(int noteIndex, int semitonesOffset) {
  return (noteIndex + semitonesOffset % 12 + 12) % 12;
}
