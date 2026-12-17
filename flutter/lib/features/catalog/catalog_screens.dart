import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../l10n/app_strings.dart';
import 'catalog_search_engine.dart';
import 'library_controller.dart';
import 'song_actions.dart';

class ActiveShellTabNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void setTab(int index) {
    if (state != index) state = index;
  }
}

/// Active branch index inside [SongbookAppShell] so hidden IndexedStack tabs
/// never keep `PopScope(canPop: false)` active on other tabs.
final activeShellTabProvider = NotifierProvider<ActiveShellTabNotifier, int>(
  ActiveShellTabNotifier.new,
);

class SelectedArtistNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void select(String? artistName) => state = artistName;
  void clear() => state = null;
}

/// Selected artist displayed on [ArtistsScreen], also set when tapping an
/// Artist result on [SongSearchScreen].
final selectedArtistProvider = NotifierProvider<SelectedArtistNotifier, String?>(
  SelectedArtistNotifier.new,
);

class CustomSongsBackHandlerNotifier extends Notifier<bool Function()?> {
  @override
  bool Function()? build() => null;

  void setHandler(bool Function()? handler) => state = handler;

  void clearIf(bool Function() handler) {
    if (!ref.mounted) return;
    if (state == handler) {
      state = null;
    }
  }
}

/// Optional sub-level Back handler registered by `CustomSongsScreen` (branch 4)
/// so [SongbookAppShell] handles all shell-level Back presses in one PopScope.
final customSongsBackHandlerProvider =
    NotifierProvider<CustomSongsBackHandlerNotifier, bool Function()?>(
      CustomSongsBackHandlerNotifier.new,
    );

class SearchFocusRequestNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void requestFocus() => state = state + 1;
}

/// Incremented whenever the user switches to the Search tab so [SongSearchScreen]
/// focuses its text field and brings up the keyboard even inside an IndexedStack.
final searchFocusRequestProvider =
    NotifierProvider<SearchFocusRequestNotifier, int>(
      SearchFocusRequestNotifier.new,
    );

class TopSongsScreen extends ConsumerWidget {
  const TopSongsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = AppStrings.of(context);
    final library = ref.watch(libraryControllerProvider);
    if (library.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    final songs = CatalogSearchEngine.sortTopSongs(
      library.allItems,
      excludedLanguages: library.excludedLanguages,
    );
    final lastOpened = library.history.isEmpty
        ? null
        : library.resolveRef(library.history.first.songRef);

    if (songs.isEmpty) {
      return _EmptyLibraryView(
        icon: Icons.filter_list_off,
        title: s.t('No songs shown', 'Brak wyświetlanych piosenek'),
        subtitle: s.t(
          'Tap the language filter icon above to include more languages.',
          'Kliknij ikonę filtra języków powyżej, aby włączyć więcej języków.',
        ),
      );
    }

    final colorScheme = Theme.of(context).colorScheme;
    final list = RefreshIndicator(
      onRefresh: () async {
        await ref.read(libraryControllerProvider.notifier).syncCatalog();
      },
      child: ListView.separated(
        key: const PageStorageKey<String>('tab_top_list'),
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: songs.length,
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (context, index) => SongListTile(item: songs[index]),
      ),
    );

    if (lastOpened == null) {
      return list;
    }

    return Column(
      children: [
        Material(
          color: colorScheme.surfaceContainerLow,
          child: InkWell(
            onTap: () => unawaited(openSong(context, ref, lastOpened.ref)),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                children: [
                  Icon(
                    Icons.history,
                    size: 18,
                    color: colorScheme.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '${s.t('Continue', 'Kontynuuj')} · ${lastOpened.title}'
                      '${lastOpened.artistDisplay.isNotEmpty ? ' - ${lastOpened.artistDisplay}' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: colorScheme.onSurface,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.play_arrow_rounded,
                    size: 20,
                    color: colorScheme.primary,
                  ),
                ],
              ),
            ),
          ),
        ),
        const Divider(height: 1),
        Expanded(child: list),
      ],
    );
  }
}

class SongSearchScreen extends ConsumerStatefulWidget {
  const SongSearchScreen({super.key});

  @override
  ConsumerState<SongSearchScreen> createState() => _SongSearchScreenState();
}

