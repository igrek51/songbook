import 'package:web/web.dart' as web;

import '../core/chords/diagram/strumming_pattern.dart';
import 'strumming_audio.dart';

/// Zero-dependency Web Audio API synthesizer producing distinct percussive
/// down-strum, up-strum, and muted-chuck cues with zero asset overhead.
class _WebStrummingAudioEngine implements StrummingAudioEngine {
  web.AudioContext? _ctx;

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

  @override
  void playStroke(StrumStroke stroke, {bool accented = false}) {
    if (stroke == StrumStroke.rest) return;
    final ctx = _ensureContext();
    if (ctx == null) return;

    try {
      final now = ctx.currentTime;
      final osc = ctx.createOscillator();
      final gain = ctx.createGain();

      switch (stroke) {
        case StrumStroke.down:
          osc.type = 'triangle';
          final startFreq = accented ? 220.0 : 196.0;
          osc.frequency.setValueAtTime(startFreq, now);
          osc.frequency.exponentialRampToValueAtTime(110.0, now + 0.085);
          gain.gain.setValueAtTime(accented ? 0.22 : 0.14, now);
          gain.gain.exponentialRampToValueAtTime(0.001, now + 0.09);
        case StrumStroke.up:
          osc.type = 'triangle';
          osc.frequency.setValueAtTime(330.0, now);
          osc.frequency.exponentialRampToValueAtTime(247.0, now + 0.065);
          gain.gain.setValueAtTime(0.12, now);
          gain.gain.exponentialRampToValueAtTime(0.001, now + 0.07);
        case StrumStroke.mute:
          osc.type = 'square';
          osc.frequency.setValueAtTime(135.0, now);
          osc.frequency.exponentialRampToValueAtTime(60.0, now + 0.035);
          gain.gain.setValueAtTime(0.11, now);
          gain.gain.exponentialRampToValueAtTime(0.001, now + 0.04);
        case StrumStroke.rest:
          return;
      }

      osc.connect(gain);
      gain.connect(ctx.destination);
      osc.start(now);
      osc.stop(now + 0.1);
    } catch (_) {
      // Ignore Web Audio autoplay restriction errors before user gesture.
    }
  }

  @override
  void dispose() {
    try {
      _ctx?.close();
    } catch (_) {}
    _ctx = null;
  }
}

StrummingAudioEngine createPlatformStrummingAudioEngine() =>
    _WebStrummingAudioEngine();
