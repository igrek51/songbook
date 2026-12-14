import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../core/storage/catalog_store.dart';
import '../../core/storage/device_identity_service.dart';
import '../../core/storage/migration/legacy_v1_migrator.dart';
import '../../core/storage/storage_providers.dart';
import '../../core/storage/user_data_store.dart';
import '../../platform/secure_kv.dart';

/// Build-time OAuth 2.0 client ID for optional 1-tap Google Drive sync.
/// When empty (for example in unsigned F-Droid builds), Drive UI stays hidden.
const String kGoogleDriveClientId = String.fromEnvironment(
  'GOOGLE_DRIVE_CLIENT_ID',
);

const String kGoogleDriveScope = 'https://www.googleapis.com/auth/drive.file';
const String kDriveFolderName = 'Songbook';
const String kDriveBackupFilename = 'songbook-backup-v2.json';

@immutable
class BackupImportReport {
  const BackupImportReport({
    required this.customSongsCount,
    required this.playlistsCount,
    required this.favouritesCount,
    required this.tweaksCount,
    this.remappedLegacyCount = 0,
    this.warnings = const [],
  });

  final int customSongsCount;
  final int playlistsCount;
  final int favouritesCount;
  final int tweaksCount;
  final int remappedLegacyCount;
  final List<String> warnings;
}

/// Handles portable v2 JSON backup export/import (with LWW merge) and Android
/// v1 `.bak` composite backup migration with legacy song ID remapping.
class PortableBackupService {
  PortableBackupService({
    required this.userDataStore,
    required this.catalogStore,
    required this.identityService,
    LegacyV1Migrator? migrator,
  }) : _migrator = migrator ?? LegacyV1Migrator();

  final UserDataStore userDataStore;
  final CatalogStore catalogStore;
  final DeviceIdentityService identityService;
  final LegacyV1Migrator _migrator;

