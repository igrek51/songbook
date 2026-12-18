import 'package:flutter_test/flutter_test.dart';
import 'package:songbook/core/chords/chords.dart';
import 'package:songbook/core/models/enums.dart';

void main() {
  group('ChordParser', () {
    test('recognizes German major chords and suffixes', () {
      final parser = ChordParser(ChordsNotation.german);
      expect(parser.recognizeSingleChord('C'), Chord(noteIndex: 0));
      expect(
        parser.recognizeSingleChord('C#'),
        Chord(noteIndex: 1, originalModifier: NoteModifier.sharp),
      );
      expect(parser.recognizeSingleChord('D'), Chord(noteIndex: 2));
      expect(
        parser.recognizeSingleChord('C#add9'),
        Chord(
          noteIndex: 1,
          suffix: 'add9',
          originalModifier: NoteModifier.sharp,
        ),
      );
      expect(
        parser.recognizeSingleChord('Csus4'),
        Chord(noteIndex: 0, suffix: 'sus4'),
      );
      expect(
        parser.recognizeSingleChord('C#sus4'),
        Chord(
          noteIndex: 1,
          suffix: 'sus4',
          originalModifier: NoteModifier.sharp,
        ),
      );
      expect(
        parser.recognizeSingleChord('Dsus4'),
        Chord(noteIndex: 2, suffix: 'sus4'),
      );
      expect(
        parser.recognizeSingleChord('C+'),
        Chord(noteIndex: 0, suffix: '+'),
      );
      expect(
        parser.recognizeSingleChord('C-'),
        Chord(noteIndex: 0, suffix: '-'),
      );
      expect(
        parser.recognizeSingleChord('G6add11'),
        Chord(noteIndex: 7, suffix: '6add11'),
      );
      expect(parser.recognizeSingleChord('dupa'), isNull);
    });

    test('recognizes German minor chords and false friends', () {
      final parser = ChordParser(ChordsNotation.german);
      expect(parser.recognizeSingleChord('c'), Chord(noteIndex: 0, minor: true));
      expect(
        parser.recognizeSingleChord('c#'),
        Chord(noteIndex: 1, minor: true, originalModifier: NoteModifier.sharp),
      );
      expect(
        parser.recognizeSingleChord('dis'),
        Chord(noteIndex: 3, minor: true, originalModifier: NoteModifier.sharp),
      );
      expect(
        parser.recognizeSingleChord('es'),
        Chord(noteIndex: 3, minor: true, originalModifier: NoteModifier.flat),
      );
      expect(parser.recognizeSingleChord('cmaj7'), isNotNull);
      expect(parser.recognizeSingleChord('Am'), isNull);
      expect(parser.recognizeSingleChord('co'), isNull);
    });

    test('recognizes German-is, English, Dutch, Japanese, and Solfege', () {
      expect(
        ChordParser(ChordsNotation.germanIs).recognizeSingleChord('cismaj7'),
        isNotNull,
      );

      final english = ChordParser(ChordsNotation.english);
      expect(
        english.recognizeSingleChord('Fmaj7'),
        Chord(noteIndex: 5, suffix: 'maj7'),
      );
      expect(english.recognizeSingleChord('Fm'), Chord(noteIndex: 5, minor: true));
      expect(
        english.recognizeSingleChord('Dmmaj7'),
        Chord(noteIndex: 2, minor: true, suffix: 'maj7'),
      );
      expect(english.recognizeSingleChord('Dmupa'), isNull);

      final dutch = ChordParser(ChordsNotation.dutch);
      expect(
        dutch.recognizeSingleChord('Besm'),
        Chord(noteIndex: 10, minor: true, originalModifier: NoteModifier.flat),
      );

      final japanese = ChordParser(ChordsNotation.japanese);
      expect(japanese.recognizeSingleChord('Ha'), Chord(noteIndex: 0));
      expect(
        japanese.recognizeSingleChord('Hen-rom'),
        Chord(noteIndex: 10, minor: true, originalModifier: NoteModifier.flat),
      );

      final solfege = ChordParser(ChordsNotation.solfege);
      expect(solfege.recognizeSingleChord('Do'), Chord(noteIndex: 0));
      expect(
        solfege.recognizeSingleChord('DOm'),
        Chord(noteIndex: 0, minor: true),
      );
      expect(
        solfege.recognizeSingleChord('Do#m'),
        Chord(noteIndex: 1, minor: true, originalModifier: NoteModifier.sharp),
      );
      expect(
        solfege.recognizeSingleChord('Mibmaj7'),
        Chord(noteIndex: 3, suffix: 'maj7', originalModifier: NoteModifier.flat),
      );
    });

    test('recognizes compound slash chords and rejects invalid ones', () {
      final german = ChordParser(ChordsNotation.german);
      expect(
        german.recognizeCompoundChord('G#maj7/F'),
        CompoundChord(
          chord1: Chord(
            noteIndex: 8,
            suffix: 'maj7',
            originalModifier: NoteModifier.sharp,
          ),
          splitter: '/',
          chord2: Chord(noteIndex: 5),
        ),
      );
      expect(german.recognizeCompoundChord('C/H'), isNotNull);
      expect(german.recognizeCompoundChord('a/G'), isNotNull);
      expect(german.recognizeCompoundChord('C/Y'), isNull);
      expect(german.recognizeCompoundChord('G#maj7-F'), isNull);
      expect(german.recognizeCompoundChord('C'), isNull);
    });

    test('parses complex chord fragments with splitters and unknowns', () {
      final parser = ChordParser(ChordsNotation.english);
      final unknowns = <String>{};
      final fragments = parser.parseChordFragments(
        'Cmaj7/G# (D-D/E)   dupa',
        unknowns,
      );

      expect(unknowns, {'dupa'});
      expect(fragments.length, 7);
      expect(fragments[0].type, ChordFragmentType.compoundChord);
      expect(fragments[1], ChordFragment(text: ' (', type: ChordFragmentType.chordSplitter));
      expect(fragments[2].singleChord, Chord(noteIndex: 2));
      expect(fragments[3].text, '-');
      expect(fragments[4].type, ChordFragmentType.compoundChord);
      expect(fragments[4].text, 'D/E');
      expect(fragments[5].text, ')   ');
      expect(fragments[6].type, ChordFragmentType.unknownChord);
    });

    test('splits dashed progressions and optional parenthesized chords while keeping valid suffixes', () {
      final parser = ChordParser(ChordsNotation.english);

      List<String> extractChords(String content) {
        final lyrics = const LyricsExtractor().parseLyrics(content);
        final unknowns = parser.parseAndFillChords(lyrics);
        expect(unknowns, isEmpty, reason: 'Unexpected unknowns for $content');
        return const UniqueChordsFinder()
            .findUniqueChordNamesInLyrics(lyrics)
            .toList();
      }

      expect(extractChords('[Em Am-Em-Am]'), ['Em', 'Am']);
      expect(extractChords('[Em(-Am)]'), ['Em', 'Am']);
      expect(extractChords('[Em(Am)]'), ['Em', 'Am']);
      expect(extractChords('[Em-(Am)]'), ['Em', 'Am']);
      expect(extractChords('[Em- Am]'), ['Em', 'Am']);
      expect(extractChords('[Cm7(b5)-Am]'), ['Cm7(b5)', 'Am']);
      expect(extractChords('[Em(Cm7(b5))]'), ['Em', 'Cm7(b5)']);
      expect(extractChords('[C-5-G]'), ['C-5', 'G']);
      expect(extractChords('[C7(b5,b9)-Am]'), ['C7(b5,b9)', 'Am']);
      expect(extractChords('[Am-G/B-C]'), ['Am', 'G/B', 'C']);

      final jpLyrics = const LyricsExtractor().parseLyrics('[Ei-ha-Ni]');
      final jpUnknowns = ChordParser(
        ChordsNotation.japanese,
      ).parseAndFillChords(jpLyrics);
      expect(jpUnknowns, isEmpty);
      expect(
        const UniqueChordsFinder().findUniqueChordNamesInLyrics(jpLyrics),
        {'Ei-ha', 'Ni'},
      );
    });

    test('parses dashed chord progressions and parentheses', () {
      final lyrics = const LyricsExtractor().parseLyrics(
        '[Dmaj7-D D-Dsus4-Dsus2]',
      );
      final unknowns = ChordParser(ChordsNotation.english).parseAndFillChords(
        lyrics,
      );
      expect(unknowns, isEmpty);
      final fragments = lyrics.lines.first.fragments.first.chordFragments;
      expect(fragments.length, 9);
      expect(fragments[0].singleChord, Chord(noteIndex: 2, suffix: 'maj7'));
      expect(fragments[6].singleChord, Chord(noteIndex: 2, suffix: 'sus4'));
      expect(fragments[8].singleChord, Chord(noteIndex: 2, suffix: 'sus2'));
    });

    test('parseGeneralChord and isWordAChord work accurately', () {
      final parser = ChordParser(ChordsNotation.english);
      final chord = parser.parseGeneralChord('Caug7');
      expect(chord?.baseChord.noteIndex, Note.c.noteIndex);
      expect(chord?.baseChord.suffix, 'aug7');
      expect(parser.isWordAChord('Am'), isTrue);
      expect(parser.isWordAChord('C/G'), isTrue);
      expect(parser.isWordAChord('hello'), isFalse);
    });

    test('parses Japanese sharp/flat chords and suffixed chords with delimiters', () {
      final japanese = ChordParser(ChordsNotation.japanese);
      final jpUnknowns = <String>{};
      final jpFragments = japanese.parseChordFragments(
        'Ei-ha Hen-ni Ei-ha/Ni (Hen-rom)',
        jpUnknowns,
      );
      expect(jpUnknowns, isEmpty);
      expect(jpFragments[0].type, ChordFragmentType.singleChord);
      expect(jpFragments[0].singleChord?.noteIndex, 1);
      expect(jpFragments[2].type, ChordFragmentType.singleChord);
      expect(jpFragments[2].singleChord?.noteIndex, 1);
      expect(jpFragments[4].type, ChordFragmentType.compoundChord);
      expect(jpFragments[4].compoundChord?.chord1.noteIndex, 1);
      expect(jpFragments[4].compoundChord?.chord2.noteIndex, 2);
      expect(japanese.parseGeneralChord('Ei-ha'), isA<Chord>());
      expect(japanese.parseGeneralChord('Ei-ha/Ni'), isA<CompoundChord>());

      final english = ChordParser(ChordsNotation.english);
      final engUnknowns = <String>{};
      final engFragments = english.parseChordFragments(
        'C6/9 Cm7(b5) C7(b5,b9) Cm7(b5)/G (Cm7(b5))',
        engUnknowns,
      );
      expect(engUnknowns, isEmpty);
      expect(
        engFragments
            .where((f) => f.type == ChordFragmentType.singleChord)
            .map((f) => f.text)
            .toList(),
        ['C6/9', 'Cm7(b5)', 'C7(b5,b9)', 'Cm7(b5)'],
      );
      final slash = engFragments.firstWhere(
        (f) => f.type == ChordFragmentType.compoundChord,
      );
      expect(slash.text, 'Cm7(b5)/G');
      expect(slash.compoundChord?.chord1.suffix, 'm7(b5)');
      expect(slash.compoundChord?.chord2.noteIndex, Note.g.noteIndex);
      expect(english.parseGeneralChord('C6/9'), isA<Chord>());
      expect(english.parseGeneralChord('Cm7(b5)'), isA<Chord>());
      expect(english.parseGeneralChord('C7(b5,b9)'), isA<Chord>());
      expect(english.parseGeneralChord('Cm7(b5)/G'), isA<CompoundChord>());
    });
  });

  group('LyricsExtractor', () {
    test('extracts regular text, chords, comments, and multiline brackets', () {
      final model = const LyricsExtractor().parseLyrics(
        '{capo 2}\n[C]Hello [Am]world\n[G\nD]',
      );
      expect(model.lines.length, 4);
      expect(model.lines[0].fragments.single.type, LyricsTextType.comment);
      expect(model.lines[0].fragments.single.text, 'capo 2');
      expect(model.lines[1].displayString(), '[C]Hello [Am]world');
      expect(model.lines[2].displayString(), '[G]');
      expect(model.lines[3].displayString(), '[D]');
    });
  });
}
