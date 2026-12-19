import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/chords/chords.dart';
import '../core/models/enums.dart';
import 'chord_audio_native.dart'
    if (dart.library.js_interop) 'chord_audio_web.dart'
    as impl;

/// Platform audio player that strums acoustic guitar chords from either a
/// parsed chord name or an explicit 6-string guitar voicing.
abstract interface class ChordAudioPlayer {
  /// Resolves [chordName] (in [notation]) to an acoustic guitar voicing and
  /// plays it. Always plays on guitar regardless of selected diagram instrument.
  void playChordName(
    String chordName, {
    ChordsNotation notation = ChordsNotation.english,
  });

  /// Plays an explicit 6-string guitar fret voicing (`-1` muted, `0` open,
  /// `>0` fretted) in standard EADGBE tuning.
  void playGuitarFrets(List<int> frets);

  /// Plays explicit MIDI note numbers ordered low-to-high on acoustic guitar.
  void playMidiNotes(List<int> midiNotes);

  void dispose();
}

/// Base mixin sharing chord-name / fret-list resolution across Web and Native.
abstract class BaseChordAudioPlayer implements ChordAudioPlayer {
  @override
  void playChordName(
    String chordName, {
    ChordsNotation notation = ChordsNotation.english,
  }) {
    final notes = GuitarChordSynthesizer.resolveGuitarMidiNotes(
      chordName,
      sourceNotation: notation,
    );
    if (notes.isEmpty) return;
    playMidiNotes(notes);
  }

  @override
  void playGuitarFrets(List<int> frets) {
    final notes = GuitarChordSynthesizer.midiNotesFromGuitarFrets(frets);
    if (notes.isEmpty) return;
    playMidiNotes(notes);
  }
}

ChordAudioPlayer createChordAudioPlayer() => impl.createPlatformChordAudioPlayer();

final chordAudioPlayerProvider = Provider<ChordAudioPlayer>((ref) {
  final player = createChordAudioPlayer();
  ref.onDispose(player.dispose);
  return player;
});
