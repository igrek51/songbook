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
          key: 'G',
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
  });
}
