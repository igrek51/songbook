import 'package:flutter_test/flutter_test.dart';
import 'package:songbook/core/chords/chords.dart';
import 'package:songbook/core/models/models.dart';

void main() {
  const german = ChordsEditorTransformer(chordsNotation: ChordsNotation.german);
  const english = ChordsEditorTransformer(
    chordsNotation: ChordsNotation.english,
  );

  group('AlignMisplacedChordsTest', () {
    test('aligns single misplaced chords inside words', () {
      const input =
          'i[a]nvalid in[G]valid invali[E]d\n'
          '[F]valid [C]valid [C#]valid';
      expect(
        german.alignMisplacedChords(input),
        '[a]invalid [G]invalid [E]invalid\n'
        '[F]valid [C]valid [C#]valid',
      );
    });

    test('aligns multiple chords in one word iteratively', () {
      final step1 = german.alignMisplacedChords('many[a]many[F]many');
      expect(step1, '[a]manymany[F]many');
      final step2 = german.alignMisplacedChords(step1);
      expect(step2, '[a][F]manymanymany');
    });
  });

  group('ChordsMarkingTest', () {
    test('detects unmarked chords from right to left', () {
      const input =
          'F    G\n'
          'word work Csus4 D\n'
          'a is a e\n'
          'a is a [e]';
      final (out, count) = german.detectChords(input);
      expect(
        out,
        '[F]    [G]\n'
        'word work [Csus4] [D]\n'
        'a is [a] [e]\n'
        'a is a [e]',
      );
      expect(count, 6);
    });

    test('detects chords while keeping indentation', () {
      const input =
          'F    Gsus4 a   \n'
          'word work  work';
      final (out, _) = german.detectChords(input, keepIndentation: true);
      expect(
        out,
        '[F]  [Gsus4][a] \n'
        'word work  work',
      );
    });

    test('detects complex compound chords', () {
      final (out, _) = german.detectChords('Asus4-C(G)-F/G E');
      expect(out, '[Asus4-C(G)-F/G] [E]');
    });
  });

  group('DetectChordsMoveInlineTest', () {
    test('detectAndMoveChordsAboveToInline merges chords cleanly', () {
      const input =
          'F    Cmaj7 Dsus4   a   B C\n'
          'word workk work inside-a-word\n'
          '[a]\n'
          'already marked\n'
          'a\n'
          'already chords [a]';
      expect(
        german.detectAndMoveChordsAboveToInline(input),
        '[F]word [Cmaj7]workk [Dsus4]work ins[a]ide-[B]a-[C]word\n'
        '[a]already marked\n'
        '[a]\n'
        'already chords [a]',
      );
    });

    test('improveUnalignedChords fixes 1-char word-start shift', () {
      const input =
          ' F   Cmaj7   Dsus4 G\n'
          'This is the world  world';
      expect(
        german.detectAndMoveChordsAboveToInline(input),
        '[F]This [Cmaj7]is the [Dsus4]world  [G]world',
      );
    });

    test('doubledLinesWithChords keeps pure chord lines intact', () {
      const input =
          'e D a\n'
          'e D a\n'
          '[e D a] [e D a]\n'
          '[e D a]';
      expect(
        german.detectAndMoveChordsAboveToInline(input),
        '[e] [D] [a]\n'
        '[e] [D] [a]\n'
        '[e D a] [e D a]\n'
        '[e D a]',
      );
    });

    test('markedAndUnmarked handles mixed sections', () {
      const input =
          'F    Cmaj7 Dsus4\n'
          'word workk work\n'
          '[a] [h]  [C]\n'
          'alr ady  marked';
      expect(
        german.detectAndMoveChordsAboveToInline(input),
        '[F]word [Cmaj7]workk [Dsus4]work\n'
        '[a]alr [h]ady  [C]marked',
      );
    });
  });

  group('LyricsReformatTest', () {
    test('joins adjacent brackets and collapses word spaces', () {
      const input = 'foo   [a] [F][C]  bar   ';
      const expected = 'foo [a F C] bar';
      expect(german.reformatAndTrim(input), expected);
      expect(german.reformatAndTrim(expected), expected);
    });

    test('pads chords stuck to the end of words', () {
      const input =
          'bar[a]\n'
          'foo[C] bar[a]\n'
          '[B]in-[F]words [G]\n'
          'end[a]';
      const expected =
          'bar [a]\n'
          'foo [C] bar [a]\n'
          '[B]in-[F]words [G]\n'
          'end [a]';
      expect(german.reformatAndTrim(input), expected);
      expect(german.reformatAndTrim(expected), expected);
    });

    test('preserves double spaces inside chords and preserves tab blocks', () {
      const input =
          '[a F  C G]\n'
          '[a F   C G]\n'
          'words  words\n'
          '{section:tab}\n'
          'e|---3---0---|\n'
          '{/section}';
      const expected =
          '[a F  C G]\n'
          '[a F  C G]\n'
          'words words\n'
          '{section:tab}\n'
          'e|---3---0---|\n'
          '{/section}';
      expect(german.reformatAndTrim(input), expected);
    });
  });

  group('MoveChordsFromAboveInlineTest & MoveChordsFromAboveRightTest', () {
    test('moveChordsAboveToInline handles single, double, inside-word, and long chords', () {
      expect(
        german.moveChordsAboveToInline(
          '[a]   [F]\nfirst line\n[C]    [G]\nsecond line',
        ),
        '[a]first [F]line\n[C]second [G]line',
      );
      expect(
        german.moveChordsAboveToInline('[a F]\nfirst line'),
        '[a F]first line',
      );
      expect(
        german.moveChordsAboveToInline('    [a] [F]\nveryLongWord'),
        'very[a]Long[F]Word',
      );
      expect(
        german.moveChordsAboveToInline('  [C]  [a] [F]\ns ort'),
        's [C]ort  [a]    [F]',
      );
      expect(
        german.removeDoubleEmptyLines('\nabc\n   \ndef\n\n\nghi\n'),
        '\nabc\ndef\n\nghi\n',
      );
    });

    test('moveChordsAboveToRight appends chord line to lyric line', () {
      expect(
        german.moveChordsAboveToRight(
          '[a F]\nfirst line\n[C G]\nsecond line',
        ),
        'first line [a F]\nsecond line [C G]',
      );
      expect(
        german.moveChordsAboveToRight('[a]inlined[F]\nfirst line'),
        '[a]inlined[F]\nfirst line',
      );
      expect(
        german.moveChordsAboveToRight('[a] [F C]\nfirst line'),
        'first line [a] [F C]',
      );
    });
  });

  group('RemoveBracketsTest, SelectNextLineTest & Extra Tools', () {
    test('removeBracketsContent and unmarkChords', () {
      const input = '[Chorus]\ntext\nand [Solo] more\n1[a\nb]2';
      expect(german.removeBracketsContent(input), '\ntext\nand  more\n12');
      expect(german.unmarkChords(input), 'Chorus\ntext\nand Solo more\n1a\nb2');
    });

    test('selectNextLine expands line selection cleanly', () {
      final s1 = german.selectNextLine(
        const EditorBufferState(text: 'line\nnext', selectionStart: 2, selectionEnd: 2),
      );
      expect((s1.selectionStart, s1.selectionEnd), (0, 5));
      final s2 = german.selectNextLine(s1);
      expect((s2.selectionStart, s2.selectionEnd), (0, 9));

      final s3 = german.selectNextLine(
        const EditorBufferState(text: '\nab\ncd\nef', selectionStart: 1, selectionEnd: 4),
      );
      expect((s3.selectionStart, s3.selectionEnd), (1, 7));
    });

    test('wrapChord, chordsFisToSharp, transposeLyrics, quietValidate, and undo/redo', () {
      final wrapped = english.wrapChord(
        const EditorBufferState(text: 'Am', selectionStart: 0, selectionEnd: 2),
      );
      expect(wrapped.text, '[Am]');

      expect(german.chordsFisToSharp('[Fis] [cis]'), '[F#] [c#]');
      expect(english.transposeLyrics('[C]Hello [G]world', 2), '[D]Hello [A]world');

      expect(english.quietValidate('[C]Hello [G]world'), isNull);
      expect(english.quietValidate('[C Hello'), isNotNull);
      expect(english.quietValidate('[NotAChord]Hello'), isNotNull);

      final history = EditorUndoHistory();
      const st1 = EditorBufferState(text: 'v1');
      const st2 = EditorBufferState(text: 'v2');
      history.push(st1);
      expect(history.undo(st2)?.text, 'v1');
      expect(history.redo(st1)?.text, 'v2');
    });
  });

  group('SongTextCodec & AiChordHelper', () {
    test('round-trips extended .txt metadata headers and tab blocks', () {
      final song = CustomSong(
        id: 'c-1',
        title: 'Every Breath You Take',
        artist: 'The Police',
        folder: 'Classics',
        chordsNotation: ChordsNotation.english,
        key: 'G',
        language: 'en',
        content:
            '[G]Every breath you take\n'
            '{section:tab}\n'
            'e|--3--3--|\n'
            '{/section}',
        metadata: const {
          'tempo_bpm': 117,
          'metre': '4/4',
          'strumming_pattern': 'D - DU - UDU',
          'capo': 1,
          'comment': 'Palm muted',
        },
      );

      final exported = SongTextCodec.exportSongText(song);
      expect(exported, contains('{title: Every Breath You Take}'));
      expect(exported, contains('{tempo_bpm: 117}'));
      expect(exported, contains('{strumming_pattern: D - DU - UDU}'));
      expect(exported, contains('{folder: Classics}'));

      final reimported = SongTextCodec.importSongText(exported, id: 'c-2');
      expect(reimported.title, song.title);
      expect(reimported.artist, song.artist);
      expect(reimported.folder, 'Classics');
      expect(reimported.key, 'G');
      expect(reimported.tempoBpm, 117);
      expect(reimported.metre, '4/4');
      expect(reimported.strummingPattern, 'D - DU - UDU');
      expect(reimported.language, 'en');
      expect(reimported.metadata['capo'], 1);
      expect(reimported.content, song.content);

      final bulkJson = SongTextCodec.exportBulkJson([song]);
      final parsedBulk = SongTextCodec.importBulkJson(bulkJson);
      expect(parsedBulk.single.title, song.title);
    });

    test('AiChordHelper builds prompt and sanitizes markdown-fenced LLM output', () {
      final prompt = AiChordHelper.buildPrompt(
        title: 'Every Breath You Take',
        artist: 'The Police',
        rawInput: 'G\nEvery breath you take',
        notation: ChordsNotation.english,
      );
      expect(prompt, contains('Every Breath You Take'));
      expect(prompt, contains('The Police'));
      expect(prompt, contains("Oh can't you [C]see, you belong to [G]me"));

      final res = AiChordHelper.sanitizeAndValidate(
        '```text\n[G]Every breath you take [Em][C]\n```',
        notation: ChordsNotation.english,
      );
      expect(res.formatted, '[G]Every breath you take [Em C]');
      expect(res.validationWarning, isNull);
    });
  });
}
