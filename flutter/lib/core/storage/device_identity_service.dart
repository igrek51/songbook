import 'package:uuid/uuid.dart';

import '../../platform/secure_kv.dart';

const String _deviceIdStorageKey = 'songbook.device_id';
const String _adminTokenStorageKey = 'songbook.admin_auth_token';

/// Manages the passwordless device account ID (`X-Songbook-Device-Id`) and
/// optional admin API token (`X-Auth-Token`).
class DeviceIdentityService {
  DeviceIdentityService(this._kv, {Uuid? uuid}) : _uuid = uuid ?? const Uuid();

  final SecureKvStore _kv;
  final Uuid _uuid;

  String? _cachedDeviceId;
  Future<String>? _inFlightGetOrCreate;

  /// Returns the existing 32-hex device UUID or generates and persists a new
  /// random one on first launch.
  Future<String> getOrCreateDeviceId() {
    final cached = _cachedDeviceId;
    if (cached != null && _isValidDeviceId(cached)) {
      return Future<String>.value(cached);
    }
    return _inFlightGetOrCreate ??= _resolveOrCreateDeviceId().whenComplete(() {
      _inFlightGetOrCreate = null;
    });
  }

  Future<String> _resolveOrCreateDeviceId() async {
    final stored = await _kv.read(_deviceIdStorageKey);
    if (stored != null && _isValidDeviceId(stored)) {
      _cachedDeviceId = stored;
      return stored;
    }
    final generated = _uuid.v4().replaceAll('-', '').toLowerCase();
    await _kv.write(_deviceIdStorageKey, generated);
    _cachedDeviceId = generated;
    return generated;
  }

  /// Returns the existing device ID without creating one.
  Future<String?> readDeviceId() async {
    final cached = _cachedDeviceId;
    if (cached != null && _isValidDeviceId(cached)) {
      return cached;
    }
    final stored = await _kv.read(_deviceIdStorageKey);
    if (stored != null && _isValidDeviceId(stored)) {
      _cachedDeviceId = stored;
      return stored;
    }
    return null;
  }

  /// Clears the stored device ID so the next on-demand request generates a fresh one.
  Future<void> resetDeviceId() async {
    _cachedDeviceId = null;
    await _kv.delete(_deviceIdStorageKey);
  }

  /// Stores a migrated or explicitly configured device ID (e.g. from v1
  /// `device.1.json:uid` or secret command `udid set`).
  Future<bool> setDeviceId(String rawId) async {
    final normalized = rawId.trim();
    if (!_isValidDeviceId(normalized)) {
      return false;
    }
    await _kv.write(_deviceIdStorageKey, normalized);
    _cachedDeviceId = normalized;
    return true;
  }

  Future<String?> getAdminToken() => _kv.read(_adminTokenStorageKey);

  Future<void> setAdminToken(String? token) async {
    final trimmed = token?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      await _kv.delete(_adminTokenStorageKey);
    } else {
      await _kv.write(_adminTokenStorageKey, trimmed);
    }
  }

  /// Redacts bearer secrets for safe display in logs or diagnostics.
  static String redactSecret(String? value) {
    if (value == null || value.isEmpty) return '<none>';
    if (value.length <= 6) return '******';
    return '****${value.substring(value.length - 4)}';
  }

  static bool _isValidDeviceId(String value) => value.length >= 16;
}
