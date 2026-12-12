import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../app/theme.dart';
import '../../core/api/api_providers.dart';
import '../../core/api/catalog_sync_service.dart';
import '../../core/models/models.dart';
import '../../core/storage/storage_providers.dart';
import 'catalog_search_engine.dart';

@immutable
class LibraryState {
  LibraryState({
    this.isLoading = true,
    this.isSyncing = false,
    this.syncError,
    this.syncState = const CatalogSyncState(),
    List<Song> publicSongs = const [],
    List<CustomSong> customSongs = const [],
    List<SongRef> favourites = const [],
    List<Playlist> playlists = const [],
    List<HistoryEntry> history = const [],
    AppSettings? settings,
  }) : publicSongs = List<Song>.unmodifiable(publicSongs),
       customSongs = List<CustomSong>.unmodifiable(customSongs),
       favourites = List<SongRef>.unmodifiable(favourites),
       playlists = List<Playlist>.unmodifiable(playlists),
       history = List<HistoryEntry>.unmodifiable(history),
       settings = settings ?? AppSettings(),
       allItems = List<SongListItem>.unmodifiable([
         for (final s in publicSongs) SongListItem.fromPublic(s),
         for (final c in customSongs) SongListItem.fromCustom(c),
       ]),
       favouriteKeys = Set<String>.unmodifiable(
         favourites.map((f) => f.storageKey),
       );

  final bool isLoading;
  final bool isSyncing;
  final String? syncError;
  final CatalogSyncState syncState;
  final List<Song> publicSongs;
  final List<CustomSong> customSongs;
  final List<SongRef> favourites;
  final List<Playlist> playlists;
  final List<HistoryEntry> history;
  final AppSettings settings;
  final List<SongListItem> allItems;
  final Set<String> favouriteKeys;

  Set<String> get excludedLanguages => settings.excludedLanguages.toSet();

  bool isFavourite(SongRef ref) => favouriteKeys.contains(ref.storageKey);

  SongListItem? resolveRef(SongRef ref) {
    if (ref.isCustom) {
      for (final c in customSongs) {
        if (c.id == ref.songId) return SongListItem.fromCustom(c);
      }
      return null;
    }
    for (final s in publicSongs) {
      if (s.id == ref.songId ||
          (ref.legacyPublicId != null && s.legacyId == ref.legacyPublicId)) {
        return SongListItem.fromPublic(s);
      }
    }
    return null;
  }

  LibraryState copyWith({
    bool? isLoading,
    bool? isSyncing,
    String? syncError,
    bool clearSyncError = false,
    CatalogSyncState? syncState,
    List<Song>? publicSongs,
    List<CustomSong>? customSongs,
    List<SongRef>? favourites,
    List<Playlist>? playlists,
    List<HistoryEntry>? history,
    AppSettings? settings,
  }) {
    return LibraryState(
      isLoading: isLoading ?? this.isLoading,
      isSyncing: isSyncing ?? this.isSyncing,
      syncError: clearSyncError ? null : (syncError ?? this.syncError),
      syncState: syncState ?? this.syncState,
      publicSongs: publicSongs ?? this.publicSongs,
      customSongs: customSongs ?? this.customSongs,
      favourites: favourites ?? this.favourites,
      playlists: playlists ?? this.playlists,
      history: history ?? this.history,
      settings: settings ?? this.settings,
    );
  }
}

class LibraryController extends Notifier<LibraryState> {
  static const _uuid = Uuid();
  final math.Random _random = math.Random();
  bool _initialized = false;

  @override
  LibraryState build() {
    if (!_initialized) {
      _initialized = true;
      Future<void>.microtask(loadInitial);
    }
    return LibraryState();
  }

  Future<void> loadInitial() async {
    try {
      final syncService = ref.read(catalogSyncServiceProvider);
      try {
        await syncService.ensureOfflineSeeded();
      } catch (_) {
        // Seed asset may be omitted in minimal test environments.
      }
      await reloadFromStore();
    } catch (e) {
      state = state.copyWith(isLoading: false, syncError: e.toString());
    }
  }

