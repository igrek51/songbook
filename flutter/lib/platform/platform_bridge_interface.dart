import 'package:flutter/foundation.dart';

enum PlatformEventType {
  volumeUp,
  volumeDown,
  mediaPlayPause,
  mediaNext,
  mediaPrevious,
  deepLink,
}

@immutable
class PlatformEvent {
  const PlatformEvent({required this.type, this.payload});

  final PlatformEventType type;
  final String? payload;

  static PlatformEvent? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final typeName = raw['type']?.toString();
    return switch (typeName) {
      'volume_up' => const PlatformEvent(type: PlatformEventType.volumeUp),
      'volume_down' => const PlatformEvent(type: PlatformEventType.volumeDown),
      'media_play_pause' => const PlatformEvent(
        type: PlatformEventType.mediaPlayPause,
      ),
      'media_next' => const PlatformEvent(type: PlatformEventType.mediaNext),
      'media_previous' => const PlatformEvent(
        type: PlatformEventType.mediaPrevious,
      ),
      'deep_link' => PlatformEvent(
        type: PlatformEventType.deepLink,
        payload: raw['url']?.toString(),
      ),
      _ => null,
    };
  }
}

@immutable
class PickedTextFile {
  const PickedTextFile({required this.name, required this.content});

  final String name;
  final String content;
}

/// Cross-platform hardware, file I/O, SAF folder backup, and deep-link bridge.
abstract interface class PlatformBridge {
  bool get supportsSafFolderBackup;
  bool get supportsNativeFilePicker;

  Stream<PlatformEvent> get events;

  Future<void> setWakeLock(bool enabled);
  Future<void> setVolumeKeyIntercept(bool enabled);
  Future<void> setMediaButtonIntercept(bool enabled);
  Future<String?> getInitialDeepLink();

  Future<String?> pickBackupFolder();
  Future<bool> writeBackupToFolder({
    required String folderUri,
    required String filename,
    required String content,
    String mimeType = 'application/json',
  });
  Future<String?> readBackupFromFolder({
    required String folderUri,
    required String filename,
  });

  Future<PickedTextFile?> pickOpenTextFile();
  Future<bool> saveTextFile({
    required String suggestedName,
    required String content,
    String mimeType = 'application/json',
  });
}

/// No-op implementation useful in unit/widget tests or unsupported platforms.
class NoopPlatformBridge implements PlatformBridge {
  @override
  bool get supportsSafFolderBackup => false;

  @override
  bool get supportsNativeFilePicker => false;

  @override
  Stream<PlatformEvent> get events => const Stream<PlatformEvent>.empty();

  @override
  Future<void> setWakeLock(bool enabled) async {}

  @override
  Future<void> setVolumeKeyIntercept(bool enabled) async {}

  @override
  Future<void> setMediaButtonIntercept(bool enabled) async {}

  @override
  Future<String?> getInitialDeepLink() async => null;

  @override
  Future<String?> pickBackupFolder() async => null;

  @override
  Future<bool> writeBackupToFolder({
    required String folderUri,
    required String filename,
    required String content,
    String mimeType = 'application/json',
  }) async => false;

  @override
  Future<String?> readBackupFromFolder({
    required String folderUri,
    required String filename,
  }) async => null;

  @override
  Future<PickedTextFile?> pickOpenTextFile() async => null;

  @override
  Future<bool> saveTextFile({
    required String suggestedName,
    required String content,
    String mimeType = 'application/json',
  }) async => false;
}
