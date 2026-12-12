import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart' show MethodChannel;

const MethodChannel _windowChannel = MethodChannel('dev.igrek.songbook/window');

bool _isDesktopPreset = false;

Future<void> initializeDesktopWindow() async {
  // Default Linux dev window size (450x800) and title are set natively in
  // linux/runner/my_application.cc without any native C++ plugin hooks.
}

Future<void> toggleDesktopWindowPreset() async {
  if (!Platform.isLinux) return;
  try {
    _isDesktopPreset = !_isDesktopPreset;
    await _windowChannel.invokeMethod<void>('setSize', <String, int>{
      'width': _isDesktopPreset ? 1100 : 450,
      'height': _isDesktopPreset ? 760 : 800,
    });
  } catch (e) {
    debugPrint('Desktop window toggle skipped: $e');
  }
}
