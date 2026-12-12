import 'dart:io' show Platform;
import 'dart:ui' show Size;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:window_manager/window_manager.dart';

const Size _phonePresetSize = Size(450, 800);
const Size _desktopPresetSize = Size(1100, 760);

bool _isDesktopPreset = false;

Future<void> initializeDesktopWindow() async {
  if (!Platform.isLinux) return;
  try {
    final window = WindowManager.instance.getCurrent();
    window?.setSize(_phonePresetSize.toNative(), false);
  } catch (e) {
    debugPrint('Desktop window setup skipped: $e');
  }
}

Future<void> toggleDesktopWindowPreset() async {
  if (!Platform.isLinux) return;
  try {
    _isDesktopPreset = !_isDesktopPreset;
    final target = _isDesktopPreset ? _desktopPresetSize : _phonePresetSize;
    WindowManager.instance.getCurrent()?.setSize(target.toNative(), false);
  } catch (e) {
    debugPrint('Desktop window toggle skipped: $e');
  }
}
