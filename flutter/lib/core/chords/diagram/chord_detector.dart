import '../../models/enums.dart';
import 'chord_diagrams_repository.dart';

/// A detected chord candidate returned by [ChordDetector].
class DetectedChordMatch {
  const DetectedChordMatch({
    required this.englishName,
    required this.displayName,
    required this.isExactVoicingMatch,
    required this.score,
    required this.soundingNotes,
  });

  final String englishName;
  final String displayName;
  final bool isExactVoicingMatch;
  final int score;
  final List<String> soundingNotes;
}

class _ChordTemplate {
  const _ChordTemplate(this.suffix, this.intervals, this.priority);

  final String suffix;
  final Set<int> intervals;
  final int priority;
}

/// Pure-Dart reverse chord detector: identifies chord names from tapped fret
/// positions on Guitar, Ukulele, or Mandolin, or from selected keys on a Piano.
abstract final class ChordDetector {
  static const List<String> _sharpNoteNames = [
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
    'A#',
    'B',
  ];

  static const List<_ChordTemplate> _templates = [
    _ChordTemplate('', {0, 4, 7}, 100),
    _ChordTemplate('m', {0, 3, 7}, 98),
    _ChordTemplate('5', {0, 7}, 90),
    _ChordTemplate('7', {0, 4, 7, 10}, 95),
    _ChordTemplate('m7', {0, 3, 7, 10}, 94),
    _ChordTemplate('maj7', {0, 4, 7, 11}, 93),
    _ChordTemplate('sus4', {0, 5, 7}, 88),
    _ChordTemplate('sus2', {0, 2, 7}, 87),
    _ChordTemplate('6', {0, 4, 7, 9}, 85),
    _ChordTemplate('m6', {0, 3, 7, 9}, 84),
    _ChordTemplate('add9', {0, 2, 4, 7}, 83),
    _ChordTemplate('madd9', {0, 2, 3, 7}, 82),
    _ChordTemplate('dim', {0, 3, 6}, 81),
    _ChordTemplate('dim7', {0, 3, 6, 9}, 80),
    _ChordTemplate('m7b5', {0, 3, 6, 10}, 79),
    _ChordTemplate('aug', {0, 4, 8}, 78),
    _ChordTemplate('7sus4', {0, 5, 7, 10}, 77),
    _ChordTemplate('mMaj7', {0, 3, 7, 11}, 76),
    _ChordTemplate('9', {0, 2, 4, 7, 10}, 75),
    _ChordTemplate('m9', {0, 2, 3, 7, 10}, 74),
    _ChordTemplate('maj9', {0, 2, 4, 7, 11}, 73),
    _ChordTemplate('aug7', {0, 4, 8, 10}, 72),
    _ChordTemplate('7b5', {0, 4, 6, 10}, 71),
    _ChordTemplate('6add9', {0, 2, 4, 7, 9}, 70),
    // Common 5th-omitted jazz/guitar voicings
    _ChordTemplate('7', {0, 4, 10}, 60),
    _ChordTemplate('m7', {0, 3, 10}, 59),
    _ChordTemplate('maj7', {0, 4, 11}, 58),
    _ChordTemplate('9', {0, 2, 4, 10}, 57),
    _ChordTemplate('m9', {0, 2, 3, 10}, 56),
  ];

  /// Detect matching chords for [frets] (`-1` muted, `0` open, `>0` fret) on
  /// [instrument], returning best matches sorted by confidence.
  static List<DetectedChordMatch> detect({
    required ChordsInstrument instrument,
    required List<int> frets,
    ChordsNotation displayNotation = ChordsNotation.english,
    bool forceSharp = false,
    int maxResults = 8,
  }) {
    final spec = InstrumentSpec.forInstrument(instrument);
    if (spec == null || frets.length != spec.stringCount) return const [];

    final soundingMidi = <int>[];
    for (var i = 0; i < frets.length; i++) {
      if (frets[i] >= 0) {
        soundingMidi.add(spec.openMidiNotes[i] + frets[i]);
      }
    }
    if (soundingMidi.isEmpty) return const [];

    final code = frets.map((f) => f < 0 ? 'x' : '$f').join(',');
    final baseMap = switch (instrument) {
      ChordsInstrument.guitar => ChordDiagramsRepository.guitarDiagrams,
      ChordsInstrument.ukulele => ChordDiagramsRepository.ukuleleDiagrams,
      ChordsInstrument.mandolin => ChordDiagramsRepository.mandolinDiagrams,
      ChordsInstrument.piano => const <String, List<String>>{},
    };

    return _detectFromMidi(
      soundingMidi: soundingMidi,
      displayNotation: displayNotation,
      forceSharp: forceSharp,
      maxResults: maxResults,
      exactVoicingCode: code,
      exactVoicingMap: baseMap,
    );
  }

