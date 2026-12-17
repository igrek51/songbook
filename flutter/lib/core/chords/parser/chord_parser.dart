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
    final slashIdx = chord.lastIndexOf('/');
    if (slashIdx <= 0 || slashIdx >= chord.length - 1) return null;

    final left = chord.substring(0, slashIdx);
    final right = chord.substring(slashIdx + 1);
    final former = recognizeSingleChord(left);
    if (former == null) return null;
    final latter = recognizeSingleChord(right);
    if (latter == null) return null;

    return CompoundChord(
      chord1: former,
      splitter: '/',
      chord2: latter,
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
      final single = recognizeSingleChord(part);
      if (single != null) {
        raw.add(
          ChordFragment(
            text: part,
            type: ChordFragmentType.singleChord,
            singleChord: single,
          ),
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
    final wholeSingle = recognizeSingleChord(text);
    if (wholeSingle != null) {
      return [
        ChordFragment(
          text: text,
          type: ChordFragmentType.singleChord,
          singleChord: wholeSingle,
        ),
      ];
    }

    if (_hasMatchingOuterParens(text)) {
      final inner = text.substring(1, text.length - 1);
      final innerFragments = <ChordFragment>[];
      if (inner.isNotEmpty) {
        final innerSingle = recognizeSingleChord(inner);
        if (innerSingle != null) {
          innerFragments.add(
            ChordFragment(
              text: inner,
              type: ChordFragmentType.singleChord,
              singleChord: innerSingle,
            ),
          );
        } else {
          final innerCompound = recognizeCompoundChord(inner);
          if (innerCompound != null) {
            innerFragments.add(
              ChordFragment(
                text: inner,
                type: ChordFragmentType.compoundChord,
                compoundChord: innerCompound,
              ),
            );
          } else {
            innerFragments.addAll(parseSingleChordFragments(inner, unknowns));
          }
        }
      }
      return [
        ChordFragment(text: '(', type: ChordFragmentType.chordSplitter),
        ...innerFragments,
        ChordFragment(text: ')', type: ChordFragmentType.chordSplitter),
      ];
    }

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

  static bool _hasMatchingOuterParens(String text) {
    if (text.length < 2 || !text.startsWith('(') || !text.endsWith(')')) {
      return false;
    }
    var depth = 0;
    for (var i = 0; i < text.length; i++) {
      if (text[i] == '(') {
        depth++;
      } else if (text[i] == ')') {
        depth--;
        if (depth == 0 && i < text.length - 1) return false;
        if (depth < 0) return false;
      }
    }
    return depth == 0;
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
    final single = recognizeSingleChord(chord);
    if (single != null) return single;
    final compound = recognizeCompoundChord(chord);
    if (compound != null) return compound;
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
