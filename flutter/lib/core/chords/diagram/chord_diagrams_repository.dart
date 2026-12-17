import '../../models/enums.dart';
import '../model/note.dart';
import '../parser/chord_parser.dart';
import '../render/chords_notation_converter.dart';
import '../syntax/chord_names.dart';
import 'chord_diagrams_data.dart';
import 'piano_chord_calculator.dart';

/// Physical tuning & string metadata for fretted instruments.
class InstrumentSpec {
  const InstrumentSpec({
    required this.instrument,
    required this.stringLabels,
    required this.openMidiNotes,
  });

  final ChordsInstrument instrument;

  /// String names ordered from lowest-index string in voicing data to highest.
  /// Guitar: E A D G B e; Ukulele: G C E A; Mandolin: G D A E.
  final List<String> stringLabels;

  /// Standard MIDI note numbers for each open string (matching [stringLabels]).
  final List<int> openMidiNotes;

  int get stringCount => stringLabels.length;

  static const guitar = InstrumentSpec(
    instrument: ChordsInstrument.guitar,
    stringLabels: ['E', 'A', 'D', 'G', 'B', 'e'],
    openMidiNotes: [40, 45, 50, 55, 59, 64],
  );

  static const ukulele = InstrumentSpec(
    instrument: ChordsInstrument.ukulele,
    stringLabels: ['G', 'C', 'E', 'A'],
    openMidiNotes: [67, 60, 64, 69],
  );

  static const mandolin = InstrumentSpec(
    instrument: ChordsInstrument.mandolin,
    stringLabels: ['G', 'D', 'A', 'E'],
    openMidiNotes: [55, 62, 69, 76],
  );

  static InstrumentSpec? forInstrument(ChordsInstrument instrument) {
    return switch (instrument) {
      ChordsInstrument.guitar => guitar,
      ChordsInstrument.ukulele => ukulele,
      ChordsInstrument.mandolin => mandolin,
      ChordsInstrument.piano => null,
    };
  }
}

/// Optional barre arc spanning [startString]..[endString] on [fret].
class BarreSpan {
  const BarreSpan({
    required this.fret,
    required this.startString,
    required this.endString,
  });

  final int fret;
  final int startString;
  final int endString;
}

/// Parsed fretted voicing (e.g. `x,3,2,0,1,0`) ready for vector rendering.
class FretboardVoicing {
  const FretboardVoicing({
    required this.rawCode,
    required this.frets,
    required this.baseFret,
    required this.fretCount,
    this.barre,
  });

  /// Original comma-separated code like `x,3,2,0,1,0`.
  final String rawCode;

  /// Fret number per string (`-1` muted, `0` open, `>0` fretted).
  final List<int> frets;

  /// First displayed fret (1 when open/near nut, otherwise `minPositiveFret`).
  final int baseFret;

  /// Number of fret rows/columns to draw (at least 4).
  final int fretCount;

  /// Detected barre span if applicable.
  final BarreSpan? barre;

  bool get startsAtNut => baseFret == 1;

  static FretboardVoicing? tryParse(
    String code, {
    int? expectedStrings,
    int minFretsShown = 4,
  }) {
    final parts = code.split(',');
    if (parts.isEmpty) return null;
    if (expectedStrings != null && parts.length != expectedStrings) return null;

    final frets = <int>[];
    for (final raw in parts) {
      final token = raw.trim().toLowerCase();
      if (token == 'x') {
        frets.add(-1);
      } else {
        final parsed = int.tryParse(token);
        if (parsed == null || parsed < 0 || parsed > 24) return null;
        frets.add(parsed);
      }
    }

    return fromFrets(frets, rawCode: code, minFretsShown: minFretsShown);
  }

