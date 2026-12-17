import 'package:flutter/foundation.dart';

import '../models/catalog_models.dart';
import '../storage/catalog_store.dart';
import '../storage/user_data_store.dart';
import 'api_exception.dart';
import 'catalog_api_client.dart';
import 'catalog_seed_loader.dart';

enum CatalogSyncMode {
  upToDate,
  incremental,
  fullSnapshot,
  resyncAfter410,
}

@immutable
class CatalogSyncResult {
  const CatalogSyncResult({
    required this.mode,
    required this.syncState,
    this.appliedEventsCount = 0,
    this.syncedSongsCount = 0,
    this.remappedLegacyIdsCount = 0,
  });

  final CatalogSyncMode mode;
  final CatalogSyncState syncState;
  final int appliedEventsCount;
  final int syncedSongsCount;
  final int remappedLegacyIdsCount;
}

/// Orchestrates offline seed hydration and API v2 incremental revision sync.
class CatalogSyncService {
  const CatalogSyncService({
    required this.api,
    required this.catalogStore,
    this.userDataStore,
    this.seedLoader,
    this.snapshotPageSize = 200,
    this.changesPageSize = 500,
  });

  final CatalogApiClient api;
  final CatalogStore catalogStore;
  final UserDataStore? userDataStore;
  final CatalogSeedLoader? seedLoader;
  final int snapshotPageSize;
  final int changesPageSize;

  /// Ensures the local catalog is hydrated from the bundled offline seed if
  /// empty. Safe to call without network connectivity.
  Future<bool> ensureOfflineSeeded() async {
    final loader = seedLoader;
    if (loader == null) return false;
    return loader.seedIfEmpty();
  }

  /// Synchronizes the local public catalog against API v2.
  ///
  /// Follows `API_V2.md` §4:
  /// 1. Hydrate bundled seed if local catalog is empty (unless forced snapshot).
  /// 2. Fetch `GET /catalog/manifest`.
  /// 3. If unseeded or forced, run full snapshot + trailing changes drain.
  /// 4. Otherwise replay `GET /catalog/changes?since_revision=<last_revision>`.
  /// 5. On `410 resync_required`, wipe local public catalog and run full snapshot
  ///    without touching custom songs, playlists, favourites, history, or settings.
  Future<CatalogSyncResult> sync({bool forceFullSnapshot = false}) async {
    if (!forceFullSnapshot && seedLoader != null) {
      try {
        await seedLoader!.seedIfEmpty();
      } catch (_) {
        // Corrupt or missing offline seed must not block online sync.
      }
    }

    final manifest = await api.getManifest();
    final localState = await catalogStore.getSyncState();

    final schemaChanged =
        manifest.schemaVersion > 0 &&
        localState.schemaVersion > 0 &&
        localState.schemaVersion != manifest.schemaVersion;
    final revisionReset = localState.lastRevision > manifest.revision;

    if (!forceFullSnapshot &&
        localState.isSeeded &&
        !schemaChanged &&
        localState.lastRevision == manifest.revision &&
        localState.catalogVersion == manifest.catalogVersion) {
      return CatalogSyncResult(
        mode: CatalogSyncMode.upToDate,
        syncState: localState,
      );
    }

    if (forceFullSnapshot ||
        !localState.isSeeded ||
        schemaChanged ||
        revisionReset) {
      return _runFullSnapshot(
        manifest,
        mode: CatalogSyncMode.fullSnapshot,
      );
    }

    try {
      return await _runIncrementalChanges(
        sinceRevision: localState.lastRevision,
        currentState: localState,
        manifest: manifest,
      );
    } on ApiException catch (error) {
      if (error.isResyncRequired) {
        return _runFullSnapshot(
          manifest,
          mode: CatalogSyncMode.resyncAfter410,
        );
      }
      rethrow;
    }
  }