  Future<String> exportPortableBackupJson() async {
    final snapshot = await userDataStore.exportSnapshot();
    final payload = <String, Object?>{
      ...snapshot.toJson(),
      'app_version': '2.0.0',
      'exported_at': DateTime.now().toUtc().toIso8601String(),
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  Future<BackupImportReport> importPortableBackupJson(
    String rawJson, {
    bool merge = true,
  }) async {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map) {
      throw const FormatException('Backup file must be a JSON object.');
    }
    final incoming = UserDataSnapshot.fromJson(
      decoded.map((k, v) => MapEntry(k.toString(), v)),
    );
    return _applySnapshot(incoming, merge: merge);
  }

  Future<BackupImportReport> importLegacyV1Backup(
    String compositeBackupJson, {
    String? deviceFileJson,
    bool merge = true,
  }) async {
    final result = _migrator.migrateFromCompositeBackup(
      compositeBackupJson,
      deviceFileJson: deviceFileJson,
    );
    if (result.migratedDeviceId != null &&
        result.migratedDeviceId!.isNotEmpty) {
      await identityService.setDeviceId(result.migratedDeviceId!);
    }
    final report = await _applySnapshot(
      result.snapshot,
      merge: merge,
      warnings: result.report.warnings,
    );
    final remapped = await _remapLegacyIds();
    return BackupImportReport(
      customSongsCount: report.customSongsCount,
      playlistsCount: report.playlistsCount,
      favouritesCount: report.favouritesCount,
      tweaksCount: report.tweaksCount,
      remappedLegacyCount: remapped,
      warnings: report.warnings,
    );
  }

  Future<BackupImportReport> _applySnapshot(
    UserDataSnapshot incoming, {
    required bool merge,
    List<String> warnings = const [],
  }) async {
    if (!merge) {
      await userDataStore.importSnapshot(incoming, replace: true);
      return BackupImportReport(
        customSongsCount: incoming.customSongs.length,
        playlistsCount: incoming.playlists.length,
        favouritesCount: incoming.favourites.length,
        tweaksCount: incoming.tweaks.length,
        warnings: warnings,
      );
    }

    final existing = await userDataStore.exportSnapshot();
    final merged = mergeSnapshots(existing, incoming);
    await userDataStore.importSnapshot(merged, replace: true);
    return BackupImportReport(
      customSongsCount: incoming.customSongs.length,
      playlistsCount: incoming.playlists.length,
      favouritesCount: incoming.favourites.length,
      tweaksCount: incoming.tweaks.length,
      warnings: warnings,
    );
  }

  Future<int> _remapLegacyIds() async {
    final songs = await catalogStore.getAllSongs();
    final legacyMap = <int, String>{
      for (final song in songs)
        if (song.legacyId != null) song.legacyId!: song.id,
    };
    if (legacyMap.isEmpty) return 0;
    return userDataStore.remapLegacyPublicSongIds(legacyMap);
  }

  /// Last-Write-Wins merge of [incoming] on top of [existing].
  static UserDataSnapshot mergeSnapshots(
    UserDataSnapshot existing,
    UserDataSnapshot incoming,
  ) {
    final songsById = <String, CustomSong>{
      for (final song in existing.customSongs) song.id: song,
    };
    for (final song in incoming.customSongs) {
      final current = songsById[song.id];
      if (current == null || song.updateTimeMs >= current.updateTimeMs) {
        songsById[song.id] = song;
      }
    }

    final favByKey = <String, SongRef>{
      for (final ref in existing.favourites) ref.storageKey: ref,
      for (final ref in incoming.favourites) ref.storageKey: ref,
    };

    final playlistsById = <String, Playlist>{
      for (final pl in existing.playlists) pl.id: pl,
      for (final pl in incoming.playlists) pl.id: pl,
    };

    final historyByKey = <String, HistoryEntry>{
      for (final h in existing.history) h.songRef.storageKey: h,
    };
    for (final h in incoming.history) {
      final current = historyByKey[h.songRef.storageKey];
      if (current == null || h.timestampMs > current.timestampMs) {
        historyByKey[h.songRef.storageKey] = h;
      }
    }
    final mergedHistory = historyByKey.values.toList()
      ..sort((a, b) => b.timestampMs.compareTo(a.timestampMs));

    final tweaksByKey = <String, SongTweak>{
      for (final t in existing.tweaks) t.songRef.storageKey: t,
      for (final t in incoming.tweaks) t.songRef.storageKey: t,
    };

    return UserDataSnapshot(
      schemaVersion: incoming.schemaVersion,
      customSongs: songsById.values.toList(growable: false),
      crossTrackSyncState: existing.crossTrackSyncState,
      favourites: favByKey.values.toList(growable: false),
      playlists: playlistsById.values.toList(growable: false),
      history: mergedHistory.take(50).toList(growable: false),
      tweaks: tweaksByKey.values.toList(growable: false),
      settings: existing.settings.copyWith(
        customSongFolders: {
          ...existing.settings.customSongFolders,
          ...incoming.settings.customSongFolders,
        }.toList()..sort(),
      ),
    );
  }
}

@immutable
class PkcePair {
  const PkcePair({required this.codeVerifier, required this.codeChallenge});

  final String codeVerifier;
  final String codeChallenge;
}

@immutable
class DriveFileEntry {
  const DriveFileEntry({
    required this.id,
    required this.name,
    this.mimeType = 'text/plain',
    this.modifiedTime,
  });

  final String id;
  final String name;
  final String mimeType;
  final DateTime? modifiedTime;

  factory DriveFileEntry.fromJson(Map<String, Object?> json) {
    final mod = json['modifiedTime'] as String?;
    return DriveFileEntry(
      id: (json['id'] as String?) ?? '',
      name: (json['name'] as String?) ?? '',
      mimeType: (json['mimeType'] as String?) ?? 'text/plain',
      modifiedTime: mod == null ? null : DateTime.tryParse(mod)?.toUtc(),
    );
  }
}

/// Pure-Dart OAuth2 PKCE + Google Drive v3 REST client (100% FOSS, zero Play
/// Services SDK). Uses the restricted `drive.file` scope and stores files in a
/// visible `Songbook/` folder owned by the user.
class DriveBackupClient {
  DriveBackupClient({
    required this.kv,
    Dio? dio,
    this.clientId = kGoogleDriveClientId,
  }) : _dio =
           dio ??
           Dio(
             BaseOptions(
               connectTimeout: const Duration(seconds: 15),
               receiveTimeout: const Duration(seconds: 30),
             ),
           );