  static FretboardVoicing fromFrets(
    List<int> frets, {
    String? rawCode,
    int minFretsShown = 4,
  }) {
    final positives = frets.where((f) => f > 0).toList();
    final minFret = positives.isEmpty
        ? 0
        : positives.reduce((a, b) => a < b ? a : b);
    final maxFret = positives.isEmpty
        ? 0
        : positives.reduce((a, b) => a > b ? a : b);

    final baseFret = maxFret <= minFretsShown ? 1 : minFret;
    final span = maxFret == 0 ? minFretsShown : (maxFret - baseFret + 1);
    final fretCount = span < minFretsShown ? minFretsShown : span;

    final barre = _detectBarre(frets, minFret);
    final encoded =
        rawCode ?? frets.map((f) => f < 0 ? 'x' : '$f').join(',');

    return FretboardVoicing(
      rawCode: encoded,
      frets: List<int>.unmodifiable(frets),
      baseFret: baseFret,
      fretCount: fretCount,
      barre: barre,
    );
  }

  static BarreSpan? _detectBarre(List<int> frets, int minFret) {
    if (minFret <= 0) return null;
    final indices = <int>[];
    for (var i = 0; i < frets.length; i++) {
      if (frets[i] == minFret) indices.add(i);
    }
    if (indices.length < 2) return null;

    final first = indices.first;
    final last = indices.last;
    if (last - first < 1) return null;

    // A barre cannot span across an open or muted string in between, or a lower fret.
    for (var i = first; i <= last; i++) {
      if (frets[i] < minFret) return null;
    }

    // Require at least 3 strings covered or adjacent double-stop at fret >= 1
    // when >= 4 fretted strings total (standard guitar barre heuristic).
    final frettedTotal = frets.where((f) => f > 0).length;
    if (indices.length >= 3 || (frettedTotal >= 4 && last - first >= 2)) {
      return BarreSpan(fret: minFret, startString: first, endString: last);
    }
    return null;
  }
}

/// Pure-Dart repository for Guitar, Ukulele, Mandolin, and Piano chord diagrams.
class ChordDiagramsRepository {
  ChordDiagramsRepository._();

  static const Map<String, List<String>> _enharmonicPrefixAliases = {
    'C#': ['Db'],
    'D#': ['Eb'],
    'F#': ['Gb'],
    'G#': ['Ab'],
    'Bb': ['A#'],
  };

  static final Map<String, List<String>> guitarDiagrams = _expandAliases(
    guitarChordDiagramsBase,
  );
  static final Map<String, List<String>> ukuleleDiagrams = _expandAliases(
    ukuleleChordDiagramsBase,
  );
  static final Map<String, List<String>> mandolinDiagrams = _expandAliases(
    mandolinChordDiagramsBase,
  );

  static Map<String, List<String>> _expandAliases(
    Map<String, List<String>> base,
  ) {
    final out = Map<String, List<String>>.of(base);
    _enharmonicPrefixAliases.forEach((prefix, aliases) {
      for (final entry in base.entries) {
        if (!entry.key.startsWith(prefix)) continue;
        final suffix = entry.key.substring(prefix.length);
        for (final alias in aliases) {
          out.putIfAbsent('$alias$suffix', () => entry.value);
        }
      }
    });
    return Map<String, List<String>>.unmodifiable(out);
  }

  static Map<String, List<String>> rawMapFor(ChordsInstrument instrument) {
    return switch (instrument) {
      ChordsInstrument.guitar => guitarDiagrams,
      ChordsInstrument.ukulele => ukuleleDiagrams,
      ChordsInstrument.mandolin => mandolinDiagrams,
      ChordsInstrument.piano => const {},
    };
  }

  /// Convert a chord string from [sourceNotation] to English chord lookup key.
  static String toEnglishChordName(
    String chordName, {
    ChordsNotation sourceNotation = ChordsNotation.english,
    bool forceSharp = false,
  }) {
    final trimmed = chordName.trim();
    if (trimmed.isEmpty) return '';
    if (sourceNotation == ChordsNotation.english && !forceSharp) return trimmed;
    final converter = ChordsNotationConverter(
      fromNotation: sourceNotation,
      toNotation: ChordsNotation.english,
      forceSharps: forceSharp,
    );
    return converter.convertChordFragments(trimmed).trim();
  }

