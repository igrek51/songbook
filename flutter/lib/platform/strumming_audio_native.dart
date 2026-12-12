import 'dart:async';

import 'package:flutter/services.dart';

import '../core/chords/diagram/strumming_pattern.dart';
import 'strumming_audio.dart';

class _NativeStrummingAudioEngine implements StrummingAudioEngine {
  @override
  void playStroke(StrumStroke stroke, {bool accented = false}) {
    if (stroke == StrumStroke.rest) return;
    try {
      unawaited(SystemSound.play(SystemSoundType.click));
    } catch (_) {
      // Ignore in headless/test environments without platform sound channel.
    }
  }

  @override
  void dispose() {}
}

StrummingAudioEngine createPlatformStrummingAudioEngine() =>
    _NativeStrummingAudioEngine();
