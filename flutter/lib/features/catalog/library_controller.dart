import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../app/theme.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_providers.dart';
import '../../core/api/catalog_sync_service.dart';
import '../../core/logging/app_log_buffer.dart';
import '../../core/models/models.dart';
import '../../core/storage/debounced_saver.dart';
import '../../core/storage/migration/legacy_v1_auto_migrator.dart';
import '../../core/storage/migration/legacy_v1_migrator.dart';
import '../../core/storage/storage_providers.dart';
import '../../l10n/app_strings.dart';
import '../../platform/platform_bridge.dart';
import '../settings/app_rating_sheet.dart';
import '../settings/backup_service.dart';
import 'catalog_search_engine.dart';

@immutable
class LibraryState {
  LibraryState({
    this.isLoading = true,
    this.isSyncing = false,
    this.isDriveSyncing = false,
    this.syncError,
    this.syncState = const CatalogSyncState(),
    List<Song> publicSongs = const [],
    List<CustomSong> customSongs = const [],
    List<SongRef> favourites = const [],
    List<Playlist> playlists = const [],
    List<HistoryEntry> history = const [],
    AppSettings? settings,
    this.legacyMigrationStatus,
  }) : publicSongs = List<Song>.unmodifiable(publicSongs),
       customSongs = List<CustomSong>.unmodifiable(customSongs),
       favourites = List<SongRef>.unmodifiable(favourites),
       playlists = List<Playlist>.unmodifiable(playlists),
       history = List<HistoryEntry>.unmodifiable(history),
       settings = settings ?? AppSettings(),
       allItems = List<SongListItem>.unmodifiable([
         for (final s in publicSongs) SongListItem.fromPublic(s),
         for (final c in customSongs) SongListItem.fromCustom(c),
       ]),
       favouriteKeys = Set<String>.unmodifiable(
         favourites.map((f) => f.storageKey),
       );

  final bool isLoading;
  final bool isSyncing;
  final bool isDriveSyncing;
  final String? syncError;
  final CatalogSyncState syncState;
  final List<Song> publicSongs;
  final List<CustomSong> customSongs;
  final List<SongRef> favourites;
  final List<Playlist> playlists;
  final List<HistoryEntry> history;
  final AppSettings settings;
  final LegacyMigrationStatusRecord? legacyMigrationStatus;
  final List<SongListItem> allItems;
  final Set<String> favouriteKeys;

  Set<String> get excludedLanguages => settings.excludedLanguages
      .map((e) => e.trim().toLowerCase())
      .where((e) => e.isNotEmpty)
      .toSet();

  bool isFavourite(SongRef ref) => favouriteKeys.contains(ref.storageKey);

  SongListItem? resolveRef(SongRef ref) {
    if (ref.isCustom) {
      for (final c in customSongs) {
        if (c.id == ref.songId) return SongListItem.fromCustom(c);
      }
      return null;
    }
    for (final s in publicSongs) {
      if (s.id == ref.songId ||
          (ref.legacyPublicId != null && s.legacyId == ref.legacyPublicId)) {
        return SongListItem.fromPublic(s);
      }
    }
    return null;
  }

  LibraryState copyWith({
    bool? isLoading,
    bool? isSyncing,
    bool? isDriveSyncing,
    String? syncError,
    bool clearSyncError = false,
    CatalogSyncState? syncState,
    List<Song>? publicSongs,
    List<CustomSong>? customSongs,
    List<SongRef>? favourites,
    List<Playlist>? playlists,
    List<HistoryEntry>? history,
    AppSettings? settings,
    LegacyMigrationStatusRecord? legacyMigrationStatus,
    bool clearLegacyMigrationStatus = false,
  }) {
    return LibraryState(
      isLoading: isLoading ?? this.isLoading,
      isSyncing: isSyncing ?? this.isSyncing,
      isDriveSyncing: isDriveSyncing ?? this.isDriveSyncing,
      syncError: clearSyncError ? null : (syncError ?? this.syncError),
      syncState: syncState ?? this.syncState,
      publicSongs: publicSongs ?? this.publicSongs,
      customSongs: customSongs ?? this.customSongs,
      favourites: favourites ?? this.favourites,
      playlists: playlists ?? this.playlists,
      history: history ?? this.history,
      settings: settings ?? this.settings,
      legacyMigrationStatus: clearLegacyMigrationStatus
          ? null
          : (legacyMigrationStatus ?? this.legacyMigrationStatus),
    );
  }
}

class LibraryController extends Notifier<LibraryState> {
  static const _uuid = Uuid();
  final math.Random _random = math.Random();
  bool _initialized = false;
  final Completer<void> _initialLoadCompleter = Completer<void>();
  DebouncedSaver<String>? _autoBackupSaver;
  DebouncedSaver<int>? _autoDriveCustomSongsSyncSaver;
  DebouncedSaver<int>? _autoDriveSettingsSyncSaver;
  AppLifecycleListener? _lifecycleListener;
  DateTime? _lastAutoDriveSyncAt;
  DriveSyncScope? _pendingDriveSyncScope;

  /// Completes once [loadInitial] has hydrated persisted library state.
  Future<void> get initialized => _initialLoadCompleter.future;

  @override
  LibraryState build() {
    if (!_initialized) {
      _initialized = true;
      _autoBackupSaver = DebouncedSaver<String>(
        delay: const Duration(seconds: 3),
        onSave: _performAutoFolderBackup,
        onError: (e, _) => AppLogBuffer.instance.log(
          'Auto local folder backup failed: $e',
          level: 'WARN',
        ),
      );
      _autoDriveCustomSongsSyncSaver = DebouncedSaver<int>(
        delay: const Duration(seconds: 5),
        onSave: (_) => _performDebouncedDriveSync(DriveSyncScope.customSongs),
        onError: (e, _) => AppLogBuffer.instance.log(
          'Auto Google Drive custom songs sync failed: $e',
          level: 'WARN',
        ),
      );
      _autoDriveSettingsSyncSaver = DebouncedSaver<int>(
        delay: const Duration(seconds: 5),
        onSave: (_) => _performDebouncedDriveSync(DriveSyncScope.settings),
        onError: (e, _) => AppLogBuffer.instance.log(
          'Auto Google Drive settings sync failed: $e',
          level: 'WARN',
        ),
      );
      try {
        _lifecycleListener = AppLifecycleListener(
          onInactive: _flushPendingBackups,
          onPause: _flushPendingBackups,
          onDetach: _flushPendingBackups,
        );
      } catch (_) {
        // Non-binding test environments may not initialize WidgetsBinding.
      }
      ref.onDispose(() {
        _lifecycleListener?.dispose();
        unawaited(_autoBackupSaver?.dispose(flushPending: false));
        unawaited(_autoDriveCustomSongsSyncSaver?.dispose(flushPending: false));
        unawaited(_autoDriveSettingsSyncSaver?.dispose(flushPending: false));
      });
      Future<void>.microtask(loadInitial);
    }
    return LibraryState();
  }

