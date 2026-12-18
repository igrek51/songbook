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
        // A trailing `-` after an already-minor chord (e.g. `Em-`, `a-`) is a
        // progression separator, never a chord suffix.
        if (suffix == '-' || suffix == '-moll') continue;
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
    if (text.isEmpty) return const [];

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

    final wholeCompound = recognizeCompoundChord(text);
    if (wholeCompound != null) {
      return [
        ChordFragment(
          text: text,
          type: ChordFragmentType.compoundChord,
          compoundChord: wholeCompound,
        ),
      ];
    }

    if (_hasMatchingOuterParens(text)) {
      final inner = text.substring(1, text.length - 1);
      final innerFragments = inner.isEmpty
          ? const <ChordFragment>[]
          : parseSingleChordFragments(inner, unknowns);
      return [
        ChordFragment(text: '(', type: ChordFragmentType.chordSplitter),
        ...innerFragments,
        ChordFragment(text: ')', type: ChordFragmentType.chordSplitter),
      ];
    }

    // 1. Split on commas and dashes outside parentheses (e.g. `Am-Em-Am`,
    // `Cm7(b5)-Am`, `C-5-G`, `Ei-ha-Ni`, `Am-G/B-C`), while rejoining valid
    // hyphenated chords such as `C-5` or Japanese `Ei-ha`.
    final dashCommaParts = _splitOutsideParens(text, const {',', '-'});
    if (dashCommaParts.length > 1) {
      final merged = _rejoinValidHyphenatedChords(dashCommaParts);
      if (merged.length > 1) {
        final result = <ChordFragment>[];
        for (final part in merged) {
          if (part == ',' || part == '-') {
            result.add(
              ChordFragment(text: part, type: ChordFragmentType.chordSplitter),
            );
          } else {
            result.addAll(parseSingleChordFragments(part, unknowns));
          }
        }
        return result;
      }
    }

    // 2. Split out parenthesized sub-expressions when the whole token is NOT a
    // recognized chord with suffix parens (e.g. `Em(-Am)` -> `Em`, `(`, `-`,
    // `Am`, `)`; `Em(Cm7(b5))` -> `Em`, `(`, `Cm7(b5)`, `)`).
    if (text.contains('(') || text.contains(')')) {
      final parenParts = _splitTopLevelParens(text);
      if (parenParts.length > 1) {
        final result = <ChordFragment>[];
        for (final part in parenParts) {
          if (part == '(' || part == ')') {
            result.add(
              ChordFragment(text: part, type: ChordFragmentType.chordSplitter),
            );
          } else {
            result.addAll(parseSingleChordFragments(part, unknowns));
          }
        }
        return result;
      }
    }

    // 3. Fallback: split on remaining single-chord delimiters (e.g. `/` when
    // not a valid compound chord).
    final parts = text
        .split(regexSplitSingleChordsWithDelimiters)
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.length > 1) {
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

    unknowns.add(text);
    return [ChordFragment(text: text, type: ChordFragmentType.unknownChord)];
  }

  /// Splits [text] on characters in [delimiters] only when parenthesis depth is 0.
  static List<String> _splitOutsideParens(
    String text,
    Set<String> delimiters,
  ) {
    final parts = <String>[];
    var depth = 0;
    var start = 0;
    for (var i = 0; i < text.length; i++) {
      final ch = text[i];
      if (ch == '(') {
        depth++;
      } else if (ch == ')') {
        if (depth > 0) depth--;
      } else if (depth == 0 && delimiters.contains(ch)) {
        if (i > start) parts.add(text.substring(start, i));
        parts.add(ch);
        start = i + 1;
      }
    }
    if (start < text.length) {
      parts.add(text.substring(start));
    }
    return parts;
  }

  /// Rejoins adjacent `left`, `-`, `right` tokens whenever `left-right` is a
  /// valid chord in [notation] (e.g. `C-5`, `C7-5`, `Ei-ha`, `Ei-ha/Ni`).
  List<String> _rejoinValidHyphenatedChords(List<String> parts) {
    final merged = <String>[];
    var i = 0;
    while (i < parts.length) {
      if (i + 2 < parts.length &&
          parts[i] != '-' &&
          parts[i] != ',' &&
          parts[i + 1] == '-' &&
          parts[i + 2] != '-' &&
          parts[i + 2] != ',') {
        final candidate = '${parts[i]}-${parts[i + 2]}';
        if (parseGeneralChord(candidate) != null) {
          merged.add(candidate);
          i += 3;
          continue;
        }
      }
      merged.add(parts[i]);
      i++;
    }
    return merged;
  }

  /// Extracts top-level `(` ... `)` groups so nested valid chord suffixes like
  /// `Em(Cm7(b5))` keep `Cm7(b5)` intact, falling back to splitting all parens
  /// if parentheses are unbalanced.
  static List<String> _splitTopLevelParens(String text) {
    final parts = <String>[];
    var depth = 0;
    var segStart = 0;
    for (var i = 0; i < text.length; i++) {
      final ch = text[i];
      if (ch == '(') {
        if (depth == 0) {
          if (i > segStart) parts.add(text.substring(segStart, i));
          parts.add('(');
          segStart = i + 1;
        }
        depth++;
      } else if (ch == ')') {
        if (depth == 0) {
          // Unbalanced closing paren.
          return text
              .split(RegExp(r'(?=[()])|(?<=[()])'))
              .where((p) => p.isNotEmpty)
              .toList();
        }
        depth--;
        if (depth == 0) {
          if (i > segStart) parts.add(text.substring(segStart, i));
          parts.add(')');
          segStart = i + 1;
        }
      }
    }
    if (depth != 0) {
      // Unbalanced opening paren.
      return text
          .split(RegExp(r'(?=[()])|(?<=[()])'))
          .where((p) => p.isNotEmpty)
          .toList();
    }
    if (segStart < text.length) {
      parts.add(text.substring(segStart));
    }
    return parts;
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
