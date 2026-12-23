import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:songbook/core/logging/app_log_buffer.dart';
import 'package:songbook/core/models/models.dart';
import 'package:songbook/core/storage/device_identity_service.dart';
import 'package:songbook/core/storage/drift/drift_catalog_store.dart';
import 'package:songbook/core/storage/drift/drift_user_data_store.dart';
import 'package:songbook/core/storage/drift/songbook_database.dart';
import 'package:songbook/core/storage/storage_providers.dart';
import 'package:songbook/core/storage/user_data_store.dart';
import 'package:songbook/features/catalog/library_controller.dart';
import 'package:songbook/features/settings/backup_service.dart';
import 'package:songbook/platform/platform_bridge.dart';
import 'package:songbook/platform/secure_kv.dart';

class _FnAdapter implements HttpClientAdapter {
  _FnAdapter(this._fn);

  final Future<(int, String, String)> Function(RequestOptions, String) _fn;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final bytes = <int>[];
    if (requestStream != null) {
      await for (final chunk in requestStream) {
        bytes.addAll(chunk);
      }
    }
    final (status, body, contentType) = await _fn(options, utf8.decode(bytes));
    return ResponseBody.fromString(
      body,
      status,
      headers: {
        Headers.contentTypeHeader: [contentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _FailingSafBridge extends NoopPlatformBridge {
  int writeAttempts = 0;

  @override
  bool get supportsSafFolderBackup => true;

  @override
  Future<bool> writeBackupToFolder({
    required String folderUri,
    required String filename,
    required String content,
    String mimeType = 'application/json',
  }) async {
    writeAttempts++;
    return false;
  }
}

Future<void> _seedDriveTokens(InMemorySecureKvStore kv) async {
  await kv.write('songbook.drive.access_token', 'tok');
  await kv.write('songbook.drive.refresh_token', 'ref');
  await kv.write(
    'songbook.drive.expires_at_ms',
    '${DateTime.now().millisecondsSinceEpoch + 3600000}',
  );
}

void main() {
  group('Bug 1: monotonic rating keys excluded from per-field LWW tracking', () {
    test('rating opens, milestones, and prompt shown do not bump settings timestamps', () async {
      final db = SongbookDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final kv = InMemorySecureKvStore();
      await kv.write('songbook.first_run_locale_notation_v1', '1');
      final driveClient = DriveBackupClient(
        kv: kv,
        dio: Dio(),
        clientId: 'test-client',
      );
      addTearDown(driveClient.dispose);

      final container = ProviderContainer(
        overrides: [
          songbookDatabaseProvider.overrideWithValue(db),
          secureKvStoreProvider.overrideWithValue(kv),
          driveBackupClientProvider.overrideWithValue(driveClient),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(libraryControllerProvider.notifier);
      await notifier.initialized;

      // Seed legacy whole-settings timestamp without per-field map.
      await kv.write('songbook.drive.local_settings_updated_ms', '5000');

      await notifier.recordSongOpen(
        const SongRef(songId: 'pub-1', isCustom: false),
      );
      await notifier.recordRatingMilestone('custom_song');
      await notifier.markRatingPromptShown();

      expect(await kv.read('songbook.drive.local_settings_updated_ms'), '5000');
      expect(await kv.read('songbook.drive.local_settings_field_ts'), isNull);

      // Direct calls with rating keys are also ignored.
      await driveClient.markLocalSettingsKeysModified(const [
        'rating_songs_opened_count',
        'rating_milestones',
        'rating_prompt_shown',
      ], 9000);
      expect(await kv.read('songbook.drive.local_settings_updated_ms'), '5000');
      expect(await kv.read('songbook.drive.local_settings_field_ts'), isNull);

      // Editing a real pref backfills untouched non-rating keys with 5000.
      await driveClient.markLocalSettingsKeysModified(const [
        'keep_screen_on',
      ], 6000);
      final rawFieldTs = await kv.read('songbook.drive.local_settings_field_ts');
      final fieldTs = (jsonDecode(rawFieldTs!) as Map).map(
        (k, v) => MapEntry(k.toString(), (v as num).toInt()),
      );
      expect(fieldTs['keep_screen_on'], 6000);
      expect(fieldTs['font_size'], 5000);
      expect(fieldTs['color_scheme_id'], 5000);
      expect(fieldTs.containsKey('rating_songs_opened_count'), isFalse);
      expect(fieldTs.containsKey('rating_milestones'), isFalse);
      expect(fieldTs.containsKey('rating_prompt_shown'), isFalse);
    });

    test('mergeSettingsPayloadWithMeta ignores polluting rating_* field timestamps and falls back to overall timestamp', () {
      final local = UserDataSnapshot(
        settings: AppSettings(
          fontSize: 28,
          colorScheme: ColorSchemePreference.bright,
        ),
      );
      final remoteJson = PortableBackupService.exportSettingsPayload(
        UserDataSnapshot(
          settings: AppSettings(
            fontSize: 18,
            colorScheme: ColorSchemePreference.dark,
          ),
        ),
        settingsUpdatedAtMs: 1000,
        settingsFieldUpdatedAtMs: const {
          'font_size': 1000,
          'color_scheme_id': 1000,
        },
      );

      final merged = PortableBackupService.mergeSettingsPayloadWithMeta(
        local,
        remoteJson,
        localSettingsUpdatedAtMs: 5000,
        localFieldTimestamps: const {
          'rating_songs_opened_count': 5000,
        },
      );

      expect(merged.snapshot.settings.fontSize, 28);
      expect(merged.snapshot.settings.colorScheme, ColorSchemePreference.bright);
      expect(merged.fieldTimestamps['font_size'], 5000);
      expect(merged.fieldTimestamps.containsKey('rating_songs_opened_count'), isFalse);
    });
  });

  group('Bug 2: Drive sync/restore mutex and atomic concurrent-edit preservation', () {
    test('restoreFromDrive and syncWithDriveNow serialize behind mutex and preserve concurrent local edits', () async {
      final db = SongbookDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final kv = InMemorySecureKvStore();
      await _seedDriveTokens(kv);
      final store = DriftUserDataStore(db);
      final idService = DeviceIdentityService(kv);
      final backupService = PortableBackupService(
        userDataStore: store,
        catalogStore: DriftCatalogStore(db),
        identityService: idService,
      );

      final songsPayload = jsonEncode(
        PortableBackupService.exportCustomSongsPayload(
          UserDataSnapshot(
            customSongs: [
              CustomSong(
                id: 'remote-song',
                title: 'From Drive',
                content: '[G]Drive lyrics',
                updateTimeMs: 2000,
              ),
            ],
          ),
        ),
      );
      final settingsPayload = jsonEncode(
        PortableBackupService.exportSettingsPayload(
          UserDataSnapshot(
            settings: AppSettings(colorScheme: ColorSchemePreference.bright),
          ),
          settingsUpdatedAtMs: 2000,
          settingsFieldUpdatedAtMs: const {'color_scheme_id': 2000},
        ),
      );

      final settingsDownloadStarted = Completer<void>();
      final releaseSettingsDownload = Completer<void>();
      var activeOps = 0;
      var maxConcurrentOps = 0;

      final dio = Dio()
        ..httpClientAdapter = _FnAdapter((opts, _) async {
          activeOps++;
          if (activeOps > maxConcurrentOps) maxConcurrentOps = activeOps;
          try {
            final uri = opts.uri;
            if (uri.path.endsWith('/drive/v3/files') && opts.method == 'GET') {
              final q = uri.queryParameters['q'] ?? '';
              if (q.contains(kDriveRoleCustomSongs)) {
                return (
                  200,
                  jsonEncode({
                    'files': [
                      {
                        'id': 'songs-id',
                        'name': kDriveCustomSongsFilename,
                        'mimeType': 'application/json',
                        'md5Checksum': 'songs-md5-1',
                      },
                    ],
                  }),
                  'application/json',
                );
              }
              if (q.contains(kDriveRoleSettingsBackup)) {
                return (
                  200,
                  jsonEncode({
                    'files': [
                      {
                        'id': 'settings-id',
                        'name': kDriveSettingsFilename,
                        'mimeType': 'application/json',
                        'md5Checksum': 'settings-md5-1',
                      },
                    ],
                  }),
                  'application/json',
                );
              }
              return (200, jsonEncode({'files': <Object?>[]}), 'application/json');
            }
            if (uri.path.endsWith('/drive/v3/files/songs-id') &&
                opts.queryParameters['alt'] == 'media') {
              return (200, songsPayload, 'application/json');
            }
            if (uri.path.endsWith('/drive/v3/files/settings-id') &&
                opts.queryParameters['alt'] == 'media') {
              if (!settingsDownloadStarted.isCompleted) {
                settingsDownloadStarted.complete();
                await releaseSettingsDownload.future;
              }
              return (200, settingsPayload, 'application/json');
            }
            if (uri.path.contains('/upload/drive/v3/files/')) {
              return (
                200,
                jsonEncode({
                  'id': uri.pathSegments.last,
                  'name': 'updated.json',
                  'md5Checksum': 'md5-updated',
                }),
                'application/json',
              );
            }
            if (uri.path.endsWith('/drive/v3/files/songs-id') ||
                uri.path.endsWith('/drive/v3/files/settings-id')) {
              return (
                200,
                jsonEncode({
                  'id': uri.pathSegments.last,
                  'name': 'file.json',
                  'md5Checksum': uri.path.endsWith('songs-id')
                      ? 'songs-md5-1'
                      : 'settings-md5-1',
                  'trashed': false,
                }),
                'application/json',
              );
            }
            return (404, '{"error":"unhandled"}', 'application/json');
          } finally {
            activeOps--;
          }
        });

      final client = DriveBackupClient(
        kv: kv,
        dio: dio,
        clientId: 'test-client',
      );
      addTearDown(client.dispose);

      // Start restoreFromDrive AND a concurrent syncWithDriveNow.
      final restoreFuture = client.restoreFromDrive(
        backupService: backupService,
        identityService: idService,
      );
      final syncFuture = client.syncWithDriveNow(
        backupService: backupService,
        identityService: idService,
        forcePull: true,
        scope: DriveSyncScope.settings,
      );

      await settingsDownloadStarted.future;
      expect(maxConcurrentOps, 1);

      // Simulate concurrent local edits happening while Drive download is in flight.
      await store.upsertCustomSong(
        CustomSong(
          id: 'local-concurrent',
          title: 'Written Mid-Download',
          content: '[C]Keep me',
          updateTimeMs: 3000,
        ),
      );
      await store.saveSettings(AppSettings(fontSize: 30));
      await client.markLocalSettingsKeysModified(const ['font_size'], 5000);

      releaseSettingsDownload.complete();
      final report = await restoreFuture;
      await syncFuture;

      expect(maxConcurrentOps, 1);
      expect(report, isNotNull);
      final songs = await store.getCustomSongs();
      expect(
        songs.map((s) => s.id).toSet(),
        {'remote-song', 'local-concurrent'},
      );
      final settings = await store.getSettings();
      expect(settings.fontSize, 30);
      expect(settings.colorScheme, ColorSchemePreference.bright);
    });

    test('LibraryController.restoreFromDrive holds isDriveSyncing guard', () async {
      final db = SongbookDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final kv = InMemorySecureKvStore();
      await kv.write('songbook.first_run_locale_notation_v1', '1');
      await _seedDriveTokens(kv);

      final lookupStarted = Completer<void>();
      final releaseLookup = Completer<void>();
      final dio = Dio()
        ..httpClientAdapter = _FnAdapter((opts, _) async {
          if (!lookupStarted.isCompleted) {
            lookupStarted.complete();
            await releaseLookup.future;
          }
          if (opts.method == 'POST') {
            return (
              200,
              jsonEncode({'id': 'folder-1', 'name': kDriveFolderName}),
              'application/json',
            );
          }
          return (200, jsonEncode({'files': <Object?>[]}), 'application/json');
        });
      final client = DriveBackupClient(
        kv: kv,
        dio: dio,
        clientId: 'test-client',
      );
      addTearDown(client.dispose);

      final container = ProviderContainer(
        overrides: [
          songbookDatabaseProvider.overrideWithValue(db),
          secureKvStoreProvider.overrideWithValue(kv),
          driveBackupClientProvider.overrideWithValue(client),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(libraryControllerProvider.notifier);
      await notifier.initialized;

      final restoreFuture = notifier.restoreFromDrive();
      await lookupStarted.future;
      expect(container.read(libraryControllerProvider).isDriveSyncing, isTrue);
      await expectLater(notifier.restoreFromDrive(), throwsStateError);

      releaseLookup.complete();
      expect(await restoreFuture, isNull);
      expect(container.read(libraryControllerProvider).isDriveSyncing, isFalse);
    });
  });

  group('Bug 6: SAF auto-backup write failures are logged as WARN', () {
    test('logs warning when writeBackupToFolder returns false', () async {
      AppLogBuffer.instance.clear();
      final db = SongbookDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final kv = InMemorySecureKvStore();
      await kv.write('songbook.first_run_locale_notation_v1', '1');
      final bridge = _FailingSafBridge();

      fakeAsync((async) {
        final container = ProviderContainer(
          overrides: [
            songbookDatabaseProvider.overrideWithValue(db),
            secureKvStoreProvider.overrideWithValue(kv),
            platformBridgeProvider.overrideWithValue(bridge),
          ],
        );
        addTearDown(container.dispose);

        final notifier = container.read(libraryControllerProvider.notifier);
        async.flushMicrotasks();
        notifier.updateSettings(
          AppSettings(
            autoBackupToLocalFolder: true,
            localBackupFolderUri: 'content://mock/tree',
          ),
        );
        async.elapse(const Duration(seconds: 4));
        async.flushMicrotasks();

        expect(bridge.writeAttempts, 1);
        final warnings = AppLogBuffer.instance.entries.where(
          (e) =>
              e.level == 'WARN' &&
              e.message.contains('Auto local folder backup failed'),
        );
        expect(warnings, isNotEmpty);
      });
    });
  });
}
