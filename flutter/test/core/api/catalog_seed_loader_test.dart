import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:songbook/core/api/catalog_seed_loader.dart';
import 'package:songbook/core/models/models.dart';
import 'package:songbook/core/storage/drift/drift_catalog_store.dart';
import 'package:songbook/core/storage/drift/drift_user_data_store.dart';
import 'package:songbook/core/storage/drift/songbook_database.dart';

void main() {
  test('hydrates bundled production catalog.json.gz offline and remaps legacy IDs', () async {
    final seedFile = File('assets/seed/catalog.json.gz');
    expect(seedFile.existsSync(), isTrue);
    final gzipBytes = await seedFile.readAsBytes();

    final db = SongbookDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final catalogStore = DriftCatalogStore(db);
    final userStore = DriftUserDataStore(db);

    final loader = CatalogSeedLoader(
      catalogStore: catalogStore,
      userDataStore: userStore,
    );

    // Decode first to pick a real legacy_id from the bundled seed for remap testing.
    final bundle = CatalogSeedBundle.decodeGzipBytes(gzipBytes);
    expect(bundle.songs.length, greaterThan(500));
    expect(bundle.artists.length, greaterThan(100));
    expect(bundle.syncState.isSeeded, isTrue);

    final songWithLegacyId = bundle.songs.firstWhere((s) => s.legacyId != null);
    await userStore.setFavourite(
      SongRef(
        songId: songWithLegacyId.legacyId!.toString(),
        isCustom: false,
        legacyPublicId: songWithLegacyId.legacyId,
      ),
      isFavourite: true,
    );

    final stopwatch = Stopwatch()..start();
    final hydrated = await loader.hydrateFromGzipBytes(gzipBytes);
    stopwatch.stop();

    expect(hydrated, isTrue);
    final storedSongs = await catalogStore.getAllSongs();
    final storedArtists = await catalogStore.getAllArtists();
    final syncState = await catalogStore.getSyncState();

    expect(storedSongs.length, bundle.songs.length);
    expect(storedArtists.length, bundle.artists.length);
    expect(syncState.lastRevision, bundle.syncState.lastRevision);
    expect(syncState.catalogVersion, bundle.syncState.catalogVersion);

    // Migrated favourite referencing legacy numeric ID was remapped to UUID.
    final favs = await userStore.getFavourites();
    expect(favs.single.songId, songWithLegacyId.id);
    expect(favs.single.needsLegacyRemap, isFalse);

    // Subsequent seedIfEmpty call is a no-op once seeded.
    expect(await loader.seedIfEmpty(), isFalse);
  });

  test('skips asset loading and hydration when disabled (FOSS builds)', () async {
    final db = SongbookDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final catalogStore = DriftCatalogStore(db);
    final bundle = _ThrowingAssetBundle();
    final loader = CatalogSeedLoader(
      catalogStore: catalogStore,
      assetBundle: bundle,
      enabled: false,
    );

    expect(await loader.seedIfEmpty(), isFalse);
    expect(bundle.loadCount, 0);
    expect((await catalogStore.getSyncState()).isSeeded, isFalse);
    expect(await catalogStore.getAllSongs(), isEmpty);
  });
}

class _ThrowingAssetBundle extends AssetBundle {
  int loadCount = 0;

  @override
  Future<ByteData> load(String key) {
    loadCount++;
    throw StateError('Should not load $key when disabled');
  }

  @override
  Future<T> loadStructuredData<T>(
    String key,
    Future<T> Function(String value) parser,
  ) {
    loadCount++;
    throw StateError('Should not load $key when disabled');
  }
}
