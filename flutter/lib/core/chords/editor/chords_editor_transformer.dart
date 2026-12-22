import '../../models/enums.dart';
import '../detect/key_detector.dart';
import '../model/lyrics_model.dart';
import '../parser/chord_parser.dart';
import '../parser/lyrics_extractor.dart';
import '../render/chords_notation_converter.dart';
import '../render/chords_renderer.dart';
import '../transpose/chords_transposer.dart';
import 'chords_marker.dart';

/// Result of heuristic detection for chords placed on separate lines above
/// lyrics instead of inline in `[chord]` brackets.
class ChordsAboveDetection {
  const ChordsAboveDetection({
    required this.isChordsAbove,
    required this.firstLineNumber,
    required this.firstCharOffset,
    required this.chordAbovePairs,
    required this.inlineChordLines,
    required this.plainLyricLines,
    required this.hasUnmarkedPairs,
    required this.hasBracketedPairs,
  });

  static const ChordsAboveDetection none = ChordsAboveDetection(
    isChordsAbove: false,
    firstLineNumber: 1,
    firstCharOffset: 0,
    chordAbovePairs: 0,
    inlineChordLines: 0,
    plainLyricLines: 0,
    hasUnmarkedPairs: false,
    hasBracketedPairs: false,
  );

  final bool isChordsAbove;
  final int firstLineNumber;
  final int firstCharOffset;
  final int chordAbovePairs;
  final int inlineChordLines;
  final int plainLyricLines;
  final bool hasUnmarkedPairs;
  final bool hasBracketedPairs;
}

enum _LineChordKind {
  emptyOrTab,
  inlineChord,
  bracketedChordOnly,
  unmarkedChordOnly,
  plainLyric,
  otherNonLyric,
}

/// Immutable snapshot of editor text and selection range.
class EditorBufferState {
  const EditorBufferState({
    required this.text,
    this.selectionStart = 0,
    this.selectionEnd = 0,
  });

  final String text;
  final int selectionStart;
  final int selectionEnd;

  bool get hasSelection => selectionStart != selectionEnd;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EditorBufferState &&
          text == other.text &&
          selectionStart == other.selectionStart &&
          selectionEnd == other.selectionEnd;

  @override
  int get hashCode => Object.hash(text, selectionStart, selectionEnd);
}

/// Undo / redo history stack for the Song Editor.
class EditorUndoHistory {
  EditorUndoHistory({this.maxEntries = 100});

  final int maxEntries;
  final List<EditorBufferState> _undoStack = [];
  final List<EditorBufferState> _redoStack = [];

  bool get canUndo => _undoStack.isNotEmpty;
  bool get canRedo => _redoStack.isNotEmpty;

  void push(EditorBufferState state) {
    if (_undoStack.isNotEmpty && _undoStack.last.text == state.text) {
      return;
    }
    _undoStack.add(state);
    if (_undoStack.length > maxEntries) {
      _undoStack.removeAt(0);
    }
    _redoStack.clear();
  }

  EditorBufferState? undo(EditorBufferState current) {
    if (_undoStack.isEmpty) return null;
    final previous = _undoStack.removeLast();
    _redoStack.add(current);
    return previous;
  }

  EditorBufferState? redo(EditorBufferState current) {
    if (_redoStack.isEmpty) return null;
    final next = _redoStack.removeLast();
    _undoStack.add(current);
    return next;
  }

  void clear() {
    _undoStack.clear();
    _redoStack.clear();
  }
}

/// Pure-Dart port of all 11 Android v1 `ChordsEditorTransformer` tools plus
/// tab-block preservation and live validation.
class ChordsEditorTransformer {
  const ChordsEditorTransformer({
    required this.chordsNotation,
    this.forceSharpNotes = false,
    this.trimWhitespaces = true,
  });

  final ChordsNotation chordsNotation;
  final bool forceSharpNotes;
  final bool trimWhitespaces;

