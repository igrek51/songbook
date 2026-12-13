import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import 'platform_bridge_interface.dart';

/// Web/PWA platform bridge using Screen Wake Lock API, Blob file downloads,
/// and `<input type="file">` uploads (100% Wasm-compatible via `package:web`).
class WebPlatformBridge implements PlatformBridge {
  JSObject? _wakeLockSentinel;

  @override
  bool get supportsSafFolderBackup => false;

  @override
  bool get supportsNativeFilePicker => true;

  @override
  Stream<PlatformEvent> get events => const Stream<PlatformEvent>.empty();

  @override
  Future<void> setWakeLock(bool enabled) async {
    try {
      if (!enabled) {
        final sentinel = _wakeLockSentinel;
        _wakeLockSentinel = null;
        if (sentinel != null && sentinel.hasProperty('release'.toJS).toDart) {
          final promise = sentinel.callMethod<JSPromise<JSAny?>>('release'.toJS);
          await promise.toDart;
        }
        return;
      }
      final nav = web.window.navigator as JSObject;
      if (!nav.hasProperty('wakeLock'.toJS).toDart) return;
      final wakeLock = nav.getProperty<JSObject?>('wakeLock'.toJS);
      if (wakeLock == null) return;
      final promise = wakeLock.callMethod<JSPromise<JSObject?>>(
        'request'.toJS,
        'screen'.toJS,
      );
      _wakeLockSentinel = await promise.toDart;
    } catch (_) {
      // Browser may deny Wake Lock without user gesture or when unsupported.
    }
  }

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
  Future<PickedTextFile?> pickOpenTextFile() async {
    final completer = Completer<PickedTextFile?>();
    final input = web.HTMLInputElement()
      ..type = 'file'
      ..accept = '.json,.txt,.cho,.chordpro,.bak,text/plain,application/json';

    input.onchange = ((web.Event _) {
      final files = input.files;
      if (files == null || files.length == 0) {
        if (!completer.isCompleted) completer.complete(null);
        return;
      }
      final file = files.item(0);
      if (file == null) {
        if (!completer.isCompleted) completer.complete(null);
        return;
      }
      final reader = web.FileReader();
      reader.onload = ((web.Event _) {
        final text = (reader.result as JSString?)?.toDart ?? '';
        if (!completer.isCompleted) {
          completer.complete(PickedTextFile(name: file.name, content: text));
        }
      }).toJS;
      reader.onerror = ((web.Event _) {
        if (!completer.isCompleted) completer.complete(null);
      }).toJS;
      reader.readAsText(file);
    }).toJS;

    input.click();
    return completer.future.timeout(
      const Duration(minutes: 5),
      onTimeout: () => null,
    );
  }

  @override
  Future<bool> saveTextFile({
    required String suggestedName,
    required String content,
    String mimeType = 'application/json',
  }) async {
    final blob = web.Blob(
      <JSAny>[content.toJS].toJS,
      web.BlobPropertyBag(type: '$mimeType;charset=utf-8'),
    );
    final url = web.URL.createObjectURL(blob);
    final anchor = web.HTMLAnchorElement()
      ..href = url
      ..download = suggestedName
      ..style.display = 'none';
    web.document.body?.appendChild(anchor);
    anchor.click();
    anchor.remove();
    web.URL.revokeObjectURL(url);
    return true;
  }
}

PlatformBridge createPlatformBridge() => WebPlatformBridge();