  void _flushPendingBackups() {
    unawaited(_autoBackupSaver?.flush());
    unawaited(_autoDriveCustomSongsSyncSaver?.flush());
    unawaited(_autoDriveSettingsSyncSaver?.flush());
  }

  void _scheduleAutoFolderBackup({
    bool customSongsChanged = false,
    bool settingsChanged = false,
  }) {
    final settings = state.settings;
    final folderUri = settings.localBackupFolderUri;
    if (settings.autoBackupToLocalFolder &&
        folderUri != null &&
        folderUri.trim().isNotEmpty) {
      _autoBackupSaver?.schedule(folderUri);
    }
    if (customSongsChanged && settings.keepCustomSongsInSync) {
      _autoDriveCustomSongsSyncSaver?.schedule(
        DateTime.now().millisecondsSinceEpoch,
      );
    }
    if (settingsChanged && settings.syncBackupAutomatically) {
      _autoDriveSettingsSyncSaver?.schedule(
        DateTime.now().millisecondsSinceEpoch,
      );
    }
  }

  Future<void> _performDebouncedDriveSync(DriveSyncScope scope) async {
    final enabled = switch (scope) {
      DriveSyncScope.customSongs => state.settings.keepCustomSongsInSync,
      DriveSyncScope.settings => state.settings.syncBackupAutomatically,
      DriveSyncScope.all =>
        state.settings.keepCustomSongsInSync ||
            state.settings.syncBackupAutomatically,
    };
    if (!enabled) return;
    final driveClient = ref.read(driveBackupClientProvider);
    if (!await driveClient.isSignedIn()) return;
    await syncWithDriveNow(silent: true, scope: scope);
  }

  /// Throttled background Google Drive sync used on startup and when opening
  /// My Songs so edits from other devices appear automatically.
  Future<DriveSyncResult?> syncDriveIfAutoEnabled({
    Duration throttle = const Duration(seconds: 15),
    DriveSyncScope? scope,
  }) async {
    final syncSongs = state.settings.keepCustomSongsInSync;
    final syncSettings = state.settings.syncBackupAutomatically;
    final DriveSyncScope? effectiveScope;
    if (scope == DriveSyncScope.customSongs) {
      effectiveScope = syncSongs ? DriveSyncScope.customSongs : null;
    } else if (scope == DriveSyncScope.settings) {
      effectiveScope = syncSettings ? DriveSyncScope.settings : null;
    } else if (syncSongs && syncSettings) {
      effectiveScope = DriveSyncScope.all;
    } else if (syncSongs) {
      effectiveScope = DriveSyncScope.customSongs;
    } else if (syncSettings) {
      effectiveScope = DriveSyncScope.settings;
    } else {
      effectiveScope = null;
    }
    if (effectiveScope == null) return null;
    final driveClient = ref.read(driveBackupClientProvider);
    if (!await driveClient.isSignedIn()) return null;
    final now = DateTime.now();
    if (_lastAutoDriveSyncAt != null &&
        now.difference(_lastAutoDriveSyncAt!) < throttle) {
      return null;
    }
    _lastAutoDriveSyncAt = now;
    return syncWithDriveNow(silent: true, scope: effectiveScope);
  }

  static DriveSyncScope _mergePendingScopes(
    DriveSyncScope? a,
    DriveSyncScope b,
  ) {
    if (a == null || a == b) return b;
    return DriveSyncScope.all;
  }

  /// Interval between automatic Google Drive startup syncs.
  static const Duration driveStartupSyncInterval = Duration(hours: 24);

  /// Runs a non-blocking two-way sync of custom songs and settings on app
  /// startup when signed in to Google Drive, enabled in Settings, and no sync
  /// has completed within [interval] (default: 24 hours).
  Future<DriveSyncResult?> syncDriveOnStartupIfDue({
    Duration interval = driveStartupSyncInterval,
    DateTime? now,
  }) async {
    if (!state.settings.syncDriveOnStartup) return null;
    final driveClient = ref.read(driveBackupClientProvider);
    if (!await driveClient.isSignedIn()) return null;
    final nowMs = (now ?? DateTime.now()).millisecondsSinceEpoch;
    final lastTs = state.settings.lastDriveBackupTimestamp;
    if (lastTs > 0 && (nowMs - lastTs) < interval.inMilliseconds) {
      return null;
    }
    return syncWithDriveNow(silent: true, scope: DriveSyncScope.all);
  }

  /// Ensures all automatic Drive sync toggles are enabled the first time a
  /// user connects Google Drive on this device (upgrading users who had older
  /// persisted `false` defaults while signed out).
  Future<void> enableDriveAutoSyncDefaultsIfFirstSignIn() async {
    final s = state.settings;
    if (s.lastDriveBackupTimestamp != 0) return;
    if (s.keepCustomSongsInSync &&
        s.syncBackupAutomatically &&
        s.syncDriveOnStartup) {
      return;
    }
    await updateSettings(
      s.copyWith(
        keepCustomSongsInSync: true,
        syncBackupAutomatically: true,
        syncDriveOnStartup: true,
      ),
      triggerAutoBackup: false,
    );
  }