  static final RegExp _bracketGroupRegex = RegExp(r'\[(.*?)\]');
  static final RegExp _multilineBracketRegex = RegExp(
    r'\[((?:.|\n)+?)\]',
    dotAll: true,
  );
  static final RegExp _fisToSharpRegex = RegExp(r'(\w)is');
  static final RegExp _misplacedChordRegex = RegExp(
    r'(\w+)\[([^\[\]]+?)\](\w+)',
    unicode: true,
  );
  static final RegExp _endWordChordRegex = RegExp(
    r'(\S)\[([^\[\]]*?)\](\s|$)',
  );
  static final RegExp _doubleEmptyLinesRegex = RegExp(r'\n[ \t\f]*\n');
  static final RegExp _tabStartRegex = RegExp(
    r'^\s*\{(?:section\s*:\s*tab|start_of_tab|sot)\}\s*$',
    caseSensitive: false,
  );
  static final RegExp _tabEndRegex = RegExp(
    r'^\s*\{(?:/section|end_of_tab|eot)\}\s*$',
    caseSensitive: false,
  );
  static final RegExp _spacedBracketGroupsRegex = RegExp(r'\]\s+\[');
  static final RegExp _unicodeWordRegex = RegExp(r'\p{L}+', unicode: true);
  static final RegExp _repeatCueRegex = RegExp(
    r'^\s*[\(\[]?\s*(?:x\s*\d+|\d+\s*x|bis)\s*[\)\]]?\s*$',
    caseSensitive: false,
  );

  (int, int) _normalizedSelection(EditorBufferState state) {
    final len = state.text.length;
    final a = state.selectionStart.clamp(0, len);
    final b = state.selectionEnd.clamp(0, len);
    return a <= b ? (a, b) : (b, a);
  }

  // 1. Wrap selection in `[...]` or insert `[]` at cursor.
  EditorBufferState wrapChord(EditorBufferState state) {
    var edited = state.text;
    var (selStart, selEnd) = _normalizedSelection(state);

    final before = edited.substring(0, selStart);
    final after = edited.substring(selEnd);

    if (selStart < selEnd) {
      final selected = edited.substring(selStart, selEnd);
      edited = '$before[$selected]$after';
      selStart += 1;
      selEnd += 1;
    } else {
      if (before.endsWith('[') && after.startsWith(']')) {
        return state;
      }
      if ((after.isEmpty || after.startsWith('\n')) &&
          before.isNotEmpty &&
          !before.endsWith(' ') &&
          !before.endsWith('\n')) {
        edited = '$before []$after';
        selStart += 2;
      } else {
        edited = '$before[]$after';
        selStart += 1;
      }
      selEnd = selStart;
    }

    return EditorBufferState(
      text: edited,
      selectionStart: selStart,
      selectionEnd: selEnd,
    );
  }

  // Insert alternating `[` or `]` bracket at cursor.
  EditorBufferState addChordSplitter(EditorBufferState state) {
    final edited = state.text;
    final (selStart, selEnd) = _normalizedSelection(state);
    final before = edited.substring(0, selStart);
    final after = edited.substring(selEnd);

    var opening = 0;
    var closing = 0;
    for (var i = 0; i < before.length; i++) {
      if (before[i] == '[') opening++;
      if (before[i] == ']') closing++;
    }
    final insert = opening > closing ? ']' : '[';
    final nextText = '$before$insert$after';
    final nextPos = selStart + 1;
    return EditorBufferState(
      text: nextText,
      selectionStart: nextPos,
      selectionEnd: nextPos,
    );
  }

  // Insert guitar tab section template at cursor.
  EditorBufferState insertTabSection(EditorBufferState state) {
    const template =
        '{section:tab}\n'
        'e|----------------|\n'
        'B|----------------|\n'
        'G|----------------|\n'
        'D|----------------|\n'
        'A|----------------|\n'
        'E|----------------|\n'
        '{/section}\n';
    final edited = state.text;
    final (selStart, selEnd) = _normalizedSelection(state);
    final before = edited.substring(0, selStart);
    final after = edited.substring(selEnd);
    final prefix = before.isEmpty || before.endsWith('\n') ? '' : '\n';
    final inserted = '$prefix$template';
    final nextText = '$before$inserted$after';
    final cursor = selStart + prefix.length + '{section:tab}\n'.length;
    return EditorBufferState(
      text: nextText,
      selectionStart: cursor,
      selectionEnd: cursor,
    );
  }

