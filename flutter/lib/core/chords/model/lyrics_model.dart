import 'chord.dart';

const String lineWrapperChar = '\u21B5';

enum LyricsTextType {
  regularText,
  chords,
  comment,
  lineWrapper,
  tab,
}

enum ChordFragmentType {
  singleChord,
  compoundChord,
  chordSplitter,
  unknownChord,
}

class ChordFragment {
  ChordFragment({
    required this.text,
    required this.type,
    this.x = 0.0,
    this.width = 0.0,
    this.singleChord,
    this.compoundChord,
  });

  String text;
  final ChordFragmentType type;
  double x;
  double width;
  final Chord? singleChord;
  final CompoundChord? compoundChord;

  ChordFragment clone() => ChordFragment(
    text: text,
    type: type,
    x: x,
    width: width,
    singleChord: singleChord?.clone(),
    compoundChord: compoundChord?.clone(),
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ChordFragment &&
          text == other.text &&
          type == other.type &&
          x == other.x &&
          width == other.width &&
          singleChord == other.singleChord &&
          compoundChord == other.compoundChord;

  @override
  int get hashCode =>
      Object.hash(text, type, x, width, singleChord, compoundChord);

  @override
  String toString() => 'ChordFragment($text, $type)';
}

class LyricsFragment {
  LyricsFragment({
    required this.text,
    required this.type,
    this.x = 0.0,
    this.width = 0.0,
    List<ChordFragment>? chordFragments,
  }) : chordFragments = chordFragments ?? <ChordFragment>[];

  String text;
  final LyricsTextType type;
  double x;
  double width;
  List<ChordFragment> chordFragments;

  double get rightX => x + width;

  String displayString() {
    return switch (type) {
      LyricsTextType.regularText => text,
      LyricsTextType.chords => '[$text]',
      LyricsTextType.comment => '{$text}',
      LyricsTextType.lineWrapper => lineWrapperChar,
      LyricsTextType.tab => text,
    };
  }

  LyricsFragment clone() => LyricsFragment(
    text: text,
    type: type,
    x: x,
    width: width,
    chordFragments: [for (final cf in chordFragments) cf.clone()],
  );

  factory LyricsFragment.text(
    String text, {
    double x = 0.0,
    double width = 0.0,
  }) => LyricsFragment(
    text: text,
    type: LyricsTextType.regularText,
    x: x,
    width: width,
  );

  factory LyricsFragment.chords(
    String text, {
    double x = 0.0,
    double width = 0.0,
  }) => LyricsFragment(
    text: text,
    type: LyricsTextType.chords,
    x: x,
    width: width,
  );

  factory LyricsFragment.tab(
    String text, {
    double x = 0.0,
    double width = 0.0,
  }) => LyricsFragment(
    text: text,
    type: LyricsTextType.tab,
    x: x,
    width: width,
  );

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! LyricsFragment) return false;
    if (text != other.text ||
        type != other.type ||
        x != other.x ||
        width != other.width ||
        chordFragments.length != other.chordFragments.length) {
      return false;
    }
    for (var i = 0; i < chordFragments.length; i++) {
      if (chordFragments[i] != other.chordFragments[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(text, type, x, width, chordFragments.length);

  @override
  String toString() => '(${displayString()}, x=$x, w=$width)';
}

class LyricsLine {
  LyricsLine({
    List<LyricsFragment>? fragments,
    this.primalIndex = 0,
    this.isTab = false,
  }) : fragments = fragments ?? <LyricsFragment>[];

  final List<LyricsFragment> fragments;
  final int primalIndex;
  final bool isTab;

  bool get isBlank => fragments.every((f) => f.text.trim().isEmpty);

  double get maxRightX {
    var maxX = 0.0;
    for (final f in fragments) {
      if (f.rightX > maxX) maxX = f.rightX;
    }
    return maxX;
  }

  String displayString() => fragments.map((f) => f.displayString()).join();

  LyricsLine clone() => LyricsLine(
    fragments: [for (final f in fragments) f.clone()],
    primalIndex: primalIndex,
    isTab: isTab,
  );

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! LyricsLine) return false;
    if (fragments.length != other.fragments.length || isTab != other.isTab) {
      return false;
    }
    for (var i = 0; i < fragments.length; i++) {
      if (fragments[i] != other.fragments[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(isTab, Object.hashAll(fragments));

  @override
  String toString() => fragments.join();
}

class LyricsModel {
  LyricsModel({List<LyricsLine>? lines}) : lines = lines ?? <LyricsLine>[];

  final List<LyricsLine> lines;

  String displayString() {
    final out = <String>[];
    var inTab = false;
    for (final line in lines) {
      if (line.isTab && !inTab) {
        out.add('{section:tab}');
        inTab = true;
      } else if (!line.isTab && inTab) {
        out.add('{/section}');
        inTab = false;
      }
      out.add(line.displayString());
    }
    if (inTab) {
      out.add('{/section}');
    }
    return out.join('\n');
  }

  LyricsModel clone() =>
      LyricsModel(lines: [for (final l in lines) l.clone()]);

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! LyricsModel || lines.length != other.lines.length) {
      return false;
    }
    for (var i = 0; i < lines.length; i++) {
      if (lines[i] != other.lines[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(lines);

  @override
  String toString() => lines.join('\n');
}
