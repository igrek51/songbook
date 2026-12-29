import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../features/settings/backup_service.dart';
import '../../../platform/secure_kv.dart';
import '../../models/models.dart';
import '../catalog_store.dart';
import '../device_identity_service.dart';
import '../drift/drift_user_data_store.dart';
import '../storage_providers.dart';
import '../user_data_store.dart';
import 'legacy_v1_dir_reader.dart';
import 'legacy_v1_migrator.dart';

/// Persisted status record of the Android v1 -> v2 migration stored in Drift
/// (`KeyValueStoreTable`) so it survives Keystore/SecureKv resets and powers
/// user-facing recovery UI when needed.
@immutable
class LegacyMigrationStatusRecord {
  const LegacyMigrationStatusRecord({
    required this.state,
    required this.timestampMs,
    this.customSongsMigrated = 0,
    this.playlistsMigrated = 0,
    this.favouritesMigrated = 0,
    this.detectedV1FilesCount = 0,
    this.detectedDailyBackupsCount = 0,
    this.hasUntouchedV1Data = false,
    this.warnings = const [],
    this.error,
  });

  /// `'none'`, `'migrated'`, `'warning'`, or `'failed'`.
  final String state;
  final int timestampMs;
  final int customSongsMigrated;
  final int playlistsMigrated;
  final int favouritesMigrated;
  final int detectedV1FilesCount;
  final int detectedDailyBackupsCount;
  final bool hasUntouchedV1Data;
  final List<String> warnings;
  final String? error;

  bool get needsUserAttention => state == 'failed' || state == 'warning';
  bool get isComplete => state == 'migrated';

  factory LegacyMigrationStatusRecord.fromJson(Map<String, Object?> json) {
    final rawWarnings = json['warnings'];
    return LegacyMigrationStatusRecord(
      state: (json['state'] as String?) ?? 'none',
      timestampMs: (json['timestamp_ms'] as num?)?.toInt() ?? 0,
      customSongsMigrated:
          (json['custom_songs_migrated'] as num?)?.toInt() ?? 0,
      playlistsMigrated: (json['playlists_migrated'] as num?)?.toInt() ?? 0,
      favouritesMigrated: (json['favourites_migrated'] as num?)?.toInt() ?? 0,
      detectedV1FilesCount:
          (json['detected_v1_files_count'] as num?)?.toInt() ?? 0,
      detectedDailyBackupsCount:
          (json['detected_daily_backups_count'] as num?)?.toInt() ?? 0,
      hasUntouchedV1Data: (json['has_untouched_v1_data'] as bool?) ?? false,
      warnings: rawWarnings is List
          ? rawWarnings.map((e) => e.toString()).toList(growable: false)
          : const [],
      error: json['error'] as String?,
    );
  }

  Map<String, Object?> toJson() => {
    'state': state,
    'timestamp_ms': timestampMs,
    'custom_songs_migrated': customSongsMigrated,
    'playlists_migrated': playlistsMigrated,
    'favourites_migrated': favouritesMigrated,
    'detected_v1_files_count': detectedV1FilesCount,
    'detected_daily_backups_count': detectedDailyBackupsCount,
    'has_untouched_v1_data': hasUntouchedV1Data,
    'warnings': warnings,
    if (error != null) 'error': error,
  };
}

/// Fault-tolerant startup migrator and recovery service for Android v1 internal
/// JSON files (`/data/data/igrek.songbook/files/*.json`, `.write.bak`, `.bak`,
/// external `data/`, and 14-day rolling `backup/customsongs/` snapshots).
///
/// Original v1 files are strictly read-only and never modified or deleted.
class LegacyV1AutoMigrator {
  LegacyV1AutoMigrator({
    required this.userStore,
    required this.catalogStore,
    required this.deviceIdentity,
    required this.kvStore,
    LegacyV1Migrator? migrator,
    this.directoryResolver,
    this.deviceScanner,
  }) : _migrator = migrator ?? LegacyV1Migrator();

  static const String _legacyKvMigratedKey = 'legacy_v1_dir_migrated_v1';
  static const String _driftStatusKey = 'legacy_v1_migration_status_v2';

  final UserDataStore userStore;
  final CatalogStore catalogStore;
  final DeviceIdentityService deviceIdentity;
  final SecureKvStore kvStore;
  final LegacyV1Migrator _migrator;
  final Future<String?> Function()? directoryResolver;
  final Future<LegacyV1ScanResult> Function()? deviceScanner;