  // Tool 1: Detect unmarked chords on lines and wrap in `[...]`.
  (String, int) detectChords(String lyrics, {bool keepIndentation = false}) {
    final marker = ChordsMarker(ChordParser(chordsNotation));
    final transformed = marker.detectAndMarkChords(
      lyrics,
      keepIndentation: keepIndentation,
    );
    return (transformed, marker.allMarkedChords.length);
  }

  // Tool 2: Detect unmarked chords AND move chords-above lines inline into lyrics.
  String detectAndMoveChordsAboveToInline(String lyrics) {
    final shared = lyrics.replaceAll(']', ']  ');
    final marker = ChordsMarker(ChordParser(chordsNotation));
    final detected = marker.detectAndMarkChords(shared, keepIndentation: false);
    const detector = ChordSegmentDetector();
    const applier = ChordSegmentApplier();

    final joined = _transformDoubleLines(detected, (first, second) {
      if (first.trim().isNotEmpty &&
          second.trim().isNotEmpty &&
          _hasOnlyChords(first) &&
          !_hasChords(second)) {
        final chords = detector.detectChordsUnaligned(first);
        return [applier.applyChords(second, chords)];
      }
      return null;
    });

    return joined.replaceAll(']  ', ']');
  }

  // Tool 3: Move marked chords-above lines inline into the lyrics line below.
  String moveChordsAboveToInline(String lyrics) {
    const detector = ChordSegmentDetector();
    const applier = ChordSegmentApplier();
    return _transformDoubleLines(lyrics, (first, second) {
      if (first.trim().isNotEmpty &&
          second.trim().isNotEmpty &&
          _hasOnlyChords(first) &&
          !_hasChords(second)) {
        final chords = detector.detectChords(first);
        return [applier.applyChords(second, chords)];
      }
      return null;
    });
  }

  // Tool 4: Move marked chords-above lines to the right end of lyrics lines.
  String moveChordsAboveToRight(String lyrics) {
    return _transformDoubleLines(lyrics, (first, second) {
      if (_hasOnlyChords(first) &&
          second.trim().isNotEmpty &&
          !_hasChords(second)) {
        final trimmed = _trimChordsLine(first);
        return ['$second $trimmed'];
      }
      return null;
    });
  }

  // Tool 5: Align misplaced mid-word chords (`i[a]nvalid` -> `[a]invalid`).
  String alignMisplacedChords(String lyrics) {
    return lyrics.replaceAllMapped(_misplacedChordRegex, (m) {
      return '[${m.group(2)}]${m.group(1)}${m.group(3)}';
    });
  }

  // Tool 6: Convert chords from another notation into [chordsNotation].
  String convertFromNotation(String lyrics, ChordsNotation fromNotation) {
    final converter = ChordsNotationConverter(
      fromNotation: fromNotation,
      toNotation: chordsNotation,
      forceSharps: forceSharpNotes,
    );
    return converter.convertLyrics(lyrics);
  }

  // Tool 7: Remove double empty lines (collapse single empty lines between blocks).
  String removeDoubleEmptyLines(String lyrics) {
    return lyrics
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .replaceAll(_doubleEmptyLinesRegex, '\n');
  }

  // Tool 8: Strip brackets AND their contents (`[C]word` -> `word`).
  String removeBracketsContent(String lyrics) {
    return lyrics.replaceAll(_multilineBracketRegex, '');
  }

  // Tool 9: Unmark chords (strip `[` and `]` characters only).
  String unmarkChords(String lyrics) {
    return lyrics.replaceAll('[', '').replaceAll(']', '');
  }

  // Tool 10: Convert `-is` chord suffixes inside brackets to `#` (`[Fis]` -> `[F#]`).
  String chordsFisToSharp(String lyrics) {
    return lyrics.replaceAllMapped(_bracketGroupRegex, (m) {
      final inner = m.group(1)!.replaceAllMapped(
        _fisToSharpRegex,
        (im) => '${im.group(1)}#',
      );
      return '[$inner]';
    });
  }