  static const String _accessTokenKey = 'songbook.drive.access_token';
  static const String _refreshTokenKey = 'songbook.drive.refresh_token';
  static const String _expiresAtKey = 'songbook.drive.expires_at_ms';
  static const String _accountEmailKey = 'songbook.drive.account_label';
  static const String _pendingVerifierKey = 'songbook.drive.pkce_verifier';
  static const String _pendingRedirectKey = 'songbook.drive.pkce_redirect';
  static const String _pendingStateKey = 'songbook.drive.pkce_state';

  final SecureKvStore kv;
  final Dio _dio;
  final String clientId;

  bool get isConfigured => clientId.trim().isNotEmpty;

  static PkcePair generatePkcePair({Random? random}) {
    final rng = random ?? Random.secure();
    final bytes = List<int>.generate(32, (_) => rng.nextInt(256));
    final verifier = base64UrlEncode(bytes).replaceAll('=', '');
    final digest = sha256.convert(ascii.encode(verifier));
    final challenge = base64UrlEncode(digest.bytes).replaceAll('=', '');
    return PkcePair(codeVerifier: verifier, codeChallenge: challenge);
  }

  Uri buildAuthorizationUri({
    required String redirectUri,
    required String codeChallenge,
    String? state,
  }) {
    return Uri.https('accounts.google.com', '/o/oauth2/v2/auth', {
      'client_id': clientId,
      'redirect_uri': redirectUri,
      'response_type': 'code',
      'scope': kGoogleDriveScope,
      'access_type': 'offline',
      'prompt': 'consent',
      'code_challenge': codeChallenge,
      'code_challenge_method': 'S256',
      if (state != null && state.isNotEmpty) 'state': state,
    });
  }

  /// Starts a PKCE authorization session by persisting the `code_verifier`,
  /// `redirect_uri`, and anti-CSRF `state` in [kv], then returning the OAuth URI.
  Future<Uri> beginAuthorization({
    required String redirectUri,
    Random? random,
  }) async {
    final pkce = generatePkcePair(random: random);
    final rng = random ?? Random.secure();
    final stateBytes = List<int>.generate(16, (_) => rng.nextInt(256));
    final state = base64UrlEncode(stateBytes).replaceAll('=', '');
    await kv.write(_pendingVerifierKey, pkce.codeVerifier);
    await kv.write(_pendingRedirectKey, redirectUri);
    await kv.write(_pendingStateKey, state);
    return buildAuthorizationUri(
      redirectUri: redirectUri,
      codeChallenge: pkce.codeChallenge,
      state: state,
    );
  }

  /// Completes a pending PKCE session from a redirect callback [callbackUri]
  /// containing `?code=...&state=...`. Returns `true` if tokens were stored.
  Future<bool> completeAuthorizationCallback(Uri callbackUri) async {
    final code = callbackUri.queryParameters['code']?.trim();
    if (code == null || code.isEmpty) return false;
    final expectedState = await kv.read(_pendingStateKey);
    final returnedState = callbackUri.queryParameters['state']?.trim();
    if (expectedState != null &&
        expectedState.isNotEmpty &&
        returnedState != null &&
        returnedState.isNotEmpty &&
        expectedState != returnedState) {
      throw const FormatException('OAuth state mismatch');
    }
    return completeAuthorizationWithCode(code);
  }

  /// Exchanges a raw authorization [code] (or full redirect URL containing
  /// `?code=...`) using the persisted PKCE `code_verifier`.
  Future<bool> completeAuthorizationWithCode(String rawInput) async {
    final trimmed = rawInput.trim();
    if (trimmed.isEmpty) return false;
    String code = trimmed;
    final parsedUri = Uri.tryParse(trimmed);
    if (parsedUri != null && parsedUri.queryParameters.containsKey('code')) {
      code = parsedUri.queryParameters['code']!.trim();
    }
    final verifier = await kv.read(_pendingVerifierKey);
    final redirectUri = await kv.read(_pendingRedirectKey);
    if (verifier == null ||
        verifier.isEmpty ||
        redirectUri == null ||
        redirectUri.isEmpty) {
      throw const FormatException('No pending Google sign-in session found');
    }
    await exchangeAuthorizationCode(
      code: code,
      redirectUri: redirectUri,
      codeVerifier: verifier,
    );
    await kv.delete(_pendingVerifierKey);
    await kv.delete(_pendingRedirectKey);
    await kv.delete(_pendingStateKey);
    return true;
  }

