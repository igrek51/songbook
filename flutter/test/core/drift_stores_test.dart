import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:songbook/core/models/models.dart';
import 'package:songbook/core/storage/drift/drift_catalog_store.dart';
import 'package:songbook/core/storage/drift/drift_user_data_store.dart';
import 'package:songbook/core/storage/drift/songbook_database.dart';
import 'package:songbook/core/storage/user_data_store.dart';

void main() {
  late SongbookDatabase db;
  late DriftCatalogStore catalogStore;
  late DriftUserDataStore userStore;

  setUp(() {
    db = SongbookDatabase(NativeDatabase.memory());
    catalogStore = DriftCatalogStore(db);
    userStore = DriftUserDataStore(db);
  });

  tearDown(() async {
    await db.close();
  });

  Song sampleSong(String id, int legacyId, String title) {
    return Song(
      id: id,
      legacyId: legacyId,
      title: title,
      rank: 4.2,
      artists: [const Artist(id: 'artist-1', name: 'Pink Floyd')],
      defaultVersionId: 'ver-$id',
      versions: [
        SongVersion(
          id: 'ver-$id',
          songId: id,
          legacyId: legacyId,
          versionNumber: 1,
          isDefault: true,
          language: 'en',
          content: '[G]Lyrics',
        ),
      ],
    );
  }

  group('DriftCatalogStore', () {
    test('replaceFullCatalog stores songs/artists and never touches user data', () async {
      await userStore.upsertCustomSong(
        CustomSong(id: 'custom-1', title: 'My Song', folder: 'Acoustic'),
      );

      await catalogStore.replaceFullCatalog(
        songs: [sampleSong('uuid-1', 101, 'Song A')],
        artists: const [Artist(id: 'artist-1', name: 'Pink Floyd')],
        syncState: const CatalogSyncState(catalogVersion: 92, lastRevision: 1144),
      );

      expect((await catalogStore.getAllSongs()).length, 1);
      expect(await catalogStore.findSongIdByLegacyId(101), 'uuid-1');
      expect((await catalogStore.getSyncState()).lastRevision, 1144);
      expect((await userStore.getCustomSongs()).length, 1);

      // Full resync wipe (410 recovery) replaces catalog while preserving user songs.
      await catalogStore.replaceFullCatalog(
        songs: [sampleSong('uuid-2', 202, 'Song B')],
        artists: const [Artist(id: 'artist-2', name: 'Nirvana')],
        syncState: const CatalogSyncState(catalogVersion: 93, lastRevision: 1200),
      );

      expect(await catalogStore.getSongById('uuid-1'), isNull);
      expect((await catalogStore.getSongById('uuid-2'))?.title, 'Song B');
      expect((await userStore.getCustomSongs()).single.id, 'custom-1');
    });

    test('applyChangeEvents replays upserts, deletes, and catalog version in revision order', () async {
      final now = DateTime.utc(2026, 12, 12);
      final song1 = sampleSong('uuid-1', 10, 'First');
      final song2 = sampleSong('uuid-2', 20, 'Second');

      await catalogStore.applyChangeEvents(
        events: [
          CatalogChangeEvent(
            revision: 3,
            type: CatalogChangeType.songDelete,
            changedAt: now,
            data: const {'id': 'uuid-1'},
          ),
          CatalogChangeEvent(
            revision: 1,
            type: CatalogChangeType.songUpsert,
            changedAt: now,
            data: song1.toJson(),
          ),
          CatalogChangeEvent(
            revision: 2,
            type: CatalogChangeType.songUpsert,
            changedAt: now,
            data: song2.toJson(),
          ),
          CatalogChangeEvent(
            revision: 4,
            type: CatalogChangeType.catalogVersion,
            changedAt: now,
            data: const {'version': 95},
          ),
        ],
        nextSyncState: const CatalogSyncState(
          catalogVersion: 92,
          lastRevision: 4,
        ),
      );

      expect(await catalogStore.getSongById('uuid-1'), isNull);
      expect((await catalogStore.getSongById('uuid-2'))?.title, 'Second');
      final sync = await catalogStore.getSyncState();
      expect(sync.lastRevision, 4);
      expect(sync.catalogVersion, 95);
    });
  });

  group('DriftUserDataStore', () {
    test('persists custom songs with folders and version history', () async {
      final song = CustomSong(
        id: 'c-1',
        title: 'My Acoustic Track',
        artist: 'Me',
        folder: 'Campfire',
        content: '[C]Hello',
        versionHistory: [
          CustomSongSnapshot(
            savedAtMs: 1000,
            title: 'Draft 1',
            content: '[G]Old draft',
          ),
        ],
      );
      await userStore.upsertCustomSong(song);

      final loaded = await userStore.getCustomSongById('c-1');
      expect(loaded, song);
      expect(loaded?.folder, 'Campfire');
      expect(loaded?.versionHistory.length, 1);
    });

    test('history caps at 50 entries ordered newest first', () async {
      for (var i = 0; i < 60; i++) {
        await userStore.recordSongOpen(
          SongRef(songId: 'song-$i', isCustom: false),
          1000 + i,
        );
      }

      final history = await userStore.getHistory();
      expect(history.length, 50);
      expect(history.first.songRef.songId, 'song-59');
      expect(history.last.songRef.songId, 'song-10');
    });

    test('history records and deduplicates songs and artists keeping newest visit', () async {
      const songA = SongRef(songId: 'song-a', isCustom: false);
      await userStore.recordSongOpen(songA, 1000);
      await userStore.recordArtistOpen('Pink Floyd', 2000);
      await userStore.recordSongOpen(songA, 3000);
      await userStore.recordArtistOpen('pink floyd', 4000);
      await userStore.recordArtistOpen('The Beatles', 3500);

      final history = await userStore.getHistory();
      expect(history.length, 3);
      expect(history[0].isArtist, isTrue);
      expect(history[0].artistName, 'pink floyd');
      expect(history[0].timestampMs, 4000);
      expect(history[1].isArtist, isTrue);
      expect(history[1].artistName, 'The Beatles');
      expect(history[1].timestampMs, 3500);
      expect(history[2].isArtist, isFalse);
      expect(history[2].songRef, songA);
      expect(history[2].timestampMs, 3000);

      // JSON round-trip and snapshot import preserve and deduplicate artist entries.
      final jsonRoundTrip = HistoryEntry.fromJson(history[0].toJson());
      expect(jsonRoundTrip, history[0]);
      final exported = await userStore.exportSnapshot();
      await userStore.clearHistory();
      await userStore.importSnapshot(exported, replace: true);
      final reloaded = await userStore.getHistory();
      expect(reloaded, history);

      await userStore.removeHistoryEntry(history[1].storageKey);
      final afterRemove = await userStore.getHistory();
      expect(afterRemove.length, 2);
      expect(afterRemove.any((e) => e.artistName == 'The Beatles'), isFalse);
    });

    test('settings recovers from backup slot if primary slot is corrupted', () async {
      final original = AppSettings(
        appLanguage: 'pl',
        fontSize: 26.0,
        chordsNotation: ChordsNotation.german,
      );
      await userStore.saveSettings(original);

      // Simulate corrupted primary settings entry.
      await db
          .into(db.keyValueStoreTable)
          .insertOnConflictUpdate(
            KeyValueStoreTableCompanion.insert(
              key: 'app_settings',
              valueJson: '{corrupted-json',
            ),
          );

      final recovered = await userStore.getSettings();
      expect(recovered, original);
    });

    test('exportSnapshot and importSnapshot round-trip cleanly', () async {
      final snapshot = UserDataSnapshot(
        customSongs: [CustomSong(id: 'c1', title: 'Custom 1', folder: 'Rock')],
        favourites: const [SongRef(songId: 'p1', isCustom: false)],
        playlists: [
          Playlist(
            id: 'pl-1',
            name: 'Favorites Live',
            songs: const [SongRef(songId: 'c1', isCustom: true)],
          ),
        ],
        history: const [
          HistoryEntry(
            songRef: SongRef(songId: 'p1', isCustom: false),
            timestampMs: 5000,
          ),
        ],
        tweaks: const [
          SongTweak(
            songRef: SongRef(songId: 'p1', isCustom: false),
            transposition: 2,
            capo: 3,
            autoscrollSpeed: 0.3,
          ),
        ],
        settings: AppSettings(fontSize: 22.0, excludedLanguages: const ['de']),
      );

      await userStore.importSnapshot(snapshot);
      final exported = await userStore.exportSnapshot();

      expect(exported.customSongs, snapshot.customSongs);
      expect(exported.favourites, snapshot.favourites);
      expect(exported.playlists, snapshot.playlists);
      expect(exported.history, snapshot.history);
      expect(exported.tweaks, snapshot.tweaks);
      expect(exported.settings, snapshot.settings);
    });

    test('SongTweak with capo round-trips and deletes cleanly on default or deleteTweak', () async {
      const ref1 = SongRef(songId: 'pub-capo', isCustom: false);
      const ref2 = SongRef(songId: 'cust-capo', isCustom: true);

      // Capo-only tweak persists.
      await userStore.upsertTweak(const SongTweak(songRef: ref1, capo: 4));
      final loaded1 = await userStore.getTweak(ref1);
      expect(loaded1, const SongTweak(songRef: ref1, capo: 4));

      // Explicit capo: 0 persists (allows overriding an official song capo to Off).
      await userStore.upsertTweak(const SongTweak(songRef: ref1, capo: 0));
      expect((await userStore.getTweak(ref1))?.capo, 0);

      // Upserting default tweak (transposition 0, capo null, speed null) deletes the row.
      await userStore.upsertTweak(const SongTweak(songRef: ref1));
      expect(await userStore.getTweak(ref1), isNull);

      // Explicit deleteTweak removes row.
      await userStore.upsertTweak(
        const SongTweak(
          songRef: ref2,
          transposition: -2,
          capo: 2,
          autoscrollSpeed: 0.22,
        ),
      );
      expect((await userStore.getTweak(ref2))?.capo, 2);
      await userStore.deleteTweak(ref2);
      expect(await userStore.getTweak(ref2), isNull);
    });

    test('Drift v1 -> v2 migration adds capo column without losing existing tweaks', () async {
      final migratedDb = SongbookDatabase(
        NativeDatabase.memory(
          setup: (rawDb) {
            rawDb.execute('''
              CREATE TABLE song_tweaks_table (
                storage_key TEXT NOT NULL PRIMARY KEY,
                song_id TEXT NOT NULL,
                is_custom INTEGER NOT NULL,
                legacy_public_id INTEGER NULL,
                transposition INTEGER NOT NULL DEFAULT 0,
                autoscroll_speed REAL NULL
              );
            ''');
            rawDb.execute('''
              INSERT INTO song_tweaks_table
                (storage_key, song_id, is_custom, legacy_public_id, transposition, autoscroll_speed)
              VALUES ('public:song-v1', 'song-v1', 0, 42, -3, 0.25);
            ''');
            rawDb.execute('PRAGMA user_version = 1;');
          },
        ),
      );
      addTearDown(migratedDb.close);

      final migratedStore = DriftUserDataStore(migratedDb);
      const existingRef = SongRef(
        songId: 'song-v1',
        isCustom: false,
        legacyPublicId: 42,
      );
      final beforeCapo = await migratedStore.getTweak(existingRef);
      expect(beforeCapo, isNotNull);
      expect(beforeCapo!.transposition, -3);
      expect(beforeCapo.autoscrollSpeed, 0.25);
      expect(beforeCapo.capo, isNull);

      // Newly added capo column accepts updates cleanly.
      await migratedStore.upsertTweak(beforeCapo.copyWith(capo: 5));
      final afterCapo = await migratedStore.getTweak(existingRef);
      expect(afterCapo!.transposition, -3);
      expect(afterCapo.autoscrollSpeed, 0.25);
      expect(afterCapo.capo, 5);
    });

    test('remapLegacyPublicSongIds remaps tombstone and LWW timestamp maps keeping max on collision', () async {
      await userStore.saveCrossTrackSyncState(
        CrossTrackSyncState(
          deletedFavourites: const {
            'public:653': 1700000005, // seconds -> 1,700,000,005,000 ms (newer)
            'public:uuid-653': 1700000001000,
            'public:42': 1700000002,
          },
          favouriteUpdatedAtMs: const {
            'public:653': 1000,
            'public:uuid-653': 9000,
            'public:42': 4000,
          },
          tweakUpdatedAtMs: const {
            'public:653': 7000,
            'public:uuid-653': 3000,
            'custom:local-1': 5555,
          },
        ),
      );

      final count = await userStore.remapLegacyPublicSongIds(const {
        653: 'uuid-653',
        42: 'uuid-42',
      });
      expect(count, 5);

      final sync = await userStore.getCrossTrackSyncState();
      expect(sync.deletedFavourites, {
        'public:uuid-653': 1700000005,
        'public:uuid-42': 1700000002,
      });
      expect(sync.favouriteUpdatedAtMs, {
        'public:uuid-653': 9000,
        'public:uuid-42': 4000,
      });
      expect(sync.tweakUpdatedAtMs, {
        'public:uuid-653': 7000,
        'custom:local-1': 5555,
      });
    });

    test('importSnapshot replace:false merges timestamp maps by max timestamp', () async {
      await userStore.saveCrossTrackSyncState(
        CrossTrackSyncState(
          localTrash: const {'s1': 1000, 's2': 5000},
          favouriteUpdatedAtMs: const {'public:f1': 2000, 'public:f2': 8000},
          customSongsOrderingUpdatedAtMs: 1000,
        ),
      );
      await userStore.importSnapshot(
        UserDataSnapshot(
          crossTrackSyncState: CrossTrackSyncState(
            localTrash: const {'s1': 4000, 's2': 2000},
            favouriteUpdatedAtMs: const {'public:f1': 6000, 'public:f2': 3000},
            customSongsOrderingUpdatedAtMs: 7000,
          ),
        ),
        replace: false,
      );
      final sync = await userStore.getCrossTrackSyncState();
      expect(sync.localTrash, {'s1': 4000, 's2': 5000});
      expect(sync.favouriteUpdatedAtMs, {'public:f1': 6000, 'public:f2': 8000});
      expect(sync.customSongsOrderingUpdatedAtMs, 7000);
    });
  });
}
