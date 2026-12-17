import 'package:web/web.dart' as web;

import 'secure_kv_interface.dart';

const String _webKeyPrefix = 'songbook_v2_kv:';

class PlatformSecureKvStore implements SecureKvStore {
  final Map<String, String> _memoryFallback = <String, String>{};

  @override
  Future<String?> read(String key) async {
    try {
      return web.window.localStorage.getItem('$_webKeyPrefix$key') ??
          _memoryFallback[key];
    } catch (_) {
      return _memoryFallback[key];
    }
  }

  @override
  Future<void> write(String key, String value) async {
    _memoryFallback[key] = value;
    try {
      web.window.localStorage.setItem('$_webKeyPrefix$key', value);
    } catch (_) {
      // Blocked storage or quota exceeded; retain in memory fallback.
    }
  }

  @override
  Future<void> delete(String key) async {
    _memoryFallback.remove(key);
    try {
      web.window.localStorage.removeItem('$_webKeyPrefix$key');
    } catch (_) {}
  }
}

SecureKvStore createPlatformSecureKvStore() => PlatformSecureKvStore();
