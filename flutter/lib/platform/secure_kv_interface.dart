/// Key-value store for sensitive account secrets (`X-Songbook-Device-Id`,
/// `X-Auth-Token`) in app-private storage. Values must never be logged or
/// placed in URLs.
abstract interface class SecureKvStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class InMemorySecureKvStore implements SecureKvStore {
  final Map<String, String> _values = <String, String>{};

  @override
  Future<String?> read(String key) async => _values[key];

  @override
  Future<void> write(String key, String value) async {
    _values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _values.remove(key);
  }
}