  // Tool 11a: Permanently transpose all chords in the text by [semitones].
  String transposeLyrics(String content, int semitones) {
    final extractor = LyricsExtractor(trimWhitespaces: trimWhitespaces);
    final loaded = extractor.parseLyrics(content);
    ChordParser(chordsNotation).parseAndFillChords(loaded);
    final transposed = const ChordsTransposer().transposeLyrics(
      loaded,
      semitones,
    );
    final key = const KeyDetector().detectKey(transposed);
    ChordsRenderer(
      toNotation: chordsNotation,
      key: key,
      forceSharps: forceSharpNotes,
    ).formatLyrics(transposed, originalModifiers: false);
    return transposed.displayString();
  }

  // Tool 11b: Reformat & trim lyrics/chords to canonical Songbook format,
  // preserving `{section:tab}` blocks untouched.
  String reformatAndTrim(String lyrics) {
    final normalized = lyrics.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final rawLines = normalized.split('\n');
    final processedLines = <String>[];
    var inTab = false;

    for (final line in rawLines) {
      if (_tabStartRegex.hasMatch(line)) {
        inTab = true;
        processedLines.add(line.trim());
        continue;
      }
      if (_tabEndRegex.hasMatch(line)) {
        inTab = false;
        processedLines.add(line.trim());
        continue;
      }
      if (inTab) {
        processedLines.add(line.trimRight());
        continue;
      }
      processedLines.add(_reformatSingleLine(line));
    }

    var joined = processedLines.join('\n');
    joined = joined
        .replaceAll(RegExp(r'\n\n+'), '\n\n')
        .replaceAll(RegExp(r'^\n+'), '')
        .replaceAll(RegExp(r'\n+$'), '');
    return joined;
  }

  String _reformatSingleLine(String line) {
    var out = line
        .trim()
        .replaceAll('\t', ' ')
        .replaceAll('\u00A0', ' ')
        .replaceAll('\uFFFD', '')
        .replaceAll('|', ' ')
        .replaceAll(RegExp(r'\[+'), '[')
        .replaceAll(RegExp(r'\]+'), ']')
        .replaceAll(RegExp(r'\[ +'), '[')
        .replaceAll(RegExp(r' +\]'), ']')
        .replaceAll('[]', '')
        .replaceAll(RegExp(r' {2} +'), '  ')
        .replaceAll(RegExp(r'\] ?\['), ' ');

    out = out.replaceAllMapped(_endWordChordRegex, (m) {
      return '${m.group(1)} [${m.group(2)}]${m.group(3)}';
    });

    out = _replaceOutsideBrackets(out, RegExp(r'  +'), ' ');
    return out;
  }

  String _replaceOutsideBrackets(
    String input,
    RegExp regex,
    String replacement,
  ) {
    final wrapped = ']$input[';
    final replaced = wrapped.replaceAllMapped(
      RegExp(r'\]([\S\s]*?)\['),
      (m) => ']${m.group(1)!.replaceAll(regex, replacement)}[',
    );
    return replaced.substring(1, replaced.length - 1);
  }

  // Helper: Select current/next line (ported from SelectNextLineTest).
  EditorBufferState selectNextLine(EditorBufferState state) {
    final text = state.text;
    final (selStart, selEnd) = _normalizedSelection(state);

    if (selStart != selEnd) {
      final (start1, _) = _findLineRange(text, selStart);
      final (_, end2) = _findLineRange(text, selEnd);
      return EditorBufferState(
        text: text,
        selectionStart: start1,
        selectionEnd: end2,
      );
    }
    final (start, end) = _findLineRange(text, selStart);
    return EditorBufferState(
      text: text,
      selectionStart: start,
      selectionEnd: end,
    );
  }

  // Helper: Duplicate selected text or current line.
  EditorBufferState duplicateSelection(EditorBufferState state) {
    final text = state.text;
    final (selStart, selEnd) = _normalizedSelection(state);

    final (start, end) = selStart != selEnd
        ? (selStart, selEnd)
        : () {
            final (s1, _) = _findLineRange(text, selStart);
            final (_, e2) = _findLineRange(text, selEnd);
            return (s1, e2);
          }();

    var copied = text.substring(start, end);
    final prefix = text.substring(0, end);
    final suffix = text.substring(end);

    if (end == text.length &&
        !copied.startsWith('\n') &&
        !copied.endsWith('\n')) {
      copied = '\n$copied';
    }

    final result = '$prefix$copied$suffix';
    return EditorBufferState(
      text: result,
      selectionStart: end,
      selectionEnd: end + copied.length,
    );
  }