  /// Detect matching chords from selected semitone / MIDI note indices (e.g.,
  /// keys pressed on a 2-octave piano keyboard where `0 = C`, `1 = C#`, ...,
  /// `23 = B` of the second octave).
  static List<DetectedChordMatch> detectFromNotes({
    required Iterable<int> notes,
    ChordsNotation displayNotation = ChordsNotation.english,
    bool forceSharp = false,
    int maxResults = 8,
  }) {
    final sortedMidi = notes.toSet().toList()..sort();
    if (sortedMidi.isEmpty) return const [];
    return _detectFromMidi(
      soundingMidi: sortedMidi,
      displayNotation: displayNotation,
      forceSharp: forceSharp,
      maxResults: maxResults,
    );
  }

  static List<DetectedChordMatch> _detectFromMidi({
    required List<int> soundingMidi,
    required ChordsNotation displayNotation,
    required bool forceSharp,
    required int maxResults,
    String? exactVoicingCode,
    Map<String, List<String>> exactVoicingMap = const {},
  }) {
    final pitchClasses = <int>{for (final m in soundingMidi) ((m % 12) + 12) % 12};
    final lowestMidi = soundingMidi.reduce((a, b) => a < b ? a : b);
    final bassPitchClass = ((lowestMidi % 12) + 12) % 12;

    final soundingNotes = <String>[];
    final seenPc = <int>{};
    for (final midi in soundingMidi) {
      final pc = ((midi % 12) + 12) % 12;
      if (seenPc.add(pc)) {
        soundingNotes.add(
          ChordDiagramsRepository.toDisplayChordName(
            _noteName(pc, forceSharp: forceSharp),
            targetNotation: displayNotation,
            forceSharp: forceSharp,
          ),
        );
      }
    }

    final candidates = <String, DetectedChordMatch>{};

    // 1. Exact voicing lookup in curated instrument database (fretted only).
    if (exactVoicingCode != null && exactVoicingMap.isNotEmpty) {
      for (final entry in exactVoicingMap.entries) {
        if (entry.value.contains(exactVoicingCode)) {
          // Avoid duplicate enharmonic spelling (prefer canonical root names).
          if (!_isPreferredEnglishSpelling(entry.key, forceSharp)) continue;
          final display = ChordDiagramsRepository.toDisplayChordName(
            entry.key,
            targetNotation: displayNotation,
            forceSharp: forceSharp,
          );
          candidates[entry.key] = DetectedChordMatch(
            englishName: entry.key,
            displayName: display,
            isExactVoicingMatch: true,
            score: 500 - entry.key.length,
            soundingNotes: soundingNotes,
          );
        }
      }
    }

    // 2. Pitch-class interval analysis for any arbitrary fingering or piano keys.
    if (pitchClasses.length >= 2) {
      for (final rootPc in pitchClasses) {
        final relative = <int>{
          for (final pc in pitchClasses) (pc - rootPc + 12) % 12,
        };
        for (final tmpl in _templates) {
          if (relative.length == tmpl.intervals.length &&
              relative.containsAll(tmpl.intervals)) {
            final rootName = _noteName(rootPc, forceSharp: forceSharp);
            final bassIsRoot = bassPitchClass == rootPc;
            final engName = bassIsRoot
                ? '$rootName${tmpl.suffix}'
                : '$rootName${tmpl.suffix}/${_noteName(bassPitchClass, forceSharp: forceSharp)}';

            final score = tmpl.priority + (bassIsRoot ? 30 : 0);
            final existing = candidates[engName];
            if (existing == null || score > existing.score) {
              candidates[engName] = DetectedChordMatch(
                englishName: engName,
                displayName: ChordDiagramsRepository.toDisplayChordName(
                  engName,
                  targetNotation: displayNotation,
                  forceSharp: forceSharp,
                ),
                isExactVoicingMatch: existing?.isExactVoicingMatch ?? false,
                score: existing != null && existing.isExactVoicingMatch
                    ? existing.score
                    : score,
                soundingNotes: soundingNotes,
              );
            }
          }
        }
      }
    }

    final sorted = candidates.values.toList()
      ..sort((a, b) {
        final byScore = b.score.compareTo(a.score);
        if (byScore != 0) return byScore;
        return a.englishName.length.compareTo(b.englishName.length);
      });

    if (sorted.length <= maxResults) return sorted;
    return sorted.sublist(0, maxResults);
  }

  static String _noteName(int pc, {required bool forceSharp}) {
    if (!forceSharp && pc == 10) return 'Bb';
    return _sharpNoteNames[pc % 12];
  }

  static bool _isPreferredEnglishSpelling(String chordKey, bool forceSharp) {
    if (forceSharp) {
      return !chordKey.startsWith('Db') &&
          !chordKey.startsWith('Eb') &&
          !chordKey.startsWith('Gb') &&
          !chordKey.startsWith('Ab') &&
          !chordKey.startsWith('Bb');
    }
    return !chordKey.startsWith('Db') &&
        !chordKey.startsWith('Eb') &&
        !chordKey.startsWith('Gb') &&
        !chordKey.startsWith('Ab') &&
        !chordKey.startsWith('A#');
  }
}