  /// Runs an immediate two-way Google Drive sync (pull + per-item LWW CRDT
  /// merge + push) for [scope] (defaults to both custom songs and settings)
  /// and reloads the local library so changes appear right away.
  Future<DriveSyncResult?> syncWithDriveNow({
    bool silent = false,
    bool forcePull = false,
    DriveSyncScope scope = DriveSyncScope.all,
  }) async {
    if (state.isDriveSyncing) {
      _pendingDriveSyncScope = _mergePendingScopes(
        _pendingDriveSyncScope,
        scope,
      );
      return null;
    }
    state = state.copyWith(isDriveSyncing: true);
    DriveSyncResult? result;
    try {
      final driveClient = ref.read(driveBackupClientProvider);
      final backupService = ref.read(portableBackupServiceProvider);
      result = await driveClient.syncWithDriveNow(
        backupService: backupService,
        identityService: ref.read(deviceIdentityServiceProvider),
        onSettingsUpdated: (next) =>
            updateSettings(next, triggerAutoBackup: false),
        forcePull: forcePull,
        scope: scope,
      );
      _lastAutoDriveSyncAt = DateTime.now();
      await reloadFromStore();
      state = state.copyWith(isDriveSyncing: false);
    } catch (e) {
      state = state.copyWith(isDriveSyncing: false);
      AppLogBuffer.instance.log('Google Drive sync failed: $e', level: 'WARN');
      if (!silent) rethrow;
      return null;
    }

    final pendingScope = _pendingDriveSyncScope;
    if (pendingScope != null) {
      _pendingDriveSyncScope = null;
      unawaited(syncWithDriveNow(silent: true, scope: pendingScope));
    }
    return result;
  }

  /// Pulls and merges Google Drive backups while holding the shared Drive sync
  /// guard so background syncs cannot race with an explicit restore.
  Future<BackupImportReport?> restoreFromDrive() async {
    if (state.isDriveSyncing) {
      throw StateError('Google Drive sync is already in progress.');
    }
    state = state.copyWith(isDriveSyncing: true);
    BackupImportReport? report;
    try {
      final driveClient = ref.read(driveBackupClientProvider);
      final backupService = ref.read(portableBackupServiceProvider);
      report = await driveClient.restoreFromDrive(
        backupService: backupService,
        identityService: ref.read(deviceIdentityServiceProvider),
      );
      if (report != null) {
        await reloadFromStore();
      }
      state = state.copyWith(isDriveSyncing: false);
    } catch (_) {
      state = state.copyWith(isDriveSyncing: false);
      rethrow;
    }

    final pendingScope = _pendingDriveSyncScope;
    if (pendingScope != null) {
      _pendingDriveSyncScope = null;
      unawaited(syncWithDriveNow(silent: true, scope: pendingScope));
    }
    return report;
  }

  Future<void> _performAutoFolderBackup(String folderUri) async {
    final bridge = ref.read(platformBridgeProvider);
    if (!bridge.supportsSafFolderBackup) return;
    final json = await ref
        .read(portableBackupServiceProvider)
        .exportPortableBackupJson();
    final ok = await bridge.writeBackupToFolder(
      folderUri: folderUri,
      filename: kDriveBackupFilename,
      content: json,
    );
    if (!ok) {
      throw StateError(
        'Could not write auto-backup file "$kDriveBackupFilename" to "$folderUri".',
      );
    }
  }

  Future<void> loadInitial() async {
    try {
      await _loadPersistedApiBaseUrl();
      final syncService = ref.read(catalogSyncServiceProvider);
      try {
        await syncService.ensureOfflineSeeded();
      } catch (_) {
        // Seed asset may be omitted in minimal test environments.
      }
      var migratedLegacyV1 = false;
      try {
        final report =
            await ref.read(legacyV1AutoMigratorProvider).migrateIfNeeded();
        if (report != null) {
          migratedLegacyV1 = true;
          AppLogBuffer.instance.log(
            'LegacyV1AutoMigrator: migrated ${report.customSongsCount} custom songs, '
            '${report.favouritesCount} favorites, '
            '${report.playlistsCount} playlists, '
            '${report.historyCount} history, '
            '${report.tweaksCount} tweaks, '
            'deviceId=${report.migratedDeviceId}',
          );
        }
      } catch (e) {
        AppLogBuffer.instance.log(
          'LegacyV1AutoMigrator: startup v1 migration skipped/failed: $e',
          level: 'WARN',
        );
      }
      if (migratedLegacyV1) {
        try {
          await ref
              .read(secureKvStoreProvider)
              .write('songbook.first_run_locale_notation_v1', '1');
        } catch (_) {}
      } else {
        await _applyFirstRunLocaleDefaults();
      }
      final migrationStatus = await ref
          .read(legacyV1AutoMigratorProvider)
          .getStoredStatus();
      await reloadFromStore();
      if (migrationStatus != null) {
        state = state.copyWith(legacyMigrationStatus: migrationStatus);
      }
      if (!_initialLoadCompleter.isCompleted) {
        _initialLoadCompleter.complete();
      }
      if (ref.read(autoBackgroundSyncEnabledProvider)) {
        unawaited(_runInitialBackgroundSyncs());
      }
    } catch (e) {
      state = state.copyWith(isLoading: false, syncError: e.toString());
      if (!_initialLoadCompleter.isCompleted) {
        _initialLoadCompleter.complete();
      }
    }
  }

  Future<void> _runInitialBackgroundSyncs() async {
    unawaited(syncDriveOnStartupIfDue());
    if (state.settings.refreshCatalogOnStartup) {
      await syncCatalog(silent: true);
    }
  }

  /// Re-runs safe non-destructive merge migration from untouched Android v1
  /// files on device and refreshes library state.
  Future<LegacyMigrationReport?> reimportFromLegacyV1() async {
    final migrator = ref.read(legacyV1AutoMigratorProvider);
    final report = await migrator.migrateIfNeeded(force: true);
    final status = await migrator.getStoredStatus();
    await reloadFromStore();
    state = state.copyWith(legacyMigrationStatus: status);
    return report;
  }

  /// Merges a specific Android v1 daily custom-songs backup snapshot into Drift.
  Future<int> restoreLegacyV1DailyBackup(LegacyDailyBackupInfo backup) async {
    final migrator = ref.read(legacyV1AutoMigratorProvider);
    final imported = await migrator.importDailyBackup(backup);
    final status = await migrator.getStoredStatus();
    await reloadFromStore();
    state = state.copyWith(legacyMigrationStatus: status);
    return imported;
  }

