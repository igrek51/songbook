import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_providers.dart';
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
const String kDriveRoleFolder = 'root_folder';
const String kDriveRoleUnifiedBackup = 'unified_backup';

@immutable
class DriveSyncResult {
  const DriveSyncResult({
    required this.pulled,
    required this.pushed,
    required this.customSongsCount,
    this.deletedSongsCount = 0,
    this.upToDate = false,
  });

  final bool pulled;
  final bool pushed;
  final int customSongsCount;
  final int deletedSongsCount;
  final bool upToDate;
}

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

  /// Last-Write-Wins per-song CRDT merge of [incoming] on top of [existing],
  /// honoring deletion tombstones for custom songs, playlists, and favourites,
  /// and automatically snapshotting overwritten local edits into version history.
  static UserDataSnapshot mergeSnapshots(
    UserDataSnapshot existing,
    UserDataSnapshot incoming, {
    int maxSnapshots = 10,
  }) {
    int toMs(int ts) => ts <= 0 ? 0 : (ts < 1000000000000 ? ts * 1000 : ts);
    int toSec(int ts) => ts <= 0 ? 0 : (ts >= 1000000000000 ? ts ~/ 1000 : ts);

    final localSongsById = <String, CustomSong>{
      for (final song in existing.customSongs) song.id: song,
    };
    final remoteSongsById = <String, CustomSong>{
      for (final song in incoming.customSongs) song.id: song,
    };

    final localTrash = existing.crossTrackSyncState.localTrash;
    final remoteTrash = incoming.crossTrackSyncState.localTrash;
    final allSongIds = <String>{
      ...localSongsById.keys,
      ...remoteSongsById.keys,
      ...localTrash.keys,
      ...remoteTrash.keys,
    };

    final mergedSongs = <CustomSong>[];
    final mergedTrash = <String, int>{};

    for (final id in allSongIds) {
      final local = localSongsById[id];
      final remote = remoteSongsById[id];
      final localDelSec = toSec(localTrash[id] ?? 0);
      final remoteDelSec = toSec(remoteTrash[id] ?? 0);
      final maxDelSec = localDelSec >= remoteDelSec ? localDelSec : remoteDelSec;
      final maxDelMs = toMs(maxDelSec);

      final localAliveMs = local?.updateTimeMs ?? 0;
      final remoteAliveMs = remote?.updateTimeMs ?? 0;
      final maxAliveMs =
          localAliveMs >= remoteAliveMs ? localAliveMs : remoteAliveMs;

      if (maxDelMs > 0 && maxDelMs >= maxAliveMs) {
        mergedTrash[id] = maxDelSec;
        continue;
      }

      if (local != null && remote == null) {
        mergedSongs.add(local);
      } else if (remote != null && local == null) {
        mergedSongs.add(remote);
      } else if (local != null && remote != null) {
        if (remoteAliveMs > localAliveMs) {
          final changed =
              local.content != remote.content ||
              local.title != remote.title ||
              (local.artist ?? '').trim() != (remote.artist ?? '').trim();
          final history = List<CustomSongSnapshot>.of(remote.versionHistory);
          if (changed) {
            history.insert(
              0,
              CustomSongSnapshot(
                savedAtMs: local.updateTimeMs,
                title: local.title,
                artist: local.artist,
                content: local.content,
                chordsNotation: local.chordsNotation,
                metadata: local.metadata,
              ),
            );
            if (history.length > maxSnapshots) {
              history.removeRange(maxSnapshots, history.length);
            }
          }
          final mergedFolder =
              (remote.folder != null && remote.folder!.trim().isNotEmpty)
              ? remote.folder
              : local.folder;
          mergedSongs.add(
            remote.copyWith(
              folder: mergedFolder,
              versionHistory: history,
            ),
          );
        } else {
          final mergedFolder =
              (local.folder != null && local.folder!.trim().isNotEmpty)
              ? local.folder
              : remote.folder;
          mergedSongs.add(
            mergedFolder != local.folder
                ? local.copyWith(folder: mergedFolder)
                : local,
          );
        }
      }
    }
    mergedSongs.sort((a, b) => a.id.compareTo(b.id));

    // Tombstone-aware favourites merge
    final mergedDeletedFavs = <String, int>{
      ...existing.crossTrackSyncState.deletedFavourites,
    };
    for (final entry
        in incoming.crossTrackSyncState.deletedFavourites.entries) {
      final prev = mergedDeletedFavs[entry.key] ?? 0;
      if (entry.value > prev) mergedDeletedFavs[entry.key] = entry.value;
    }
    final favByKey = <String, SongRef>{
      for (final ref in existing.favourites) ref.storageKey: ref,
      for (final ref in incoming.favourites) ref.storageKey: ref,
    };
    for (final key in mergedDeletedFavs.keys) {
      favByKey.remove(key);
    }

    // Tombstone-aware playlists merge
    final mergedDeletedPlaylists = <String, int>{
      ...existing.crossTrackSyncState.deletedPlaylists,
    };
    for (final entry in incoming.crossTrackSyncState.deletedPlaylists.entries) {
      final prev = mergedDeletedPlaylists[entry.key] ?? 0;
      if (entry.value > prev) mergedDeletedPlaylists[entry.key] = entry.value;
    }
    final playlistsById = <String, Playlist>{
      for (final pl in existing.playlists) pl.id: pl,
      for (final pl in incoming.playlists) pl.id: pl,
    };
    for (final pid in mergedDeletedPlaylists.keys) {
      playlistsById.remove(pid);
    }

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
      customSongs: mergedSongs,
      crossTrackSyncState: existing.crossTrackSyncState.copyWith(
        localTrash: mergedTrash,
        deletedPlaylists: mergedDeletedPlaylists,
        deletedFavourites: mergedDeletedFavs,
      ),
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

  /// Deterministic content digest over syncable library data (excluding
  /// device-local UI preferences and timestamps) so sync skips redundant uploads.
  static String computeSyncContentDigest(UserDataSnapshot snapshot) {
    final songs = List<CustomSong>.of(snapshot.customSongs)
      ..sort((a, b) => a.id.compareTo(b.id));
    final playlists = List<Playlist>.of(snapshot.playlists)
      ..sort((a, b) => a.id.compareTo(b.id));
    final favs = snapshot.favourites.map((f) => f.storageKey).toList()..sort();
    final trashKeys = snapshot.crossTrackSyncState.localTrash.keys.toList()
      ..sort();
    final delPlKeys =
        snapshot.crossTrackSyncState.deletedPlaylists.keys.toList()..sort();
    final delFavKeys =
        snapshot.crossTrackSyncState.deletedFavourites.keys.toList()..sort();
    final folders = List<String>.of(snapshot.settings.customSongFolders)
      ..sort();

    final canonical = jsonEncode(<String, Object?>{
      'songs': [
        for (final s in songs)
          {
            'id': s.id,
            'title': s.title,
            'artist': s.artist,
            'content': s.content,
            'folder': s.folder,
            'update_time_ms': s.updateTimeMs,
            'notation': s.chordsNotation?.id,
            'key': s.key,
            'lang': s.language,
            'meta': s.metadata,
          },
      ],
      'playlists': [for (final p in playlists) p.toJson()],
      'favs': favs,
      'trash': {
        for (final k in trashKeys) k: snapshot.crossTrackSyncState.localTrash[k],
      },
      'del_pl': {
        for (final k in delPlKeys)
          k: snapshot.crossTrackSyncState.deletedPlaylists[k],
      },
      'del_fav': {
        for (final k in delFavKeys)
          k: snapshot.crossTrackSyncState.deletedFavourites[k],
      },
      'folders': folders,
    });
    return sha256.convert(utf8.encode(canonical)).toString();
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
    this.md5Checksum,
    this.trashed = false,
  });

  final String id;
  final String name;
  final String mimeType;
  final DateTime? modifiedTime;
  final String? md5Checksum;
  final bool trashed;

  factory DriveFileEntry.fromJson(Map<String, Object?> json) {
    final mod = json['modifiedTime'] as String?;
    return DriveFileEntry(
      id: (json['id'] as String?) ?? '',
      name: (json['name'] as String?) ?? '',
      mimeType: (json['mimeType'] as String?) ?? 'text/plain',
      modifiedTime: mod == null ? null : DateTime.tryParse(mod)?.toUtc(),
      md5Checksum: json['md5Checksum'] as String?,
      trashed: (json['trashed'] as bool?) ?? false,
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
    this.apiDio,
    String clientId = kGoogleDriveClientId,
  }) : _dio =
           dio ??
           Dio(
             BaseOptions(
               connectTimeout: const Duration(seconds: 15),
               receiveTimeout: const Duration(seconds: 30),
             ),
           ),
       _clientId = clientId.trim();

  static const String _accessTokenKey = 'songbook.drive.access_token';
  static const String _refreshTokenKey = 'songbook.drive.refresh_token';
  static const String _expiresAtKey = 'songbook.drive.expires_at_ms';
  static const String _accountEmailKey = 'songbook.drive.account_label';
  static const String _pendingVerifierKey = 'songbook.drive.pkce_verifier';
  static const String _pendingRedirectKey = 'songbook.drive.pkce_redirect';
  static const String _pendingStateKey = 'songbook.drive.pkce_state';
  static const String _cachedClientIdKey = 'songbook.drive.client_id';
  static const String _cachedFolderIdKey = 'songbook.drive.folder_id';
  static const String _cachedBackupFileIdKey = 'songbook.drive.backup_file_id';
  static const String _lastSyncedMd5Key = 'songbook.drive.last_synced_md5';

  final SecureKvStore kv;
  final Dio _dio;
  final Dio? apiDio;
  String _clientId;
  bool _serverOAuthEnabled = false;

  String get clientId => _clientId;

  bool get isConfigured => _clientId.trim().isNotEmpty;

  /// Resolves the Google Drive OAuth client ID from build-time env, cached KV,
  /// or the stateless `/api/v2/drive/oauth/config` endpoint on `songbook.igrek.dev`.
  Future<bool> resolveConfiguration() async {
    if (_clientId.trim().isNotEmpty) {
      return true;
    }
    final cached = await kv.read(_cachedClientIdKey);
    if (cached != null && cached.trim().isNotEmpty) {
      _clientId = cached.trim();
      _serverOAuthEnabled = apiDio != null;
    }
    if (apiDio != null) {
      try {
        final resp = await apiDio!.get<Object?>('/drive/oauth/config');
        if (resp.data is Map) {
          final map = resp.data! as Map;
          final enabled = map['enabled'] == true;
          final id = (map['client_id'] as String?)?.trim() ?? '';
          if (enabled && id.isNotEmpty) {
            _clientId = id;
            _serverOAuthEnabled = true;
            await kv.write(_cachedClientIdKey, id);
            return true;
          }
        }
      } catch (_) {
        // Offline or server not configured yet.
      }
    }
    return isConfigured;
  }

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

  /// Runs a daily automatic Drive sync if enabled, signed in, and not yet
  /// synced today. Never throws.
  Future<bool> performDailyAutoBackupIfDue({
    required PortableBackupService backupService,
    required AppSettings settings,
    required Future<void> Function(AppSettings next) onSettingsUpdated,
  }) async {
    if (!settings.syncBackupAutomatically) return false;
    await resolveConfiguration();
    if (!isConfigured || !await isSignedIn()) return false;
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
      await syncWithDriveNow(
        backupService: backupService,
        settings: settings,
        onSettingsUpdated: onSettingsUpdated,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Unified two-way Google Drive sync (Custom Songs + Playlists + Favourites
  /// + Tweaks + Tombstones) using per-song Last-Write-Wins CRDT resolution.
  ///
  /// 1. Checks remote metadata (`md5Checksum`) via cached `fileId` or
  ///    `appProperties` (works even if user moved or renamed `Songbook/`).
  /// 2. Pulls & merges if remote changed (or [forcePull] is true).
  /// 3. Uploads merged `songbook-backup-v2.json` only if local/merged differs.
  Future<DriveSyncResult> syncWithDriveNow({
    required PortableBackupService backupService,
    AppSettings? settings,
    Future<void> Function(AppSettings next)? onSettingsUpdated,
    bool forcePull = false,
  }) async {
    await resolveConfiguration();
    final localBefore = await backupService.userDataStore.exportSnapshot();
    final localBeforeDigest = PortableBackupService.computeSyncContentDigest(
      localBefore,
    );

    final remoteMeta = await findUnifiedBackupFile();
    final lastSyncedMd5 = await kv.read(_lastSyncedMd5Key);
    final remoteChanged =
        remoteMeta != null &&
        (forcePull ||
            remoteMeta.md5Checksum == null ||
            remoteMeta.md5Checksum != lastSyncedMd5);

    var merged = localBefore;
    String? remoteDigest;
    var pulled = false;

    if (remoteMeta != null && remoteChanged) {
      final rawRemote = await readDriveFile(remoteMeta.id);
      if (rawRemote.trim().isNotEmpty) {
        final decoded = jsonDecode(rawRemote);
        if (decoded is Map) {
          final remoteSnapshot = UserDataSnapshot.fromJson(
            decoded.map((k, v) => MapEntry(k.toString(), v)),
          );
          remoteDigest = PortableBackupService.computeSyncContentDigest(
            remoteSnapshot,
          );
          merged = PortableBackupService.mergeSnapshots(
            localBefore,
            remoteSnapshot,
          );
          final mergedDigest = PortableBackupService.computeSyncContentDigest(
            merged,
          );
          if (mergedDigest != localBeforeDigest) {
            await backupService.userDataStore.importSnapshot(
              merged,
              replace: true,
            );
            pulled = true;
          }
        }
      }
    }

    final mergedDigest = PortableBackupService.computeSyncContentDigest(merged);
    final needsPush =
        remoteMeta == null ||
        (remoteDigest != null && mergedDigest != remoteDigest) ||
        (remoteDigest == null &&
            localBefore.crossTrackSyncState.lastLocalHash != mergedDigest);

    var pushed = false;
    String? finalMd5 = remoteMeta?.md5Checksum;

    if (needsPush) {
      final exportJson = const JsonEncoder.withIndent('  ').convert({
        ...merged.toJson(),
        'app_version': '2.0.0',
        'exported_at': DateTime.now().toUtc().toIso8601String(),
      });
      final uploaded = await uploadBackupJsonWithMeta(exportJson);
      finalMd5 = uploaded.md5Checksum;
      pushed = true;
    }

    if (finalMd5 != null && finalMd5.isNotEmpty) {
      await kv.write(_lastSyncedMd5Key, finalMd5);
    }

    // Record last synced local digest so subsequent syncs skip no-op pushes.
    if (merged.crossTrackSyncState.lastLocalHash != mergedDigest) {
      await backupService.userDataStore.saveCrossTrackSyncState(
        merged.crossTrackSyncState.copyWith(
          lastLocalHash: mergedDigest,
          lastRemoteHash: finalMd5 ?? mergedDigest,
        ),
      );
    }

    if (settings != null && onSettingsUpdated != null) {
      await onSettingsUpdated(
        settings.copyWith(
          lastDriveBackupTimestamp: DateTime.now().millisecondsSinceEpoch,
        ),
      );
    }

    return DriveSyncResult(
      pulled: pulled,
      pushed: pushed,
      customSongsCount: merged.customSongs.length,
      deletedSongsCount: merged.crossTrackSyncState.localTrash.length,
      upToDate: !pulled && !pushed,
    );
  }

  Future<void> exchangeAuthorizationCode({
    required String code,
    required String redirectUri,
    required String codeVerifier,
  }) async {
    await resolveConfiguration();
    if (apiDio != null && _serverOAuthEnabled) {
      final response = await apiDio!.post<Object?>(
        '/drive/oauth/exchange',
        data: <String, Object?>{
          'code': code.trim(),
          'code_verifier': codeVerifier,
          'redirect_uri': redirectUri,
        },
      );
      await _saveTokenResponse(response.data);
      return;
    }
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
    await kv.delete(_cachedFolderIdKey);
    await kv.delete(_cachedBackupFileIdKey);
    await kv.delete(_lastSyncedMd5Key);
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
    if (refresh != null && refresh.isNotEmpty) {
      await resolveConfiguration();
      if (apiDio != null && _serverOAuthEnabled) {
        final response = await apiDio!.post<Object?>(
          '/drive/oauth/refresh',
          data: <String, Object?>{'refresh_token': refresh},
        );
        await _saveTokenResponse(response.data);
      } else if (isConfigured) {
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
      }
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

  Future<DriveFileEntry?> _fetchFileMeta(String fileId, String token) async {
    try {
      final resp = await _dio.get<Object?>(
        'https://www.googleapis.com/drive/v3/files/$fileId',
        queryParameters: const <String, Object?>{
          'fields': 'id,name,mimeType,modifiedTime,md5Checksum,trashed',
        },
        options: _authOptions(token),
      );
      if (resp.data is Map) {
        final entry = DriveFileEntry.fromJson(
          (resp.data! as Map).map((k, v) => MapEntry(k.toString(), v)),
        );
        if (!entry.trashed && entry.id.isNotEmpty) return entry;
      }
    } catch (_) {
      // Cached file may have been deleted or revoked; fall back to search.
    }
    return null;
  }

  /// Finds the user's Songbook folder even if moved or renamed, using cached ID
  /// -> `appProperties` role tag -> legacy name lookup, or creates a new one.
  Future<String> findOrCreateSongbookFolder() async {
    final token = await _requireAccessToken();

    // 1. Cached folder ID (resilient to moves and renames)
    final cachedId = await kv.read(_cachedFolderIdKey);
    if (cachedId != null && cachedId.isNotEmpty) {
      final meta = await _fetchFileMeta(cachedId, token);
      if (meta != null) return meta.id;
    }

    // 2. appProperties role tag lookup (works on brand-new devices even after move/rename)
    final taggedResp = await _dio.get<Object?>(
      'https://www.googleapis.com/drive/v3/files',
      queryParameters: const <String, Object?>{
        'q':
            "mimeType = 'application/vnd.google-apps.folder' and appProperties has { key='songbook_role' and value='$kDriveRoleFolder' } and trashed = false",
        'fields': 'files(id,name,modifiedTime)',
        'orderBy': 'modifiedTime desc',
        'spaces': 'drive',
      },
      options: _authOptions(token),
    );
    final tagged = _extractFiles(taggedResp.data);
    if (tagged.isNotEmpty) {
      await kv.write(_cachedFolderIdKey, tagged.first.id);
      return tagged.first.id;
    }

    // 3. Fallback by folder name (for existing Songbook/ folders created earlier)
    final listResp = await _dio.get<Object?>(
      'https://www.googleapis.com/drive/v3/files',
      queryParameters: const <String, Object?>{
        'q':
            "mimeType = 'application/vnd.google-apps.folder' and name = '$kDriveFolderName' and trashed = false",
        'fields': 'files(id,name,modifiedTime)',
        'orderBy': 'modifiedTime desc',
        'spaces': 'drive',
      },
      options: _authOptions(token),
    );
    final files = _extractFiles(listResp.data);
    if (files.isNotEmpty) {
      await kv.write(_cachedFolderIdKey, files.first.id);
      return files.first.id;
    }

    // 4. Create new Songbook/ folder stamped with appProperties
    final createResp = await _dio.post<Object?>(
      'https://www.googleapis.com/drive/v3/files',
      data: const <String, Object?>{
        'name': kDriveFolderName,
        'mimeType': 'application/vnd.google-apps.folder',
        'appProperties': {'songbook_role': kDriveRoleFolder},
      },
      options: _authOptions(token, contentType: Headers.jsonContentType),
    );
    if (createResp.data is Map) {
      final id = (createResp.data! as Map)['id'] as String?;
      if (id != null && id.isNotEmpty) {
        await kv.write(_cachedFolderIdKey, id);
        return id;
      }
    }
    throw StateError('Could not create Songbook folder on Google Drive.');
  }

  /// Locates the unified `songbook-backup-v2.json` file regardless of moves or
  /// renames using cached ID -> `appProperties` tag -> legacy folder/name lookup.
  Future<DriveFileEntry?> findUnifiedBackupFile({
    String filename = kDriveBackupFilename,
  }) async {
    final token = await _requireAccessToken();

    // 1. Cached file ID
    final cachedFileId = await kv.read(_cachedBackupFileIdKey);
    if (cachedFileId != null && cachedFileId.isNotEmpty) {
      final meta = await _fetchFileMeta(cachedFileId, token);
      if (meta != null) return meta;
    }

    // 2. appProperties tag search anywhere in Drive
    final taggedResp = await _dio.get<Object?>(
      'https://www.googleapis.com/drive/v3/files',
      queryParameters: const <String, Object?>{
        'q':
            "appProperties has { key='songbook_role' and value='$kDriveRoleUnifiedBackup' } and trashed = false",
        'fields': 'files(id,name,modifiedTime,md5Checksum)',
        'orderBy': 'modifiedTime desc',
      },
      options: _authOptions(token),
    );
    final tagged = _extractFiles(taggedResp.data)
        .where((f) => f.mimeType != 'application/vnd.google-apps.folder')
        .toList();
    if (tagged.isNotEmpty) {
      await kv.write(_cachedBackupFileIdKey, tagged.first.id);
      return tagged.first;
    }

    // 3. Fallback inside Songbook/ folder by filename
    final folderId = await findOrCreateSongbookFolder();
    final listResp = await _dio.get<Object?>(
      'https://www.googleapis.com/drive/v3/files',
      queryParameters: <String, Object?>{
        'q':
            "'$folderId' in parents and name = '$filename' and trashed = false",
        'fields': 'files(id,name,modifiedTime,md5Checksum)',
        'orderBy': 'modifiedTime desc',
      },
      options: _authOptions(token),
    );
    final files = _extractFiles(listResp.data);
    if (files.isEmpty) return null;
    await kv.write(_cachedBackupFileIdKey, files.first.id);
    return files.first;
  }

  Future<String> uploadBackupJson(
    String jsonContent, {
    String filename = kDriveBackupFilename,
  }) async {
    final meta = await uploadBackupJsonWithMeta(
      jsonContent,
      filename: filename,
    );
    return meta.id;
  }

  Future<DriveFileEntry> uploadBackupJsonWithMeta(
    String jsonContent, {
    String filename = kDriveBackupFilename,
  }) async {
    final token = await _requireAccessToken();
    final existing = await findUnifiedBackupFile(filename: filename);

    if (existing != null) {
      final patchResp = await _dio.patch<Object?>(
        'https://www.googleapis.com/upload/drive/v3/files/${existing.id}',
        queryParameters: const <String, Object?>{
          'uploadType': 'media',
          'fields': 'id,name,modifiedTime,md5Checksum',
        },
        data: jsonContent,
        options: _authOptions(token, contentType: 'application/json'),
      );
      if (patchResp.data is Map) {
        final updated = DriveFileEntry.fromJson(
          (patchResp.data! as Map).map((k, v) => MapEntry(k.toString(), v)),
        );
        if (updated.id.isNotEmpty) {
          await kv.write(_cachedBackupFileIdKey, updated.id);
          return updated;
        }
      }
      return existing;
    }

    final folderId = await findOrCreateSongbookFolder();
    const boundary = 'songbook_drive_boundary_v2';
    final metadata = jsonEncode(<String, Object?>{
      'name': filename,
      'parents': [folderId],
      'mimeType': 'application/json',
      'appProperties': const {'songbook_role': kDriveRoleUnifiedBackup},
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
      queryParameters: const <String, Object?>{
        'uploadType': 'multipart',
        'fields': 'id,name,modifiedTime,md5Checksum',
      },
      data: body,
      options: _authOptions(
        token,
        contentType: 'multipart/related; boundary=$boundary',
      ),
    );
    if (createResp.data is Map) {
      final created = DriveFileEntry.fromJson(
        (createResp.data! as Map).map((k, v) => MapEntry(k.toString(), v)),
      );
      if (created.id.isNotEmpty) {
        await kv.write(_cachedBackupFileIdKey, created.id);
      }
      return created;
    }
    return DriveFileEntry(id: '', name: filename);
  }

  Future<String?> downloadBackupJson({
    String filename = kDriveBackupFilename,
  }) async {
    final existing = await findUnifiedBackupFile(filename: filename);
    if (existing == null) return null;
    return readDriveFile(existing.id);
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
    final data = resp.data;
    if (data == null) return '';
    if (data is String) return data;
    if (data is Map || data is List) return jsonEncode(data);
    return data.toString();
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
  return DriveBackupClient(
    kv: ref.watch(secureKvStoreProvider),
    apiDio: ref.watch(songbookDioProvider),
  );
});
