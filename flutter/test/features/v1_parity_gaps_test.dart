import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:songbook/app/app.dart';
import 'package:songbook/app/router.dart';
import 'package:songbook/core/api/api_providers.dart';
import 'package:songbook/core/api/catalog_seed_loader.dart';
import 'package:songbook/core/chords/chords.dart';
import 'package:songbook/core/logging/app_log_buffer.dart';
import 'package:songbook/core/models/models.dart';
import 'package:songbook/core/storage/catalog_store.dart';
import 'package:songbook/core/storage/device_identity_service.dart';
import 'package:songbook/core/storage/drift/drift_catalog_store.dart';
import 'package:songbook/core/storage/drift/drift_user_data_store.dart';
import 'package:songbook/core/storage/drift/songbook_database.dart';
import 'package:songbook/core/storage/migration/legacy_v1_auto_migrator.dart';
import 'package:songbook/core/storage/pdf_text_extractor.dart';
import 'package:songbook/core/storage/storage_providers.dart';
import 'package:songbook/features/cast/cast_controller.dart';
import 'package:songbook/features/secret/secret_commander.dart';
import 'package:songbook/features/settings/backup_service.dart';
import 'package:songbook/l10n/app_strings.dart';
import 'package:songbook/platform/deep_link_parser.dart';
import 'package:songbook/platform/secure_kv.dart';

class _NoopSeedLoader extends CatalogSeedLoader {
  _NoopSeedLoader(CatalogStore store) : super(catalogStore: store);

  @override
  Future<bool> seedIfEmpty() async => false;
}

class _MockDriveAdapter implements HttpClientAdapter {
  _MockDriveAdapter(this.handler);