  /// Runs a daily automatic Drive backup if enabled, signed in, and not yet
  /// backed up today. Never throws.
  Future<bool> performDailyAutoBackupIfDue({
    required PortableBackupService backupService,
    required AppSettings settings,
    required Future<void> Function(AppSettings next) onSettingsUpdated,
  }) async {
    if (!isConfigured || !settings.syncBackupAutomatically) return false;
    if (!await isSignedIn()) return false;
    final now = DateTime.now();
    if (settings.lastDriveBackupTimestamp > 0) {
      final last = DateTime.fromMillisecondsSinceEpoch(
        settings.lastDriveBackupTimestamp,
      );
      if (last.year == now.year &&
          last.month == now.month &&
          last.day == now.day) {
        return false;
      }
    }
    try {
      final json = await backupService.exportPortableBackupJson();
      await uploadBackupJson(json);
      await onSettingsUpdated(
        settings.copyWith(lastDriveBackupTimestamp: now.millisecondsSinceEpoch),
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> exchangeAuthorizationCode({
    required String code,
    required String redirectUri,
    required String codeVerifier,
  }) async {
    final response = await _dio.post<Object?>(
      'https://oauth2.googleapis.com/token',
      data: <String, Object?>{
        'client_id': clientId,
        'code': code.trim(),
        'code_verifier': codeVerifier,
        'redirect_uri': redirectUri,
        'grant_type': 'authorization_code',
      },
      options: Options(contentType: Headers.formUrlEncodedContentType),
    );
    await _saveTokenResponse(response.data);
  }

  Future<void> storeAccessTokenDirectly({
    required String accessToken,
    String? refreshToken,
    int expiresInSeconds = 3600,
    String? accountLabel,
  }) async {
    final expiresAtMs =
        DateTime.now().millisecondsSinceEpoch + expiresInSeconds * 1000;
    await kv.write(_accessTokenKey, accessToken.trim());
    await kv.write(_expiresAtKey, '$expiresAtMs');
    if (refreshToken != null && refreshToken.trim().isNotEmpty) {
      await kv.write(_refreshTokenKey, refreshToken.trim());
    }
    if (accountLabel != null && accountLabel.trim().isNotEmpty) {
      await kv.write(_accountEmailKey, accountLabel.trim());
    }
  }

  Future<void> _saveTokenResponse(Object? raw) async {
    if (raw is! Map) {
      throw const FormatException('Unexpected OAuth token response');
    }
    final accessToken = raw['access_token'] as String?;
    if (accessToken == null || accessToken.isEmpty) {
      throw const FormatException('Missing access_token in OAuth response');
    }
    final expiresIn = (raw['expires_in'] as num?)?.toInt() ?? 3600;
    final refreshToken = raw['refresh_token'] as String?;
    await storeAccessTokenDirectly(
      accessToken: accessToken,
      refreshToken: refreshToken,
      expiresInSeconds: expiresIn,
    );
  }

  Future<bool> isSignedIn() async {
    final access = await kv.read(_accessTokenKey);
    final refresh = await kv.read(_refreshTokenKey);
    return (access != null && access.isNotEmpty) ||
        (refresh != null && refresh.isNotEmpty);
  }

  Future<String?> getAccountLabel() => kv.read(_accountEmailKey);

  Future<void> signOut() async {
    await kv.delete(_accessTokenKey);
    await kv.delete(_refreshTokenKey);
    await kv.delete(_expiresAtKey);
    await kv.delete(_accountEmailKey);
  }

  Future<String> _requireAccessToken() async {
    final access = await kv.read(_accessTokenKey);
    final expiresRaw = await kv.read(_expiresAtKey);
    final expiresAt = int.tryParse(expiresRaw ?? '') ?? 0;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (access != null && access.isNotEmpty && nowMs < expiresAt - 60000) {
      return access;
    }

    final refresh = await kv.read(_refreshTokenKey);
    if (refresh != null && refresh.isNotEmpty && isConfigured) {
      final response = await _dio.post<Object?>(
        'https://oauth2.googleapis.com/token',
        data: <String, Object?>{
          'client_id': clientId,
          'refresh_token': refresh,
          'grant_type': 'refresh_token',
        },
        options: Options(contentType: Headers.formUrlEncodedContentType),
      );
      await _saveTokenResponse(response.data);
      final refreshed = await kv.read(_accessTokenKey);
      if (refreshed != null && refreshed.isNotEmpty) {
        return refreshed;
      }
    }

    if (access != null && access.isNotEmpty) {
      return access;
    }
    throw StateError('Not signed in to Google Drive.');
  }

  Options _authOptions(String token, {String? contentType}) {
    return Options(
      headers: <String, Object?>{'Authorization': 'Bearer $token'},
      contentType: contentType,
    );
  }

  Future<String> findOrCreateSongbookFolder() async {
    final token = await _requireAccessToken();
    final listResp = await _dio.get<Object?>(
      'https://www.googleapis.com/drive/v3/files',
      queryParameters: <String, Object?>{
        'q':
            "mimeType = 'application/vnd.google-apps.folder' and name = '$kDriveFolderName' and trashed = false",
        'fields': 'files(id,name)',
        'spaces': 'drive',
      },
      options: _authOptions(token),
    );
    final files = _extractFiles(listResp.data);
    if (files.isNotEmpty) {
      return files.first.id;
    }

    final createResp = await _dio.post<Object?>(
      'https://www.googleapis.com/drive/v3/files',
      data: <String, Object?>{
        'name': kDriveFolderName,
        'mimeType': 'application/vnd.google-apps.folder',
      },
      options: _authOptions(token, contentType: Headers.jsonContentType),
    );
    if (createResp.data is Map) {
      final id = (createResp.data! as Map)['id'] as String?;
      if (id != null && id.isNotEmpty) return id;
    }
    throw StateError('Could not create Songbook folder on Google Drive.');
  }

  Future<String> uploadBackupJson(
    String jsonContent, {
    String filename = kDriveBackupFilename,
  }) async {
    final token = await _requireAccessToken();
    final folderId = await findOrCreateSongbookFolder();

    final existingResp = await _dio.get<Object?>(
      'https://www.googleapis.com/drive/v3/files',
      queryParameters: <String, Object?>{
        'q':
            "'$folderId' in parents and name = '$filename' and trashed = false",
        'fields': 'files(id,name)',
      },
      options: _authOptions(token),
    );
    final existing = _extractFiles(existingResp.data);

    if (existing.isNotEmpty) {
      final fileId = existing.first.id;
      await _dio.patch<Object?>(
        'https://www.googleapis.com/upload/drive/v3/files/$fileId',
        queryParameters: const <String, Object?>{'uploadType': 'media'},
        data: jsonContent,
        options: _authOptions(token, contentType: 'application/json'),
      );
      return fileId;
    }

    const boundary = 'songbook_drive_boundary_v2';
    final metadata = jsonEncode(<String, Object?>{
      'name': filename,
      'parents': [folderId],
      'mimeType': 'application/json',
    });
    final body =
        '--$boundary\r\n'
        'Content-Type: application/json; charset=UTF-8\r\n\r\n'
        '$metadata\r\n'
        '--$boundary\r\n'
        'Content-Type: application/json; charset=UTF-8\r\n\r\n'
        '$jsonContent\r\n'
        '--$boundary--';

    final createResp = await _dio.post<Object?>(
      'https://www.googleapis.com/upload/drive/v3/files',
      queryParameters: const <String, Object?>{'uploadType': 'multipart'},
      data: body,
      options: _authOptions(
        token,
        contentType: 'multipart/related; boundary=$boundary',
      ),
    );
    if (createResp.data is Map) {
      return ((createResp.data! as Map)['id'] as String?) ?? '';
    }
    return '';
  }

  Future<String?> downloadBackupJson({
    String filename = kDriveBackupFilename,
  }) async {
    final token = await _requireAccessToken();
    final folderId = await findOrCreateSongbookFolder();
    final listResp = await _dio.get<Object?>(
      'https://www.googleapis.com/drive/v3/files',
      queryParameters: <String, Object?>{
        'q':
            "'$folderId' in parents and name = '$filename' and trashed = false",
        'fields': 'files(id,name,modifiedTime)',
        'orderBy': 'modifiedTime desc',
      },
      options: _authOptions(token),
    );
    final files = _extractFiles(listResp.data);
    if (files.isEmpty) return null;
    return readDriveFile(files.first.id);
  }

  Future<List<DriveFileEntry>> listDriveSongs() async {
    final token = await _requireAccessToken();
    final folderId = await findOrCreateSongbookFolder();
    final listResp = await _dio.get<Object?>(
      'https://www.googleapis.com/drive/v3/files',
      queryParameters: <String, Object?>{
        'q':
            "'$folderId' in parents and mimeType != 'application/vnd.google-apps.folder' and trashed = false",
        'fields': 'files(id,name,mimeType,modifiedTime)',
        'orderBy': 'modifiedTime desc',
      },
      options: _authOptions(token),
    );
    return _extractFiles(listResp.data)
        .where(
          (f) =>
              f.name.endsWith('.txt') ||
              f.name.endsWith('.cho') ||
              f.name.endsWith('.chordpro'),
        )
        .toList(growable: false);
  }

  Future<String> readDriveFile(String fileId) async {
    final token = await _requireAccessToken();
    final resp = await _dio.get<Object?>(
      'https://www.googleapis.com/drive/v3/files/$fileId',
      queryParameters: const <String, Object?>{'alt': 'media'},
      options: Options(
        headers: <String, Object?>{'Authorization': 'Bearer $token'},
        responseType: ResponseType.plain,
      ),
    );
    return resp.data?.toString() ?? '';
  }

  Future<void> saveDriveFileInPlace(String fileId, String content) async {
    final token = await _requireAccessToken();
    await _dio.patch<Object?>(
      'https://www.googleapis.com/upload/drive/v3/files/$fileId',
      queryParameters: const <String, Object?>{'uploadType': 'media'},
      data: content,
      options: _authOptions(token, contentType: 'text/plain; charset=UTF-8'),
    );
  }

  Future<String> createDriveSongFile({
    required String filename,
    required String content,
  }) async {
    final token = await _requireAccessToken();
    final folderId = await findOrCreateSongbookFolder();
    const boundary = 'songbook_drive_song_boundary_v2';
    final metadata = jsonEncode(<String, Object?>{
      'name': filename,
      'parents': [folderId],
      'mimeType': 'text/plain',
    });
    final body =
        '--$boundary\r\n'
        'Content-Type: application/json; charset=UTF-8\r\n\r\n'
        '$metadata\r\n'
        '--$boundary\r\n'
        'Content-Type: text/plain; charset=UTF-8\r\n\r\n'
        '$content\r\n'
        '--$boundary--';

    final createResp = await _dio.post<Object?>(
      'https://www.googleapis.com/upload/drive/v3/files',
      queryParameters: const <String, Object?>{'uploadType': 'multipart'},
      data: body,
      options: _authOptions(
        token,
        contentType: 'multipart/related; boundary=$boundary',
      ),
    );
    if (createResp.data is Map) {
      return ((createResp.data! as Map)['id'] as String?) ?? '';
    }
    return '';
  }

  List<DriveFileEntry> _extractFiles(Object? raw) {
    if (raw is! Map) return const [];
    final list = raw['files'];
    if (list is! List) return const [];
    return [
      for (final item in list)
        if (item is Map)
          DriveFileEntry.fromJson(
            item.map((k, v) => MapEntry(k.toString(), v)),
          ),
    ];
  }
}

final portableBackupServiceProvider = Provider<PortableBackupService>((ref) {
  return PortableBackupService(
    userDataStore: ref.watch(userDataStoreProvider),
    catalogStore: ref.watch(catalogStoreProvider),
    identityService: ref.watch(deviceIdentityServiceProvider),
  );
});

final driveBackupClientProvider = Provider<DriveBackupClient>((ref) {
  return DriveBackupClient(kv: ref.watch(secureKvStoreProvider));
});
