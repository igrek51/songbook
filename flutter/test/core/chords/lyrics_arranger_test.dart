import 'package:flutter_test/flutter_test.dart';
import 'package:songbook/core/chords/chords.dart';
import 'package:songbook/core/models/enums.dart';

void main() {
  const measurer = MonospaceTextMeasurer(unitWidth: 1.0);

  LyricsFragment text(String s) =>
      LyricsFragment.text(s, width: s.length.toDouble());
  LyricsFragment chord(String s) =>
      LyricsFragment.chords(s, width: s.length.toDouble());
  LyricsFragment wrapper(double screenW) => LyricsFragment(
    text: lineWrapperChar,
    type: LyricsTextType.lineWrapper,
    x: screenW - 1.0,
    width: 1.0,
  );

  test('ChordsInline preserves spacing and skips mid-word padding', () {
    final arranger = LyricsArranger(
      displayStyle: ChordsDisplayStyle.chordsInline,
      screenWRelative: 100.0,
      measurer: measurer,
    );
    final arranged = arranger.arrangeModel(
      LyricsModel(
        lines: [
          LyricsLine(fragments: [chord('A'), text('before. '), chord('B'), text(' after'), chord('H')]),
          LyricsLine(fragments: [text('middle'), chord('A'), text('word')]),
        ],
      ),
    );

    expect(arranged.lines.length, 2);
    expect(arranged.lines[0].fragments, [
      LyricsFragment.chords('A', x: 0, width: 1),
      LyricsFragment.text(' before.', x: 1, width: 9),
      LyricsFragment.chords('B', x: 10, width: 1),
      LyricsFragment.text(' after', x: 11, width: 7),
      LyricsFragment.chords('H', x: 18, width: 1),
    ]);
    expect(arranged.lines[1].fragments, [
      LyricsFragment.text('middle', x: 0, width: 6),
      LyricsFragment.chords('A', x: 6, width: 1),
      LyricsFragment.text('word', x: 7, width: 4),
    ]);
  });

  test('ChordsOnly and LyricsOnly filter fragments cleanly', () {
    final source = LyricsModel(
      lines: [
        LyricsLine(fragments: [text('bb'), chord('a'), text('bb')]),
      ],
    );

    final chordsOnly = LyricsArranger(
      displayStyle: ChordsDisplayStyle.chordsOnly,
      screenWRelative: 100.0,
      measurer: measurer,
    ).arrangeModel(source);
    expect(chordsOnly.lines.single.fragments, [
      LyricsFragment.chords('a', x: 0, width: 1),
    ]);

    final lyricsOnly = LyricsArranger(
      displayStyle: ChordsDisplayStyle.lyricsOnly,
      screenWRelative: 100.0,
      measurer: measurer,
    ).arrangeModel(source);
    expect(lyricsOnly.lines.single.fragments, [
      LyricsFragment.text('bb', x: 0, width: 2),
      LyricsFragment.text('bb', x: 2, width: 2),
    ]);
  });

  test('ChordsAlignedRight aligns chords flush to right screen edge', () {
    final arranged = LyricsArranger(
      displayStyle: ChordsDisplayStyle.chordsAlignedRight,
      screenWRelative: 100.0,
      measurer: measurer,
    ).arrangeModel(
      LyricsModel(
        lines: [
          LyricsLine(
            fragments: [text('bb'), chord('a F'), text(' '), chord('C'), text('bb')],
          ),
        ],
      ),
    );

    expect(arranged.lines.single.fragments, [
      LyricsFragment.text('bb', x: 0, width: 2),
      LyricsFragment.text('bb', x: 3, width: 3),
      LyricsFragment.chords('a F', x: 94, width: 3),
      LyricsFragment.chords(' C', x: 97, width: 2),
    ]);
  });

  test('ChordsAbove positions chords above lyrics, prevents overlaps, and aligns single trailing chord left', () {
    final arranger = LyricsArranger(
      displayStyle: ChordsDisplayStyle.chordsAbove,
      screenWRelative: 100.0,
      measurer: measurer,
    );

    final overlapped = arranger.arrangeModel(
      LyricsModel(
        lines: [
          LyricsLine(fragments: [chord('C'), text('c'), chord('F'), text('f')]),
          LyricsLine(fragments: [text('wo lo lo'), chord('G e')]),
        ],
      ),
    );

    expect(overlapped.lines, [
      LyricsLine(fragments: [
        LyricsFragment.chords('C', x: 0, width: 1),
        LyricsFragment.chords('F', x: 2, width: 1),
      ]),
      LyricsLine(fragments: [
        LyricsFragment.text('c', x: 0, width: 1),
        LyricsFragment.text('f', x: 2, width: 1),
      ]),
      LyricsLine(fragments: [
        LyricsFragment.chords('G e', x: 0, width: 3),
      ]),
      LyricsLine(fragments: [
        LyricsFragment.text('wo lo lo', x: 0, width: 8),
      ]),
    ]);
  });

  test('DoubleLineWrapper wraps ChordsAbove pairs synchronously with line wrappers', () {
    final arranged = LyricsArranger(
      displayStyle: ChordsDisplayStyle.chordsAbove,
      screenWRelative: 8.0,
      measurer: measurer,
    ).arrangeModel(
      LyricsModel(
        lines: [
          LyricsLine(
            fragments: [
              chord('G e a7 D'),
              text('wo wo wo'),
              chord('G e a7 D'),
              text('wo wo wo'),
            ],
          ),
        ],
      ),
    );

    expect(arranged.lines, [
      LyricsLine(fragments: [
        LyricsFragment.chords('G e a7 D', x: 0, width: 8),
        wrapper(8.0),
      ]),
      LyricsLine(fragments: [
        LyricsFragment.text('wo wo wo', x: 0, width: 8),
        wrapper(8.0),
      ]),
      LyricsLine(fragments: [
        LyricsFragment.chords('G e a7 D', x: 0, width: 8),
      ]),
      LyricsLine(fragments: [
        LyricsFragment.text('wo wo wo', x: 0, width: 8),
      ]),
    ]);
  });

  test('horizontalScroll disables wrapping on narrow screens', () {
    final arranged = LyricsArranger(
      displayStyle: ChordsDisplayStyle.chordsInline,
      screenWRelative: 16.0,
      measurer: measurer,
      horizontalScroll: true,
    ).arrangeModel(
      LyricsModel(
        lines: [
          LyricsLine(
            fragments: [
              chord('G'),
              text('mrs robinson'),
              chord('e'),
              text('know'),
            ],
          ),
        ],
      ),
    );

    expect(arranged.lines.length, 1);
    expect(arranged.lines.single.maxRightX, greaterThan(16.0));
  });

  test('ChordsAbove preserves order for 3+ consecutive chords without text between them', () {
    final arranger = LyricsArranger(
      displayStyle: ChordsDisplayStyle.chordsAbove,
      screenWRelative: 100.0,
      measurer: measurer,
    );

    final arranged = arranger.arrangeModel(
      LyricsModel(
        lines: [
          LyricsLine(
            fragments: [
              chord('C'),
              chord('G'),
              chord('Am'),
              chord('F'),
            ],
          ),
        ],
      ),
    );

    final chordLine = arranged.lines.single;
    expect(chordLine.fragments.map((f) => f.text).toList(), ['C', 'G', 'Am', 'F']);
    for (var i = 1; i < chordLine.fragments.length; i++) {
      expect(
        chordLine.fragments[i].x,
        greaterThanOrEqualTo(
          chordLine.fragments[i - 1].x + chordLine.fragments[i - 1].width + 1.0,
        ),
      );
    }
  });

  test('ChordsAlignedRight does not shift chords left over lyrics when line overflows screen width', () {
    final arranged = LyricsArranger(
      displayStyle: ChordsDisplayStyle.chordsAlignedRight,
      screenWRelative: 12.0,
      measurer: measurer,
      horizontalScroll: true,
    ).arrangeModel(
      LyricsModel(
        lines: [
          LyricsLine(
            fragments: [
              text('very long lyric line'),
              chord('Am'),
              chord('G'),
            ],
          ),
        ],
      ),
    );

    final line = arranged.lines.single;
    final textFrag = line.fragments.firstWhere(
      (f) => f.type == LyricsTextType.regularText,
    );
    final chordFrags = line.fragments
        .where((f) => f.type == LyricsTextType.chords)
        .toList();
    expect(chordFrags, isNotEmpty);
    for (final c in chordFrags) {
      expect(c.x, greaterThanOrEqualTo(textFrag.x + textFrag.width));
    }
  });
}
