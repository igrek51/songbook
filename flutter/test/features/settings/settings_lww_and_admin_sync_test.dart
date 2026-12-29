import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:songbook/core/models/models.dart';
import 'package:songbook/core/storage/device_identity_service.dart';
import 'package:songbook/core/storage/drift/drift_catalog_store.dart';
import 'package:songbook/core/storage/drift/drift_user_data_store.dart';
import 'package:songbook/core/storage/drift/songbook_database.dart';
import 'package:songbook/core/storage/storage_providers.dart';
import 'package:songbook/core/storage/user_data_store.dart';
import 'package:songbook/features/catalog/library_controller.dart';
import 'package:songbook/features/settings/backup_service.dart';
import 'package:songbook/platform/secure_kv.dart';

class _InMemoryDriveBackend {
  final Map<String, ({String name, String content, String md5, Map<String, String> appProps})>
      files = {};
  int _nextId = 1;

  String _md5(String s) => '${s.length}-${s.hashCode}';

  late final HttpClientAdapter adapter = _FnAdapter((opts, bodyStr) async {
    final uri = opts.uri;
    if (uri.path.endsWith('/drive/v3/files') && opts.method == 'GET') {
      final q = uri.queryParameters['q'] ?? '';
      final matches = <Map<String, Object?>>[];
      for (final entry in files.entries) {
        final f = entry.value;
        var ok = true;
        if (q.contains("value='$kDriveRoleFolder'")) {
          ok = f.appProps['songbook_role'] == kDriveRoleFolder;
        } else if (q.contains("value='$kDriveRoleSettingsBackup'")) {
          ok = f.appProps['songbook_role'] == kDriveRoleSettingsBackup;
        } else if (q.contains("value='$kDriveRoleCustomSongs'")) {
          ok = f.appProps['songbook_role'] == kDriveRoleCustomSongs;
        } else if (q.contains("value='$kDriveRoleUnifiedBackup'")) {
          ok = f.appProps['songbook_role'] == kDriveRoleUnifiedBackup;
        } else if (q.contains("value='$kDriveRoleReadme'")) {
          ok = f.appProps['songbook_role'] == kDriveRoleReadme;
        } else if (q.contains("name = '$kDriveSettingsFilename'")) {
          ok = f.name == kDriveSettingsFilename;
        } else if (q.contains("name = '$kDriveCustomSongsFilename'")) {
          ok = f.name == kDriveCustomSongsFilename;
        } else if (q.contains("name = '$kDriveBackupFilename'")) {
          ok = f.name == kDriveBackupFilename;
        } else if (q.contains("name = '$kDriveFolderName'")) {
          ok = f.name == kDriveFolderName;
        }
        if (ok) {
          matches.add({
            'id': entry.key,
            'name': f.name,
            'mimeType': f.appProps['songbook_role'] == kDriveRoleFolder
                ? 'application/vnd.google-apps.folder'
                : f.appProps['songbook_role'] == kDriveRoleReadme
                ? 'text/plain'
                : 'application/json',
            'md5Checksum': f.md5,
            'appProperties': f.appProps,
          });
        }
      }
      return (200, jsonEncode({'files': matches}), 'application/json');
    }

    if (uri.path.contains('/drive/v3/files/') && opts.method == 'GET') {
      final id = uri.pathSegments.last;
      final f = files[id];
      if (f == null) return (404, '{"error":"not found"}', 'application/json');
      if (uri.queryParameters['alt'] == 'media') {
        return (200, f.content, 'application/json');
      }
      return (
        200,
        jsonEncode({
          'id': id,
          'name': f.name,
          'md5Checksum': f.md5,
          'appProperties': f.appProps,
        }),
        'application/json',
      );
    }

    if (!uri.path.contains('/upload/') &&
        uri.path.endsWith('/drive/v3/files') &&
        opts.method == 'POST') {
      final map = jsonDecode(bodyStr) as Map<String, Object?>;
      final id = 'file-${_nextId++}';
      final appProps = <String, String>{
        if (map['appProperties'] is Map)
          for (final e in (map['appProperties']! as Map).entries)
            e.key.toString(): e.value.toString(),
      };
      files[id] = (
        name: (map['name'] as String?) ?? '',
        content: '',
        md5: _md5(''),
        appProps: appProps,
      );
      return (
        200,
        jsonEncode({'id': id, 'name': files[id]!.name, 'md5Checksum': files[id]!.md5}),
        'application/json',
      );
    }

    if (uri.path.contains('/upload/drive/v3/files')) {
      final boundaryMatch = RegExp(r'boundary=([^\s;]+)').firstMatch(
        opts.contentType ?? opts.headers['content-type']?.toString() ?? '',
      );
      String name = '';
      Map<String, String> appProps = {};
      String jsonContent = bodyStr;
      if (boundaryMatch != null) {
        final sections = bodyStr.split('--${boundaryMatch.group(1)!}');
        final jsonParts = <String>[];
        for (final section in sections) {
          final idx = section.indexOf('\r\n\r\n');
          if (idx >= 0) {
            final partBody = section.substring(idx + 4).trim();
            if (partBody.isNotEmpty) jsonParts.add(partBody);
          }
        }
        if (jsonParts.length >= 2) {
          final metaMap = jsonDecode(jsonParts[0]) as Map<String, Object?>;
          name = (metaMap['name'] as String?) ?? '';
          if (metaMap['appProperties'] is Map) {
            appProps = {
              for (final e in (metaMap['appProperties']! as Map).entries)
                e.key.toString(): e.value.toString(),
            };
          }
          jsonContent = jsonParts[1];
        } else if (jsonParts.length == 1) {
          jsonContent = jsonParts[0];
        }
      }
      String id;
      if (opts.method == 'PATCH') {
        id = uri.pathSegments.last;
        final existing = files[id];
        if (existing != null) {
          name = name.isEmpty ? existing.name : name;
          appProps = appProps.isEmpty ? existing.appProps : appProps;
        }
      } else {
        id = 'file-${_nextId++}';
      }
      final md5 = _md5(jsonContent);
      files[id] = (name: name, content: jsonContent, md5: md5, appProps: appProps);
      return (
        200,
        jsonEncode({'id': id, 'name': name, 'md5Checksum': md5}),
        'application/json',
      );
    }

    return (404, '{"error":"unhandled"}', 'application/json');
  });
}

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