  // Helper: Delete selected text, or the current line when selection is collapsed.
  EditorBufferState deleteSelectionOrLine(EditorBufferState state) {
    final text = state.text;
    if (text.isEmpty) return state;
    final (selStart, selEnd) = _normalizedSelection(state);

    if (selStart != selEnd) {
      final result = text.substring(0, selStart) + text.substring(selEnd);
      return EditorBufferState(
        text: result,
        selectionStart: selStart,
        selectionEnd: selStart,
      );
    }

    var (start, end) = _findLineRange(text, selStart);
    if (end == text.length && start > 0 && text[start - 1] == '\n') {
      start -= 1;
    }
    final result = text.substring(0, start) + text.substring(end);
    final cursor = start.clamp(0, result.length);
    return EditorBufferState(
      text: result,
      selectionStart: cursor,
      selectionEnd: cursor,
    );
  }

  /// Detects when chords appear to be placed on separate lines above lyrics
  /// (either bracketed like `[G]   [Em]\nEvery breath` or unmarked like
  /// `G   Em\nEvery breath`) instead of inline in `[brackets]`, with guards to
  /// avoid false positives on intros, instrumental sections, and cues.
  ChordsAboveDetection detectChordsAboveLyrics(String text) {
    if (text.trim().isEmpty) return ChordsAboveDetection.none;
    final lines = text.split('\n');
    if (lines.length < 2) return ChordsAboveDetection.none;

    final parser = ChordParser(chordsNotation);
    final kinds = List<_LineChordKind>.filled(
      lines.length,
      _LineChordKind.emptyOrTab,
    );
    final spacedBrackets = List<bool>.filled(lines.length, false);
    final offsets = List<int>.filled(lines.length, 0);

    var inTab = false;
    var runningOffset = 0;
    var inlineChordLines = 0;
    var plainLyricLines = 0;

    for (var i = 0; i < lines.length; i++) {
      offsets[i] = runningOffset;
      final line = lines[i];
      runningOffset += line.length + 1;

      if (_tabStartRegex.hasMatch(line)) {
        inTab = true;
        continue;
      }
      if (_tabEndRegex.hasMatch(line)) {
        inTab = false;
        continue;
      }
      if (inTab || line.trim().isEmpty) {
        continue;
      }

      if (line.contains('[') && line.contains(']')) {
        var hasValidChord = false;
        var hasUnknown = false;
        for (final match in _bracketGroupRegex.allMatches(line)) {
          final group = match.group(1)!;
          if (group.trim().isEmpty) continue;
          final unknowns = <String>{};
          final frags = parser.parseChordFragments(group, unknowns);
          if (unknowns.isNotEmpty) {
            hasUnknown = true;
            break;
          }
          for (final frag in frags) {
            if (frag.type == ChordFragmentType.singleChord ||
                frag.type == ChordFragmentType.compoundChord) {
              hasValidChord = true;
              break;
            }
          }
        }
        final outside = line.replaceAll(_bracketGroupRegex, '').trim();
        if (hasValidChord && !hasUnknown) {
          if (outside.isNotEmpty) {
            kinds[i] = _LineChordKind.inlineChord;
            inlineChordLines++;
          } else {
            kinds[i] = _LineChordKind.bracketedChordOnly;
            spacedBrackets[i] = _spacedBracketGroupsRegex.hasMatch(line);
          }
          continue;
        }
        kinds[i] = _LineChordKind.otherNonLyric;
        continue;
      }

      if (!line.contains('[') && !line.contains(']')) {
        final marker = ChordsMarker(parser);
        final marked = marker.detectAndMarkChords(
          line,
          keepIndentation: false,
        );
        final outsideMarked = marked.replaceAll(_bracketGroupRegex, '').trim();
        final chordCount = marker.allMarkedChords.length;
        if (chordCount > 0 && outsideMarked.isEmpty) {
          final leadingSpaces = line.length - line.trimLeft().length;
          final singleToken = marker.allMarkedChords.first;
          final unambiguous =
              chordCount >= 2 ||
              singleToken.length >= 2 ||
              leadingSpaces >= 2;
          if (unambiguous) {
            kinds[i] = _LineChordKind.unmarkedChordOnly;
            continue;
          }
        }

        if (_isSubstantialPlainLyricLine(line)) {
          kinds[i] = _LineChordKind.plainLyric;
          plainLyricLines++;
        } else {
          kinds[i] = _LineChordKind.otherNonLyric;
        }
        continue;
      }

      kinds[i] = _LineChordKind.otherNonLyric;
    }

    var chordAbovePairs = 0;
    var spacedBracketPairs = 0;
    var hasUnmarkedPairs = false;
    var hasBracketedPairs = false;
    var firstLineNumber = 1;
    var firstCharOffset = 0;

    for (var i = 0; i + 1 < lines.length; i++) {
      final curr = kinds[i];
      final next = kinds[i + 1];
      final isChordOnly =
          curr == _LineChordKind.bracketedChordOnly ||
          curr == _LineChordKind.unmarkedChordOnly;
      if (isChordOnly && next == _LineChordKind.plainLyric) {
        if (chordAbovePairs == 0) {
          firstLineNumber = i + 1;
          firstCharOffset = offsets[i];
        }
        chordAbovePairs++;
        if (curr == _LineChordKind.unmarkedChordOnly) {
          hasUnmarkedPairs = true;
        } else {
          hasBracketedPairs = true;
          if (spacedBrackets[i]) {
            spacedBracketPairs++;
          }
        }
      }
    }

    final sufficientCoverage =
        plainLyricLines > 0 && chordAbovePairs * 5 >= plainLyricLines * 2;
    final pureChordsAbove =
        inlineChordLines == 0 && chordAbovePairs >= 2 && sufficientCoverage;
    final dominantChordsAbove =
        chordAbovePairs >= 4 &&
        chordAbovePairs > inlineChordLines * 2 &&
        sufficientCoverage;
    final spacedBracketChordsAbove =
        spacedBracketPairs >= 2 && spacedBracketPairs >= inlineChordLines;

    final isChordsAbove =
        pureChordsAbove || dominantChordsAbove || spacedBracketChordsAbove;

    return ChordsAboveDetection(
      isChordsAbove: isChordsAbove,
      firstLineNumber: firstLineNumber,
      firstCharOffset: firstCharOffset,
      chordAbovePairs: chordAbovePairs,
      inlineChordLines: inlineChordLines,
      plainLyricLines: plainLyricLines,
      hasUnmarkedPairs: hasUnmarkedPairs,
      hasBracketedPairs: hasBracketedPairs,
    );
  }

