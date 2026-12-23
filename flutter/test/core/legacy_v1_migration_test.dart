import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:songbook/core/api/catalog_seed_loader.dart';
import 'package:songbook/core/models/models.dart';
import 'package:songbook/core/storage/device_identity_service.dart';
import 'package:songbook/core/storage/drift/drift_catalog_store.dart';
import 'package:songbook/core/storage/drift/drift_user_data_store.dart';
import 'package:songbook/core/storage/drift/songbook_database.dart';
import 'package:songbook/core/storage/migration/legacy_backup_codec.dart';
import 'package:songbook/core/storage/migration/legacy_v1_auto_migrator.dart';
import 'package:songbook/core/storage/migration/legacy_v1_dir_reader.dart';
import 'package:songbook/core/storage/migration/legacy_v1_migrator.dart';
import 'package:songbook/core/storage/user_data_store.dart';
import 'package:songbook/features/settings/backup_service.dart';
import 'package:songbook/platform/secure_kv.dart';

void main() {
  const fixtureDir = 'test/fixtures/v1';

  group('LegacyBackupCodec', () {
    test('encodes and decodes v1 AES-128-CBC + GZIP composite backup', () async {
      final files = await readLegacyV1FilesFromDirectory(fixtureDir);
      final codec = LegacyBackupCodec();

      final encodedBak = codec.encodeCompositeBackup(files);
      expect(encodedBak, contains('"backupVersion":2'));
      expect(encodedBak, isNot(contains('Ognisko 2026')));
      expect(LegacyBackupCodec.isCompositeBackup(encodedBak), isTrue);
      expect(
        LegacyBackupCodec.isCompositeBackup('{"format":"songbook-v2-backup"}'),
        isFalse,
      );

      final decoded = codec.decodeCompositeBackup(encodedBak);
      expect(decoded.keys, containsAll([
        'customsongs.1.json',
        'exclusion.2.json',
        'favourites.1.json',
        'history.1.json',
        'playlist.1.json',
        'transpose.1.json',
        'unlocked.1.json',
        'preferences.1.json',
      ]));
      expect(decoded['playlist.1.json'], contains('Ognisko 2026'));
    });
  });

  group('LegacyV1Migrator', () {
    test('migrates full synthetic Android v1 directory losslessly', () async {
      final files = await readLegacyV1FilesFromDirectory(fixtureDir);
      final migrator = LegacyV1Migrator();

      final result = migrator.migrateFromFiles(files);
      final snapshot = result.snapshot;

      // Device ID: device.1.json:uid takes precedence over preferences:deviceId
      expect(result.migratedDeviceId, '0123456789abcdef0123456789abcdef');
      expect(result.report.migratedDeviceId, isTrue);

      // Unlocked songs gracefully skipped with warning
      expect(result.report.skippedUnlockedCount, 2);
      expect(
        result.report.warnings.any((w) => w.contains('locked-song')),
        isTrue,
      );

      // Custom songs & CrossTrack sync state
      expect(snapshot.customSongs.length, 2);
      final polishSong = snapshot.customSongs.first;
      expect(polishSong.title, 'Żółta Łódź Podwodna (Acoustic)');
      expect(polishSong.artist, 'Mój Zespół');
      expect(polishSong.chordsNotation, ChordsNotation.english);
      expect(polishSong.originalSongLegacyId, 653);
      expect(polishSong.comment, 'Wersja ogniskowa');
      expect(polishSong.metre, '4/4');
      expect(polishSong.scrollSpeed, 0.25);

      final germanSong = snapshot.customSongs[1];
      expect(germanSong.chordsNotation, ChordsNotation.german);

      expect(snapshot.crossTrackSyncState.lastLocalHash, 'abc123local');
      expect(
        snapshot.crossTrackSyncState.localIdToRemoteMap[polishSong.id],
        'remote-uuid-1',
      );
      expect(
        snapshot.crossTrackSyncState.localTrash['deleted-local-song-1'],
        1714999000,
      );

      // Favourites, playlists, history
      expect(snapshot.favourites.length, 3);
      expect(snapshot.favourites.first.legacyPublicId, 653);
      expect(snapshot.playlists.length, 2);
      expect(snapshot.playlists.first.name, 'Ognisko 2026');
      expect(snapshot.playlists.first.songs.length, 4);
      expect(snapshot.history.length, 2);

      // Merged transpose.1.json + songtweak.1.json (ignoring Ephemeral ns=4)
      expect(snapshot.tweaks.length, 3);
      final song653Tweak = snapshot.tweaks.firstWhere(
        (t) => t.songRef.songId == '653' && !t.songRef.isCustom,
      );
      expect(song653Tweak.transposition, 2);
      expect(song653Tweak.autoscrollSpeed, closeTo(0.35, 0.0001));

      // Preferences & exclusions (dropped ad/billing/analytics keys ignored)
      final s = snapshot.settings;
      expect(s.appLanguage, 'pl');
      expect(s.chordsNotation, ChordsNotation.german);
      expect(s.colorScheme, ColorSchemePreference.bright);
      expect(s.chordsInstrument, ChordsInstrument.ukulele);
      expect(s.chordsDisplayStyle, ChordsDisplayStyle.chordsInline);
      expect(s.chordDiagramStyle, ChordDiagramStyle.horizontal);
      expect(s.fontFamily, FontFamilyPreference.serif);
      expect(s.fontSize, closeTo(24.5, 0.01));
      expect(s.autoscrollSpeed, closeTo(0.32, 0.001));
      expect(s.autoscrollSpeedAutoAdjustment, isFalse);
      expect(s.autoscrollIndividualSpeed, isTrue);
      expect(s.mediaButtonBehaviour, MediaButtonBehaviour.nextSong);
      expect(s.customSongsOrdering, CustomSongsOrdering.sortByArtist);
      expect(s.castScrollControl, CastScrollControl.slides4);
      expect(s.homeScreen, HomeScreenPreference.playlists);
      expect(s.forceSharpNotes, isTrue);
      expect(s.keepCustomSongsInSync, isTrue);
      expect(s.excludedLanguages, ['de', 'fr']);
    });

    test('recovers 0-byte truncated file from .write.bak mirror', () async {
      final files = await readLegacyV1FilesFromDirectory(fixtureDir);
      final originalPlaylist = files['playlist.1.json']!;
      files['playlist.1.json'] = '';
      files['playlist.1.json.write.bak'] = originalPlaylist;

      final result = LegacyV1Migrator().migrateFromFiles(files);
      expect(result.snapshot.playlists.length, 2);
      expect(
        result.report.warnings.any((w) => w.contains('.write.bak')),
        isTrue,
      );
    });

    test('migrates from encrypted .bak composite backup and remaps legacy public IDs to UUIDs in Drift', () async {
      final files = await readLegacyV1FilesFromDirectory(fixtureDir);
      final codec = LegacyBackupCodec();
      final bakContent = codec.encodeCompositeBackup(files);
      final deviceContent = files['device.1.json'];

      final migrator = LegacyV1Migrator(backupCodec: codec);
      final migrated = migrator.migrateFromCompositeBackup(
        bakContent,
        deviceFileJson: deviceContent,
      );

      final db = SongbookDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final catalogStore = DriftCatalogStore(db);
      final userStore = DriftUserDataStore(db);

      // Persist migrated data BEFORE catalog is synced.
      await userStore.importSnapshot(migrated.snapshot);

      // Sync API v2 catalog containing legacy_id 653 and 42 (but NOT 9999).
      await catalogStore.replaceFullCatalog(
        songs: [
          Song(id: 'uuid-song-653', legacyId: 653, title: 'Yellow Submarine'),
          Song(id: 'uuid-song-42', legacyId: 42, title: 'Wish You Were Here'),
        ],
        artists: const [],
        syncState: const CatalogSyncState(catalogVersion: 92, lastRevision: 100),
      );

      final map = await catalogStore.getLegacyIdToUuidMap();
      final remappedCount = await userStore.remapLegacyPublicSongIds(map);
      expect(remappedCount, greaterThanOrEqualTo(6));

      // Verify all public references to 653 & 42 became UUIDs, while 9999 stays intact.
      final favs = await userStore.getFavourites();
      expect(favs.map((f) => f.songId), containsAll([
        'uuid-song-653',
        'a1b2c3d4e5f647a89b0c1d2e3f4a5b6c',
        '9999',
      ]));

      final playlists = await userStore.getPlaylists();
      expect(playlists.first.songs.map((s) => s.songId).toList(), [
        'uuid-song-653',
        'a1b2c3d4e5f647a89b0c1d2e3f4a5b6c',
        'uuid-song-42',
        '9999',
      ]);

      final customSong = await userStore.getCustomSongById(
        'a1b2c3d4e5f647a89b0c1d2e3f4a5b6c',
      );
      expect(customSong?.originalSongId, 'uuid-song-653');

      final history = await userStore.getHistory();
      expect(history.first.songRef.songId, 'uuid-song-653');

      final tweak653 = await userStore.getTweak(
        const SongRef(songId: 'uuid-song-653', isCustom: false),
      );
      expect(tweak653?.transposition, 2);
      expect(migrated.migratedDeviceId, '0123456789abcdef0123456789abcdef');
    });

    test('parses plain customsongs.json bulk export', () async {
      final raw = await File('$fixtureDir/customsongs.1.json').readAsString();
      final songs = LegacyV1Migrator().parseCustomSongsExport(raw);
      expect(songs.length, 2);
      expect(songs.first.title, 'Żółta Łódź Podwodna (Acoustic)');
    });

    test(
      'migrates anonymized v1 customsongs backup (2026-12-13-customsongs.json) into Drift',
      () async {
        final raw = await File(
          '$fixtureDir/2026-12-13-customsongs.json',
        ).readAsString();
        final migrator = LegacyV1Migrator();
        final migrated = migrator.migrateFromFiles({'customsongs.1.json': raw});

        expect(migrated.report.warnings, isEmpty);
        expect(migrated.report.customSongsCount, 15);
        expect(migrated.snapshot.customSongs.length, 15);
        expect(migrated.snapshot.customSongs.first.title, 'Puppe');
        expect(migrated.snapshot.customSongs.first.artist, 'Rammstein');
        expect(
          migrated.snapshot.customSongs.every(
            (s) =>
                s.id.isNotEmpty &&
                s.title.isNotEmpty &&
                s.content.isNotEmpty &&
                s.chordsNotation == ChordsNotation.english &&
                s.createTimeMs > 0 &&
                s.updateTimeMs > 0,
          ),
          isTrue,
        );
        expect(
          migrated.snapshot.crossTrackSyncState.lastLocalHash,
          'db88e483c84174ba717dfe923b3c68a96f783b83fd27dd0b65dab268f9337613',
        );
        expect(
          migrated.snapshot.crossTrackSyncState.localIdToRemoteMap.length,
          16,
        );

        final db = SongbookDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final userStore = DriftUserDataStore(db);
        await userStore.importSnapshot(migrated.snapshot);

        final storedSongs = await userStore.getCustomSongs();
        expect(storedSongs.length, 15);
        final byId = {for (final s in storedSongs) s.id: s};
        expect(byId['f6f548f96e54421db2fc9ee1a0e10d4d']?.title, 'The Boxer');
        expect(
          byId['5c3260a742b6c0474fd8e0bd57d6a84d']?.title,
          'Całuj Mnie',
        );

        final syncState = await userStore.getCrossTrackSyncState();
        expect(syncState.localIdToRemoteMap.length, 16);
        expect(
          syncState.localIdToRemoteMap['7e9659f17eb73ca8dd7496896ee2c768'],
          '513e6aa33d45b0533d9aa254f59c48cd',
        );
      },
    );
  });

  group('Optional local full .bak rehearsal (gitignored local_backups/v1-phone)', () {
    const localBackupDir = '../local_backups/v1-phone';

    test(
      'migrates full phone composite .bak backup and remaps public IDs via real catalog seed',
      () async {
        final rootDir = Directory(localBackupDir);
        if (!rootDir.existsSync()) return;

        final bakFiles = rootDir
            .listSync()
            .whereType<File>()
            .where(
              (f) => f.path.endsWith('.bak') || f.path.endsWith('.bak.txt'),
            )
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));
        if (bakFiles.isEmpty) return;

        final bakRaw = await bakFiles.last.readAsString();
        expect(LegacyBackupCodec.isCompositeBackup(bakRaw), isTrue);
        final deviceFile = File('$localBackupDir/device.1.json');
        final deviceRaw =
            deviceFile.existsSync() ? await deviceFile.readAsString() : null;

        final migrated = LegacyV1Migrator().migrateFromCompositeBackup(
          bakRaw,
          deviceFileJson: deviceRaw,
        );
        expect(migrated.report.warnings, isEmpty);

        final db = SongbookDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final catalogStore = DriftCatalogStore(db);
        final userStore = DriftUserDataStore(db);
        await userStore.importSnapshot(migrated.snapshot);

        final seedBytes = await File(kDefaultCatalogSeedAsset).readAsBytes();
        final seedLoader = CatalogSeedLoader(
          catalogStore: catalogStore,
          userDataStore: userStore,
        );
        await seedLoader.hydrateFromGzipBytes(seedBytes);

        final storedCustom = await userStore.getCustomSongs();
        final storedFavs = await userStore.getFavourites();
        final storedPlaylists = await userStore.getPlaylists();
        final storedHistory = await userStore.getHistory();
        expect(storedCustom.length, migrated.report.customSongsCount);
        expect(storedFavs.length, migrated.report.favouritesCount);
        expect(storedPlaylists.length, migrated.report.playlistsCount);
        expect(storedHistory.length, migrated.report.historyCount);
      },
    );
  });

  group('Hardened v1 fault tolerance & recovery', () {
    test('falls back through .write.bak -> .bak -> daily rolling backups and leaves original files untouched', () async {
      final tmp = await Directory.systemTemp.createTemp('songbook_v1_hardened_');
      addTearDown(() => tmp.delete(recursive: true));

      final dataDir = Directory('${tmp.path}/files')..createSync(recursive: true);
      final backupDir = Directory('${tmp.path}/ext/backup/customsongs')
        ..createSync(recursive: true);

      // 1. Primary customsongs.1.json is 0-byte, .write.bak is truncated, .bak is valid!
      File('${dataDir.path}/customsongs.1.json').writeAsStringSync('');
      File('${dataDir.path}/customsongs.1.json.write.bak')
          .writeAsStringSync('{"songs": [broken');
      final bakJson = jsonEncode({
        'songs': [
          {
            'id': 'bak-song-1',
            'title': 'Rescued From Bak',
            'categoryName': 'Campfire',
            'content': '[G]Still alive',
          },
        ],
      });
      File('${dataDir.path}/customsongs.1.json.bak').writeAsStringSync(bakJson);

      // Also place a daily backup snapshot.
      final dailyJson = jsonEncode({
        'songs': [
          {
            'id': 'daily-song-1',
            'title': 'Daily Snapshot Song',
            'categoryName': 'Folk',
            'content': '[Am]From daily backup',
          },
        ],
      });
      File('${backupDir.path}/2026-12-20-customsongs.json')
          .writeAsStringSync(dailyJson);

      final scan = await scanLegacyV1DeviceData(
        overrideDataDirs: [dataDir.path],
        overrideBackupDirs: [backupDir.path],
      );
      expect(scan.filesByName.containsKey('customsongs.1.json.bak'), isTrue);
      expect(scan.dailyCustomSongBackups.length, 1);
      expect(scan.dailyCustomSongBackups.first.dateLabel, '2026-12-20');
      expect(scan.dailyCustomSongBackups.first.songCount, 1);

      final migratedFromBak = LegacyV1Migrator().migrateFromFiles(
        scan.filesByName,
        dailyCustomSongBackups: scan.dailyCustomSongBackups,
      );
      expect(migratedFromBak.snapshot.customSongs.length, 1);
      expect(migratedFromBak.snapshot.customSongs.first.id, 'bak-song-1');
      expect(
        migratedFromBak.report.warnings.any((w) => w.contains('.bak backup')),
        isTrue,
      );

      // 2. If even .bak is corrupted, fall back automatically to newest valid daily backup!
      File('${dataDir.path}/customsongs.1.json.bak').writeAsStringSync('corrupt!');
      final scanDaily = await scanLegacyV1DeviceData(
        overrideDataDirs: [dataDir.path],
        overrideBackupDirs: [backupDir.path],
      );
      final migratedFromDaily = LegacyV1Migrator().migrateFromFiles(
        scanDaily.filesByName,
        dailyCustomSongBackups: scanDaily.dailyCustomSongBackups,
      );
      expect(migratedFromDaily.snapshot.customSongs.length, 1);
      expect(migratedFromDaily.snapshot.customSongs.first.id, 'daily-song-1');
      expect(
        migratedFromDaily.report.warnings.any((w) => w.contains('daily v1 backup')),
        isTrue,
      );

      // 3. Raw ZIP export bundles every untouched file cleanly.
      final zipBytes = buildLegacyV1RawZip(scanDaily.rawFilesForExport);
      final decodedArchive = ZipDecoder().decodeBytes(zipBytes);
      final archiveNames = decodedArchive.files.map((f) => f.name).toSet();
      expect(archiveNames, contains('files/customsongs.1.json'));
      expect(archiveNames, contains('files/customsongs.1.json.bak'));
      expect(
        archiveNames,
        contains('backup/customsongs/2026-12-20-customsongs.json'),
      );
      // Original files remain untouched on disk.
      expect(File('${dataDir.path}/customsongs.1.json').existsSync(), isTrue);
      expect(
        File('${backupDir.path}/2026-12-20-customsongs.json').existsSync(),
        isTrue,
      );
    });

    test('isolates malformed song entries and corrupt sibling files without losing valid songs', () {
      final res = LegacyV1Migrator().migrateFromFiles({
        'customsongs.1.json': jsonEncode({
          'songs': [
            {
              'id': 12345, // numeric id coerced safely
              'title': 'Numeric Id Song',
              'categoryName': 'Artist',
              'content': '[C]Hello',
              'versionNumber': '2',
            },
            {
              'id': 'good-2',
              'title': 'Good Song',
              'content': '[G]World',
            },
            'not-a-map-entry',
          ],
        }),
        'preferences.1.json': '{totally broken json',
        'history.1.json': '[1,2,3]',
      });

      expect(res.snapshot.customSongs.length, 2);
      expect(res.snapshot.customSongs[0].id, '12345');
      expect(res.snapshot.customSongs[0].versionNumber, 2);
      expect(res.snapshot.customSongs[1].id, 'good-2');
      expect(res.report.customSongsSuspiciouslyEmpty, isFalse);
      expect(res.report.warnings, isNotEmpty);
    });

    test('LegacyV1AutoMigrator verifies post-write persistence, flags suspicious empty parses as warning, and supports safe re-import', () async {
      final db = SongbookDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final userStore = DriftUserDataStore(db);
      final catalogStore = DriftCatalogStore(db);
      final kv = InMemorySecureKvStore();
      final identity = DeviceIdentityService(kv);

      // Case A: Non-empty corrupt customsongs.1.json -> status='warning', NOT marked migrated.
      final corruptMigrator = LegacyV1AutoMigrator(
        userStore: userStore,
        catalogStore: catalogStore,
        deviceIdentity: identity,
        kvStore: kv,
        deviceScanner: () async => LegacyV1ScanResult(
          filesByName: {
            'customsongs.1.json':
                '{"songs":[{"id":"x","title":"Lost Song","content":"[C]Broken JSON without closing brace',
          },
          rawFilesForExport: {
            'files/customsongs.1.json':
                '{"songs":[{"id":"x","title":"Lost Song","content":"[C]Broken JSON without closing brace',
          },
        ),
      );
      final warnReport = await corruptMigrator.migrateIfNeeded();
      expect(warnReport, isNotNull);
      expect(warnReport!.customSongsSuspiciouslyEmpty, isTrue);
      final warnStatus = await corruptMigrator.getStoredStatus();
      expect(warnStatus?.state, 'warning');
      expect(warnStatus?.needsUserAttention, isTrue);

      // Case B: Existing v2 song is preserved when re-importing valid v1 data.
      await userStore.upsertCustomSong(
        CustomSong(id: 'v2-new', title: 'New V2 Song', content: '[D]V2'),
      );
      final validMigrator = LegacyV1AutoMigrator(
        userStore: userStore,
        catalogStore: catalogStore,
        deviceIdentity: identity,
        kvStore: kv,
        deviceScanner: () async => LegacyV1ScanResult(
          filesByName: {
            'customsongs.1.json': jsonEncode({
              'songs': [
                {
                  'id': 'v1-old',
                  'title': 'Old V1 Song',
                  'content': '[Am]V1',
                },
              ],
            }),
          },
          rawFilesForExport: {
            'files/customsongs.1.json': jsonEncode({
              'songs': [
                {
                  'id': 'v1-old',
                  'title': 'Old V1 Song',
                  'content': '[Am]V1',
                },
              ],
            }),
          },
        ),
      );
      final okReport = await validMigrator.migrateIfNeeded(force: true);
      expect(okReport?.customSongsCount, 1);
      final okStatus = await validMigrator.getStoredStatus();
      expect(okStatus?.state, 'migrated');
      expect(okStatus?.needsUserAttention, isFalse);

      final allSongs = await userStore.getCustomSongs();
      expect(allSongs.map((s) => s.id).toSet(), {'v2-new', 'v1-old'});
    });

    test('migrateIfNeeded uses CRDT merge, preserves customized v2 settings, honors tombstones, and importDailyBackup revives deleted songs', () async {
      final db = SongbookDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final userStore = DriftUserDataStore(db);
      final catalogStore = DriftCatalogStore(db);
      final kv = InMemorySecureKvStore();
      final identity = DeviceIdentityService(kv);

      // Existing v2 state: newer edit, tombstone for deleted v1 song, customized settings.
      await userStore.upsertCustomSong(
        CustomSong(
          id: 'shared-song',
          title: 'Newer V2 Title',
          content: '[G]Newer v2 lyrics',
          updateTimeMs: 5000,
        ),
      );
      await userStore.saveCrossTrackSyncState(
        CrossTrackSyncState(localTrash: const {'deleted-song': 5000}),
      );
      await userStore.saveSettings(
        AppSettings(fontSize: 30, colorScheme: ColorSchemePreference.bright),
      );

      final migrator = LegacyV1AutoMigrator(
        userStore: userStore,
        catalogStore: catalogStore,
        deviceIdentity: identity,
        kvStore: kv,
        deviceScanner: () async => LegacyV1ScanResult(
          filesByName: {
            'customsongs.1.json': jsonEncode({
              'songs': [
                {
                  'id': 'shared-song',
                  'title': 'Stale V1 Title',
                  'content': '[C]Old v1 lyrics',
                  'updateTime': 1,
                },
                {
                  'id': 'deleted-song',
                  'title': 'Deleted In V2',
                  'content': '[D]Stay deleted',
                  'updateTime': 1,
                },
              ],
            }),
            'preferences.1.json': jsonEncode({
              'fontSize': 14.0,
              'colorScheme': 1,
            }),
          },
          rawFilesForExport: const {},
        ),
      );

      // Initial auto-migration must not overwrite newer song, resurrect tombstoned song,
      // fail post-write verification, or clobber customized v2 settings.
      final report = await migrator.migrateIfNeeded();
      expect(report, isNotNull);
      final songsAfterAuto = await userStore.getCustomSongs();
      expect(songsAfterAuto.map((s) => s.id).toSet(), {'shared-song'});
      expect(songsAfterAuto.single.title, 'Newer V2 Title');
      expect(
        songsAfterAuto.single.versionHistory.single.title,
        'Stale V1 Title',
      );
      final settingsAfterAuto = await userStore.getSettings();
      expect(settingsAfterAuto.fontSize, 30);
      expect(settingsAfterAuto.colorScheme, ColorSchemePreference.bright);

      // Explicit daily backup restore bumps updateTimeMs and clears localTrash tombstone.
      final dailyContent = jsonEncode({
        'songs': [
          {
            'id': 'deleted-song',
            'title': 'Restored From Daily',
            'content': '[D]Back from daily backup',
            'updateTime': 1,
          },
          {
            'id': 'shared-song',
            'title': 'Restored Shared Version',
            'content': '[C]Daily version',
            'updateTime': 1,
          },
        ],
      });
      final importedCount = await migrator.importDailyBackup(
        LegacyDailyBackupInfo(
          sourcePath: '/tmp/2026-12-20-customsongs.json',
          filename: '2026-12-20-customsongs.json',
          dateLabel: '2026-12-20',
          content: dailyContent,
          songCount: 2,
        ),
      );
      expect(importedCount, 2);

      final songsAfterDaily = {
        for (final s in await userStore.getCustomSongs()) s.id: s,
      };
      expect(songsAfterDaily.keys, {'deleted-song', 'shared-song'});
      expect(songsAfterDaily['deleted-song']!.title, 'Restored From Daily');
      expect(songsAfterDaily['deleted-song']!.updateTimeMs, greaterThan(5000));
      expect(songsAfterDaily['shared-song']!.title, 'Restored Shared Version');
      expect(songsAfterDaily['shared-song']!.updateTimeMs, greaterThan(5000));
      expect(
        songsAfterDaily['shared-song']!.versionHistory.first.title,
        'Newer V2 Title',
      );
      final trashAfterDaily =
          (await userStore.getCrossTrackSyncState()).localTrash;
      expect(trashAfterDaily.containsKey('deleted-song'), isFalse);

      // Verify remapSnapshotLegacyIdsWithMap remaps tombstones & LWW timestamp maps with max collision.
      final remapped = PortableBackupService.remapSnapshotLegacyIdsWithMap(
        UserDataSnapshot(
          crossTrackSyncState: CrossTrackSyncState(
            deletedFavourites: const {
              'public:653': 1700000002, // 1,700,000,002,000 ms (newer)
              'public:uuid-653': 1700000001000,
              'public:42': 1700000000,
            },
            favouriteUpdatedAtMs: const {
              'public:653': 1500,
              'public:uuid-653': 3000,
            },
            tweakUpdatedAtMs: const {
              'public:42': 4000,
              'public:uuid-42': 2500,
            },
          ),
        ),
        const {653: 'uuid-653', 42: 'uuid-42'},
      );
      expect(remapped.snapshot.crossTrackSyncState.deletedFavourites, {
        'public:uuid-653': 1700000002,
        'public:uuid-42': 1700000000,
      });
      expect(remapped.snapshot.crossTrackSyncState.favouriteUpdatedAtMs, {
        'public:uuid-653': 3000,
      });
      expect(remapped.snapshot.crossTrackSyncState.tweakUpdatedAtMs, {
        'public:uuid-42': 4000,
      });
    });
  });
}
