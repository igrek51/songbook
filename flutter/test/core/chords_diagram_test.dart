import 'package:flutter_test/flutter_test.dart';
import 'package:songbook/core/chords/chords.dart';
import 'package:songbook/core/models/enums.dart';

void main() {
  group('ChordDiagramsRepository integrity (AllDiagramBuild & Duplicates)', () {
    void verifyInstrumentMap(
      ChordsInstrument instrument,
      Map<String, List<String>> rawMap,
    ) {
      final spec = InstrumentSpec.forInstrument(instrument)!;
      expect(rawMap, isNotEmpty);

      for (final entry in rawMap.entries) {
        final chordName = entry.key;
        final voicings = entry.value;
        expect(voicings, isNotEmpty, reason: '$instrument $chordName is empty');
        expect(
          voicings.toSet().length,
          voicings.length,
          reason: 'Duplicate voicing in $instrument $chordName: $voicings',
        );
        for (final code in voicings) {
          final parsed = FretboardVoicing.tryParse(
            code,
            expectedStrings: spec.stringCount,
          );
          expect(
            parsed,
            isNotNull,
            reason: 'Failed to parse $instrument $chordName voicing "$code"',
          );
        }
      }
    }

    test('all guitar voicings parse cleanly without duplicates', () {
      verifyInstrumentMap(
        ChordsInstrument.guitar,
        guitarChordDiagramsBase,
      );
      expect(guitarChordDiagramsBase.length, greaterThanOrEqualTo(600));
    });

    test('all ukulele voicings parse cleanly without duplicates', () {
      verifyInstrumentMap(
        ChordsInstrument.ukulele,
        ukuleleChordDiagramsBase,
      );
      expect(ukuleleChordDiagramsBase.length, greaterThanOrEqualTo(40));
    });

    test('all mandolin voicings parse cleanly without duplicates', () {
      verifyInstrumentMap(
        ChordsInstrument.mandolin,
        mandolinChordDiagramsBase,
      );
      expect(mandolinChordDiagramsBase.length, greaterThanOrEqualTo(20));
    });

    test('enharmonic aliases and non-English notations resolve cleanly', () {
      expect(
        ChordDiagramsRepository.findFrettedVoicings(
          'Db',
          instrument: ChordsInstrument.guitar,
        ),
        isNotEmpty,
      );
      expect(
        ChordDiagramsRepository.findFrettedVoicings(
          'H',
          instrument: ChordsInstrument.guitar,
          sourceNotation: ChordsNotation.german,
        ),
        isNotEmpty,
      );
      expect(
        ChordDiagramsRepository.findFrettedVoicings(
          'Fis',
          instrument: ChordsInstrument.guitar,
          sourceNotation: ChordsNotation.germanIs,
        ),
        isNotEmpty,
      );
      expect(
        ChordDiagramsRepository.findFrettedVoicings(
          'Sol',
          instrument: ChordsInstrument.ukulele,
          sourceNotation: ChordsNotation.solfege,
        ),
        isNotEmpty,
      );
    });

    test('barre chord heuristic detects F major barre and skips open C', () {
      final fBarre = FretboardVoicing.tryParse('1,3,3,2,1,1')!;
      expect(fBarre.barre, isNotNull);
      expect(fBarre.barre!.fret, 1);
      expect(fBarre.barre!.startString, 0);
      expect(fBarre.barre!.endString, 5);

      final openC = FretboardVoicing.tryParse('x,3,2,0,1,0')!;
      expect(openC.barre, isNull);
      expect(openC.startsAtNut, isTrue);

      final highC = FretboardVoicing.tryParse('8,10,10,9,8,8')!;
      expect(highC.baseFret, 8);
      expect(highC.startsAtNut, isFalse);
      expect(highC.barre?.fret, 8);
    });
  });

  group('PianoChordCalculator', () {
    test('calculates triads, sevenths, and slash inversions', () {
      final cMajor = PianoChordCalculator.calculate('C')!;
      expect(cMajor.markedNotes, {0, 4, 7});
      expect(cMajor.octaves, 1);

      final aMinor7 = PianoChordCalculator.calculate('Am7')!;
      expect(aMinor7.markedNotes, {9, 12, 16, 19});
      expect(aMinor7.octaves, 2);

      // First inversion C/E puts E at the bottom and moves C up an octave.
      final cOverE = PianoChordCalculator.calculate('C/E')!;
      expect(cOverE.markedNotes, {4, 7, 12});

      // German notation H minor -> B minor.
      final bm = PianoChordCalculator.calculate(
        'h',
        sourceNotation: ChordsNotation.german,
      )!;
      expect(bm.markedNotes, {11, 14, 18});
    });
  });

  group('ChordDetector', () {
    test('detects standard guitar chords and slash voicings', () {
      final cMatches = ChordDetector.detect(
        instrument: ChordsInstrument.guitar,
        frets: const [-1, 3, 2, 0, 1, 0],
      );
      expect(cMatches, isNotEmpty);
      expect(cMatches.first.englishName, 'C');
      expect(cMatches.first.isExactVoicingMatch, isTrue);

      final gMatches = ChordDetector.detect(
        instrument: ChordsInstrument.guitar,
        frets: const [3, 2, 0, 0, 0, 3],
      );
      expect(gMatches.first.englishName, 'G');

      final amMatches = ChordDetector.detect(
        instrument: ChordsInstrument.guitar,
        frets: const [-1, 0, 2, 2, 1, 0],
      );
      expect(amMatches.first.englishName, 'Am');

      // Non-curated slash voicing C/G should still be identified by pitch-class analysis.
      final cOverG = ChordDetector.detect(
        instrument: ChordsInstrument.guitar,
        frets: const [3, 3, 2, 0, 1, 0],
      );
      expect(cOverG.any((m) => m.englishName == 'C/G'), isTrue);
    });

    test('detects ukulele chords and respects display notation', () {
      final ukeC = ChordDetector.detect(
        instrument: ChordsInstrument.ukulele,
        frets: const [0, 0, 0, 3],
      );
      expect(ukeC.first.englishName, 'C');

      final bGerman = ChordDetector.detect(
        instrument: ChordsInstrument.guitar,
        frets: const [-1, 2, 4, 4, 4, 2],
        displayNotation: ChordsNotation.german,
      );
      expect(bGerman.first.displayName, 'H');
    });

    test('detects piano chords from arbitrary 2-octave note sets', () {
      final cMajor = ChordDetector.detectFromNotes(notes: const {0, 4, 7});
      expect(cMajor, isNotEmpty);
      expect(cMajor.first.englishName, 'C');
      expect(cMajor.first.soundingNotes, ['C', 'E', 'G']);

      final am7 = ChordDetector.detectFromNotes(notes: const {9, 12, 16, 19});
      expect(am7.first.englishName, 'Am7');

      final cSlashE = ChordDetector.detectFromNotes(notes: const {4, 7, 12});
      expect(cSlashE.first.englishName, 'C/E');
      expect(cSlashE.first.soundingNotes, ['E', 'G', 'C']);

      final c9 = ChordDetector.detectFromNotes(
        notes: const {0, 4, 7, 10, 14},
      );
      expect(c9.first.englishName, 'C9');

      final hmGerman = ChordDetector.detectFromNotes(
        notes: const {11, 14, 18},
        displayNotation: ChordsNotation.german,
      );
      expect(hmGerman.first.displayName, 'h');
      expect(hmGerman.first.soundingNotes, ['H', 'D', 'F#']);

      // Fewer than 2 distinct pitch classes yields no chord.
      expect(ChordDetector.detectFromNotes(notes: const {0}), isEmpty);
      expect(ChordDetector.detectFromNotes(notes: const {0, 12}), isEmpty);
    });
  });

  group('StrummingPattern', () {
    test('parses D/U/X/- and unicode arrows with BPM timing', () {
      final pattern = StrummingPattern.parse(
        'D - DU - UDU',
        tempoBpm: 120,
        metre: '4/4',
      );
      expect(pattern.steps.length, 8);
      expect(pattern.steps[0].stroke, StrumStroke.down);
      expect(pattern.steps[1].stroke, StrumStroke.rest);
      expect(pattern.steps[2].stroke, StrumStroke.down);
      expect(pattern.steps[3].stroke, StrumStroke.up);
      // 120 BPM quarter note = 500ms -> 8th-note step = 250ms.
      expect(pattern.stepDuration, const Duration(milliseconds: 250));

      final waltz = StrummingPattern.parse('↓ x ↑', tempoBpm: 90, metre: '3/4');
      expect(waltz.beatsPerBar, 3);
      expect(waltz.steps.map((s) => s.stroke).toList(), [
        StrumStroke.down,
        StrumStroke.mute,
        StrumStroke.up,
      ]);
      // 3 steps in 3/4 -> quarter notes = 60000 / 90 ≈ 667ms.
      expect(waltz.stepDuration.inMilliseconds, closeTo(667, 2));
    });
  });
}