  Future<void> _applyFirstRunLocaleDefaults() async {
    try {
      final kv = ref.read(secureKvStoreProvider);
      const markerKey = 'songbook.first_run_locale_notation_v1';
      if (await kv.read(markerKey) == '1') return;
      final localeCode = PlatformDispatcher.instance.locale.languageCode;
      final suggested = defaultNotationForLocale(localeCode);
      if (suggested != ChordsNotation.english) {
        final userStore = ref.read(userDataStoreProvider);
        final current = await userStore.getSettings();
        if (current.chordsNotation == ChordsNotation.english) {
          await userStore.saveSettings(
            current.copyWith(chordsNotation: suggested),
          );
        }
      }
      await kv.write(markerKey, '1');
    } catch (_) {
      // Non-critical first-run locale hint.
    }
  }

  Future<void> reloadFromStore() async {
    final catalogStore = ref.read(catalogStoreProvider);
    final userStore = ref.read(userDataStoreProvider);

    final results = await Future.wait<Object?>([
      catalogStore.getSyncState(),
      catalogStore.getAllSongs(),
      userStore.getCustomSongs(),
      userStore.getFavourites(),
      userStore.getPlaylists(),
      userStore.getHistory(),
      userStore.getSettings(),
    ]);

    final loadedSettings = results[6]! as AppSettings;
    ref
        .read(themeModeProvider.notifier)
        .syncFromPreference(loadedSettings.colorScheme);
    ref
        .read(pureBlackThemeProvider.notifier)
        .setPureBlack(loadedSettings.pureBlackDarkTheme);
    state = state.copyWith(
      isLoading: false,
      syncState: results[0]! as CatalogSyncState,
      publicSongs: results[1]! as List<Song>,
      customSongs: results[2]! as List<CustomSong>,
      favourites: results[3]! as List<SongRef>,
      playlists: results[4]! as List<Playlist>,
      history: results[5]! as List<HistoryEntry>,
      settings: loadedSettings,
      clearSyncError: true,
    );

    // Keep MaterialApp ThemeMode & AMOLED state aligned with persisted settings.
    ref
        .read(themeModeProvider.notifier)
        .syncFromPreference(loadedSettings.colorScheme);
    ref
        .read(pureBlackThemeProvider.notifier)
        .setPureBlack(loadedSettings.pureBlackDarkTheme);
  }

  Future<void> _loadPersistedApiBaseUrl() async {
    try {
      final raw = await ref.read(secureKvStoreProvider).read(kApiServerUrlKvKey);
      if (raw == null || raw.trim().isEmpty) return;
      final normalized = normalizeApiServerOrigin(raw);
      if (normalized != null) {
        ref.read(apiServerOriginProvider.notifier).setOrigin(normalized);
      }
    } catch (_) {
      // Fall back to default API URL if KV storage is unavailable.
    }
  }

