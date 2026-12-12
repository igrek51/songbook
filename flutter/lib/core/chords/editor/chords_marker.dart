import '../parser/chord_parser.dart';

class ChordSegment {
  const ChordSegment({required this.chord, required this.start});

  final String chord;
  final int start;
}

class ChordSegmentDetector {
  const ChordSegmentDetector();

  static final RegExp _bracketRegex = RegExp(r'\[(.*?)\]');

  List<ChordSegment> detectChords(String line) {
    final segments = <ChordSegment>[];
    for (final match in _bracketRegex.allMatches(line)) {
      segments.add(ChordSegment(chord: match.group(1)!, start: match.start));
    }
    return segments;
  }

  List<ChordSegment> detectChordsUnaligned(String line) {
    final segments = <ChordSegment>[];
    var offset = 0;
    for (final match in _bracketRegex.allMatches(line)) {
      segments.add(
        ChordSegment(chord: match.group(1)!, start: match.start - offset),
      );
      offset += 2;
    }
    return segments;
  }
}

class ChordSegmentApplier {
  const ChordSegmentApplier();

  static final RegExp _lettersOnly = RegExp(r'^\p{L}+$', unicode: true);

  String applyChords(String line, List<ChordSegment> chords) {
    if (chords.isEmpty) return line;
    var maxStart = 0;
    for (final c in chords) {
      if (c.start > maxStart) maxStart = c.start;
    }
    var result = line.padRight(maxStart, ' ');
    for (final chord in chords.reversed) {
      final split = _splitPoint(chord.start, line);
      final before = split <= result.length ? result.substring(0, split) : result;
      final after = split <= result.length ? result.substring(split) : '';
      result = '$before[${chord.chord}]$after';
    }
    return result;
  }

  int _splitPoint(int draft, String line) {
    final clamped = draft.clamp(0, line.length);
    final before = line.substring(0, clamped);
    final after = line.substring(clamped);

    // Solve "w[a]ord" 1-character unalignment at word start.
    final minus2 = before.length >= 2
        ? before.substring(before.length - 2, before.length - 1)
        : '';
    final minus1 = before.isNotEmpty ? before.substring(before.length - 1) : '';
    final plus1 = after.isNotEmpty ? after.substring(0, 1) : '';

    if ((minus2.isEmpty || !_hasLetters(minus2)) &&
        minus1.isNotEmpty &&
        _hasLetters(minus1) &&
        plus1.isNotEmpty &&
        _hasLetters(plus1)) {
      return draft - 1;
    }
    return draft;
  }

  bool _hasLetters(String s) => _lettersOnly.hasMatch(s);
}

/// Scans unmarked lines from right to left and wraps recognized chords in `[...]`.
class ChordsMarker {
  ChordsMarker(this.chordParser);

  final ChordParser chordParser;
  final List<String> allMarkedChords = <String>[];

  static final RegExp _spaceSplit = RegExp(r'(?<= )|(?= )');

  String detectAndMarkChords(String lyrics, {bool keepIndentation = false}) {
    return lyrics
        .split('\n')
        .map((line) {
          if (line.contains('[') || line.contains(']')) {
            return line;
          }
          return _markChordsInSentence(line, keepIndentation: keepIndentation);
        })
        .join('\n');
  }

  String _markChordsInSentence(
    String sentence, {
    required bool keepIndentation,
  }) {
    final words = sentence.split(_spaceSplit);
    final chordsFound = <String>[];
    final wordsIngredients = <String>[];
    var wordsConsumed = 0;

    for (var i = words.length - 1; i >= 0; i--) {
      final word = words[i];
      if (word.trim().isEmpty) {
        wordsIngredients.add(word);
        wordsConsumed++;
        continue;
      }
      if (!chordParser.isWordAChord(word)) {
        break;
      }
      wordsConsumed++;
      if (keepIndentation && _allFragmentsAreChords(wordsIngredients)) {
        _removeLastSpace(wordsIngredients);
        _removeLastSpace(wordsIngredients);
      }
      wordsIngredients.add('[$word]');
      chordsFound.add(word);
    }

    allMarkedChords.addAll(chordsFound);
    final remainingCount = words.length - wordsConsumed;
    for (var i = remainingCount - 1; i >= 0; i--) {
      wordsIngredients.add(words[i]);
    }

    if (chordsFound.isEmpty) return sentence;
    return wordsIngredients.reversed.join();
  }

  bool _allFragmentsAreChords(List<String> list) {
    for (final fragment in list) {
      final trimmed = fragment.trim();
      if (trimmed.isEmpty) continue;
      if (!(trimmed.startsWith('[') && trimmed.endsWith(']'))) {
        return false;
      }
    }
    return true;
  }

  void _removeLastSpace(List<String> list) {
    list.removeWhere((e) => e.isEmpty);
    if (list.isNotEmpty && list.last.startsWith(' ')) {
      list[list.length - 1] = list.last.substring(1);
    }
  }
}
