import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../core/chords/editor/song_text_codec.dart';
import '../core/storage/pdf_text_extractor.dart';
import 'platform_bridge_interface.dart';

const MethodChannel kSongbookPlatformMethodChannel = MethodChannel(
  'dev.igrek.songbook/platform',
);
const EventChannel kSongbookPlatformEventChannel = EventChannel(
  'dev.igrek.songbook/platform_events',
);

/// Native platform bridge for Android (Kotlin `MainActivity` MethodChannel +
/// EventChannel) and Linux Desktop (local filesystem backup directory).
class NativePlatformBridge implements PlatformBridge {
  NativePlatformBridge({
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
    bool? forceAndroidChannel,
  }) : _methodChannel = methodChannel ?? kSongbookPlatformMethodChannel,
       _eventChannel = eventChannel ?? kSongbookPlatformEventChannel,
       _useAndroidChannel = forceAndroidChannel ?? Platform.isAndroid;

  final MethodChannel _methodChannel;
  final EventChannel _eventChannel;
  final bool _useAndroidChannel;

  Stream<PlatformEvent>? _cachedEvents;

  @override
  bool get supportsSafFolderBackup => _useAndroidChannel || Platform.isLinux;

  @override
  bool get supportsNativeFilePicker => _useAndroidChannel;

  @override
  Stream<PlatformEvent> get events {
    if (!_useAndroidChannel) {
      return const Stream<PlatformEvent>.empty();
    }
    _cachedEvents ??= _eventChannel
        .receiveBroadcastStream()
        .map(PlatformEvent.fromMap)
        .where((e) => e != null)
        .cast<PlatformEvent>()
        .handleError((Object _) {});
    return _cachedEvents!;
  }

  Future<T?> _invokeSafely<T>(String method, [Map<String, Object?>? args]) async {
    try {
      return await _methodChannel.invokeMethod<T>(method, args);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      rethrow;
    }
  }

  @override
  Future<void> setWakeLock(bool enabled) async {
    if (!_useAndroidChannel) return;
    await _invokeSafely<bool>('setWakeLock', {'enabled': enabled});
  }

  @override
  Future<void> setVolumeKeyIntercept(bool enabled) async {
    if (!_useAndroidChannel) return;
    await _invokeSafely<bool>('setVolumeKeyIntercept', {'enabled': enabled});
  }

  @override
  Future<void> setMediaButtonIntercept(bool enabled) async {
    if (!_useAndroidChannel) return;
    await _invokeSafely<bool>('setMediaButtonIntercept', {'enabled': enabled});
  }

  @override
  Future<String?> getInitialDeepLink() async {
    if (!_useAndroidChannel) return null;
    return _invokeSafely<String>('getInitialDeepLink');
  }

  @override
  Future<String?> pickBackupFolder() async {
    if (_useAndroidChannel) {
      return _invokeSafely<String>('pickSafFolder');
    }
    if (Platform.isLinux) {
      final docs = await getApplicationDocumentsDirectory();
      final dir = Directory('${docs.path}/Songbook');
      if (!dir.existsSync()) {
        dir.createSync(recursive: true);
      }
      return dir.path;
    }
    return null;
  }

  @override
  Future<bool> writeBackupToFolder({
    required String folderUri,
    required String filename,
    required String content,
    String mimeType = 'application/json',
  }) async {
    if (_useAndroidChannel && folderUri.startsWith('content://')) {
      final ok = await _invokeSafely<bool>('writeSafFile', {
        'treeUri': folderUri,
        'filename': filename,
        'content': content,
        'mimeType': mimeType,
      });
      return ok ?? false;
    }
    final dir = Directory(folderUri);
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    final primary = File('${dir.path}/$filename');
    final temp = File('${dir.path}/$filename.tmp');
    await temp.writeAsString(content, flush: true);
    await temp.rename(primary.path);
    return true;
  }

  @override
  Future<String?> readBackupFromFolder({
    required String folderUri,
    required String filename,
  }) async {
    if (_useAndroidChannel && folderUri.startsWith('content://')) {
      return _invokeSafely<String>('readSafFile', {
        'treeUri': folderUri,
        'filename': filename,
      });
    }
    final file = File('$folderUri/$filename');
    if (!file.existsSync()) return null;
    return file.readAsString();
  }