  Future<void> reloadFromStore() async {
    final catalogStore = ref.read(catalogStoreProvider);
    final userStore = ref.read(userDataStoreProvider);

    final results = await Future.wait<Object?>([
      catalogStore.getSyncState(),
      catalogStore.getAllSongs(),
      userStore.getCustomSongs(),
      userStore.getFavourites(),
      userStore.getPlaylists(),
      userStore.getHistory(),
      userStore.getSettings(),
    ]);

    final loadedSettings = results[6]! as AppSettings;
    state = state.copyWith(
      isLoading: false,
      syncState: results[0]! as CatalogSyncState,
      publicSongs: results[1]! as List<Song>,
      customSongs: results[2]! as List<CustomSong>,
      favourites: results[3]! as List<SongRef>,
      playlists: results[4]! as List<Playlist>,
      history: results[5]! as List<HistoryEntry>,
      settings: loadedSettings,
      clearSyncError: true,
    );

    // Keep MaterialApp ThemeMode & AMOLED state aligned with persisted settings.
    ref
        .read(themeModeProvider.notifier)
        .syncFromPreference(loadedSettings.colorScheme);
    ref
        .read(pureBlackThemeProvider.notifier)
        .setPureBlack(loadedSettings.pureBlackDarkTheme);
  }

  Future<CatalogSyncResult?> syncCatalog({bool forceFull = false}) async {
    if (state.isSyncing) return null;
    state = state.copyWith(isSyncing: true, clearSyncError: true);
    try {
      final result = await ref
          .read(catalogSyncServiceProvider)
          .sync(forceFullSnapshot: forceFull);
      await reloadFromStore();
      state = state.copyWith(isSyncing: false);
      return result;
    } catch (e) {
      state = state.copyWith(isSyncing: false, syncError: e.toString());
      return null;
    }
  }

  Future<void> toggleLanguageExclusion(String languageCode) async {
    final code = languageCode.toLowerCase();
    final next = Set<String>.of(state.settings.excludedLanguages);
    if (next.contains(code)) {
      next.remove(code);
    } else {
      next.add(code);
    }
    await updateSettings(
      state.settings.copyWith(excludedLanguages: next.toList()..sort()),
    );
  }

  Future<void> updateSettings(AppSettings next) async {
    state = state.copyWith(settings: next);
    ref.read(themeModeProvider.notifier).syncFromPreference(next.colorScheme);
    ref
        .read(pureBlackThemeProvider.notifier)
        .setPureBlack(next.pureBlackDarkTheme);
    await ref.read(userDataStoreProvider).saveSettings(next);
  }

  Future<void> toggleFavourite(SongRef refItem) async {
    final isNowFav = !state.isFavourite(refItem);
    await ref
        .read(userDataStoreProvider)
        .setFavourite(refItem, isFavourite: isNowFav);
    final updated = await ref.read(userDataStoreProvider).getFavourites();
    state = state.copyWith(favourites: updated);
  }