class _SongSearchScreenState extends ConsumerState<SongSearchScreen> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  Timer? _debounce;
  SongSearchFilter _filter = const SongSearchFilter();
  bool _initialFocusChecked = false;
  bool _focusScheduled = false;

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void _requestSearchFocus() {
    if (_focusScheduled) return;
    _focusScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _focusScheduled = false;
      if (!mounted) return;
      // Never call raw `TextInput.show` directly: on Flutter Web, invoking
      // `TextInput.show` before `EditableText` sends `TextInput.setClient`
      // leaves `HybridTextEditing.isEditing` stuck `true` with no active DOM
      // input element. Always go through FocusNode / EditableTextState.
      if (_searchFocusNode.hasFocus) {
        final editable = _searchFocusNode.context
            ?.findAncestorStateOfType<EditableTextState>();
        editable?.requestKeyboard();
      } else {
        _searchFocusNode.requestFocus();
      }
    });
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 200), () {
      if (!mounted) return;
      setState(() => _filter = _filter.copyWith(query: value));
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(searchFocusRequestProvider, (prev, next) {
      if (prev != next) {
        _requestSearchFocus();
      }
    });
    final s = AppStrings.of(context);
    final library = ref.watch(libraryControllerProvider);
    if (library.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (!_initialFocusChecked) {
      _initialFocusChecked = true;
      final path = GoRouterState.of(context).uri.path;
      if (path == AppRoutes.search) {
        _requestSearchFocus();
      }
    }

    final languages = CatalogSearchEngine.extractAvailableLanguages(
      library.allItems,
    );
    final keys = CatalogSearchEngine.extractAvailableKeys(library.allItems);
    final tags = CatalogSearchEngine.extractAvailableTags(library.allItems);
    final effectiveFilter = _filter.copyWith(
      includeLyricsSearch: library.settings.songLyricsSearch,
    );
    final artistResults = CatalogSearchEngine.searchArtists(
      library.allItems,
      effectiveFilter,
      excludedLanguages: library.excludedLanguages,
    );
    final songResults = CatalogSearchEngine.search(
      library.allItems,
      effectiveFilter,
      excludedLanguages: library.excludedLanguages,
    );

    final colorScheme = Theme.of(context).colorScheme;
    final totalEntries = artistResults.length + songResults.length;
    final countSummary = artistResults.isEmpty
        ? _formatSongCount(s, songResults.length)
        : '${_formatArtistCount(s, artistResults.length)} · ${_formatSongCount(s, songResults.length)}';

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
          child: ValueListenableBuilder<TextEditingValue>(
            valueListenable: _controller,
            builder: (context, value, _) => TextField(
              controller: _controller,
              focusNode: _searchFocusNode,
              textInputAction: TextInputAction.search,
              onChanged: _onQueryChanged,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: s.t(
                  'Search songs, artists, or lyrics...',
                  'Szukaj piosenek, artystów lub tekstu...',
                ),
                border: const OutlineInputBorder(),
                isDense: true,
                suffixIcon: value.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: s.t('Clear search', 'Wyczyść wyszukiwanie'),
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _controller.clear();
                          _debounce?.cancel();
                          setState(() => _filter = _filter.copyWith(query: ''));
                          _searchFocusNode.requestFocus();
                        },
                      ),
              ),
            ),
          ),
        ),
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: FilterChip(
                  label: Text(s.t('Tabs', 'Tabulatury')),
                  selected: _filter.hasTabsOnly,
                  onSelected: (v) => setState(
                    () => _filter = _filter.copyWith(hasTabsOnly: v),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: FilterChip(
                  label: Text(s.t('Strumming', 'Bicia')),
                  selected: _filter.hasStrummingOnly,
                  onSelected: (v) => setState(
                    () => _filter = _filter.copyWith(hasStrummingOnly: v),
                  ),
                ),
              ),
              for (final lang in languages)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(lang.toUpperCase()),
                    selected: _filter.language == lang,
                    onSelected: (selected) => setState(
                      () => _filter = selected
                          ? _filter.copyWith(language: lang)
                          : _filter.copyWith(clearLanguage: true),
                    ),
                  ),
                ),
              if (keys.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ActionChip(
                    avatar: const Icon(Icons.music_note, size: 16),
                    label: Text(
                      _filter.key == null
                          ? s.t('Key', 'Tonacja')
                          : s.t('Key: ${_filter.key}', 'Tonacja: ${_filter.key}'),
                    ),
                    onPressed: () => _pickKey(keys),
                  ),
                ),
              if (tags.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ActionChip(
                    avatar: const Icon(Icons.label_outline, size: 16),
                    label: Text(
                      _filter.tag == null
                          ? s.t('Tag', 'Tag')
                          : s.t('Tag: ${_filter.tag}', 'Tag: ${_filter.tag}'),
                    ),
                    onPressed: () => _pickTag(tags),
                  ),
                ),
              if (_filter.hasActiveFilters)
                ActionChip(
                  label: Text(s.t('Reset filters', 'Resetuj filtry')),
                  onPressed: () => setState(
                    () => _filter = SongSearchFilter(query: _filter.query),
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              countSummary,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: totalEntries == 0
              ? Center(
                  child: Text(
                    s.t(
                      'No matching songs found.',
                      'Nie znaleziono pasujących piosenek.',
                    ),
                  ),
                )
              : ListView.separated(
                  key: const PageStorageKey<String>('tab_search_list'),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  itemCount: totalEntries,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    if (index < artistResults.length) {
                      final group = artistResults[index];
                      return ListTile(
                        leading: Icon(
                          Icons.person_outline,
                          color: colorScheme.primary,
                        ),
                        title: Text(group.name),
                        trailing: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: colorScheme.secondaryContainer,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            '${group.songs.length}',
                            style: Theme.of(context).textTheme.labelMedium
                                ?.copyWith(
                                  color: colorScheme.onSecondaryContainer,
                                  fontWeight: FontWeight.w600,
                                ),
                          ),
                        ),
                        onTap: () {
                          _searchFocusNode.unfocus();
                          ref
                              .read(selectedArtistProvider.notifier)
                              .select(group.name);
                          context.go(AppRoutes.artists);
                        },
                      );
                    }
                    final song = songResults[index - artistResults.length];
                    return SongListTile(item: song);
                  },
                ),
        ),
      ],
    );
  }

  Future<void> _pickKey(List<String> keys) async {
    final chosen = await showDialog<String?>(
      context: context,
      builder: (dialogContext) {
        final s = AppStrings.of(dialogContext);
        return SimpleDialog(
          title: Text(s.t('Filter by key', 'Filtruj według tonacji')),
          children: [
            SimpleDialogOption(
              onPressed: () => Navigator.of(dialogContext).pop(''),
              child: Text(s.t('Any key', 'Dowolna tonacja')),
            ),
            for (final k in keys)
              SimpleDialogOption(
                onPressed: () => Navigator.of(dialogContext).pop(k),
                child: Text(k),
              ),
          ],
        );
      },
    );
    if (chosen == null || !mounted) return;
    setState(() {
      _filter = chosen.isEmpty
          ? _filter.copyWith(clearKey: true)
          : _filter.copyWith(key: chosen);
    });
  }

  Future<void> _pickTag(List<String> tags) async {
    final chosen = await showDialog<String?>(
      context: context,
      builder: (dialogContext) {
        final s = AppStrings.of(dialogContext);
        return SimpleDialog(
          title: Text(s.t('Filter by tag', 'Filtruj według tagu')),
          children: [
            SimpleDialogOption(
              onPressed: () => Navigator.of(dialogContext).pop(''),
              child: Text(s.t('Any tag', 'Dowolny tag')),
            ),
            for (final t in tags)
              SimpleDialogOption(
                onPressed: () => Navigator.of(dialogContext).pop(t),
                child: Text(t),
              ),
          ],
        );
      },
    );
    if (chosen == null || !mounted) return;
    setState(() {
      _filter = chosen.isEmpty
          ? _filter.copyWith(clearTag: true)
          : _filter.copyWith(tag: chosen);
    });
  }
}