  final Future<(int, Object)> Function(RequestOptions opts) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final (status, body) = await handler(options);
    final encoded = body is String ? body : jsonEncode(body);
    return ResponseBody.fromString(
      encoded,
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Uint8List _buildFlatePdf(String contentStream, {String? cmapStream}) {
  final out = BytesBuilder();
  out.add(ascii.encode('%PDF-1.4\n'));
  if (cmapStream != null) {
    final compressedCmap = const ZLibEncoder().encode(ascii.encode(cmapStream));
    out.add(
      ascii.encode(
        '1 0 obj << /Filter /FlateDecode /Length ${compressedCmap.length} >>\nstream\n',
      ),
    );
    out.add(compressedCmap);
    out.add(ascii.encode('\nendstream\nendobj\n'));
  }
  final compressed = const ZLibEncoder().encode(ascii.encode(contentStream));
  out.add(
    ascii.encode(
      '2 0 obj << /Filter /FlateDecode /Length ${compressed.length} >>\nstream\n',
    ),
  );
  out.add(compressed);
  out.add(ascii.encode('\nendstream\nendobj\n%%EOF'));
  return out.toBytes();
}

void main() {
  group('PdfTextExtractor', () {
    test('extracts compressed FlateDecode text, line breaks, and ToUnicode CMap diacritics', () {
      const cmap = '''
beginbfchar
<01> <0142>
<02> <017C>
endbfchar
''';
      const content = '''
BT
/F1 12 Tf
14 TL
72 720 Td
(Wish You Were Here) Tj
T*
([G]So, so you think you can tell) Tj
0 -28 Td
[<01> 0 (od) -200 <02>] TJ
ET
''';
      final pdfBytes = _buildFlatePdf(content, cmapStream: cmap);
      expect(PdfTextExtractor.isPdfBytes(pdfBytes), isTrue);

      final text = PdfTextExtractor.extractText(pdfBytes);
      expect(text, contains('Wish You Were Here'));
      expect(text, contains('[G]So, so you think you can tell'));
      expect(text, contains('łod ż'));
    });
  });

  group('Expanded Ukulele & Mandolin Chord Diagrams', () {
    test('contains comprehensive Ukulele and Mandolin tables and detects Mandolin chords', () {
      expect(ukuleleChordDiagramsBase.length, greaterThanOrEqualTo(190));
      expect(mandolinChordDiagramsBase.length, greaterThanOrEqualTo(190));
      expect(ukuleleChordDiagramsBase['Cmaj7'], contains('0,0,0,2'));
      expect(ukuleleChordDiagramsBase['Dsus4'], isNotEmpty);
      expect(mandolinChordDiagramsBase['G7'], isNotEmpty);

      // Verify Mandolin G major (0,0,2,3) detects G.
      final detected = ChordDetector.detect(
        instrument: ChordsInstrument.mandolin,
        frets: const [0, 0, 2, 3],
      );
      expect(detected.first.englishName, 'G');
    });
  });

  group('LegacyV1AutoMigrator', () {
    test('auto-migrates Android v1 files from directory once and preserves device ID', () async {
      final tempDir = await Directory.systemTemp.createTemp('songbook_v1_test_');
      addTearDown(() async {
        if (tempDir.existsSync()) {
          await tempDir.delete(recursive: true);
        }
      });

      await File('${tempDir.path}/customsongs.1.json').writeAsString(
        jsonEncode({
          'songs': [
            {
              'id': 'legacy-1',
              'title': 'Campfire Song',
              'categoryName': 'Me',
              'content': '[G]Hello world',
              'versionNumber': 1,
              'createTime': 1700000000000,
              'updateTime': 1700000005000,
              'chordsNotation': 3,
            },
          ],
        }),
      );
      await File('${tempDir.path}/device.1.json').writeAsString(
        jsonEncode({'uid': 'a1b2c3d4e5f60718293a4b5c6d7e8f90'}),
      );

      final db = SongbookDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final userStore = DriftUserDataStore(db);
      final catalogStore = DriftCatalogStore(db);
      final kv = InMemorySecureKvStore();
      final identity = DeviceIdentityService(kv);

      final autoMigrator = LegacyV1AutoMigrator(
        userStore: userStore,
        catalogStore: catalogStore,
        deviceIdentity: identity,
        kvStore: kv,
        directoryResolver: () async => tempDir.path,
      );

      final first = await autoMigrator.migrateIfNeeded();
      expect(first, isNotNull);
      expect(first!.customSongsCount, 1);
      expect(first.migratedDeviceId, isTrue);

      final songs = await userStore.getCustomSongs();
      expect(songs.single.title, 'Campfire Song');
      expect(
        await identity.getOrCreateDeviceId(),
        'a1b2c3d4e5f60718293a4b5c6d7e8f90',
      );

      // Second call must be a no-op.
      final second = await autoMigrator.migrateIfNeeded();
      expect(second, isNull);
    });
  });

  group('DriveBackupClient PKCE OAuth & Daily Auto-Backup', () {
    test('persists PKCE state, completes callback exchange, and runs daily auto-backup once per day', () async {
      final kv = InMemorySecureKvStore();
      var uploadCount = 0;
      String? capturedVerifier;

      final dio = Dio();
      dio.httpClientAdapter = _MockDriveAdapter((opts) async {
        if (opts.uri.host == 'oauth2.googleapis.com') {
          final body = opts.data as Map<String, Object?>;
          capturedVerifier = body['code_verifier'] as String?;
          return (200, {
            'access_token': 'ya29.test-access',
            'refresh_token': '1//test-refresh',
            'expires_in': 3600,
          });
        }
        if (opts.uri.path.contains('/drive/v3/files') && opts.method == 'GET') {
          final q = (opts.queryParameters['q'] ?? '').toString();
          if (q.contains(kDriveRoleUnifiedBackup) ||
              q.contains(kDriveRoleCustomSongs) ||
              q.contains(kDriveRoleSettingsBackup) ||
              q.contains(kDriveBackupFilename) ||
              q.contains(kDriveCustomSongsFilename) ||
              q.contains(kDriveSettingsFilename)) {
            return (200, {'files': <Object?>[]});
          }
          return (200, {
            'files': [
              {'id': 'folder-1', 'name': 'Songbook'},
            ],
          });
        }
        if (opts.uri.path.contains('/upload/drive/v3/files')) {
          uploadCount++;
          return (200, {'id': 'backup-file-1'});
        }
        return (200, <String, Object?>{});
      });

      final client = DriveBackupClient(
        kv: kv,
        dio: dio,
        clientId: 'test-client-id.apps.googleusercontent.com',
      );

      final authUri = await client.beginAuthorization(
        redirectUri: 'https://songbook.igrek.dev/app/',
      );
      final state = authUri.queryParameters['state'];
      expect(state, isNotNull);

      final ok = await client.completeAuthorizationCallback(
        Uri.parse('https://songbook.igrek.dev/app/?code=auth-code-99&state=$state'),
      );
      expect(ok, isTrue);
      expect(capturedVerifier, isNotNull);
      expect(await client.isSignedIn(), isTrue);

      final db = SongbookDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final userStore = DriftUserDataStore(db);
      final backupService = PortableBackupService(
        userDataStore: userStore,
        catalogStore: DriftCatalogStore(db),
        identityService: DeviceIdentityService(kv),
      );

      var settings = AppSettings();
      expect(settings.keepCustomSongsInSync, isTrue);
      expect(settings.syncBackupAutomatically, isTrue);
      final didBackup1 = await client.performDailyAutoBackupIfDue(
        backupService: backupService,
        settings: settings,
        onSettingsUpdated: (next) async => settings = next,
      );
      expect(didBackup1, isTrue);
      expect(uploadCount, 2);
      expect(settings.lastDriveBackupTimestamp, greaterThan(0));

      // Second run on the same calendar day should be skipped.
      final didBackup2 = await client.performDailyAutoBackupIfDue(
        backupService: backupService,
        settings: settings,
        onSettingsUpdated: (next) async => settings = next,
      );
      expect(didBackup2, isFalse);
      expect(uploadCount, 2);
    });
  });

  group('Localization (EN / PL) & Deep Links & Slides & Playlist Reorder', () {
    test('maps locales to chord notation and UI language cleanly', () {
      expect(defaultNotationForLocale('pl'), ChordsNotation.german);
      expect(defaultNotationForLocale('de_DE'), ChordsNotation.german);
      expect(defaultNotationForLocale('cs'), ChordsNotation.german);
      expect(defaultNotationForLocale('en_US'), ChordsNotation.english);
      expect(defaultNotationForLocale('es'), ChordsNotation.english);

      expect(localeFromAppLanguage('pl'), const Locale('pl'));
      expect(localeFromAppLanguage('en'), const Locale('en'));
      expect(localeFromAppLanguage(''), isNull);

      const pl = AppStrings(Locale('pl'));
      expect(pl.tabSearch, 'Szukaj');
      expect(pl.drawerSettings, 'Ustawienia');
      expect(
        parseSongbookDeepLink(
          'https://songbook.igrek.dev/app/#/custom-songs',
        ),
        '/custom-songs',
      );
      expect(slideLineCountForMode(CastScrollControl.slides4), 4);
      expect(slideLineCountForMode(CastScrollControl.shareScroll), 0);
    });

    test('DriftUserDataStore.reorderPlaylists persists new order', () async {
      final db = SongbookDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final store = DriftUserDataStore(db);

      await store.upsertPlaylist(Playlist(id: 'a', name: 'Alpha'));
      await store.upsertPlaylist(Playlist(id: 'b', name: 'Beta'));
      await store.upsertPlaylist(Playlist(id: 'c', name: 'Gamma'));
      await store.reorderPlaylists(['c', 'a', 'b']);

      final reordered = await store.getPlaylists();
      expect(reordered.map((p) => p.id).toList(), ['c', 'a', 'b']);
    });

    testWidgets('switching appLanguage to Polish updates shell labels and secret logs works', (
      tester,
    ) async {
      final db = SongbookDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final catalogStore = DriftCatalogStore(db);
      final userStore = DriftUserDataStore(db);
      await userStore.saveSettings(AppSettings(appLanguage: 'pl'));

      final router = createAppRouter(initialLocation: AppRoutes.top);
      addTearDown(router.dispose);

      WidgetRef? capturedRef;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            songbookDatabaseProvider.overrideWithValue(db),
            catalogStoreProvider.overrideWithValue(catalogStore),
            userDataStoreProvider.overrideWithValue(userStore),
            secureKvStoreProvider.overrideWithValue(InMemorySecureKvStore()),
            catalogSeedLoaderProvider.overrideWithValue(
              _NoopSeedLoader(catalogStore),
            ),
            appRouterProvider.overrideWithValue(router),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              capturedRef = ref;
              return const SongbookApp();
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Szukaj'), findsOneWidget);
      expect(find.text('Moje Piosenki'), findsOneWidget);
      expect(find.text('Playlisty'), findsOneWidget);
      expect(find.text('Historia'), findsOneWidget);

      AppLogBuffer.instance.clear();
      final commander = SecretCommander();
      final logsRes = await tester.runAsync(
        () => commander.execute(capturedRef!, 'logs'),
      );
      expect(logsRes!.openLogsViewer, isTrue);
      expect(logsRes.message, contains('secret: logs'));
    });
  });
}