Future<DriveBackupClient> _signedInClient({
  required InMemorySecureKvStore kv,
  required _InMemoryDriveBackend backend,
}) async {
  await kv.write('songbook.drive.access_token', 'tok');
  await kv.write('songbook.drive.refresh_token', 'ref');
  await kv.write(
    'songbook.drive.expires_at_ms',
    '${DateTime.now().millisecondsSinceEpoch + 3600000}',
  );
  final dio = Dio()..httpClientAdapter = backend.adapter;
  return DriveBackupClient(kv: kv, dio: dio, clientId: 'test-client');
}

void main() {
  test('mergeSettingsPayloadWithMeta merges individual preferences and admin token via LWW', () {
    final local = UserDataSnapshot(
      settings: AppSettings(
        fontSize: 24,
        colorScheme: ColorSchemePreference.dark,
        autoscrollDoubleTapStart: false,
      ),
    );
    final remoteJson = PortableBackupService.exportSettingsPayload(
      UserDataSnapshot(
        settings: AppSettings(
          fontSize: 18,
          colorScheme: ColorSchemePreference.bright,
          autoscrollDoubleTapStart: true,
        ),
      ),
      settingsUpdatedAtMs: 210,
      settingsFieldUpdatedAtMs: const {
        'font_size': 100,
        'color_scheme_id': 210,
        'autoscroll_double_tap_start': 100,
      },
      adminToken: 'adm_secret_token_123',
      adminTokenUpdatedAtMs: 300,
    );

    final merged = PortableBackupService.mergeSettingsPayloadWithMeta(
      local,
      remoteJson,
      localSettingsUpdatedAtMs: 200,
      localFieldTimestamps: const {
        'font_size': 200,
        'color_scheme_id': 100,
        'autoscroll_double_tap_start': 200,
      },
      localAdminToken: '',
      localAdminTokenUpdatedAtMs: 0,
    );

    // Per-field LWW keeps newer local font_size & double-tap while adopting newer remote theme.
    expect(merged.snapshot.settings.fontSize, 24);
    expect(merged.snapshot.settings.autoscrollDoubleTapStart, isFalse);
    expect(merged.snapshot.settings.colorScheme, ColorSchemePreference.bright);
    expect(merged.adminToken, 'adm_secret_token_123');
    expect(merged.adminTokenUpdatedAtMs, 300);

    // Signing out later on remote clears the admin token locally.
    final signedOutRemote = PortableBackupService.exportSettingsPayload(
      UserDataSnapshot(),
      adminToken: '',
      adminTokenUpdatedAtMs: 400,
    );
    final afterSignOut = PortableBackupService.mergeSettingsPayloadWithMeta(
      merged.snapshot,
      signedOutRemote,
      localSettingsUpdatedAtMs: merged.settingsUpdatedAtMs,
      localFieldTimestamps: merged.fieldTimestamps,
      localAdminToken: merged.adminToken,
      localAdminTokenUpdatedAtMs: merged.adminTokenUpdatedAtMs,
    );
    expect(afterSignOut.adminToken, isEmpty);
    expect(afterSignOut.adminTokenUpdatedAtMs, 400);

    // Raw token must never appear in digest.
    final digest = PortableBackupService.computeSettingsDigest(
      merged.snapshot,
      adminToken: 'adm_secret_token_123',
    );
    expect(digest.contains('adm_secret_token_123'), isFalse);
  });

  test('two-device Drive sync transfers admin token and resolves preference conflicts per field', () async {
    final backend = _InMemoryDriveBackend();

    // Device A (Desktop Web)
    final dbA = SongbookDatabase(NativeDatabase.memory());
    addTearDown(dbA.close);
    final kvA = InMemorySecureKvStore();
    final idA = DeviceIdentityService(kvA);
    final storeA = DriftUserDataStore(dbA);
    final backupA = PortableBackupService(
      catalogStore: DriftCatalogStore(dbA),
      userDataStore: storeA,
      identityService: idA,
    );
    final clientA = await _signedInClient(kv: kvA, backend: backend);
    addTearDown(clientA.dispose);

    // Device B (Android)
    final dbB = SongbookDatabase(NativeDatabase.memory());
    addTearDown(dbB.close);
    final kvB = InMemorySecureKvStore();
    final idB = DeviceIdentityService(kvB);
    final storeB = DriftUserDataStore(dbB);
    final backupB = PortableBackupService(
      catalogStore: DriftCatalogStore(dbB),
      userDataStore: storeB,
      identityService: idB,
    );
    final clientB = await _signedInClient(kv: kvB, backend: backend);
    addTearDown(clientB.dispose);

    var adminNotifiedOnB = 0;
    final sub = clientB.adminTokenSynced.listen((_) => adminNotifiedOnB++);
    addTearDown(sub.cancel);

    // Device A sets admin token and font size, then syncs.
    await idA.setAdminToken('adm_desktop_token');
    await clientA.markLocalSettingsKeysModified(const ['admin_token'], 500);
    await storeA.saveSettings(AppSettings(fontSize: 26));
    await clientA.markLocalSettingsKeysModified(const ['font_size'], 510);
    await clientA.syncWithDriveNow(
      backupService: backupA,
      identityService: idA,
      forcePull: true,
      scope: DriveSyncScope.settings,
    );

    // Device B changes theme at a later timestamp without touching admin token or font size.
    await storeB.saveSettings(
      AppSettings(colorScheme: ColorSchemePreference.bright),
    );
    await clientB.markLocalSettingsKeysModified(const ['color_scheme_id'], 600);
    await clientB.syncWithDriveNow(
      backupService: backupB,
      identityService: idB,
      forcePull: true,
      scope: DriveSyncScope.settings,
    );

    expect(await idB.getAdminToken(), 'adm_desktop_token');
    expect(adminNotifiedOnB, 1);
    final settingsB = await storeB.getSettings();
    expect(settingsB.fontSize, 26);
    expect(settingsB.colorScheme, ColorSchemePreference.bright);

    // Sync Device A again -> receives Device B's newer theme while keeping font size & admin token.
    await clientA.syncWithDriveNow(
      backupService: backupA,
      identityService: idA,
      forcePull: true,
      scope: DriveSyncScope.settings,
    );
    final settingsA = await storeA.getSettings();
    expect(settingsA.fontSize, 26);
    expect(settingsA.colorScheme, ColorSchemePreference.bright);
    expect(await idA.getAdminToken(), 'adm_desktop_token');
  });

  test('syncDriveOnStartup is device-local, defaults to true, and gates startup sync to 24 hours', () async {
    expect(AppSettings().syncDriveOnStartup, isTrue);
    expect(
      AppSettings.fromJson(const {}).syncDriveOnStartup,
      isTrue,
    );
    expect(
      PortableBackupService.portableSettingsMap(
        AppSettings(syncDriveOnStartup: false),
      ).containsKey('sync_drive_on_startup'),
      isFalse,
    );

    final backend = _InMemoryDriveBackend();
    final db = SongbookDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final kv = InMemorySecureKvStore();
    final catalogStore = DriftCatalogStore(db);
    final userStore = DriftUserDataStore(db);
    final client = await _signedInClient(kv: kv, backend: backend);
    addTearDown(client.dispose);

    final container = ProviderContainer(
      overrides: [
        songbookDatabaseProvider.overrideWithValue(db),
        catalogStoreProvider.overrideWithValue(catalogStore),
        userDataStoreProvider.overrideWithValue(userStore),
        secureKvStoreProvider.overrideWithValue(kv),
        driveBackupClientProvider.overrideWithValue(client),
        autoBackgroundSyncEnabledProvider.overrideWithValue(false),
      ],
    );
    addTearDown(container.dispose);

    final notifier = container.read(libraryControllerProvider.notifier);
    await notifier.initialized;
    final now = DateTime.utc(2026, 12, 29, 18, 0);

    // 1. Toggle disabled -> skips even if never synced.
    await notifier.updateSettings(
      AppSettings(
        syncDriveOnStartup: false,
        keepCustomSongsInSync: false,
        syncBackupAutomatically: false,
        lastDriveBackupTimestamp: 0,
      ),
      triggerAutoBackup: false,
    );
    expect(await notifier.syncDriveOnStartupIfDue(now: now), isNull);

    // 2. Enabled and synced 23h ago -> skips.
    await notifier.updateSettings(
      AppSettings(
        syncDriveOnStartup: true,
        keepCustomSongsInSync: false,
        syncBackupAutomatically: false,
        lastDriveBackupTimestamp:
            now.subtract(const Duration(hours: 23)).millisecondsSinceEpoch,
      ),
      triggerAutoBackup: false,
    );
    expect(await notifier.syncDriveOnStartupIfDue(now: now), isNull);

    // 3. Enabled and last sync 25h ago -> runs full sync even if edit-sync toggles are off.
    await notifier.updateSettings(
      AppSettings(
        syncDriveOnStartup: true,
        keepCustomSongsInSync: false,
        syncBackupAutomatically: false,
        lastDriveBackupTimestamp:
            now.subtract(const Duration(hours: 25)).millisecondsSinceEpoch,
      ),
      triggerAutoBackup: false,
    );
    final res = await notifier.syncDriveOnStartupIfDue(now: now);
    expect(res, isNotNull);
    expect(res!.syncedCustomSongs, isTrue);
    expect(res.syncedSettings, isTrue);
    expect(
      container.read(libraryControllerProvider).settings.lastDriveBackupTimestamp,
      greaterThan(0),
    );

    // 4. Signed out -> skips even when timestamp is 0.
    await client.signOut();
    await notifier.updateSettings(
      AppSettings(syncDriveOnStartup: true, lastDriveBackupTimestamp: 0),
      triggerAutoBackup: false,
    );
    expect(await notifier.syncDriveOnStartupIfDue(now: now), isNull);
  });
}
