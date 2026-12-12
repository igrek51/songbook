import '../core/chords/diagram/strumming_pattern.dart';
import 'strumming_audio_native.dart'
    if (dart.library.js_interop) 'strumming_audio_web.dart' as impl;

/// Lightweight cross-platform audio feedback for strumming pattern playback.
abstract interface class StrummingAudioEngine {
  void playStroke(StrumStroke stroke, {bool accented = false});
  void dispose();
}

StrummingAudioEngine createStrummingAudioEngine() =>
    impl.createPlatformStrummingAudioEngine();
