import 'package:flutter_test/flutter_test.dart';
import 'package:songbook/core/chords/chords.dart';
import 'package:songbook/core/models/enums.dart';

void main() {
  String quickTranspose(
    String input,
    ChordsNotation notation,
    int semitones, {
    ChordsNotation? targetNotation,
    bool forceSharps = false,
  }) {
    final lyrics = const LyricsExtractor().parseLyrics(input);
    ChordParser(notation).parseAndFillChords(lyrics);
    final transposed = const ChordsTransposer().transposeLyrics(
      lyrics,
      semitones,
    );
    final key = const KeyDetector().detectKey(transposed);
    ChordsRenderer(
      toNotation: targetNotation ?? notation,
      key: key,
      forceSharps: forceSharps,
    ).formatLyrics(transposed);
    return transposed.displayString();
  }

  group('ChordsTransposer', () {
    test('0, +12, -12 transposition preserves chords', () {
      const input = 'a b c d [e f G Ab B C]';
      expect(quickTranspose(input, ChordsNotation.german, 0), input);
      expect(quickTranspose(input, ChordsNotation.german, 12), input);
      expect(quickTranspose(input, ChordsNotation.german, -12), input);
    });

    test('transposes German +1 and -1 with key-aware enharmonics', () {
      expect(
        quickTranspose('a b [e f G Ab B C]', ChordsNotation.german, 1),
        'a b [f f# G# A H C#]',
      );
      expect(
        quickTranspose('a b [f f# G# A H C#]', ChordsNotation.german, -1),
        'a b [e f G Ab B C]',
      );
    });

    test('transposes German to English and German-is accurately', () {
      expect(
        quickTranspose(
          'a b [e f G Ab B C]',
          ChordsNotation.german,
          0,
          targetNotation: ChordsNotation.english,
        ),
        'a b [Em Fm G Ab Bb C]',
      );
      expect(
        quickTranspose(
          'a b [e f G Ab B C]',
          ChordsNotation.german,
          1,
          targetNotation: ChordsNotation.english,
        ),
        'a b [Fm F#m G# A B C#]',
      );
      expect(
        quickTranspose('a b [e f G7 G# B H]', ChordsNotation.germanIs, 0),
        'a b [e f G7 As B H]',
      );
      expect(
        quickTranspose('a b [e f G7 G# B H]', ChordsNotation.germanIs, 1),
        'a b [f fis Gis7 A H C]',
      );
    });

    test('handles parentheses, slash chords, newlines, and unknown chords', () {
      expect(quickTranspose('[(C-h)]', ChordsNotation.german, 2), '[(D-c#)]');
      expect(
        quickTranspose('[a-F-C\na-C/G]', ChordsNotation.german, 2),
        '[h-G-D]\n[h-D/A]',
      );
      expect(
        quickTranspose('[a\nF\n]', ChordsNotation.german, 2),
        '[h]\n[G]',
      );
      expect(
        quickTranspose('[not_a_chord]', ChordsNotation.german, 4),
        '[not_a_chord]',
      );
      expect(quickTranspose('[a]', ChordsNotation.german, 1), '[b]');
      expect(quickTranspose('[A]', ChordsNotation.german, 1), '[B]');
      expect(quickTranspose('[A]', ChordsNotation.german, 2), '[H]');
      expect(quickTranspose('[A]', ChordsNotation.german, 4), '[Db]');
    });

    test('forceSharps converts flats to sharps while keeping German B', () {
      expect(
        quickTranspose(
          '[Bb Eb Ab]',
          ChordsNotation.english,
          0,
          forceSharps: true,
        ),
        '[A# D# G#]',
      );
      expect(
        quickTranspose(
          '[B Eb Ab]',
          ChordsNotation.german,
          0,
          forceSharps: true,
        ),
        '[B D# G#]',
      );
    });
  });

  group('KeyDetector', () {
    MajorKey detect(String input) {
      final lyrics = const LyricsExtractor().parseLyrics(input);
      ChordParser(ChordsNotation.english).parseAndFillChords(lyrics);
      return const KeyDetector().detectKey(lyrics);
    }

    test('detects major and relative minor keys accurately', () {
      expect(detect('dupa [Am F C7/G# G]\n[F] next [Am]verse [G]'), MajorKey.cMajor);
      expect(detect('[F# E D G]'), MajorKey.gMajor);
      expect(detect('[E D A]'), MajorKey.aMajor);
      expect(detect('[D E F#m]'), MajorKey.aMajor);
      expect(detect('[F#m E D A]'), MajorKey.aMajor);
      expect(detect('[Dm C Bb F]'), MajorKey.fMajor);
      expect(detect('[Dm C Bb F Eb]'), MajorKey.bFlatMajor);
      expect(detect('[G D C G]'), MajorKey.gMajor);
      expect(
        detect('[C C# D D# E F F# G G# A Bb B]'),
        MajorKey.cMajor,
      );
    });
  });

  group('ChordsNotationConverter', () {
    test('converts between German, German-is, English, Dutch, Japanese, and Solfege', () {
      const g2e = ChordsNotationConverter(
        fromNotation: ChordsNotation.german,
        toNotation: ChordsNotation.english,
      );
      const e2g = ChordsNotationConverter(
        fromNotation: ChordsNotation.english,
        toNotation: ChordsNotation.german,
      );

      const german = 'lyrics [a b B Asus4 d7 f# g#7 C-G7-a a/G]\n[h H H7]';
      const english = 'lyrics [Am Bbm Bb Asus4 Dm7 F#m G#m7 C-G7-Am Am/G]\n[Bm B B7]';
      expect(g2e.convertLyrics(german), english);
      expect(e2g.convertLyrics(english), german);

      expect(
        g2e.convertLyrics('[unknown a dupa h Dsus2]'),
        '[unknown Am dupa Bm Dsus2]',
      );
      expect(
        e2g.convertChordFragments('G#m', originalModifiers: true),
        'g#',
      );
      expect(
        e2g.convertChordFragments('G#m', originalModifiers: false),
        'ab',
      );
      expect(
        e2g.convertChordFragments('G#m/A', originalModifiers: true),
        'g#/A',
      );
      expect(e2g.convertLyrics('[C/B]'), '[C/H]');

      const e2solfege = ChordsNotationConverter(
        fromNotation: ChordsNotation.english,
        toNotation: ChordsNotation.solfege,
      );
      expect(e2solfege.convertLyrics('[C Am F G]'), '[Do Lam Fa Sol]');

      const e2dutch = ChordsNotationConverter(
        fromNotation: ChordsNotation.english,
        toNotation: ChordsNotation.dutch,
      );
      expect(
        e2dutch.convertLyrics('[Bb F#m]', originalModifiers: true),
        '[Bes Fism]',
      );
      expect(e2dutch.convertLyrics('[Bb F]'), '[Bes F]');
    });

    test('indexToNote returns B (not Cb) for note index 11 in F# major unless flat forced', () {
      expect(indexToNote(11, key: MajorKey.fSharpMajor), Note.b);
      expect(
        indexToNote(
          11,
          key: MajorKey.fSharpMajor,
          forceModifier: NoteModifier.flat,
        ),
        Note.cFlat,
      );
      expect(
        quickTranspose('[F# G#m A#m B C#]', ChordsNotation.english, 0),
        '[F# G#m A#m B C#]',
      );
    });
  });
}