class ArtistsScreen extends ConsumerWidget {
  const ArtistsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = AppStrings.of(context);
    final library = ref.watch(libraryControllerProvider);
    final selectedArtist = ref.watch(selectedArtistProvider);
    if (library.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    final groups = CatalogSearchEngine.groupByArtist(
      library.allItems,
      excludedLanguages: library.excludedLanguages,
    );

    if (selectedArtist != null) {
      final selectedGroup =
          groups.where((g) => g.name == selectedArtist).firstOrNull ??
          CatalogSearchEngine.groupByArtist(
            library.allItems,
          ).where((g) => g.name == selectedArtist).firstOrNull;
      if (selectedGroup != null) {
        return Column(
          children: [
            Material(
              color: Theme.of(context).colorScheme.surfaceContainerLow,
              child: ListTile(
                leading: IconButton(
                  tooltip: s.t('All artists', 'Wszyscy artyści'),
                  icon: const Icon(Icons.arrow_back),
                  onPressed: () =>
                      ref.read(selectedArtistProvider.notifier).clear(),
                ),
                title: Text(
                  selectedGroup.name,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                trailing: Text('${selectedGroup.songs.length}'),
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView.separated(
                itemCount: selectedGroup.songs.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, index) =>
                    SongListTile(item: selectedGroup.songs[index]),
              ),
            ),
          ],
        );
      }
    }

    if (groups.isEmpty) {
      return _EmptyLibraryView(
        icon: Icons.people_outline,
        title: s.t('No artists shown', 'Brak wyświetlanych artystów'),
        subtitle: s.t(
          'Tap the language filter icon above to include more languages.',
          'Kliknij ikonę filtra języków powyżej, aby włączyć więcej języków.',
        ),
      );
    }

    final colorScheme = Theme.of(context).colorScheme;
    return ListView.separated(
      key: const PageStorageKey<String>('tab_artists_list'),
      itemCount: groups.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final group = groups[index];
        return ListTile(
          leading: Icon(Icons.person_outline, color: colorScheme.primary),
          title: Text(group.name),
          trailing: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(
              color: colorScheme.secondaryContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              '${group.songs.length}',
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: colorScheme.onSecondaryContainer,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          onTap: () =>
              ref.read(selectedArtistProvider.notifier).select(group.name),
        );
      },
    );
  }
}

class LatestSongsScreen extends ConsumerWidget {
  const LatestSongsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = AppStrings.of(context);
    final library = ref.watch(libraryControllerProvider);
    if (library.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    final songs = CatalogSearchEngine.sortLatestSongs(
      library.allItems,
      excludedLanguages: library.excludedLanguages,
    );
    final sync = library.syncState;

    return Column(
      children: [
        Material(
          color: Theme.of(context).colorScheme.surfaceContainerLow,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.t(
                          'Song Catalog v${sync.catalogVersion}',
                          'Katalog piosenek v${sync.catalogVersion}',
                        ),
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                      Text(
                        library.syncError ??
                            s.t(
                              '${library.publicSongs.length} songs · rev ${sync.lastRevision}',
                              '${_formatPolishSongs(library.publicSongs.length)} · rew. ${sync.lastRevision}',
                            ),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: library.syncError != null
                              ? Theme.of(context).colorScheme.error
                              : Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                FilledButton.tonalIcon(
                  onPressed: library.isSyncing
                      ? null
                      : () => unawaited(
                          ref
                              .read(libraryControllerProvider.notifier)
                              .syncCatalog(),
                        ),
                  icon: library.isSyncing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.sync, size: 18),
                  label: Text(
                    library.isSyncing
                        ? s.t('Syncing...', 'Synchronizacja...')
                        : s.t('Refresh', 'Odśwież'),
                  ),
                ),
              ],
            ),
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () =>
                ref.read(libraryControllerProvider.notifier).syncCatalog(),
            child: songs.isEmpty
                ? ListView(
                    children: [
                      const SizedBox(height: 120),
                      Center(
                        child: Text(
                          library.excludedLanguages.isNotEmpty
                              ? s.t(
                                  'No songs match the active language filter.',
                                  'Brak piosenek pasujących do aktywnego filtra języków.',
                                )
                              : s.t(
                                  'No songs available.',
                                  'Brak dostępnych piosenek.',
                                ),
                        ),
                      ),
                    ],
                  )
                    : ListView.separated(
                        key: const PageStorageKey<String>('tab_latest_list'),
                        physics: const AlwaysScrollableScrollPhysics(),
                        itemCount: songs.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, index) =>
                        SongListTile(item: songs[index]),
                  ),
          ),
        ),
      ],
    );
  }
}

