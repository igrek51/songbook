import '../../models/enums.dart';
import '../model/chord.dart';
import '../model/lyrics_model.dart';
import '../model/note.dart';
import '../syntax/chord_names.dart';
import '../syntax/chord_syntax.dart';

class ChordParser {
  ChordParser(this.notation) {
    _baseChordEntries = _buildSortedEntries(
      ChordNames.validMajorChordNames[notation]!,
    );
    _minorChordEntries = _buildSortedEntries(
      ChordNames.validMinorChordNames[notation]!,
    );
    _baseChordToIndex = Map<String, int>.fromEntries(_baseChordEntries);
    _minorChordToIndex = Map<String, int>.fromEntries(_minorChordEntries);
  }

  final ChordsNotation notation;

  late final List<MapEntry<String, int>> _baseChordEntries;
  late final List<MapEntry<String, int>> _minorChordEntries;
  late final Map<String, int> _baseChordToIndex;
  late final Map<String, int> _minorChordToIndex;

  Chord? recognizeSingleChord(String chord) {
    if ((ChordNames.falseFriends[notation] ?? const {}).contains(chord)) {
      return null;
    }

    final exactMinor = _minorChordToIndex[chord];
    if (exactMinor != null) {
      return Chord(
        noteIndex: exactMinor,
        minor: true,
        originalModifier: _getNoteModifier(chord),
      );
    }
    final exactMajor = _baseChordToIndex[chord];
    if (exactMajor != null) {
      return Chord(
        noteIndex: exactMajor,
        minor: false,
        originalModifier: _getNoteModifier(chord),
      );
    }

    for (final entry in _minorChordEntries) {
      if (chord.startsWith(entry.key)) {
        final suffix = chord.substring(entry.key.length);
        if (chordSuffixes.contains(suffix)) {
          return Chord(
            noteIndex: entry.value,
            minor: true,
            suffix: suffix,
            originalModifier: _getNoteModifier(entry.key),
          );
        }
      }
    }
    for (final entry in _baseChordEntries) {
      if (chord.startsWith(entry.key)) {
        final suffix = chord.substring(entry.key.length);
        if (chordSuffixes.contains(suffix)) {
          return Chord(
            noteIndex: entry.value,
            minor: false,
            suffix: suffix,
            originalModifier: _getNoteModifier(entry.key),
          );
        }
      }
    }
    return null;
  }

  CompoundChord? recognizeCompoundChord(String chord) {
    final parts = chord
        .split(regexSplitSingleChordsWithDelimiters)
        .where((p) => p.isNotEmpty);
    final fragments = <ChordFragment>[];
    for (final part in parts) {
      if (singleChordsDelimiters.contains(part)) {
        fragments.add(
          ChordFragment(text: part, type: ChordFragmentType.chordSplitter),
        );
        continue;
      }
      final single = recognizeSingleChord(part);
      if (single == null) return null;
      fragments.add(
        ChordFragment(
          text: part,
          type: ChordFragmentType.singleChord,
          singleChord: single,
        ),
      );
    }

    if (fragments.length != 3) return null;
    final former = fragments[0];
    final splitter = fragments[1];
    final latter = fragments[2];

    if (former.type != ChordFragmentType.singleChord ||
        splitter.type != ChordFragmentType.chordSplitter ||
        latter.type != ChordFragmentType.singleChord ||
        !compoundChordAllowedSplitters.contains(splitter.text)) {
      return null;
    }

    return CompoundChord(
      chord1: former.singleChord!,
      splitter: splitter.text,
      chord2: latter.singleChord!,
    );
  }

  Set<String> parseAndFillChords(LyricsModel lyrics) {
    final unknowns = <String>{};
    for (final line in lyrics.lines) {
      if (line.isTab) continue;
      for (final fragment in line.fragments) {
        if (fragment.type == LyricsTextType.chords) {
          fragment.chordFragments = parseChordFragments(
            fragment.text,
            unknowns,
          );
        }
      }
    }
    return unknowns;
  }

