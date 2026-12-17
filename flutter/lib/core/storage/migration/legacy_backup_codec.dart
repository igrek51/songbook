import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:encrypt/encrypt.dart' as enc;

/// Decodes and encodes Android v1 composite backup files (`songbook-backup*.bak`).
///
/// Mirrors `app/src/main/java/igrek/songbook/settings/sync/BackupEncoder.kt`:
///   UTF-8 JSON -> GZIP -> AES-128-CBC (PKCS7) -> standard Base64.
class LegacyBackupCodec {
  LegacyBackupCodec();

  // Public shared obfuscation key/IV from Android v1 BackupEncoder.kt.
  static final enc.Key _key = enc.Key.fromUtf8('n75V9&bB4ufzR^fQ');
  static final enc.IV _iv = enc.IV.fromUtf8('sW637CJJ&rzy8RPA');
  static final enc.Encrypter _encrypter = enc.Encrypter(
    enc.AES(_key, mode: enc.AESMode.cbc),
  );

  static const Map<String, String> _slotToFilename = {
    'customsongs': 'customsongs.1.json',
    'exclusion': 'exclusion.2.json',
    'favourites': 'favourites.1.json',
    'history': 'history.1.json',
    'playlist': 'playlist.1.json',
    'transpose': 'transpose.1.json',
    'unlocked': 'unlocked.1.json',
    'preferences': 'preferences.1.json',
  };

  /// Returns `true` when [raw] looks like an Android v1 `CompositeBackup` JSON
  /// payload (regardless of file extension, e.g. `.bak` or `.bak.txt`).
  static bool isCompositeBackup(String raw) {
    final trimmed = raw.trim();
    if (!trimmed.startsWith('{')) return false;
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is! Map) return false;
      if (decoded['backupVersion'] is! num) return false;
      return _slotToFilename.keys.any(
        (key) => decoded[key] is String && (decoded[key] as String).isNotEmpty,
      );
    } catch (_) {
      return false;
    }
  }

  /// Decodes a `CompositeBackup` JSON string into a map of legacy filenames
  /// (e.g. `customsongs.1.json`) to UTF-8 JSON content.
  Map<String, String> decodeCompositeBackup(String compositeJson) {
    final decoded = jsonDecode(compositeJson);
    if (decoded is! Map) {
      throw const FormatException('Composite backup must be a JSON object');
    }
    final result = <String, String>{};
    for (final entry in _slotToFilename.entries) {
      final encodedSlot = decoded[entry.key];
      if (encodedSlot is String && encodedSlot.isNotEmpty) {
        try {
          result[entry.value] = decodeFileSlot(encodedSlot);
        } catch (_) {
          // Skip corrupt individual slot so remaining slots can still migrate.
        }
      }
    }
    if (result.isEmpty) {
      throw const FormatException(
        'Composite backup contained no recognized v1 data slots',
      );
    }
    return result;
  }

  /// Encodes a map of legacy filenames to UTF-8 JSON content into a v1
  /// `CompositeBackup` JSON string (used for compatibility tests & fixtures).
  String encodeCompositeBackup(
    Map<String, String> filesByName, {
    int backupVersion = 2,
  }) {
    final payload = <String, Object?>{'backupVersion': backupVersion};
    for (final entry in _slotToFilename.entries) {
      final raw = filesByName[entry.value];
      payload[entry.key] = raw == null ? null : encodeFileSlot(raw);
    }
    return jsonEncode(payload);
  }

  String decodeFileSlot(String base64Ciphertext) {
    final encrypted = enc.Encrypted.fromBase64(base64Ciphertext.trim());
    final compressed = _encrypter.decryptBytes(encrypted, iv: _iv);
    final rawBytes = const GZipDecoder().decodeBytes(compressed);
    return utf8.decode(rawBytes);
  }

  String encodeFileSlot(String utf8Content) {
    final rawBytes = utf8.encode(utf8Content);
    final compressed = const GZipEncoder().encode(rawBytes);
    final encrypted = _encrypter.encryptBytes(
      Uint8List.fromList(compressed),
      iv: _iv,
    );
    return encrypted.base64;
  }
}