  Future<void> recordSongOpen(SongRef refItem) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    await ref.read(userDataStoreProvider).recordSongOpen(refItem, nowMs);
    final updated = await ref.read(userDataStoreProvider).getHistory();
    state = state.copyWith(history: updated);
  }

  Future<void> clearHistory() async {
    await ref.read(userDataStoreProvider).clearHistory();
    state = state.copyWith(history: const []);
  }

  Future<Playlist> createPlaylist(String name) async {
    final playlist = Playlist(id: _uuid.v4(), name: name.trim());
    await ref.read(userDataStoreProvider).upsertPlaylist(playlist);
    final updated = await ref.read(userDataStoreProvider).getPlaylists();
    state = state.copyWith(playlists: updated);
    return playlist;
  }

  Future<void> renamePlaylist(String playlistId, String newName) async {
    final existing = state.playlists.where((p) => p.id == playlistId).firstOrNull;
    if (existing == null) return;
    await ref
        .read(userDataStoreProvider)
        .upsertPlaylist(existing.copyWith(name: newName.trim()));
    final updated = await ref.read(userDataStoreProvider).getPlaylists();
    state = state.copyWith(playlists: updated);
  }

  Future<void> deletePlaylist(String playlistId) async {
    await ref.read(userDataStoreProvider).deletePlaylist(playlistId);
    final updated = await ref.read(userDataStoreProvider).getPlaylists();
    state = state.copyWith(playlists: updated);
  }

  Future<void> setPlaylistSongs(String playlistId, List<SongRef> songs) async {
    final existing = state.playlists.where((p) => p.id == playlistId).firstOrNull;
    if (existing == null) return;
    await ref
        .read(userDataStoreProvider)
        .upsertPlaylist(existing.copyWith(songs: songs));
    final updated = await ref.read(userDataStoreProvider).getPlaylists();
    state = state.copyWith(playlists: updated);
  }

  Future<void> toggleSongInPlaylist(String playlistId, SongRef songRef) async {
    final existing = state.playlists.where((p) => p.id == playlistId).firstOrNull;
    if (existing == null) return;
    final next = List<SongRef>.of(existing.songs);
    final idx = next.indexWhere((s) => s.storageKey == songRef.storageKey);
    if (idx >= 0) {
      next.removeAt(idx);
    } else {
      next.add(songRef);
    }
    await setPlaylistSongs(playlistId, next);
  }

  Future<void> reorderPlaylistSong(
    String playlistId,
    int oldIndex,
    int newIndex,
  ) async {
    final existing = state.playlists.where((p) => p.id == playlistId).firstOrNull;
    if (existing == null) return;
    final next = List<SongRef>.of(existing.songs);
    if (oldIndex < 0 ||
        oldIndex >= next.length ||
        newIndex < 0 ||
        newIndex >= next.length) {
      return;
    }
    final moved = next.removeAt(oldIndex);
    next.insert(newIndex, moved);
    await setPlaylistSongs(playlistId, next);
  }

  Future<CustomSong> copyPublicSongToCustom(Song song) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final ver = song.defaultVersion;
    final copy = CustomSong(
      id: _uuid.v4().replaceAll('-', ''),
      title: song.title,
      artist: song.artistsDisplay.isEmpty ? null : song.artistsDisplay,
      content: ver?.content ?? '',
      createTimeMs: nowMs,
      updateTimeMs: nowMs,
      chordsNotation: ver?.chordsNotation ?? state.settings.chordsNotation,
      language: ver?.language,
      key: ver?.key,
      metadata: {
        ...song.metadata,
        if (ver != null) ...ver.metadata,
      },
      originalSongId: song.id,
      originalSongLegacyId: song.legacyId,
    );
    await ref.read(userDataStoreProvider).upsertCustomSong(copy);
    final updated = await ref.read(userDataStoreProvider).getCustomSongs();
    state = state.copyWith(customSongs: updated);
    return copy;
  }

  SongListItem? pickRandomSong({SongRef? exclude}) {
    var pool = state.allItems
        .where((i) => i.matchesLanguageExclusions(state.excludedLanguages))
        .toList();

    if (state.settings.randomFavouriteSongsOnly) {
      final favPool = pool.where((i) => state.isFavourite(i.ref)).toList();
      if (favPool.isNotEmpty) pool = favPool;
    } else if (state.settings.randomPlaylistSongs) {
      final playlistKeys = {
        for (final pl in state.playlists)
          for (final s in pl.songs) s.storageKey,
      };
      final plPool = pool
          .where((i) => playlistKeys.contains(i.ref.storageKey))
          .toList();
      if (plPool.isNotEmpty) pool = plPool;
    }

    if (exclude != null && pool.length > 1) {
      pool = pool.where((i) => i.ref.storageKey != exclude.storageKey).toList();
    }
    if (pool.isEmpty) return null;
    return pool[_random.nextInt(pool.length)];
  }
}

final libraryControllerProvider =
    NotifierProvider<LibraryController, LibraryState>(LibraryController.new);