  /// Scans all known v1 storage locations in strictly read-only mode.
  Future<LegacyV1ScanResult> inspectDeviceV1Data() async {
    if (deviceScanner != null) {
      return deviceScanner!();
    }
    if (directoryResolver != null) {
      final dirPath = await directoryResolver!();
      if (dirPath == null || dirPath.trim().isEmpty) {
        return LegacyV1ScanResult.empty;
      }
      return scanLegacyV1DeviceData(
        overrideDataDirs: [dirPath],
        overrideBackupDirs: ['$dirPath/backup/customsongs'],
      );
    }
    return scanLegacyV1DeviceData();
  }

  /// Reads the persisted migration status record from Drift (`KeyValueStoreTable`).
  Future<LegacyMigrationStatusRecord?> getStoredStatus() async {
    try {
      final raw = await userStore.getMetadataValue(_driftStatusKey);
      if (raw == null || raw.trim().isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return LegacyMigrationStatusRecord.fromJson(
          decoded.map((k, v) => MapEntry(k.toString(), v)),
        );
      }
    } catch (_) {}
    return null;
  }

  Future<void> _saveStatus(LegacyMigrationStatusRecord record) async {
    try {
      await userStore.setMetadataValue(
        _driftStatusKey,
        jsonEncode(record.toJson()),
      );
    } catch (_) {}
  }