  Future<CatalogSyncResult> _runFullSnapshot(
    CatalogManifest manifest, {
    required CatalogSyncMode mode,
  }) async {
    final songs = <Song>[];
    final artistsById = <String, Artist>{};
    String? cursor;
    final seenCursors = <String>{};
    var pageCount = 0;
    const maxPages = 1000;
    int? snapshotRevision;
    var snapshotVersion = manifest.catalogVersion;

    while (pageCount < maxPages) {
      pageCount++;
      final page = await api.getSongsPage(
        limit: snapshotPageSize,
        cursor: cursor,
      );
      snapshotRevision ??= page.revision;
      if (page.catalogVersion > 0) {
        snapshotVersion = page.catalogVersion;
      }
      for (final song in page.songs) {
        songs.add(song);
        for (final artist in song.artists) {
          artistsById[artist.id] = artist;
        }
      }
      final nextCursor = page.nextCursor;
      if (!page.hasMore ||
          nextCursor == null ||
          nextCursor.isEmpty ||
          !seenCursors.add(nextCursor)) {
        break;
      }
      cursor = nextCursor;
    }

    final baseRevision = (snapshotRevision ?? 0) > 0
        ? snapshotRevision!
        : manifest.revision;
    final baseState = CatalogSyncState(
      catalogVersion: snapshotVersion,
      schemaVersion: manifest.schemaVersion,
      lastRevision: baseRevision,
      updatedAt: manifest.updatedAt,
    );

    await catalogStore.replaceFullCatalog(
      songs: songs,
      artists: artistsById.values.toList(growable: false),
      syncState: baseState,
    );

    // Drain any events emitted while snapshot pages were being fetched.
    final trailing = await _fetchAllChangePages(
      sinceRevision: baseRevision,
      currentState: baseState,
      manifest: manifest,
    );
    var finalState = baseState;
    if (trailing.events.isNotEmpty ||
        trailing.nextState.lastRevision > baseState.lastRevision) {
      await catalogStore.applyChangeEvents(
        events: trailing.events,
        nextSyncState: trailing.nextState,
      );
      finalState = await catalogStore.getSyncState();
    }

    final remapped = await _remapLegacyIds();
    return CatalogSyncResult(
      mode: mode,
      syncState: finalState,
      appliedEventsCount: trailing.events.length,
      syncedSongsCount: songs.length,
      remappedLegacyIdsCount: remapped,
    );
  }

  Future<CatalogSyncResult> _runIncrementalChanges({
    required int sinceRevision,
    required CatalogSyncState currentState,
    required CatalogManifest manifest,
  }) async {
    final collected = await _fetchAllChangePages(
      sinceRevision: sinceRevision,
      currentState: currentState,
      manifest: manifest,
    );

    await catalogStore.applyChangeEvents(
      events: collected.events,
      nextSyncState: collected.nextState,
    );
    final persistedState = await catalogStore.getSyncState();
    final remapped = collected.events.isEmpty ? 0 : await _remapLegacyIds();

    return CatalogSyncResult(
      mode: CatalogSyncMode.incremental,
      syncState: persistedState,
      appliedEventsCount: collected.events.length,
      remappedLegacyIdsCount: remapped,
    );
  }

  Future<({List<CatalogChangeEvent> events, CatalogSyncState nextState})>
  _fetchAllChangePages({
    required int sinceRevision,
    required CatalogSyncState currentState,
    required CatalogManifest manifest,
  }) async {
    final allEvents = <CatalogChangeEvent>[];
    String? cursor;
    final seenCursors = <String>{};
    var pageCount = 0;
    const maxPages = 1000;
    var nextRevision = sinceRevision;
    var catalogVersion = manifest.catalogVersion > 0
        ? manifest.catalogVersion
        : currentState.catalogVersion;
    var updatedAt = manifest.updatedAt ?? currentState.updatedAt;

    while (pageCount < maxPages) {
      pageCount++;
      final page = await api.getChangesPage(
        sinceRevision: sinceRevision,
        limit: changesPageSize,
        cursor: cursor,
      );
      allEvents.addAll(page.events);
      if (page.nextRevision > nextRevision) {
        nextRevision = page.nextRevision;
      }
      if (page.catalogVersion > 0) {
        catalogVersion = page.catalogVersion;
      }
      if (page.serverTime != null) {
        updatedAt = page.serverTime;
      }
      final nextCursor = page.nextCursor;
      if (!page.hasMore ||
          nextCursor == null ||
          nextCursor.isEmpty ||
          !seenCursors.add(nextCursor)) {
        break;
      }
      cursor = nextCursor;
    }

    return (
      events: allEvents,
      nextState: CatalogSyncState(
        catalogVersion: catalogVersion,
        schemaVersion: manifest.schemaVersion,
        lastRevision: nextRevision,
        updatedAt: updatedAt,
      ),
    );
  }

  Future<int> _remapLegacyIds() async {
    final userStore = userDataStore;
    if (userStore == null) return 0;
    final legacyMap = await catalogStore.getLegacyIdToUuidMap();
    return userStore.remapLegacyPublicSongIds(legacyMap);
  }
}