  /// Persists and activates a self-hosted API server origin (protocol + host,
  /// optional port), or resets to [kDefaultApiServerOrigin] when [raw] is empty.
  Future<String> setApiServerUrl(String raw) async {
    final kv = ref.read(secureKvStoreProvider);
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      await kv.delete(kApiServerUrlKvKey);
      ref.read(apiServerOriginProvider.notifier).reset();
      return ref.read(apiServerOriginProvider);
    }
    final normalized = normalizeApiServerOrigin(trimmed);
    if (normalized == null) {
      throw const FormatException('Invalid API server URL');
    }
    await kv.write(kApiServerUrlKvKey, normalized);
    ref.read(apiServerOriginProvider.notifier).setOrigin(normalized);
    return normalized;
  }

  Future<CatalogSyncResult?> syncCatalog({
    bool forceFull = false,
    bool silent = false,
  }) async {
    if (state.isSyncing) return null;
    state = state.copyWith(isSyncing: true, clearSyncError: !silent);
    try {
      final currentBaseUrl = ref.read(apiBaseUrlProvider);
      final defaultBaseUrl = buildApiV2BaseUrl(kDefaultApiServerOrigin);
      String? lastSyncedServer;
      try {
        lastSyncedServer = await ref
            .read(secureKvStoreProvider)
            .read(kCatalogSyncServerUrlKvKey);
      } catch (_) {}
      final serverChanged =
          (lastSyncedServer != null &&
              lastSyncedServer.isNotEmpty &&
              lastSyncedServer != currentBaseUrl) ||
          ((lastSyncedServer == null || lastSyncedServer.isEmpty) &&
              currentBaseUrl != defaultBaseUrl);

      final result = await ref
          .read(catalogSyncServiceProvider)
          .sync(forceFullSnapshot: forceFull || serverChanged);
      try {
        await ref
            .read(secureKvStoreProvider)
            .write(kCatalogSyncServerUrlKvKey, currentBaseUrl);
      } catch (_) {}
      await reloadFromStore();
      state = state.copyWith(isSyncing: false);
      return result;
    } catch (e) {
      state = state.copyWith(
        isSyncing: false,
        syncError: silent ? state.syncError : e.toString(),
      );
      return null;
    }
  }

  /// Optimistically persists an admin-created or admin-updated official song
  /// into the local catalog store so Song Preview and Catalog lists update
  /// immediately without waiting for an incremental sync roundtrip.
  Future<void> applyOfficialSongUpsert(Song song) async {
    final catalogStore = ref.read(catalogStoreProvider);
    if (song.artists.isNotEmpty) {
      await catalogStore.upsertArtists(song.artists);
    }
    await catalogStore.upsertSongs([song]);
    await reloadFromStore();
  }

  Future<void> applyOfficialSongDelete(String songId) async {
    final catalogStore = ref.read(catalogStoreProvider);
    await catalogStore.deleteSong(songId);
    await reloadFromStore();
  }

  Future<void> applyOfficialArtistUpsert(Artist artist) async {
    final catalogStore = ref.read(catalogStoreProvider);
    await catalogStore.upsertArtists([artist]);
    await reloadFromStore();
  }

  Future<void> toggleLanguageExclusion(String languageCode) async {
    final code = languageCode.toLowerCase();
    final next = Set<String>.of(state.settings.excludedLanguages);
    if (next.contains(code)) {
      next.remove(code);
    } else {
      next.add(code);
    }
    await updateSettings(
      state.settings.copyWith(excludedLanguages: next.toList()..sort()),
    );
  }

  Future<void> updateSettings(
    AppSettings next, {
    bool triggerAutoBackup = true,
  }) async {
    final prev = state.settings;
    final orderingChanged = next.customSongsOrdering != prev.customSongsOrdering;
    final foldersChanged = !listEquals(
      next.customSongFolders,
      prev.customSongFolders,
    );
    final customDomainChanged = orderingChanged || foldersChanged;
    final prevPortable = PortableBackupService.portableSettingsMap(prev);
    final nextPortable = PortableBackupService.portableSettingsMap(next);
    final allPortableKeys = <String>{
      ...prevPortable.keys,
      ...nextPortable.keys,
    };
    final changedPrefKeys = <String>[
      for (final key in allPortableKeys)
        if (!PortableBackupService.monotonicRatingKeys.contains(key) &&
            jsonEncode(prevPortable[key]) != jsonEncode(nextPortable[key]))
          key,
    ];
    final settingsDomainChanged = changedPrefKeys.isNotEmpty;

    state = state.copyWith(settings: next);
    ref.read(themeModeProvider.notifier).syncFromPreference(next.colorScheme);
    ref
        .read(pureBlackThemeProvider.notifier)
        .setPureBlack(next.pureBlackDarkTheme);
    final userStore = ref.read(userDataStoreProvider);
    await userStore.saveSettings(next);
    if (orderingChanged) {
      final syncState = await userStore.getCrossTrackSyncState();
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final nextTs = nowMs > syncState.customSongsOrderingUpdatedAtMs
          ? nowMs
          : syncState.customSongsOrderingUpdatedAtMs + 1;
      await userStore.saveCrossTrackSyncState(
        syncState.copyWith(customSongsOrderingUpdatedAtMs: nextTs),
      );
    }
    if (triggerAutoBackup && settingsDomainChanged) {
      await ref
          .read(driveBackupClientProvider)
          .markLocalSettingsKeysModified(
            changedPrefKeys,
            null,
            allPortableKeys,
          );
    }
    if (triggerAutoBackup) {
      _scheduleAutoFolderBackup(
        customSongsChanged: customDomainChanged,
        settingsChanged: settingsDomainChanged,
      );
    }
  }

  /// Schedules a debounced Google Drive settings-file sync (e.g. after admin
  /// token sign-in or sign-out).
  void scheduleDriveSettingsSync() {
    _scheduleAutoFolderBackup(settingsChanged: true);
  }

  Future<void> toggleFavourite(SongRef refItem) async {
    final userStore = ref.read(userDataStoreProvider);
    final isNowFav = !state.isFavourite(refItem);
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    await userStore.setFavourite(refItem, isFavourite: isNowFav);
    final syncState = await userStore.getCrossTrackSyncState();
    final updatedDelFavs = Map<String, int>.of(syncState.deletedFavourites);
    final updatedFavTs = Map<String, int>.of(syncState.favouriteUpdatedAtMs);
    final prevDel = updatedDelFavs[refItem.storageKey] ?? 0;
    final prevAdd = updatedFavTs[refItem.storageKey] ?? 0;
    final prevMax = prevDel > prevAdd ? prevDel : prevAdd;
    final monotonicMs = nowMs > prevMax ? nowMs : prevMax + 1;
    if (isNowFav) {
      updatedDelFavs.remove(refItem.storageKey);
      updatedFavTs[refItem.storageKey] = monotonicMs;
    } else {
      updatedDelFavs[refItem.storageKey] = monotonicMs;
    }
    await userStore.saveCrossTrackSyncState(
      syncState.copyWith(
        deletedFavourites: updatedDelFavs,
        favouriteUpdatedAtMs: updatedFavTs,
      ),
    );
    final updated = await userStore.getFavourites();
    state = state.copyWith(favourites: updated);
    _scheduleAutoFolderBackup(settingsChanged: true);
  }

  Future<void> recordTweakUpdated(SongRef refItem) async {
    final userStore = ref.read(userDataStoreProvider);
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final syncState = await userStore.getCrossTrackSyncState();
    final prevTs = syncState.tweakUpdatedAtMs[refItem.storageKey] ?? 0;
    final nextTs = nowMs > prevTs ? nowMs : prevTs + 1;
    final updatedTweakTs = Map<String, int>.of(syncState.tweakUpdatedAtMs)
      ..[refItem.storageKey] = nextTs;
    await userStore.saveCrossTrackSyncState(
      syncState.copyWith(tweakUpdatedAtMs: updatedTweakTs),
    );
    _scheduleAutoFolderBackup(settingsChanged: true);
  }

  Future<void> recordSongOpen(SongRef refItem) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    await ref.read(userDataStoreProvider).recordSongOpen(refItem, nowMs);
    final updated = await ref.read(userDataStoreProvider).getHistory();
    state = state.copyWith(history: updated);
    if (!state.settings.ratingPromptShown &&
        state.settings.ratingSongsOpenedCount < kRatingMinSongsOpened) {
      await updateSettings(
        state.settings.copyWith(
          ratingSongsOpenedCount: state.settings.ratingSongsOpenedCount + 1,
        ),
      );
    }
  }

  Future<void> recordRatingMilestone(String milestoneId) async {
    final clean = milestoneId.trim();
    if (clean.isEmpty) return;
    if (state.settings.ratingPromptShown) return;
    if (state.settings.ratingMilestones.contains(clean)) return;
    await updateSettings(
      state.settings.copyWith(
        ratingMilestones: [...state.settings.ratingMilestones, clean],
      ),
    );
  }

  Future<void> markRatingPromptShown() async {
    if (state.settings.ratingPromptShown) return;
    await updateSettings(state.settings.copyWith(ratingPromptShown: true));
  }

  Future<void> recordArtistOpen(String artistName) async {
    final clean = artistName.trim();
    if (clean.isEmpty) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    await ref.read(userDataStoreProvider).recordArtistOpen(clean, nowMs);
    final updated = await ref.read(userDataStoreProvider).getHistory();
    state = state.copyWith(history: updated);
  }

  Future<void> removeHistoryEntry(String storageKey) async {
    await ref.read(userDataStoreProvider).removeHistoryEntry(storageKey);
    final updated = await ref.read(userDataStoreProvider).getHistory();
    state = state.copyWith(history: updated);
  }

  Future<void> clearHistory() async {
    await ref.read(userDataStoreProvider).clearHistory();
    state = state.copyWith(history: const []);
  }

  Future<void> _recordPlaylistUpdated(String playlistId) async {
    final userStore = ref.read(userDataStoreProvider);
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final syncState = await userStore.getCrossTrackSyncState();
    final prevTs = syncState.playlistUpdatedAtMs[playlistId] ?? 0;
    final prevDel = syncState.deletedPlaylists[playlistId] ?? 0;
    final prevMax = prevTs > prevDel ? prevTs : prevDel;
    final nextTs = nowMs > prevMax ? nowMs : prevMax + 1;
    final updatedPlTs = Map<String, int>.of(syncState.playlistUpdatedAtMs)
      ..[playlistId] = nextTs;
    final updatedDelPl = Map<String, int>.of(syncState.deletedPlaylists)
      ..remove(playlistId);
    await userStore.saveCrossTrackSyncState(
      syncState.copyWith(
        playlistUpdatedAtMs: updatedPlTs,
        deletedPlaylists: updatedDelPl,
      ),
    );
  }

  Future<Playlist> createPlaylist(String name) async {
    final playlist = Playlist(id: _uuid.v4(), name: name.trim());
    await ref.read(userDataStoreProvider).upsertPlaylist(playlist);
    await _recordPlaylistUpdated(playlist.id);
    final updated = await ref.read(userDataStoreProvider).getPlaylists();
    state = state.copyWith(playlists: updated);
    unawaited(recordRatingMilestone(RatingMilestones.playlistOrCast));
    _scheduleAutoFolderBackup(settingsChanged: true);
    return playlist;
  }

  Future<void> renamePlaylist(String playlistId, String newName) async {
    final existing = state.playlists.where((p) => p.id == playlistId).firstOrNull;
    if (existing == null) return;
    await ref
        .read(userDataStoreProvider)
        .upsertPlaylist(existing.copyWith(name: newName.trim()));
    await _recordPlaylistUpdated(playlistId);
    final updated = await ref.read(userDataStoreProvider).getPlaylists();
    state = state.copyWith(playlists: updated);
    _scheduleAutoFolderBackup(settingsChanged: true);
  }

  Future<void> deletePlaylist(String playlistId) async {
    final userStore = ref.read(userDataStoreProvider);
    await userStore.deletePlaylist(playlistId);
    final syncState = await userStore.getCrossTrackSyncState();
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final prevTs = syncState.playlistUpdatedAtMs[playlistId] ?? 0;
    final delTs = nowMs > prevTs ? nowMs : prevTs + 1;
    final updatedDelPl = Map<String, int>.of(syncState.deletedPlaylists)
      ..[playlistId] = delTs;
    await userStore.saveCrossTrackSyncState(
      syncState.copyWith(deletedPlaylists: updatedDelPl),
    );
    final updated = await userStore.getPlaylists();
    state = state.copyWith(playlists: updated);
    _scheduleAutoFolderBackup(settingsChanged: true);
  }

  Future<void> reorderPlaylists(
    int oldIndex,
    int newIndex, {
    bool isAdjusted = false,
  }) async {
    final next = List<Playlist>.of(state.playlists);
    if (oldIndex < 0 || oldIndex >= next.length) return;
    var target = newIndex;
    if (!isAdjusted && target > oldIndex) target--;
    target = target.clamp(0, next.length - 1);
    final moved = next.removeAt(oldIndex);
    next.insert(target, moved);
    state = state.copyWith(playlists: next);
    await ref
        .read(userDataStoreProvider)
        .reorderPlaylists([for (final p in next) p.id]);
    _scheduleAutoFolderBackup(settingsChanged: true);
  }

  Future<void> setPlaylistSongs(String playlistId, List<SongRef> songs) async {
    final existing = state.playlists.where((p) => p.id == playlistId).firstOrNull;
    if (existing == null) return;
    await ref
        .read(userDataStoreProvider)
        .upsertPlaylist(existing.copyWith(songs: songs));
    await _recordPlaylistUpdated(playlistId);
    final updated = await ref.read(userDataStoreProvider).getPlaylists();
    state = state.copyWith(playlists: updated);
    _scheduleAutoFolderBackup(settingsChanged: true);
  }

  Future<void> toggleSongInPlaylist(String playlistId, SongRef songRef) async {
    final existing = state.playlists.where((p) => p.id == playlistId).firstOrNull;
    if (existing == null) return;
    final next = List<SongRef>.of(existing.songs);
    final idx = next.indexWhere((s) => s.storageKey == songRef.storageKey);
    if (idx >= 0) {
      next.removeAt(idx);
    } else {
      next.add(songRef);
    }
    await setPlaylistSongs(playlistId, next);
  }

  Future<void> reorderPlaylistSong(
    String playlistId,
    int oldIndex,
    int newIndex,
  ) async {
    final existing = state.playlists.where((p) => p.id == playlistId).firstOrNull;
    if (existing == null) return;
    final next = List<SongRef>.of(existing.songs);
    if (oldIndex < 0 ||
        oldIndex >= next.length ||
        newIndex < 0 ||
        newIndex >= next.length) {
      return;
    }
    final moved = next.removeAt(oldIndex);
    next.insert(newIndex, moved);
    await setPlaylistSongs(playlistId, next);
  }

  Future<CustomSong> copyPublicSongToCustom(Song song) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final ver = song.defaultVersion;
    final copy = CustomSong(
      id: _uuid.v4().replaceAll('-', ''),
      title: song.title,
      artist: song.artistsDisplay.isEmpty ? null : song.artistsDisplay,
      content: ver?.content ?? '',
      createTimeMs: nowMs,
      updateTimeMs: nowMs,
      chordsNotation: ver?.chordsNotation ?? state.settings.chordsNotation,
      language: ver?.language,
      metadata: {
        ...song.metadata,
        if (ver != null) ...ver.metadata,
      },
      originalSongId: song.id,
      originalSongLegacyId: song.legacyId,
    );
    return saveCustomSong(copy, recordHistorySnapshot: false);
  }

  static const int maxLocalVersionHistory = 10;

  Future<CustomSong> saveCustomSong(
    CustomSong song, {
    bool recordHistorySnapshot = true,
  }) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final userStore = ref.read(userDataStoreProvider);
    final existing = await userStore.getCustomSongById(song.id);

    var nextHistory = List<CustomSongSnapshot>.of(
      existing?.versionHistory ?? song.versionHistory,
    );
    var nextVersionNumber = existing?.versionNumber ?? song.versionNumber;

    if (existing != null &&
        recordHistorySnapshot &&
        state.settings.editorKeepVersionHistory &&
        (existing.content != song.content ||
            existing.title != song.title ||
            existing.artist != song.artist)) {
      nextHistory.insert(
        0,
        CustomSongSnapshot(
          savedAtMs: existing.updateTimeMs > 0 ? existing.updateTimeMs : nowMs,
          title: existing.title,
          artist: existing.artist,
          content: existing.content,
          chordsNotation: existing.chordsNotation,
          metadata: existing.metadata,
        ),
      );
      if (nextHistory.length > maxLocalVersionHistory) {
        nextHistory = nextHistory.sublist(0, maxLocalVersionHistory);
      }
      nextVersionNumber += 1;
    }

    final nextUpdateMs =
        existing != null && nowMs <= existing.updateTimeMs
        ? existing.updateTimeMs + 1
        : nowMs;

    final toSave = song.copyWith(
      id: song.id.isEmpty ? _uuid.v4().replaceAll('-', '') : song.id,
      createTimeMs:
          existing?.createTimeMs ??
          (song.createTimeMs > 0 ? song.createTimeMs : nowMs),
      updateTimeMs: nextUpdateMs,
      versionNumber: nextVersionNumber,
      versionHistory: nextHistory,
    );

    await userStore.upsertCustomSong(toSave);
    unawaited(recordRatingMilestone(RatingMilestones.customSong));

    // Ensure folder is tracked in settings if non-empty.
    final folder = toSave.folder?.trim();
    if (folder != null &&
        folder.isNotEmpty &&
        !state.settings.customSongFolders.contains(folder)) {
      await updateSettings(
        state.settings.copyWith(
          customSongFolders: [...state.settings.customSongFolders, folder]
            ..sort(),
        ),
      );
    }

    // Clear any deletion tombstone if song ID was recreated (preserving all other tombstones).
    final syncState = await userStore.getCrossTrackSyncState();
    final updatedTrash = Map<String, int>.of(syncState.localTrash);
    final updatedFolderTs = Map<String, int>.of(syncState.folderUpdatedAtMs);
    final updatedDelFolders = Map<String, int>.of(syncState.deletedFolders);
    var syncChanged = false;
    if (updatedTrash.remove(toSave.id) != null) {
      syncChanged = true;
    }
    if (folder != null && folder.isNotEmpty) {
      updatedFolderTs[folder] = nowMs;
      updatedDelFolders.remove(folder);
      syncChanged = true;
    }
    if (syncChanged) {
      await userStore.saveCrossTrackSyncState(
        syncState.copyWith(
          localTrash: updatedTrash,
          folderUpdatedAtMs: updatedFolderTs,
          deletedFolders: updatedDelFolders,
        ),
      );
    }

    final updated = await userStore.getCustomSongs();
    state = state.copyWith(customSongs: updated);
    _scheduleAutoFolderBackup(customSongsChanged: true);
    return toSave;
  }

  Future<void> deleteCustomSong(String songId) async {
    await deleteCustomSongs([songId]);
  }

  Future<int> deleteCustomSongs(Iterable<String> songIds) async {
    final ids = songIds.where((id) => id.trim().isNotEmpty).toSet();
    if (ids.isEmpty) return 0;

    final userStore = ref.read(userDataStoreProvider);
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final existingUpdateById = <String, int>{
      for (final s in state.customSongs) s.id: s.updateTimeMs,
    };
    for (final songId in ids) {
      await userStore.deleteCustomSong(songId);
    }

    // Record millisecond LWW tombstones guaranteed strictly newer than the deleted song.
    final syncState = await userStore.getCrossTrackSyncState();
    final updatedTrash = Map<String, int>.of(syncState.localTrash);
    for (final songId in ids) {
      final prevUpdate = existingUpdateById[songId] ?? 0;
      updatedTrash[songId] = nowMs > prevUpdate ? nowMs : prevUpdate + 1;
    }
    await userStore.saveCrossTrackSyncState(
      syncState.copyWith(localTrash: updatedTrash),
    );

    final updated = await userStore.getCustomSongs();
    state = state.copyWith(customSongs: updated);
    _scheduleAutoFolderBackup(customSongsChanged: true);
    return ids.length;
  }

  Future<CustomSong?> restoreCustomSongSnapshot(
    String songId,
    CustomSongSnapshot snapshot,
  ) async {
    final existing = state.customSongs.where((s) => s.id == songId).firstOrNull;
    if (existing == null) return null;
    final restored = existing.copyWith(
      title: snapshot.title,
      artist: snapshot.artist,
      clearArtist: snapshot.artist == null || snapshot.artist!.isEmpty,
      content: snapshot.content,
      chordsNotation: snapshot.chordsNotation ?? existing.chordsNotation,
      metadata: snapshot.metadata,
    );
    return saveCustomSong(restored, recordHistorySnapshot: true);
  }

  Future<void> moveCustomSongToFolder(String songId, String? folderName) async {
    final existing = state.customSongs.where((s) => s.id == songId).firstOrNull;
    if (existing == null) return;
    final clean = folderName?.trim();
    final updated = clean == null || clean.isEmpty
        ? existing.copyWith(clearFolder: true)
        : existing.copyWith(folder: clean);
    await saveCustomSong(updated, recordHistorySnapshot: false);
  }

  List<String> getAllCustomFolders() {
    final set = <String>{
      ...state.settings.customSongFolders.where((f) => f.trim().isNotEmpty),
      for (final s in state.customSongs)
        if (s.folder != null && s.folder!.trim().isNotEmpty) s.folder!.trim(),
    };
    return set.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  }

  Future<void> createFolder(String name) async {
    final clean = name.trim();
    if (clean.isEmpty) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final userStore = ref.read(userDataStoreProvider);
    final syncState = await userStore.getCrossTrackSyncState();
    final updatedFolderTs = Map<String, int>.of(syncState.folderUpdatedAtMs)
      ..[clean] = nowMs;
    final updatedDelFolders = Map<String, int>.of(syncState.deletedFolders)
      ..remove(clean);
    await userStore.saveCrossTrackSyncState(
      syncState.copyWith(
        folderUpdatedAtMs: updatedFolderTs,
        deletedFolders: updatedDelFolders,
      ),
    );
    final next = {...state.settings.customSongFolders, clean}.toList()..sort();
    await updateSettings(state.settings.copyWith(customSongFolders: next));
  }

  Future<void> renameFolder(String oldName, String newName) async {
    final cleanOld = oldName.trim();
    final cleanNew = newName.trim();
    if (cleanNew.isEmpty || cleanOld == cleanNew) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final userStore = ref.read(userDataStoreProvider);
    for (final song in state.customSongs) {
      if (song.folder?.trim() == cleanOld) {
        final nextTs = nowMs > song.updateTimeMs
            ? nowMs
            : song.updateTimeMs + 1;
        await userStore.upsertCustomSong(
          song.copyWith(folder: cleanNew, updateTimeMs: nextTs),
        );
      }
    }
    final syncState = await userStore.getCrossTrackSyncState();
    final updatedFolderTs = Map<String, int>.of(syncState.folderUpdatedAtMs)
      ..[cleanNew] = nowMs;
    final updatedDelFolders = Map<String, int>.of(syncState.deletedFolders)
      ..[cleanOld] = nowMs
      ..remove(cleanNew);
    await userStore.saveCrossTrackSyncState(
      syncState.copyWith(
        folderUpdatedAtMs: updatedFolderTs,
        deletedFolders: updatedDelFolders,
      ),
    );
    final nextFolders = {
      for (final f in state.settings.customSongFolders)
        if (f.trim() == cleanOld) cleanNew else f.trim(),
      cleanNew,
    }.toList()..sort();
    await updateSettings(
      state.settings.copyWith(customSongFolders: nextFolders),
      triggerAutoBackup: false,
    );
    final updated = await userStore.getCustomSongs();
    state = state.copyWith(customSongs: updated);
    _scheduleAutoFolderBackup(customSongsChanged: true);
  }

  Future<void> deleteFolder(String folderName, {bool deleteSongs = false}) async {
    final cleanName = folderName.trim();
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final userStore = ref.read(userDataStoreProvider);
    final matchingSongs = state.customSongs
        .where((song) => song.folder?.trim() == cleanName)
        .toList(growable: false);
    if (deleteSongs && matchingSongs.isNotEmpty) {
      await deleteCustomSongs(matchingSongs.map((s) => s.id));
    } else {
      for (final song in matchingSongs) {
        final nextTs = nowMs > song.updateTimeMs
            ? nowMs
            : song.updateTimeMs + 1;
        await userStore.upsertCustomSong(
          song.copyWith(clearFolder: true, updateTimeMs: nextTs),
        );
      }
    }
    final syncState = await userStore.getCrossTrackSyncState();
    final updatedDelFolders = Map<String, int>.of(syncState.deletedFolders)
      ..[cleanName] = nowMs;
    await userStore.saveCrossTrackSyncState(
      syncState.copyWith(deletedFolders: updatedDelFolders),
    );
    final nextFolders = state.settings.customSongFolders
        .where((f) => f.trim() != cleanName)
        .toList();
    await updateSettings(
      state.settings.copyWith(customSongFolders: nextFolders),
      triggerAutoBackup: false,
    );
    final updated = await userStore.getCustomSongs();
    state = state.copyWith(customSongs: updated);
    _scheduleAutoFolderBackup(customSongsChanged: true);
  }

  Future<int> importCustomSongs(List<CustomSong> songs) async {
    var count = 0;
    for (final song in songs) {
      final withId = song.id.isEmpty
          ? song.copyWith(id: _uuid.v4().replaceAll('-', ''))
          : song;
      await saveCustomSong(withId, recordHistorySnapshot: false);
      count++;
    }
    return count;
  }

  ({SongListItem item, String? playlistId, int? playlistIndex})?
  pickRandomSongWithContext({SongRef? exclude, String? playlistId}) {
    if (state.settings.randomFromOpenedPlaylist &&
        playlistId != null &&
        playlistId.isNotEmpty) {
      final playlist = state.playlists
          .where((p) => p.id == playlistId)
          .firstOrNull;
      if (playlist != null) {
        final entries = <({SongListItem item, int index})>[];
        for (var i = 0; i < playlist.songs.length; i++) {
          final resolved = state.resolveRef(playlist.songs[i]);
          if (resolved != null) {
            entries.add((item: resolved, index: i));
          }
        }
        if (entries.length > 1) {
          var candidates = entries;
          if (exclude != null) {
            final different = entries
                .where((e) => e.item.ref.storageKey != exclude.storageKey)
                .toList(growable: false);
            if (different.isNotEmpty) {
              candidates = different;
            }
          }
          final chosen = candidates[_random.nextInt(candidates.length)];
          return (
            item: chosen.item,
            playlistId: playlist.id,
            playlistIndex: chosen.index,
          );
        }
      }
    }

    final picked = pickRandomSong(exclude: exclude);
    if (picked == null) return null;
    return (item: picked, playlistId: null, playlistIndex: null);
  }

  SongListItem? pickRandomSong({SongRef? exclude}) {
    var pool = state.allItems
        .where((i) => i.matchesLanguageExclusions(state.excludedLanguages))
        .toList();

    if (state.settings.randomPlaylistSongs) {
      final playlistKeys = {
        for (final pl in state.playlists)
          for (final s in pl.songs) s.storageKey,
      };
      final filteredPool = pool
          .where(
            (i) =>
                state.isFavourite(i.ref) ||
                playlistKeys.contains(i.ref.storageKey),
          )
          .toList();
      if (filteredPool.isNotEmpty) pool = filteredPool;
    }

    if (exclude != null && pool.length > 1) {
      pool = pool.where((i) => i.ref.storageKey != exclude.storageKey).toList();
    }
    if (pool.isEmpty) return null;
    return pool[_random.nextInt(pool.length)];
  }
}

/// Enables a silent non-blocking catalog sync check after initial seed load.
/// Enabled in `main.dart` for runtime builds and disabled by default in tests.
final autoBackgroundSyncEnabledProvider = Provider<bool>((ref) => false);

final libraryControllerProvider =
    NotifierProvider<LibraryController, LibraryState>(LibraryController.new);