  /// Runs one-time automatic migration on startup (or forced safe-merge
  /// re-import when [force] is true). Never modifies or deletes original v1
  /// files, verifies that migrated custom songs actually persisted in Drift,
  /// and never marks migration complete when empty/suspicious/failed.
  Future<LegacyMigrationReport?> migrateIfNeeded({bool force = false}) async {
    if (!force) {
      final stored = await getStoredStatus();
      if (stored != null && stored.isComplete) {
        return null;
      }
      // Respect legacy SecureKv marker only if Drift has no warning/failure
      // record and either no untouched v1 data exists or custom songs already exist.
      final legacyMarker = await kvStore.read(_legacyKvMigratedKey);
      if (legacyMarker == '1' && stored == null) {
        final scanCheck = await inspectDeviceV1Data();
        if (!scanCheck.hasAnyData) {
          return null;
        }
        final existingSongs = await userStore.getCustomSongs();
        if (existingSongs.isNotEmpty) {
          await _saveStatus(
            LegacyMigrationStatusRecord(
              state: 'migrated',
              timestampMs: DateTime.now().millisecondsSinceEpoch,
              customSongsMigrated: existingSongs.length,
              detectedV1FilesCount: scanCheck.filesByName.length,
              detectedDailyBackupsCount:
                  scanCheck.dailyCustomSongBackups.length,
              hasUntouchedV1Data: scanCheck.hasAnyData,
            ),
          );
          return null;
        }
      }
    }

    LegacyV1ScanResult scan;
    try {
      scan = await inspectDeviceV1Data();
    } catch (e) {
      await _saveStatus(
        LegacyMigrationStatusRecord(
          state: 'failed',
          timestampMs: DateTime.now().millisecondsSinceEpoch,
          error: 'Could not scan legacy v1 directory: $e',
        ),
      );
      rethrow;
    }

    // Do NOT permanently mark migrated when no v1 files were found:
    // fast stat check on non-v1 installs is negligible, and guarantees retry if
    // files become accessible later.
    if (!scan.hasAnyData) {
      return null;
    }

    try {
      final result = _migrator.migrateFromFiles(
        scan.filesByName,
        dailyCustomSongBackups: scan.dailyCustomSongBackups,
      );

      final legacyToUuid = await catalogStore.getLegacyIdToUuidMap();
      final remappedIncoming =
          PortableBackupService.remapSnapshotLegacyIdsWithMap(
            result.snapshot,
            legacyToUuid,
          ).snapshot;

      // CRDT merge: preserves newer v2 edits, tombstones, folders, and tweaks.
      UserDataSnapshot mergeV1Snapshot(UserDataSnapshot existing) {
        final merged = PortableBackupService.mergeSnapshots(
          existing,
          remappedIncoming,
        );
        if (force) return merged;

        final currentMap = PortableBackupService.portableSettingsMap(
          existing.settings,
        )..removeWhere(
          (k, _) => PortableBackupService.monotonicRatingKeys.contains(k),
        );
        final defaultMap = PortableBackupService.portableSettingsMap(
          AppSettings(),
        )..removeWhere(
          (k, _) => PortableBackupService.monotonicRatingKeys.contains(k),
        );
        var isDefault = currentMap.length == defaultMap.length;
        if (isDefault) {
          for (final key in defaultMap.keys) {
            if (jsonEncode(currentMap[key]) != jsonEncode(defaultMap[key])) {
              isDefault = false;
              break;
            }
          }
        }
        if (!isDefault) return merged;

        final nextSettings = remappedIncoming.settings.copyWith(
          customSongFolders: merged.settings.customSongFolders,
          customSongsOrdering: merged.settings.customSongsOrdering,
          lastDriveBackupTimestamp: existing.settings.lastDriveBackupTimestamp,
          localBackupFolderUri: existing.settings.localBackupFolderUri,
          autoBackupToLocalFolder: existing.settings.autoBackupToLocalFolder,
          syncBackupAutomatically: existing.settings.syncBackupAutomatically,
          keepCustomSongsInSync: existing.settings.keepCustomSongsInSync,
          syncDriveOnStartup: existing.settings.syncDriveOnStartup,
          ratingPromptShown: merged.settings.ratingPromptShown,
          ratingSongsOpenedCount: merged.settings.ratingSongsOpenedCount,
          ratingMilestones: merged.settings.ratingMilestones,
        );
        return UserDataSnapshot(
          schemaVersion: merged.schemaVersion,
          customSongs: merged.customSongs,
          crossTrackSyncState: merged.crossTrackSyncState,
          favourites: merged.favourites,
          playlists: merged.playlists,
          history: merged.history,
          tweaks: merged.tweaks,
          settings: nextSettings,
        );
      }

      final store = userStore;
      if (store is DriftUserDataStore) {
        await store.mergeAndImportSnapshot(
          (existing) => (snapshot: mergeV1Snapshot(existing), shouldWrite: true),
        );
      } else {
        final existing = await store.exportSnapshot();
        await store.importSnapshot(mergeV1Snapshot(existing), replace: true);
      }

      if (result.migratedDeviceId != null &&
          result.migratedDeviceId!.trim().isNotEmpty) {
        await deviceIdentity.setDeviceId(result.migratedDeviceId!);
      }

      // Remap any remaining legacy integer public song IDs in Drift.
      if (legacyToUuid.isNotEmpty) {
        await userStore.remapLegacyPublicSongIds(legacyToUuid);
      }

      // Post-write verification: confirm every migrated custom song landed in Drift
      // (unless intentionally kept deleted by a newer v2 tombstone).
      final persistedSongs = await userStore.getCustomSongs();
      final persistedTrash =
          (await userStore.getCrossTrackSyncState()).localTrash;
      final persistedIds = {for (final s in persistedSongs) s.id};
      final missingIds = [
        for (final s in result.snapshot.customSongs)
          if (!persistedIds.contains(s.id) &&
              !persistedTrash.containsKey(s.id))
            s.id,
      ];
      if (missingIds.isNotEmpty) {
        final err =
            'Post-migration verification failed: ${missingIds.length} custom song(s) missing after write.';
        await _saveStatus(
          LegacyMigrationStatusRecord(
            state: 'failed',
            timestampMs: DateTime.now().millisecondsSinceEpoch,
            customSongsMigrated: persistedSongs.length,
            playlistsMigrated: result.report.playlistsCount,
            favouritesMigrated: result.report.favouritesCount,
            detectedV1FilesCount: scan.filesByName.length,
            detectedDailyBackupsCount: scan.dailyCustomSongBackups.length,
            hasUntouchedV1Data: true,
            warnings: result.report.warnings,
            error: err,
          ),
        );
        throw StateError(err);
      }

      final suspiciousEmpty = result.report.customSongsSuspiciouslyEmpty;
      final statusRecord = LegacyMigrationStatusRecord(
        state: suspiciousEmpty ? 'warning' : 'migrated',
        timestampMs: DateTime.now().millisecondsSinceEpoch,
        customSongsMigrated: result.report.customSongsCount,
        playlistsMigrated: result.report.playlistsCount,
        favouritesMigrated: result.report.favouritesCount,
        detectedV1FilesCount: scan.filesByName.length,
        detectedDailyBackupsCount: scan.dailyCustomSongBackups.length,
        hasUntouchedV1Data: true,
        warnings: [
          ...result.report.warnings,
          if (suspiciousEmpty)
            'Original customsongs.1.json appears non-empty but 0 songs were parsed.',
        ],
      );
      await _saveStatus(statusRecord);

      if (!suspiciousEmpty) {
        await kvStore.write(_legacyKvMigratedKey, '1');
      }
      return result.report;
    } catch (e) {
      final existing = await getStoredStatus();
      if (existing == null || existing.state != 'failed') {
        await _saveStatus(
          LegacyMigrationStatusRecord(
            state: 'failed',
            timestampMs: DateTime.now().millisecondsSinceEpoch,
            detectedV1FilesCount: scan.filesByName.length,
            detectedDailyBackupsCount: scan.dailyCustomSongBackups.length,
            hasUntouchedV1Data: true,
            error: e.toString(),
          ),
        );
      }
      rethrow;
    }
  }