class FavouritesScreen extends ConsumerWidget {
  const FavouritesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = AppStrings.of(context);
    final library = ref.watch(libraryControllerProvider);
    final favs = library.favourites;

    return Scaffold(
      appBar: AppBar(
        leading: context.canPop()
            ? null
            : IconButton(
                tooltip: s.t('Back to Songbook', 'Wróć do Songbook'),
                icon: const Icon(Icons.home_outlined),
                onPressed: () => context.go(AppRoutes.top),
              ),
        title: Text(s.drawerFavourites),
      ),
      body: library.isLoading
          ? const Center(child: CircularProgressIndicator())
          : favs.isEmpty
          ? _EmptyLibraryView(
              icon: Icons.star_outline,
              title: s.t('No favourites yet', 'Brak ulubionych'),
              subtitle: s.t(
                'Tap the star on any song to keep it handy here.',
                'Kliknij gwiazdkę przy piosence, aby mieć ją tutaj pod ręką.',
              ),
            )
          : ListView.separated(
              itemCount: favs.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final favRef = favs[index];
                final resolved = library.resolveRef(favRef);
                if (resolved != null) {
                  return SongListTile(item: resolved);
                }
                return ListTile(
                  leading: const Icon(Icons.broken_image_outlined),
                  title: Text(
                    s.t(
                      'Unavailable song (${favRef.songId})',
                      'Niedostępna piosenka (${favRef.songId})',
                    ),
                  ),
                  subtitle: Text(
                    s.t(
                      'Removed from catalog or not yet synced',
                      'Usunięta z katalogu lub jeszcze niezsynchronizowana',
                    ),
                  ),
                  trailing: IconButton(
                    tooltip: s.t('Remove', 'Usuń'),
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => unawaited(
                      ref
                          .read(libraryControllerProvider.notifier)
                          .toggleFavourite(favRef),
                    ),
                  ),
                );
              },
            ),
    );
  }
}