  @override
  Future<PickedTextFile?> pickOpenTextFile() async {
    if (!_useAndroidChannel) return null;
    final raw = await _invokeSafely<Map<Object?, Object?>>('pickOpenTextFile');
    if (raw == null) return null;
    final name = raw['name']?.toString() ?? 'imported.txt';
    final rawBytes = raw['bytes'];
    if (rawBytes is Uint8List) {
      if (name.toLowerCase().endsWith('.pdf') ||
          PdfTextExtractor.isPdfBytes(rawBytes)) {
        final extracted = PdfTextExtractor.extractText(rawBytes);
        return PickedTextFile(name: name, content: extracted);
      }
      final decoded = SongTextCodec.decodeUtf8WithWarning(rawBytes);
      return PickedTextFile(
        name: name,
        content: decoded.text,
        hadInvalidUtf8: decoded.hadInvalidUtf8,
      );
    }
    final content = raw['content']?.toString();
    if (content == null) return null;
    return PickedTextFile(name: name, content: content);
  }

  @override
  Future<bool> saveTextFile({
    required String suggestedName,
    required String content,
    String mimeType = 'application/json',
  }) async {
    if (_useAndroidChannel) {
      final ok = await _invokeSafely<bool>('saveTextFile', {
        'suggestedName': suggestedName,
        'content': content,
        'mimeType': mimeType,
      });
      return ok ?? false;
    }
    if (Platform.isLinux) {
      final folder = await pickBackupFolder();
      if (folder == null) return false;
      return writeBackupToFolder(
        folderUri: folder,
        filename: suggestedName,
        content: content,
        mimeType: mimeType,
      );
    }
    return false;
  }

  @override
  Future<PickedBinaryFile?> pickOpenBinaryFile({
    String accept = '.zip,application/zip',
  }) async {
    if (!_useAndroidChannel) return null;
    final raw = await _invokeSafely<Map<Object?, Object?>>(
      'pickOpenBinaryFile',
      {'accept': accept},
    );
    if (raw == null) return null;
    final name = raw['name']?.toString() ?? 'songs.zip';
    final rawBytes = raw['bytes'];
    if (rawBytes is Uint8List) {
      return PickedBinaryFile(name: name, bytes: rawBytes);
    }
    if (rawBytes is List) {
      return PickedBinaryFile(
        name: name,
        bytes: Uint8List.fromList(rawBytes.cast<int>()),
      );
    }
    return null;
  }

  @override
  Future<bool> saveBinaryFile({
    required String suggestedName,
    required Uint8List bytes,
    String mimeType = 'application/zip',
  }) async {
    if (_useAndroidChannel) {
      final ok = await _invokeSafely<bool>('saveBinaryFile', {
        'suggestedName': suggestedName,
        'bytes': bytes,
        'mimeType': mimeType,
      });
      return ok ?? false;
    }
    if (Platform.isLinux) {
      final folder = await pickBackupFolder();
      if (folder == null) return false;
      final dir = Directory(folder);
      if (!dir.existsSync()) {
        dir.createSync(recursive: true);
      }
      final primary = File('${dir.path}/$suggestedName');
      final temp = File('${dir.path}/$suggestedName.tmp');
      await temp.writeAsBytes(bytes, flush: true);
      await temp.rename(primary.path);
      return true;
    }
    return false;
  }

  @override
  Future<bool> shareText({required String text, String? subject}) async {
    if (_useAndroidChannel) {
      final ok = await _invokeSafely<bool>('shareText', {
        'text': text,
        'subject': ?subject,
      });
      return ok ?? false;
    }
    return false;
  }

  @override
  Future<bool> openExternalUrl(String url) async {
    if (_useAndroidChannel) {
      final ok = await _invokeSafely<bool>('openExternalUrl', {'url': url});
      return ok ?? false;
    }
    if (Platform.isLinux) {
      try {
        await Process.start('xdg-open', [url], mode: ProcessStartMode.detached);
        return true;
      } catch (_) {
        return false;
      }
    }
    return false;
  }

  @override
  Future<bool> playStrumTone(String strokeType) async {
    if (_useAndroidChannel) {
      final ok = await _invokeSafely<bool>('playStrumTone', {
        'strokeType': strokeType,
      });
      return ok ?? false;
    }
    return false;
  }

  @override
  Future<bool> isInAppReviewSupported() async {
    if (!_useAndroidChannel) return false;
    final ok = await _invokeSafely<bool>('isInAppReviewSupported');
    return ok ?? false;
  }

  @override
  Future<bool> requestInAppReview() async {
    if (!_useAndroidChannel) return false;
    final ok = await _invokeSafely<bool>('requestInAppReview');
    return ok ?? false;
  }
}

PlatformBridge createPlatformBridge() => NativePlatformBridge();