  /// Safely merges custom songs from a specific v1 daily backup snapshot
  /// (`backup/customsongs/YYYY-MM-DD-customsongs.json`) into Drift via LWW CRDT
  /// merge, bumping `updateTimeMs` and clearing matching tombstones so an
  /// explicit restore wins over older versions or prior deletions.
  Future<int> importDailyBackup(LegacyDailyBackupInfo backup) async {
    final songs = _migrator.parseCustomSongsExport(backup.content);
    if (songs.isEmpty) return 0;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    int tombstoneToMs(int ts) =>
        ts <= 0 ? 0 : (ts < 100000000000 ? ts * 1000 : ts);

    UserDataSnapshot mergeDailyRestore(UserDataSnapshot existing) {
      final existingById = {for (final s in existing.customSongs) s.id: s};
      final cleanedTrash = Map<String, int>.of(
        existing.crossTrackSyncState.localTrash,
      );
      final bumpedSongs = <CustomSong>[];
      for (final song in songs) {
        final prevAlive = existingById[song.id]?.updateTimeMs ?? 0;
        final prevDel = tombstoneToMs(cleanedTrash.remove(song.id) ?? 0);
        var maxPrev = song.updateTimeMs;
        if (prevAlive > maxPrev) maxPrev = prevAlive;
        if (prevDel > maxPrev) maxPrev = prevDel;
        final bumpedTs = nowMs > maxPrev ? nowMs : maxPrev + 1;
        bumpedSongs.add(song.copyWith(updateTimeMs: bumpedTs));
      }
      final cleanedExisting = UserDataSnapshot(
        schemaVersion: existing.schemaVersion,
        customSongs: existing.customSongs,
        crossTrackSyncState: existing.crossTrackSyncState.copyWith(
          localTrash: cleanedTrash,
        ),
        favourites: existing.favourites,
        playlists: existing.playlists,
        history: existing.history,
        tweaks: existing.tweaks,
        settings: existing.settings,
      );
      return PortableBackupService.mergeSnapshots(
        cleanedExisting,
        UserDataSnapshot(customSongs: bumpedSongs),
      );
    }

    final store = userStore;
    if (store is DriftUserDataStore) {
      await store.mergeAndImportSnapshot(
        (existing) => (snapshot: mergeDailyRestore(existing), shouldWrite: true),
      );
    } else {
      final existing = await store.exportSnapshot();
      await store.importSnapshot(mergeDailyRestore(existing), replace: true);
    }
    final persisted = await userStore.getCustomSongs();
    final scan = await inspectDeviceV1Data();
    await _saveStatus(
      LegacyMigrationStatusRecord(
        state: 'migrated',
        timestampMs: DateTime.now().millisecondsSinceEpoch,
        customSongsMigrated: persisted.length,
        detectedV1FilesCount: scan.filesByName.length,
        detectedDailyBackupsCount: scan.dailyCustomSongBackups.length,
        hasUntouchedV1Data: scan.hasAnyData,
        warnings: ['Merged ${songs.length} song(s) from ${backup.filename}'],
      ),
    );
    await kvStore.write(_legacyKvMigratedKey, '1');
    return songs.length;
  }

  /// Exports all untouched raw v1 files discovered on device as a ZIP archive
  /// so users can rescue or share their exact original files.
  Future<Uint8List?> exportRawV1FilesZip() async {
    final scan = await inspectDeviceV1Data();
    if (scan.rawFilesForExport.isEmpty) return null;
    return buildLegacyV1RawZip(scan.rawFilesForExport);
  }
}

final legacyV1AutoMigratorProvider = Provider<LegacyV1AutoMigrator>((ref) {
  return LegacyV1AutoMigrator(
    userStore: ref.watch(userDataStoreProvider),
    catalogStore: ref.watch(catalogStoreProvider),
    deviceIdentity: ref.watch(deviceIdentityServiceProvider),
    kvStore: ref.watch(secureKvStoreProvider),
  );
});
