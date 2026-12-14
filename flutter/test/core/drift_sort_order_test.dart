import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:songbook/core/models/models.dart';
import 'package:songbook/core/storage/drift/drift_user_data_store.dart';
import 'package:songbook/core/storage/drift/songbook_database.dart';

void main() {
  test('DriftUserDataStore avoids sortOrder collisions after deletions', () async {
    final db = SongbookDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final store = DriftUserDataStore(db);

    await store.upsertPlaylist(Playlist(id: 'p1', name: 'First'));
    await store.upsertPlaylist(Playlist(id: 'p2', name: 'Second'));
    await store.upsertPlaylist(Playlist(id: 'p3', name: 'Third'));

    // Delete middle item, then insert a fourth item.
    await store.deletePlaylist('p2');
    await store.upsertPlaylist(Playlist(id: 'p4', name: 'Fourth'));

    final playlists = await store.getPlaylists();
    expect(playlists.map((p) => p.id).toList(), ['p1', 'p3', 'p4']);
    final playlistRows = await db.select(db.playlistsTable).get();
    final playlistOrders = playlistRows.map((r) => r.sortOrder).toList()..sort();
    expect(playlistOrders.toSet().length, 3);
    expect(playlistOrders[2], greaterThan(playlistOrders[1]));

    // Verify the same monotonic ordering for favourites after deletion.
    const ref1 = SongRef(songId: 's1', isCustom: false);
    const ref2 = SongRef(songId: 's2', isCustom: false);
    const ref3 = SongRef(songId: 's3', isCustom: false);
    const ref4 = SongRef(songId: 's4', isCustom: false);

    await store.setFavourite(ref1, isFavourite: true);
    await store.setFavourite(ref2, isFavourite: true);
    await store.setFavourite(ref3, isFavourite: true);
    await store.setFavourite(ref2, isFavourite: false);
    await store.setFavourite(ref4, isFavourite: true);

    final favs = await store.getFavourites();
    expect(favs.map((f) => f.songId).toList(), ['s1', 's3', 's4']);
    final favRows = await db.select(db.favouritesTable).get();
    final favOrders = favRows.map((r) => r.sortOrder).toList()..sort();
    expect(favOrders.toSet().length, 3);
    expect(favOrders[2], greaterThan(favOrders[1]));
  });
}
