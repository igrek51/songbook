import 'package:flutter_test/flutter_test.dart';
import 'package:songbook/core/chords/chords.dart';
import 'package:songbook/core/models/enums.dart';

void main() {
  const measurer = MonospaceTextMeasurer(unitWidth: 1.0);

  test('parses mixed chords/lyrics with {section:tab} and ignores transposition inside tabs', () {
    const content = '''
[Em]So, so you think you can [G]tell
{section:tab}
e|------3--3----3--3--|
B|------3--3----3--3--|
G|--0---0--0----0--0--|
  D|--0h2---2----2------|
{/section}
Heaven from [Am]hell
''';

    final result = const LyricsPipeline().process(
      content: content,
      sourceNotation: ChordsNotation.english,
      targetNotation: ChordsNotation.english,
      displayStyle: ChordsDisplayStyle.chordsAbove,
      screenWRelative: 14.0,
      measurer: measurer,
      transposition: 2,
    );

    expect(result.unknownChords, isEmpty);
    expect(result.uniqueChordNames, {'F#m', 'A', 'Bm'});

    final tabLines = result.arranged.lines.where((l) => l.isTab).toList();
    expect(tabLines.length, 4);
    // Wide tab lines MUST NOT soft-wrap even on narrow screenWRelative=14.0!
    expect(tabLines[0].fragments.single.text, 'e|------3--3----3--3--|');
    expect(tabLines[0].fragments.single.width, 23.0);
    // Leading indentation inside tab block is preserved.
    expect(tabLines[3].fragments.single.text, '  D|--0h2---2----2------|');
    // No lineWrapper characters inside tab lines.
    expect(
      tabLines.every(
        (l) => l.fragments.every((f) => f.type == LyricsTextType.tab),
      ),
      isTrue,
    );

    // Non-tab lyric lines still wrap cleanly on screenWRelative=14.0.
    final nonTabLines = result.arranged.lines.where((l) => !l.isTab).toList();
    expect(
      nonTabLines.any(
        (l) => l.fragments.any((f) => f.type == LyricsTextType.lineWrapper),
      ),
      isTrue,
    );
  });

  test('supports ChordPro {start_of_tab}/{sot} aliases and separate metadata.tabs', () {
    const content = '''
[C]Verse line
{sot}
e|--0--1--3--|
{eot}
''';

    final result = const LyricsPipeline().process(
      content: content,
      separateTabs: 'E|--3--2--0--|',
      sourceNotation: ChordsNotation.english,
      targetNotation: ChordsNotation.english,
      displayStyle: ChordsDisplayStyle.chordsInline,
      screenWRelative: 10.0,
      measurer: measurer,
    );

    final tabTexts = result.arranged.lines
        .where((l) => l.isTab)
        .map((l) => l.fragments.single.text)
        .toList();
    expect(tabTexts, ['e|--0--1--3--|', 'E|--3--2--0--|']);
  });

  test('LyricsOnly display style hides tab sections', () {
    const content = '''
[C]Hello world
{section:tab}
e|--0--3--|
{/section}
''';

    final result = const LyricsPipeline().process(
      content: content,
      sourceNotation: ChordsNotation.english,
      targetNotation: ChordsNotation.english,
      displayStyle: ChordsDisplayStyle.lyricsOnly,
      screenWRelative: 40.0,
      measurer: measurer,
    );

    expect(result.arranged.lines.where((l) => l.isTab), isEmpty);
    expect(result.arranged.displayString(), 'Hello world');
  });

  test('convertLyrics and transposeLyrics preserve {section:tab} markers', () {
    const content =
        '[Em]Intro line\n'
        '{section:tab}\n'
        'e|--0--2--3--|\n'
        'B|--0--0--0--|\n'
        '{/section}\n'
        '[G]Outro line';

    const converter = ChordsNotationConverter(
      fromNotation: ChordsNotation.english,
      toNotation: ChordsNotation.german,
    );
    final converted = converter.convertLyrics(content);
    expect(
      converted,
      '[e]Intro line\n'
      '{section:tab}\n'
      'e|--0--2--3--|\n'
      'B|--0--0--0--|\n'
      '{/section}\n'
      '[G]Outro line',
    );

    const editor = ChordsEditorTransformer(
      chordsNotation: ChordsNotation.english,
    );
    final transposed = editor.transposeLyrics(content, 2);
    expect(
      transposed,
      '[F#m]Intro line\n'
      '{section:tab}\n'
      'e|--0--2--3--|\n'
      'B|--0--0--0--|\n'
      '{/section}\n'
      '[A]Outro line',
    );
  });
}