  static bool _isSubstantialPlainLyricLine(String line) {
    final trimmed = line.trim();
    if (trimmed.isEmpty || _repeatCueRegex.hasMatch(trimmed)) return false;
    final words = _unicodeWordRegex.allMatches(trimmed).toList();
    if (words.isEmpty) return false;
    var letters = 0;
    for (final m in words) {
      letters += m.end - m.start;
    }
    return (words.length >= 2 && letters >= 5) || letters >= 8;
  }

  /// Returns `true` if [text] contains at least one recognized chord inside
  /// square brackets (ignoring `{section:tab}` blocks).
  bool hasValidChords(String text) {
    final parser = ChordParser(chordsNotation);
    final nonTabLines = <String>[];
    var inTab = false;
    for (final line in text.split('\n')) {
      if (_tabStartRegex.hasMatch(line)) {
        inTab = true;
        continue;
      }
      if (_tabEndRegex.hasMatch(line)) {
        inTab = false;
        continue;
      }
      if (!inTab) nonTabLines.add(line);
    }
    final filtered = nonTabLines.join('\n');

    for (final match in _multilineBracketRegex.allMatches(filtered)) {
      final group = match.group(1)!;
      if (group.trim().isEmpty) continue;
      final unknowns = <String>{};
      final fragments = parser.parseChordFragments(group, unknowns);
      for (final frag in fragments) {
        if (frag.type == ChordFragmentType.singleChord ||
            frag.type == ChordFragmentType.compoundChord) {
          return true;
        }
      }
    }
    return false;
  }

