import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart' show AssetBundle, rootBundle;

import '../models/catalog_models.dart';
import '../storage/catalog_store.dart';
import '../storage/user_data_store.dart';

const String kDefaultCatalogSeedAsset = 'assets/seed/catalog.json.gz';

class CatalogSeedBundle {
  const CatalogSeedBundle({
    required this.syncState,
    required this.artists,
    required this.songs,
  });

  final CatalogSyncState syncState;
  final List<Artist> artists;
  final List<Song> songs;

  static CatalogSeedBundle decodeGzipBytes(Uint8List gzipBytes) {
    final jsonBytes = const GZipDecoder().decodeBytes(gzipBytes);
    final decoded = jsonDecode(utf8.decode(jsonBytes));
    if (decoded is! Map) {
      throw const FormatException('Seed asset must decode to a JSON object');
    }
    final map = decoded.map((k, v) => MapEntry(k.toString(), v));
    final syncMap = map['sync_state'];
    final rawArtists = (map['artists'] as List<Object?>?) ?? const [];
    final rawSongs = (map['songs'] as List<Object?>?) ?? const [];

    return CatalogSeedBundle(
      syncState: syncMap is Map
          ? CatalogSyncState.fromJson(
              syncMap.map((k, v) => MapEntry(k.toString(), v)),
            )
          : const CatalogSyncState(),
      artists: [
        for (final item in rawArtists)
          if (item is Map)
            Artist.fromJson(item.map((k, v) => MapEntry(k.toString(), v))),
      ],
      songs: [
        for (final item in rawSongs)
          if (item is Map)
            Song.fromJson(item.map((k, v) => MapEntry(k.toString(), v))),
      ],
    );
  }
}

/// Hydrates an empty [CatalogStore] from the bundled offline gzipped seed asset
/// so the app works immediately on first launch with no network connection.
class CatalogSeedLoader {
  CatalogSeedLoader({
    required this.catalogStore,
    this.userDataStore,
    AssetBundle? assetBundle,
    this.assetPath = kDefaultCatalogSeedAsset,
    this.enabled = true,
  }) : _assetBundle = assetBundle ?? rootBundle;

  final CatalogStore catalogStore;
  final UserDataStore? userDataStore;
  final AssetBundle _assetBundle;
  final String assetPath;
  final bool enabled;

  /// Returns `true` if the catalog was hydrated from the bundled seed, or
  /// `false` if disabled or if the local catalog was already populated.
  Future<bool> seedIfEmpty() async {
    if (!enabled) return false;
    final existing = await catalogStore.getSyncState();
    if (existing.isSeeded) return false;

    final data = await _assetBundle.load(assetPath);
    final bytes = data.buffer.asUint8List(
      data.offsetInBytes,
      data.lengthInBytes,
    );
    return hydrateFromGzipBytes(bytes);
  }

  Future<bool> hydrateFromGzipBytes(Uint8List gzipBytes) async {
    final bundle = CatalogSeedBundle.decodeGzipBytes(gzipBytes);
    await catalogStore.replaceFullCatalog(
      songs: bundle.songs,
      artists: bundle.artists,
      syncState: bundle.syncState,
    );
    if (userDataStore != null) {
      final legacyMap = await catalogStore.getLegacyIdToUuidMap();
      await userDataStore!.remapLegacyPublicSongIds(legacyMap);
    }
    return true;
  }
}