  List<ChordFragment> parseChordFragments(
    String text,
    Set<String> unknowns,
  ) {
    final raw = <ChordFragment>[];
    final parts = text
        .split(regexSplitCompoundChordsWithDelimiters)
        .where((p) => p.isNotEmpty);

    for (final part in parts) {
      if (compoundChordsDelimiters.contains(part)) {
        raw.add(
          ChordFragment(text: part, type: ChordFragmentType.chordSplitter),
        );
        continue;
      }
      final compound = recognizeCompoundChord(part);
      if (compound != null) {
        raw.add(
          ChordFragment(
            text: part,
            type: ChordFragmentType.compoundChord,
            compoundChord: compound,
          ),
        );
        continue;
      }
      raw.addAll(parseSingleChordFragments(part, unknowns));
    }

    // Join adjacent splitters.
    final joined = <ChordFragment>[];
    for (final segment in raw) {
      if (joined.isNotEmpty &&
          joined.last.type == ChordFragmentType.chordSplitter &&
          segment.type == ChordFragmentType.chordSplitter) {
        joined.last.text += segment.text;
      } else {
        joined.add(segment);
      }
    }
    return joined;
  }

  List<ChordFragment> parseSingleChordFragments(
    String text,
    Set<String> unknowns,
  ) {
    final parts = text
        .split(regexSplitSingleChordsWithDelimiters)
        .where((p) => p.isNotEmpty);
    final result = <ChordFragment>[];

    for (final part in parts) {
      if (singleChordsDelimiters.contains(part)) {
        result.add(
          ChordFragment(text: part, type: ChordFragmentType.chordSplitter),
        );
        continue;
      }
      final single = recognizeSingleChord(part);
      if (single != null) {
        result.add(
          ChordFragment(
            text: part,
            type: ChordFragmentType.singleChord,
            singleChord: single,
          ),
        );
      } else {
        unknowns.add(part);
        result.add(
          ChordFragment(text: part, type: ChordFragmentType.unknownChord),
        );
      }
    }
    return result;
  }

  bool isWordAChord(String word) {
    final unknowns = <String>{};
    final fragments = parseChordFragments(word, unknowns);
    if (fragments.any((f) => f.type == ChordFragmentType.unknownChord)) {
      return false;
    }
    return fragments.any(
      (f) =>
          f.type == ChordFragmentType.singleChord ||
          f.type == ChordFragmentType.compoundChord,
    );
  }

  GeneralChord? parseGeneralChord(String chord) {
    final parts = chord
        .split(regexSplitSingleChordsWithDelimiters)
        .where((p) => p.isNotEmpty);
    final fragments = <ChordFragment>[];
    for (final part in parts) {
      if (singleChordsDelimiters.contains(part)) {
        fragments.add(
          ChordFragment(text: part, type: ChordFragmentType.chordSplitter),
        );
        continue;
      }
      final single = recognizeSingleChord(part);
      if (single == null) return null;
      fragments.add(
        ChordFragment(
          text: part,
          type: ChordFragmentType.singleChord,
          singleChord: single,
        ),
      );
    }

    if (fragments.isEmpty) return null;
    if (fragments.every((f) => f.type == ChordFragmentType.chordSplitter)) {
      return null;
    }

    if (fragments.length == 3 &&
        fragments[0].type == ChordFragmentType.singleChord &&
        fragments[1].type == ChordFragmentType.chordSplitter &&
        fragments[2].type == ChordFragmentType.singleChord) {
      return CompoundChord(
        chord1: fragments[0].singleChord!,
        splitter: fragments[1].text,
        chord2: fragments[2].singleChord!,
      );
    }

    if (fragments.length == 1 &&
        fragments[0].type == ChordFragmentType.singleChord) {
      return fragments[0].singleChord;
    }
    return null;
  }

  NoteModifier _getNoteModifier(String note) {
    if ((ChordNames.sharpNotes[notation] ?? const {}).contains(note)) {
      return NoteModifier.sharp;
    }
    if ((ChordNames.flatNotes[notation] ?? const {}).contains(note)) {
      return NoteModifier.flat;
    }
    return NoteModifier.natural;
  }

  static List<MapEntry<String, int>> _buildSortedEntries(
    List<List<String>> namesByIndex,
  ) {
    final map = <String, int>{};
    for (var index = 0; index < namesByIndex.length; index++) {
      for (final name in namesByIndex[index]) {
        map[name] = index;
      }
    }
    final entries = map.entries.toList();
    entries.sort((lhs, rhs) {
      if (rhs.key.length != lhs.key.length) {
        return rhs.key.length.compareTo(lhs.key.length);
      }
      return lhs.key.compareTo(rhs.key);
    });
    return entries;
  }
}