class OpenHistoryScreen extends ConsumerWidget {
  const OpenHistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = AppStrings.of(context);
    final library = ref.watch(libraryControllerProvider);
    final history = library.history;

    return Scaffold(
      appBar: AppBar(
        leading: context.canPop()
            ? null
            : IconButton(
                tooltip: s.t('Back to Songbook', 'Wróć do Songbook'),
                icon: const Icon(Icons.home_outlined),
                onPressed: () => context.go(AppRoutes.top),
              ),
        title: Text(s.drawerHistory),
        actions: [
          if (history.isNotEmpty)
            IconButton(
              tooltip: s.t('Clear history', 'Wyczyść historię'),
              icon: const Icon(Icons.delete_sweep_outlined),
              onPressed: () => unawaited(
                ref.read(libraryControllerProvider.notifier).clearHistory(),
              ),
            ),
        ],
      ),
      body: library.isLoading
          ? const Center(child: CircularProgressIndicator())
          : history.isEmpty
          ? _EmptyLibraryView(
              icon: Icons.history,
              title: s.t('No recent songs', 'Brak ostatnich piosenek'),
              subtitle: s.t(
                'Songs you open will appear here for quick access.',
                'Otwierane piosenki pojawią się tutaj dla szybkiego dostępu.',
              ),
            )
          : ListView.separated(
              itemCount: history.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final entry = history[index];
                final resolved = library.resolveRef(entry.songRef);
                if (resolved != null) {
                  return SongListTile(item: resolved);
                }
                return ListTile(
                  leading: const Icon(Icons.history),
                  title: Text(
                    s.t(
                      'Unavailable song (${entry.songRef.songId})',
                      'Niedostępna piosenka (${entry.songRef.songId})',
                    ),
                  ),
                );
              },
            ),
    );
  }
}

String _formatPolishSongs(int count) {
  if (count == 1) return '1 piosenka';
  final mod10 = count % 10;
  final mod100 = count % 100;
  if (mod10 >= 2 && mod10 <= 4 && (mod100 < 12 || mod100 > 14)) {
    return '$count piosenki';
  }
  return '$count piosenek';
}

String _formatSongCount(AppStrings s, int count) {
  return s.t(
    '$count song${count == 1 ? '' : 's'}',
    _formatPolishSongs(count),
  );
}

String _formatArtistCount(AppStrings s, int count) {
  return s.t(
    '$count artist${count == 1 ? '' : 's'}',
    count == 1 ? '1 artysta' : '$count artystów',
  );
}

class _EmptyLibraryView extends StatelessWidget {
  const _EmptyLibraryView({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48, color: theme.colorScheme.outline),
            const SizedBox(height: 12),
            Text(title, style: theme.textTheme.titleMedium),
            const SizedBox(height: 6),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
