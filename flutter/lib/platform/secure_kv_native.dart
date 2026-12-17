import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'secure_kv_interface.dart';

/// Stores secrets in an app-private JSON file inside the OS-sandboxed
/// application support directory (zero `libsecret` / Keystore auto-backup
/// failure risks, matching API v2's private app storage contract).
class PlatformSecureKvStore implements SecureKvStore {
  PlatformSecureKvStore({Future<Directory> Function()? directoryProvider})
    : _directoryProvider = directoryProvider ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _directoryProvider;
  Future<void> _lock = Future<void>.value();
  int _tmpCounter = 0;

  Future<T> _synchronized<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    final prev = _lock;
    _lock = completer.future.then((_) {}, onError: (_, _) {});
    prev.then((_) async {
      try {
        completer.complete(await action());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  Future<File> _file() async {
    final dir = await _directoryProvider();
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    return File('${dir.path}${Platform.pathSeparator}private_kv.json');
  }

  Future<Map<String, String>> _loadAll() async {
    final file = await _file();
    if (!file.existsSync()) return <String, String>{};
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is Map) {
        return decoded.map((k, v) => MapEntry(k.toString(), v.toString()));
      }
    } catch (_) {}
    return <String, String>{};
  }

  Future<void> _saveAll(Map<String, String> map) async {
    final file = await _file();
    final tmp = File('${file.path}.$pid.${++_tmpCounter}.tmp');
    await tmp.writeAsString(jsonEncode(map), flush: true);
    if (Platform.isLinux || Platform.isMacOS) {
      await Process.run('chmod', ['600', tmp.path]);
    }
    await tmp.rename(file.path);
  }

  @override
  Future<String?> read(String key) =>
      _synchronized(() async => (await _loadAll())[key]);

  @override
  Future<void> write(String key, String value) => _synchronized(() async {
    final all = await _loadAll();
    all[key] = value;
    await _saveAll(all);
  });

  @override
  Future<void> delete(String key) => _synchronized(() async {
    final all = await _loadAll();
    if (all.remove(key) != null) {
      await _saveAll(all);
    }
  });
}

SecureKvStore createPlatformSecureKvStore() => PlatformSecureKvStore();
