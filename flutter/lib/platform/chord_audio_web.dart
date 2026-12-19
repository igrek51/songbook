import 'dart:js_interop';

import 'package:web/web.dart' as web;

import '../core/chords/audio/guitar_chord_synthesizer.dart';
import 'chord_audio.dart';

/// Web Audio API acoustic guitar chord player using pure-Dart Karplus-Strong
/// PCM buffers played via `AudioBufferSourceNode`.
class _WebChordAudioPlayer extends BaseChordAudioPlayer {
  web.AudioContext? _ctx;
  web.AudioBufferSourceNode? _activeSource;
  web.GainNode? _activeGain;

  web.AudioContext? _ensureContext() {
    try {
      final ctx = _ctx ??= web.AudioContext();
      if (ctx.state == 'suspended') {
        ctx.resume();
      }
      return ctx;
    } catch (_) {
      return null;
    }
  }

  void _fadeOutActive(web.AudioContext ctx) {
    final prevSrc = _activeSource;
    final prevGain = _activeGain;
    _activeSource = null;
    _activeGain = null;
    if (prevSrc == null || prevGain == null) return;
    try {
      final now = ctx.currentTime;
      prevGain.gain.cancelScheduledValues(now);
      prevGain.gain.setValueAtTime(prevGain.gain.value, now);
      prevGain.gain.linearRampToValueAtTime(0.0001, now + 0.025);
      prevSrc.stop(now + 0.03);
    } catch (_) {}
  }

  @override
  void playMidiNotes(List<int> midiNotes) {
    if (midiNotes.isEmpty) return;
    final ctx = _ensureContext();
    if (ctx == null) return;

    try {
      const sampleRate = GuitarChordSynthesizer.defaultSampleRate;
      final samples = GuitarChordSynthesizer.synthesize(
        midiNotes,
        sampleRate: sampleRate,
      );
      if (samples.isEmpty) return;

      _fadeOutActive(ctx);

      final now = ctx.currentTime;
      final buffer = ctx.createBuffer(1, samples.length, sampleRate);
      buffer.copyToChannel(samples.toJS, 0);

      final src = ctx.createBufferSource();
      src.buffer = buffer;

      final gain = ctx.createGain();
      gain.gain.setValueAtTime(0.95, now);

      src.connect(gain);
      gain.connect(ctx.destination);
      src.start(now);

      _activeSource = src;
      _activeGain = gain;
    } catch (_) {
      // Ignore Web Audio autoplay/context errors.
    }
  }

  @override
  void dispose() {
    final ctx = _ctx;
    if (ctx != null) {
      _fadeOutActive(ctx);
      try {
        ctx.close();
      } catch (_) {}
    }
    _ctx = null;
  }
}

ChordAudioPlayer createPlatformChordAudioPlayer() => _WebChordAudioPlayer();
