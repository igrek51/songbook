import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import '../core/storage/pdf_text_extractor.dart';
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
      ..accept =
          '.json,.txt,.cho,.chordpro,.bak,.pdf,text/plain,application/json,application/pdf';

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
      final isPdf = file.name.toLowerCase().endsWith('.pdf') ||
          file.type == 'application/pdf';
      final reader = web.FileReader();
      reader.onload = ((web.Event _) {
        if (isPdf) {
          final buf = reader.result as JSArrayBuffer?;
          final bytes = buf != null
              ? buf.toDart.asUint8List()
              : Uint8List(0);
          final text = PdfTextExtractor.isPdfBytes(bytes)
              ? PdfTextExtractor.extractText(bytes)
              : utf8.decode(bytes, allowMalformed: true);
          if (!completer.isCompleted) {
            completer.complete(PickedTextFile(name: file.name, content: text));
          }
          return;
        }
        final text = (reader.result as JSString?)?.toDart ?? '';
        if (!completer.isCompleted) {
          completer.complete(PickedTextFile(name: file.name, content: text));
        }
      }).toJS;
      reader.onerror = ((web.Event _) {
        if (!completer.isCompleted) completer.complete(null);
      }).toJS;
      if (isPdf) {
        reader.readAsArrayBuffer(file);
      } else {
        reader.readAsText(file);
      }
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

  @override
  Future<PickedBinaryFile?> pickOpenBinaryFile({
    String accept = '.zip,application/zip',
  }) async {
    final completer = Completer<PickedBinaryFile?>();
    final input = web.HTMLInputElement()
      ..type = 'file'
      ..accept = accept;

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
        final buf = reader.result as JSArrayBuffer?;
        final bytes = buf != null ? buf.toDart.asUint8List() : Uint8List(0);
        if (!completer.isCompleted) {
          completer.complete(PickedBinaryFile(name: file.name, bytes: bytes));
        }
      }).toJS;
      reader.onerror = ((web.Event _) {
        if (!completer.isCompleted) completer.complete(null);
      }).toJS;
      reader.readAsArrayBuffer(file);
    }).toJS;

    input.click();
    return completer.future.timeout(
      const Duration(minutes: 5),
      onTimeout: () => null,
    );
  }

  @override
  Future<bool> saveBinaryFile({
    required String suggestedName,
    required Uint8List bytes,
    String mimeType = 'application/zip',
  }) async {
    final blob = web.Blob(
      <JSAny>[bytes.toJS].toJS,
      web.BlobPropertyBag(type: mimeType),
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

  @override
  Future<bool> shareText({required String text, String? subject}) async {
    try {
      final nav = web.window.navigator as JSObject;
      if (!nav.hasProperty('share'.toJS).toDart) return false;
      final payload = JSObject();
      payload.setProperty('text'.toJS, text.toJS);
      if (subject != null && subject.isNotEmpty) {
        payload.setProperty('title'.toJS, subject.toJS);
      }
      final promise = nav.callMethod<JSPromise<JSAny?>>('share'.toJS, payload);
      await promise.toDart;
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> openExternalUrl(String url) async {
    try {
      web.window.open(url, '_blank');
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> playStrumTone(String strokeType) async => false;
}

PlatformBridge createPlatformBridge() => WebPlatformBridge();
