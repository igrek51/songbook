import 'package:flutter_test/flutter_test.dart';
import 'package:songbook/core/chords/chords.dart';
import 'package:songbook/core/models/enums.dart';

void main() {
  group('ChordDiagramsRepository & PianoChordCalculator fixes', () {
    test('toDisplayChordName honors forceSharp for English notation', () {
      expect(
        ChordDiagramsRepository.toDisplayChordName(
          'Bb',
          targetNotation: ChordsNotation.english,
          forceSharp: true,
        ),
        'A#',
      );
      expect(
        ChordDiagramsRepository.toDisplayChordName(
          'Eb/Bb',
          targetNotation: ChordsNotation.english,
          forceSharp: true,
        ),
        'D#/A#',
      );
      expect(
        ChordDiagramsRepository.toDisplayChordName(
          'Bb',
          targetNotation: ChordsNotation.english,
          forceSharp: false,
        ),
        'Bb',
      );
    });

    test('findFrettedVoicings falls back to base chord for both major and minor slash chords', () {
      // Ukulele does not have curated slash voicings like C/E or Dm/F;
      // both major and minor slash chords should fall back to their base chord.
      final majorSlash = ChordDiagramsRepository.findFrettedVoicings(
        'C/E',
        instrument: ChordsInstrument.ukulele,
      );
      expect(majorSlash, isNotEmpty);

      final minorSlash = ChordDiagramsRepository.findFrettedVoicings(
        'Dm/F',
        instrument: ChordsInstrument.ukulele,
      );
      expect(minorSlash, isNotEmpty);
    });

    test('PianoChordCalculator places bass lowest without blank leading octave on extended/high-root slash chords', () {
      final cAdd9OverD = PianoChordCalculator.calculate('Cadd9/D')!;
      final cAdd9Min = cAdd9OverD.markedNotes.reduce((a, b) => a < b ? a : b);
      expect(cAdd9Min, Note.d.noteIndex);
      expect(cAdd9OverD.markedNotes.map((n) => n % 12).toSet(), {0, 2, 4, 7});
      expect(cAdd9OverD.octaves, lessThanOrEqualTo(2));

      final f9OverG = PianoChordCalculator.calculate('F9/G')!;
      final f9Min = f9OverG.markedNotes.reduce((a, b) => a < b ? a : b);
      expect(f9Min, Note.g.noteIndex);
      expect(f9OverG.markedNotes.map((n) => n % 12).toSet(), {0, 3, 5, 7, 9});
      expect(f9OverG.octaves, 2);

      final gOverD = PianoChordCalculator.calculate('G/D')!;
      final gOverDMin = gOverD.markedNotes.reduce((a, b) => a < b ? a : b);
      expect(gOverDMin, Note.d.noteIndex);
      expect(gOverD.markedNotes, {2, 7, 11});
      expect(gOverD.octaves, 1);
    });
  });
}
