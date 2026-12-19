import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import '../core/chords/audio/guitar_chord_synthesizer.dart';
import 'chord_audio.dart';
import 'platform_bridge_native.dart';

/// Native (Android & Linux desktop) acoustic guitar chord player.
///
/// On Android, streams pure-Dart synthesized 16-bit PCM to `MainActivity`
/// `AudioTrack`. On Linux desktop, writes a temporary WAV and plays via
/// `paplay` (PulseAudio/PipeWire) or `aplay` (ALSA).
class _NativeChordAudioPlayer extends BaseChordAudioPlayer {
  Process? _desktopProcess;
  File? _tempWavFile;
  int _playSeq = 0;

  @override
  void playMidiNotes(List<int> midiNotes) {
    if (midiNotes.isEmpty) return;
    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      return;
    }

    const sampleRate = GuitarChordSynthesizer.defaultSampleRate;
    final samples = GuitarChordSynthesizer.synthesize(
      midiNotes,
      sampleRate: sampleRate,
    );
    if (samples.isEmpty) return;

    if (Platform.isAndroid) {
      final pcm16 = GuitarChordSynthesizer.encodePcm16(samples);
      unawaited(
        kSongbookPlatformMethodChannel
            .invokeMethod<bool>('playPcmAudio', <String, Object?>{
              'pcm16': pcm16,
              'sampleRate': sampleRate,
            })
            .catchError((Object _) => false),
      );
      return;
    }

    if (Platform.isLinux) {
      unawaited(_playDesktopWav(samples, sampleRate));
    }
  }

  Future<void> _playDesktopWav(Float32List samples, int sampleRate) async {
    final seq = ++_playSeq;
    try {
      _desktopProcess?.kill();
      _desktopProcess = null;

      final wav = GuitarChordSynthesizer.encodeWav(
        samples,
        sampleRate: sampleRate,
      );
      final file = _tempWavFile ??= File(
        '${Directory.systemTemp.path}/songbook_chord_$pid.wav',
      );
      await file.writeAsBytes(wav, flush: true);
      if (seq != _playSeq) return;

      Process? proc;
      try {
        proc = await Process.start('paplay', [file.path]);
      } on ProcessException {
        try {
          proc = await Process.start('aplay', ['-q', file.path]);
        } on ProcessException {
          proc = null;
        }
      }
      if (proc == null) return;
      if (seq != _playSeq) {
        proc.kill();
        return;
      }
      _desktopProcess = proc;
      unawaited(
        proc.exitCode.then((_) {
          if (_desktopProcess == proc) {
            _desktopProcess = null;
          }
        }),
      );
    } catch (_) {
      // Ignore audio output errors on headless Linux environments.
    }
  }

  @override
  void dispose() {
    try {
      _desktopProcess?.kill();
    } catch (_) {}
    _desktopProcess = null;
    try {
      if (_tempWavFile != null && _tempWavFile!.existsSync()) {
        _tempWavFile!.deleteSync();
      }
    } catch (_) {}
    _tempWavFile = null;
  }
}

ChordAudioPlayer createPlatformChordAudioPlayer() => _NativeChordAudioPlayer();
