import 'package:web/web.dart' as web;

import 'secure_kv_interface.dart';

const String _webKeyPrefix = 'songbook_v2_kv:';

class PlatformSecureKvStore implements SecureKvStore {
  @override
  Future<String?> read(String key) async {
    return web.window.localStorage.getItem('$_webKeyPrefix$key');
  }

  @override
  Future<void> write(String key, String value) async {
    web.window.localStorage.setItem('$_webKeyPrefix$key', value);
  }

  @override
  Future<void> delete(String key) async {
    web.window.localStorage.removeItem('$_webKeyPrefix$key');
  }
}

SecureKvStore createPlatformSecureKvStore() => PlatformSecureKvStore();
