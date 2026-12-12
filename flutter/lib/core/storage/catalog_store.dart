import '../models/catalog_models.dart';

/// Storage contract for the synced public catalog (official songs & artists).
///
/// Public catalog mutations (full snapshot replace, incremental change replay,
/// `410 resync_required` wipe) must NEVER delete or overwrite custom user data.
abstract interface class CatalogStore {
  Future<CatalogSyncState> getSyncState();
  Future<void> saveSyncState(CatalogSyncState state);

  Future<List<Song>> getAllSongs();
  Future<Song?> getSongById(String id);
  Future<String?> findSongIdByLegacyId(int legacyId);
  Future<Map<int, String>> getLegacyIdToUuidMap();
  Future<List<Artist>> getAllArtists();

  Future<void> upsertSongs(List<Song> songs);
  Future<void> deleteSong(String id);
  Future<void> upsertArtists(List<Artist> artists);
  Future<void> deleteArtist(String id);

  /// Atomically replaces the entire public catalog (used on first seed or
  /// `410 resync_required` recovery).
  Future<void> replaceFullCatalog({
    required List<Song> songs,
    required List<Artist> artists,
    required CatalogSyncState syncState,
  });

  /// Applies ordered catalog change events atomically and updates sync state.
  Future<void> applyChangeEvents({
    required List<CatalogChangeEvent> events,
    required CatalogSyncState nextSyncState,
  });
}
