import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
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
      expect(english.quietValidate('[Cm7(b5)]Hello [C6/9 C7(b5,b9)]'), isNull);
      expect(english.quietValidate('[C Hello'), isNotNull);
      expect(english.quietValidate('[NotAChord]Hello'), isNotNull);

      const japanese = ChordsEditorTransformer(
        chordsNotation: ChordsNotation.japanese,
      );
      expect(japanese.quietValidate('[Ei-ha]Hello [Hen-ni/Ni]'), isNull);

      final history = EditorUndoHistory();
      const st1 = EditorBufferState(text: 'v1');
      const st2 = EditorBufferState(text: 'v2');
      history.push(st1);
      expect(history.undo(st2)?.text, 'v1');
      expect(history.redo(st1)?.text, 'v2');
    });

    test('reversed selection does not throw in duplicateSelection, addChordSplitter, insertTabSection, selectNextLine', () {
      const reversed = EditorBufferState(
        text: 'line one\nline two\nline three',
        selectionStart: 12,
        selectionEnd: 5,
      );

      final dup = english.duplicateSelection(reversed);
      expect(dup.text, 'line one\nlinone\nline two\nline three');

      final split = english.addChordSplitter(reversed);
      expect(split.text, 'line [e two\nline three');

      final tab = english.insertTabSection(reversed);
      expect(tab.text, contains('{section:tab}'));
      expect(tab.text, contains('{/section}'));

      final sel = english.selectNextLine(reversed);
      expect(sel.selectionStart, 0);
      expect(sel.selectionEnd, 18);
    });

    test('deleteSelectionOrLine deletes selected range or current line cleanly', () {
      // Deletes selected text when non-empty.
      final delSel = english.deleteSelectionOrLine(
        const EditorBufferState(
          text: 'Hello [Am]world',
          selectionStart: 6,
          selectionEnd: 10,
        ),
      );
      expect(delSel.text, 'Hello world');
      expect((delSel.selectionStart, delSel.selectionEnd), (6, 6));

      // Deletes first line including newline when collapsed.
      final delFirst = english.deleteSelectionOrLine(
        const EditorBufferState(
          text: 'Line 1\nLine 2\nLine 3',
          selectionStart: 2,
          selectionEnd: 2,
        ),
      );
      expect(delFirst.text, 'Line 2\nLine 3');
      expect((delFirst.selectionStart, delFirst.selectionEnd), (0, 0));

      // Deletes last line along with preceding newline when no trailing newline.
      final delLast = english.deleteSelectionOrLine(
        const EditorBufferState(
          text: 'Line 1\nLine 2',
          selectionStart: 9,
          selectionEnd: 9,
        ),
      );
      expect(delLast.text, 'Line 1');
      expect((delLast.selectionStart, delLast.selectionEnd), (6, 6));

      // Deletes single line to empty string.
      final delSingle = english.deleteSelectionOrLine(
        const EditorBufferState(
          text: 'Only line',
          selectionStart: 3,
          selectionEnd: 3,
        ),
      );
      expect(delSingle.text, '');
      expect((delSingle.selectionStart, delSingle.selectionEnd), (0, 0));
    });

    test('detectChordsAboveLyrics flags bracketed and unmarked chords-above while avoiding false positives', () {
      // 1. Bracketed chords above lyrics -> flagged.
      final bracketed = english.detectChordsAboveLyrics(
        '[G]      [Em]\nEvery breath you take\n[C]      [D]\nEvery move you make',
      );
      expect(bracketed.isChordsAbove, isTrue);
      expect(bracketed.hasBracketedPairs, isTrue);
      expect(bracketed.hasUnmarkedPairs, isFalse);

      // 2. Compact bracketed chord lines above lyrics -> flagged.
      final compactBracketed = english.detectChordsAboveLyrics(
        '[G Em]\nEvery breath you take\n[C D]\nEvery move you make',
      );
      expect(compactBracketed.isChordsAbove, isTrue);

      // 3. Unmarked chords above lyrics -> flagged.
      final unmarked = english.detectChordsAboveLyrics(
        'G        Em\nEvery breath you take\nC        D\nEvery move you make',
      );
      expect(unmarked.isChordsAbove, isTrue);
      expect(unmarked.hasUnmarkedPairs, isTrue);

      // 4. Legitimate inline song with intro chord line -> NOT flagged.
      final validInline = english.detectChordsAboveLyrics(
        '[Am F C G]\n[Am F C G]\n\n[Am]First verse line [F]here\n[C]Second verse line [G]now',
      );
      expect(validInline.isChordsAbove, isFalse);

      // 5. Stanza chord progression header above 4-line plain verses (25% coverage) -> NOT flagged.
      final stanzaHeader = english.detectChordsAboveLyrics(
        '[Am F C G]\nLine one of the verse\nLine two of the verse\nLine three of the verse\nLine four of the verse\n\n'
        '[Am F C G]\nNext verse line one\nNext verse line two\nNext verse line three\nNext verse line four',
      );
      expect(stanzaHeader.isChordsAbove, isFalse);

      // 6. Instrumental progression with repeat cues -> NOT flagged.
      final instrumental = english.detectChordsAboveLyrics(
        '[Am F C G]\n(x2)\n[Dm G C Am]\n(x4)',
      );
      expect(instrumental.isChordsAbove, isFalse);

      // 7. Chords inside {section:tab} are ignored.
      final tabOnly = english.detectChordsAboveLyrics(
        '{section:tab}\nG Em\nEvery breath you take\nC D\nEvery move you make\n{/section}',
      );
      expect(tabOnly.isChordsAbove, isFalse);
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
        language: 'en',
        content:
            '[G]Every breath you take\n'
            '{section:tab}\n'
            'e|--3--3--|\n'
            '{/section}',
        metadata: const {
          'key': 7,
          'capo': 2,
          'tempo_bpm': 117,
          'metre': '4/4',
          'strumming_pattern': 'D - DU - UDU',
          'comment': 'Palm muted',
        },
      );

      final exported = SongTextCodec.exportSongText(song);
      expect(exported, contains('{title: Every Breath You Take}'));
      expect(exported, contains('{key: 7}'));
      expect(exported, contains('{capo: 2}'));
      expect(exported, contains('{tempo_bpm: 117}'));
      expect(exported, contains('{strumming_pattern: D - DU - UDU}'));
      expect(exported, contains('{folder: Classics}'));

      final reimported = SongTextCodec.importSongText(exported, id: 'c-2');
      expect(reimported.title, song.title);
      expect(reimported.artist, song.artist);
      expect(reimported.folder, 'Classics');
      expect(reimported.key, 7);
      expect(reimported.capo, 2);
      expect(reimported.tempoBpm, 117);
      expect(reimported.metre, '4/4');
      expect(reimported.strummingPattern, 'D - DU - UDU');
      expect(reimported.language, 'en');
      expect(reimported.content, song.content);

      // Named {key: Am} parses into integer tonic 0 (C / Am) and {capo: 3} parses into 3.
      final withNamedDirectives = SongTextCodec.importSongText(
        '{title: Legacy Song}\n{key: Am}\n{capo: 3}\n\n[Am]Hello world\n',
        id: 'c-legacy',
      );
      expect(withNamedDirectives.title, 'Legacy Song');
      expect(withNamedDirectives.key, 0);
      expect(withNamedDirectives.capo, 3);
      expect(withNamedDirectives.content, '[Am]Hello world');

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

    test('AiChordHelper builds unified composer prompt (skipping draft section when empty, including draft to fix when non-empty)', () {
      // 1. Empty lyrics -> composes from scratch and omits the draft section.
      final fromScratch = AiChordHelper.buildPrompt(
        title: 'Zegarek',
        artist: 'Test Band',
        rawInput: '   ',
        notation: ChordsNotation.english,
      );
      expect(fromScratch, contains('Song: Zegarek'));
      expect(fromScratch, contains('Artist: Test Band'));
      expect(fromScratch, isNot(contains('Ultimate Guitar')));
      expect(fromScratch, isNot(contains('spiewnik.wywrota.pl')));
      expect(fromScratch, contains("Oh can't you [C]see, you belong to [G]me"));
      expect(fromScratch, contains('ze[Am]garek'));
      expect(fromScratch, contains('("never [G]gonna", NEVER "never[G] gonna")'));
      expect(fromScratch, isNot(contains('bez [G]gumy')));
      expect(fromScratch, contains('[Verse]'));
      expect(
        fromScratch,
        contains('https://igrek51.github.io/songbook/chord-format/'),
      );
      expect(
        fromScratch,
        contains('https://igrek51.github.io/songbook/chord-notations/'),
      );
      expect(fromScratch, isNot(contains('Current lyrics / draft')));

      // 2. Non-empty lyrics -> includes current draft and instructs to fix/complete lyrics & chords.
      final withDraft = AiChordHelper.buildPrompt(
        title: 'Every Breath You Take',
        artist: 'The Police',
        rawInput: 'G\nEvery breath you take',
        notation: ChordsNotation.english,
      );
      expect(withDraft, contains('Every Breath You Take'));
      expect(withDraft, contains('The Police'));
      expect(withDraft, isNot(contains('Ultimate Guitar')));
      expect(withDraft, isNot(contains('spiewnik.wywrota.pl')));
      expect(withDraft, contains('Current lyrics / draft to fix and format:'));
      expect(
        withDraft,
        contains('https://igrek51.github.io/songbook/chord-format/'),
      );
      expect(
        withDraft,
        contains('https://igrek51.github.io/songbook/chord-notations/'),
      );
      expect(withDraft, contains('Every breath you take'));
      expect(withDraft, contains('fix typos or missing verses'));
    });

    test('AiChordHelper.sanitizeAndValidate strips preamble, section headers, fixes trailing-word chords, and converts chords-above', () {
      const messy = '''
Here is the song in Songbook format:
```text
[Verse 1]
We are never[G] gonna give you up
[Chorus]
Oh can't you [C]see, you belong to [G]me
[Zwrotka 2]
[F]Na ze[Am]garek patrzę
```
Hope this helps!
''';
      final cleaned = AiChordHelper.sanitizeAndValidate(
        messy,
        notation: ChordsNotation.english,
      );
      expect(cleaned.validationWarning, isNull);
      expect(cleaned.formatted, isNot(contains('[Verse 1]')));
      expect(cleaned.formatted, isNot(contains('[Chorus]')));
      expect(cleaned.formatted, isNot(contains('[Zwrotka 2]')));
      expect(cleaned.formatted, isNot(contains('Here is the song')));
      expect(cleaned.formatted, isNot(contains('Hope this helps')));
      // Fixes trailing-word chord (`never[G] gonna` -> `never [G]gonna`) while preserving `ze[Am]garek`!
      expect(cleaned.formatted, contains('never [G]gonna'));
      expect(cleaned.formatted, contains('ze[Am]garek'));

      // Auto-converts chords-above-lyrics fallback if the AI ignored inline rule.
      const aboveInput = 'C              G\nOh cant you see, you belong to me';
      final converted = AiChordHelper.sanitizeAndValidate(
        aboveInput,
        notation: ChordsNotation.english,
      );
      expect(converted.validationWarning, isNull);
      expect(converted.formatted, contains('[C]'));
      expect(converted.formatted, contains('[G]'));
      expect(converted.formatted.split('\n'), hasLength(1));
    });

    test('AiChordHelper supports extra instructions in Compose prompt and builds surgical Edit prompt', () {
      final composePrompt = AiChordHelper.buildPrompt(
        title: 'Zegarek',
        artist: 'Test Band',
        extraInstructions: 'Keep it in Am with easy chords',
        notation: ChordsNotation.english,
      );
      expect(composePrompt, contains('Additional instructions:'));
      expect(composePrompt, contains('Keep it in Am with easy chords'));
      expect(composePrompt, contains(AiChordHelper.chordFormatDocsUrl));
      expect(composePrompt, contains(AiChordHelper.chordNotationsDocsUrl));

      final editPrompt = AiChordHelper.buildCustomEditPrompt(
        currentContent: '[Am]Zolty jesienny lisc',
        instruction: 'Fix Polish diacritics only',
        title: 'Test',
        artist: 'Author',
        notation: ChordsNotation.english,
      );
      expect(editPrompt, contains('Requested change:'));
      expect(editPrompt, contains('Fix Polish diacritics only'));
      expect(editPrompt, contains('ONLY the requested change'));
      expect(editPrompt, contains('[Am]Zolty jesienny lisc'));
      expect(editPrompt, contains(AiChordHelper.chordFormatDocsUrl));
      expect(editPrompt, contains(AiChordHelper.chordNotationsDocsUrl));
    });

    test('exportSongText sanitizes CR/LF and closing braces in single-line directives', () {
      final song = CustomSong(
        id: 'c-bad',
        title: 'Title}\n{key: Evil',
        artist: 'Artist\r\nLine2}',
        folder: 'My}Folder\nName',
        metadata: const {'comment': 'Line1\nLine2}End'},
        content: '[C]Lyrics body',
        chordsNotation: ChordsNotation.english,
      );

      final exported = SongTextCodec.exportSongText(song);
      final headerSection = exported.split('\n\n').first;
      for (final line in headerSection.split('\n')) {
        expect(line.startsWith('{'), isTrue);
        expect(line.endsWith('}'), isTrue);
        expect(line.indexOf('}'), line.length - 1);
      }

      final reimported = SongTextCodec.importSongText(exported, id: 'c-re');
      expect(reimported.title, 'Title {key: Evil');
      expect(reimported.artist, 'Artist Line2');
      expect(reimported.folder, 'MyFolder Name');
      expect(reimported.comment, 'Line1 Line2End');
      expect(reimported.content, '[C]Lyrics body');
    });

    test('importSongsZip enforces max entries and max per-entry size limits', () {
      // Exceed max entries (2001).
      final manyArchive = Archive();
      for (var i = 0; i <= SongTextCodec.maxZipEntries; i++) {
        final bytes = utf8.encode('[C]Song $i');
        manyArchive.addFile(ArchiveFile('song_$i.txt', bytes.length, bytes));
      }
      final manyZip = Uint8List.fromList(ZipEncoder().encode(manyArchive));
      expect(
        () => SongTextCodec.importSongsZip(manyZip, idGenerator: () => 'id'),
        throwsFormatException,
      );

      // Exceed max single entry size (> 1 MB).
      final bigArchive = Archive();
      final bigBytes = Uint8List(SongTextCodec.maxZipEntryBytes + 1)
        ..fillRange(0, SongTextCodec.maxZipEntryBytes + 1, 0x41);
      bigArchive.addFile(ArchiveFile('huge.txt', bigBytes.length, bigBytes));
      final bigZip = Uint8List.fromList(ZipEncoder().encode(bigArchive));
      expect(
        () => SongTextCodec.importSongsZip(bigZip, idGenerator: () => 'id'),
        throwsFormatException,
      );
    });

    test('decodeUtf8WithWarning flags invalid UTF-8 and importSongsZip lists affected files', () {
      final valid = SongTextCodec.decodeUtf8WithWarning(
        utf8.encode('Zażółć gęślą jaźń [C]'),
      );
      expect(valid.hadInvalidUtf8, isFalse);
      expect(valid.text, 'Zażółć gęślą jaźń [C]');

      final invalidBytes = <int>[0x5B, 0x43, 0x5D, 0x41, 0xB3, 0x42]; // "[C]A\xB3B"
      final invalid = SongTextCodec.decodeUtf8WithWarning(invalidBytes);
      expect(invalid.hadInvalidUtf8, isTrue);
      expect(invalid.text, contains('\uFFFD'));

      final archive = Archive();
      final okBytes = utf8.encode('[G]Valid Polish: łódź');
      archive.addFile(ArchiveFile('Good - Song.txt', okBytes.length, okBytes));
      archive.addFile(
        ArchiveFile('Legacy - Broken.txt', invalidBytes.length, invalidBytes),
      );
      final zipBytes = Uint8List.fromList(ZipEncoder().encode(archive));
      final invalidFiles = <String>[];
      var nextId = 0;
      final songs = SongTextCodec.importSongsZip(
        zipBytes,
        idGenerator: () => 'id-${++nextId}',
        invalidUtf8Files: invalidFiles,
      );
      expect(songs.length, 2);
      expect(invalidFiles, ['Legacy - Broken.txt']);
    });
  });
}
