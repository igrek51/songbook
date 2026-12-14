import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import '../core/chords/diagram/strumming_pattern.dart';
import 'platform_bridge_native.dart';
import 'strumming_audio.dart';

class _NativeStrummingAudioEngine implements StrummingAudioEngine {
  @override
  void playStroke(StrumStroke stroke, {bool accented = false}) {
    if (stroke == StrumStroke.rest) return;
    final strokeType = switch (stroke) {
      StrumStroke.down => 'down',
      StrumStroke.up => 'up',
      StrumStroke.mute => 'mute',
      StrumStroke.rest => 'rest',
    };
    if (Platform.isAndroid) {
      unawaited(
        kSongbookPlatformMethodChannel
            .invokeMethod<bool>('playStrumTone', {'strokeType': strokeType})
            .catchError((Object _) => false),
      );
      return;
    }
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
