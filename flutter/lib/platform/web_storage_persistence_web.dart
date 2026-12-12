import 'dart:js_interop';

import 'package:web/web.dart' as web;

Future<bool> requestPersistentStorage() async {
  try {
    final result = await web.window.navigator.storage.persist().toDart;
    return result.toDart;
  } catch (_) {
    return false;
  }
}

Future<bool> isStoragePersistent() async {
  try {
    final result = await web.window.navigator.storage.persisted().toDart;
    return result.toDart;
  } catch (_) {
    return false;
  }
}
