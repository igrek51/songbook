import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:songbook/core/api/catalog_seed_loader.dart';
import 'package:songbook/core/models/models.dart';
import 'package:songbook/core/storage/drift/drift_catalog_store.dart';
import 'package:songbook/core/storage/drift/drift_user_data_store.dart';
import 'package:songbook/core/storage/drift/songbook_database.dart';
import 'package:songbook/core/storage/migration/legacy_backup_codec.dart';
import 'package:songbook/core/storage/migration/legacy_v1_dir_reader.dart';
import 'package:songbook/core/storage/migration/legacy_v1_migrator.dart';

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
}