  /// Validate brackets, chord symbols, and canonical formatting.
  /// Returns `null` when valid, or a clear user-facing error message.
  String? quietValidate(String text) {
    final bracketErr = _validateBrackets(text);
    if (bracketErr != null) return bracketErr;

    final chordErr = _validateChords(text);
    if (chordErr != null) return chordErr;

    if (text.trim().isNotEmpty && text != reformatAndTrim(text)) {
      return 'Formatting can be cleaned up (tap "Reformat & trim").';
    }
    return null;
  }

  String? _validateBrackets(String text) {
    var inBracket = false;
    var inTab = false;
    for (final line in text.split('\n')) {
      if (_tabStartRegex.hasMatch(line)) {
        inTab = true;
        continue;
      }
      if (_tabEndRegex.hasMatch(line)) {
        inTab = false;
        continue;
      }
      if (inTab) continue;
      for (var i = 0; i < line.length; i++) {
        final ch = line[i];
        if (ch == '[') {
          if (inBracket) {
            return 'Missing closing bracket "]".';
          }
          inBracket = true;
        } else if (ch == ']') {
          if (!inBracket) {
            return 'Unexpected closing bracket "]" without opening "[".';
          }
          inBracket = false;
        }
      }
    }
    if (inBracket) {
      return 'Missing closing bracket "]".';
    }
    return null;
  }

  String? _validateChords(String text) {
    final parser = ChordParser(chordsNotation);
    // Strip tab blocks before validating chord brackets.
    final nonTabLines = <String>[];
    var inTab = false;
    for (final line in text.split('\n')) {
      if (_tabStartRegex.hasMatch(line)) {
        inTab = true;
        continue;
      }
      if (_tabEndRegex.hasMatch(line)) {
        inTab = false;
        continue;
      }
      if (!inTab) nonTabLines.add(line);
    }
    final filtered = nonTabLines.join('\n');

    for (final match in _multilineBracketRegex.allMatches(filtered)) {
      final group = match.group(1)!;
      if (group.trim().isEmpty) continue;
      final unknowns = <String>{};
      parser.parseChordFragments(group, unknowns);
      if (unknowns.isNotEmpty) {
        final token = unknowns.first;
        return 'Unrecognized chord "$token" for ${chordsNotation.name} notation.';
      }
    }
    return null;
  }

  String _transformDoubleLines(
    String input,
    List<String>? Function(String first, String second) transformer,
  ) {
    final inputLines = input.split('\n');
    final lines = <String>[];
    var i = 0;
    while (i < inputLines.length) {
      final line = inputLines[i++];
      if (i >= inputLines.length) {
        lines.add(line);
        continue;
      }
      final next = inputLines[i];
      final result = transformer(line, next);
      if (result == null) {
        lines.add(line);
      } else {
        lines.addAll(result);
        i++;
      }
    }
    return lines.join('\n');
  }

  bool _hasChords(String line) => line.contains('[') && line.contains(']');

  bool _hasOnlyChords(String line) {
    if (!_hasChords(line)) return false;
    return line.replaceAll(_bracketGroupRegex, '').trim().isEmpty;
  }

  String _trimChordsLine(String line) {
    return line
        .trim()
        .replaceAll(RegExp(r'\[ +'), '[')
        .replaceAll(RegExp(r' +\]'), ']')
        .replaceAll(RegExp(r' +'), ' ');
  }

  (int, int) _findLineRange(String text, int at) {
    final before = text.substring(0, at);
    final after = text.substring(at);
    final beforeIndex = before.lastIndexOf('\n') + 1;
    final afterIdx = after.indexOf('\n');
    final afterIndex2 = afterIdx == -1
        ? text.length
        : (afterIdx + before.length + 1).clamp(0, text.length);
    return (beforeIndex, afterIndex2);
  }
}
