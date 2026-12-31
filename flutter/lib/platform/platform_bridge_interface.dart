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
  const PickedTextFile({
    required this.name,
    required this.content,
    this.hadInvalidUtf8 = false,
  });

  final String name;
  final String content;
  final bool hadInvalidUtf8;
}

@immutable
class PickedBinaryFile {
  const PickedBinaryFile({required this.name, required this.bytes});

  final String name;
  final Uint8List bytes;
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

  Future<PickedBinaryFile?> pickOpenBinaryFile({
    String accept = '.zip,application/zip',
  });
  Future<bool> saveBinaryFile({
    required String suggestedName,
    required Uint8List bytes,
    String mimeType = 'application/zip',
  });

  /// Opens the native OS share sheet (Android `ACTION_SEND` / Web Share API).
  /// Returns `false` if unavailable so callers can fall back to clipboard.
  Future<bool> shareText({required String text, String? subject});

  /// Opens an external HTTP(S) URL in the system browser.
  Future<bool> openExternalUrl(String url);

  /// Plays a short native synthesized strumming stroke tone (`down`, `up`, `mute`).
  /// Returns `false` if unavailable on the current platform.
  Future<bool> playStrumTone(String strokeType);

  /// Returns `true` only on Android builds that ship Google Play In-App Review.
  Future<bool> isInAppReviewSupported();

  /// Requests the official system Google Play In-App Review bottom sheet.
  /// Returns `false` on non-Android or FOSS builds.
  Future<bool> requestInAppReview();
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

  @override
  Future<PickedBinaryFile?> pickOpenBinaryFile({
    String accept = '.zip,application/zip',
  }) async => null;

  @override
  Future<bool> saveBinaryFile({
    required String suggestedName,
    required Uint8List bytes,
    String mimeType = 'application/zip',
  }) async => false;

  @override
  Future<bool> shareText({required String text, String? subject}) async =>
      false;

  @override
  Future<bool> openExternalUrl(String url) async => false;

  @override
  Future<bool> playStrumTone(String strokeType) async => false;

  @override
  Future<bool> isInAppReviewSupported() async => false;

  @override
  Future<bool> requestInAppReview() async => false;
}