  /// Convert an English chord name to display [targetNotation].
  static String toDisplayChordName(
    String englishChordName, {
    required ChordsNotation targetNotation,
    bool forceSharp = false,
  }) {
    if (targetNotation == ChordsNotation.english && !forceSharp) {
      return englishChordName;
    }
    final converter = ChordsNotationConverter(
      fromNotation: ChordsNotation.english,
      toNotation: targetNotation,
      forceSharps: forceSharp,
    );
    return converter.convertChordFragments(englishChordName).trim();
  }

  /// Lookup all parsed fretted voicings for [chordName] on [instrument].
  static List<FretboardVoicing> findFrettedVoicings(
    String chordName, {
    required ChordsInstrument instrument,
    ChordsNotation sourceNotation = ChordsNotation.english,
  }) {
    final spec = InstrumentSpec.forInstrument(instrument);
    if (spec == null) return const [];

    final eng = toEnglishChordName(chordName, sourceNotation: sourceNotation);
    if (eng.isEmpty) return const [];

    final map = rawMapFor(instrument);
    var codes = map[eng];

    // Fallback: try toggling sharp/flat root spelling if exact lookup missed.
    if (codes == null) {
      final parsed = ChordParser(ChordsNotation.english).parseGeneralChord(eng);
      if (parsed != null) {
        final altSharp = toEnglishChordName(
          chordName,
          sourceNotation: sourceNotation,
          forceSharp: true,
        );
        codes = map[altSharp];
        if (codes == null) {
          final base = parsed.baseChord;
          final rootSharp = ChordNames
              .validMajorChordNames[ChordsNotation.english]![base.noteIndex]
              .first;
          final baseKey = base.minor
              ? '${rootSharp}m${base.suffix}'
              : '$rootSharp${base.suffix}';
          codes = map[baseKey];
        }
      }
    }

    if (codes == null || codes.isEmpty) return const [];
    return [
      for (final code in codes)
        ?FretboardVoicing.tryParse(code, expectedStrings: spec.stringCount),
    ];
  }

  static bool hasDiagram(
    String chordName, {
    required ChordsInstrument instrument,
    ChordsNotation sourceNotation = ChordsNotation.english,
  }) {
    if (instrument == ChordsInstrument.piano) {
      return PianoChordCalculator.calculate(
            chordName,
            sourceNotation: sourceNotation,
          ) !=
          null;
    }
    return findFrettedVoicings(
      chordName,
      instrument: instrument,
      sourceNotation: sourceNotation,
    ).isNotEmpty;
  }

  /// Canonical 12 root notes in English matching the chord diagram base maps.
  static const List<String> canonicalEnglishRoots = [
    'C',
    'C#',
    'D',
    'D#',
    'E',
    'F',
    'F#',
    'G',
    'G#',
    'A',
    'Bb',
    'B',
  ];

  /// Return all English chord names available for [instrument] starting with
  /// [rootNote] (e.g. `Note.c` returns `C`, `Cm`, `C7`, `Cmaj7`, ...).
  static List<String> listChordsForRoot(
    ChordsInstrument instrument,
    Note rootNote,
  ) {
    final canonicalRoot = canonicalEnglishRoots[rootNote.noteIndex];

    if (instrument == ChordsInstrument.piano) {
      return [
        for (final suffix in PianoChordCalculator.canonicalBrowseSuffixes)
          '$canonicalRoot$suffix',
      ];
    }

    final baseMap = switch (instrument) {
      ChordsInstrument.guitar => guitarChordDiagramsBase,
      ChordsInstrument.ukulele => ukuleleChordDiagramsBase,
      ChordsInstrument.mandolin => mandolinChordDiagramsBase,
      ChordsInstrument.piano => const <String, List<String>>{},
    };

    final matches = <String>[];
    for (final key in baseMap.keys) {
      if (_matchesRoot(key, canonicalRoot)) {
        matches.add(key);
      }
    }
    return matches;
  }

  static bool _matchesRoot(String chordKey, String root) {
    if (!chordKey.startsWith(root)) return false;
    // Prevent 'C' from matching 'C#' or 'Cb'
    if (root.length == 1 && chordKey.length > 1) {
      final second = chordKey[1];
      if (second == '#' || second == 'b') return false;
    }
    return true;
  }
}
