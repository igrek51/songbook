import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_shell.dart';
import '../../app/router.dart';
import '../../core/models/models.dart';
import '../../l10n/app_strings.dart';
import 'catalog_search_engine.dart';
import 'library_controller.dart';
import 'song_actions.dart';
import 'string_simplifier.dart';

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
/// Artist result on [SongSearchScreen] or [OpenHistoryScreen].
final selectedArtistProvider = NotifierProvider<SelectedArtistNotifier, String?>(
  SelectedArtistNotifier.new,
);

/// Selects [artistName], records the visit in deduplicated open history, and
/// opens [ArtistsScreen].
void openArtist(BuildContext context, WidgetRef ref, String artistName) {
  final trimmed = artistName.trim();
  if (trimmed.isEmpty) return;
  ref.read(selectedArtistProvider.notifier).select(trimmed);
  unawaited(
    ref.read(libraryControllerProvider.notifier).recordArtistOpen(trimmed),
  );
  if (GoRouterState.of(context).uri.path != AppRoutes.artists) {
    unawaited(context.push(AppRoutes.artists));
  }
}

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

/// Optional sub-level Back handler registered by `CustomSongsScreen` (branch 2)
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
    final lastSongEntry = library.history.where((h) => !h.isArtist).firstOrNull;
    final lastOpened = lastSongEntry == null
        ? null
        : library.resolveRef(lastSongEntry.songRef);

    if (songs.isEmpty) {
      return EmptyStateView(
        icon: Icons.filter_list_off,
        title: s.t('No songs shown', 'Brak wyświetlanych piosenek'),
        subtitle: s.t(
          'Your language filter hides all songs in this view.',
          'Filtr języków ukrywa wszystkie piosenki w tym widoku.',
        ),
        actionLabel: library.excludedLanguages.isNotEmpty
            ? s.t('Filter languages', 'Filtruj języki')
            : null,
        actionIcon: Icons.filter_list,
        onAction: library.excludedLanguages.isNotEmpty
            ? () => unawaited(showLanguageFilterSheet(context, ref))
            : null,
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
    final tags = CatalogSearchEngine.extractAvailableTags(library.allItems);
    final lyricsSearchEnabled = library.settings.songLyricsSearch;
    final effectiveFilter = _filter.copyWith(
      includeLyricsSearch: lyricsSearchEnabled,
    );
    final effectiveExcluded = _filter.language != null
        ? const <String>{}
        : library.excludedLanguages;
    final artistResults = CatalogSearchEngine.searchArtists(
      library.allItems,
      effectiveFilter,
      excludedLanguages: effectiveExcluded,
    );
    final songResults = CatalogSearchEngine.search(
      library.allItems,
      effectiveFilter,
      excludedLanguages: effectiveExcluded,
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
                hintText: lyricsSearchEnabled
                    ? s.t(
                        'Search songs, artists, or lyrics...',
                        'Szukaj piosenek, artystów lub tekstu...',
                      )
                    : s.t(
                        'Search songs or artists...',
                        'Szukaj piosenek lub artystów...',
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
                  label: Text(s.t('Lyrics', 'Tekst')),
                  selected: lyricsSearchEnabled,
                  onSelected: (v) => unawaited(
                    ref
                        .read(libraryControllerProvider.notifier)
                        .updateSettings(
                          library.settings.copyWith(songLyricsSearch: v),
                        ),
                  ),
                ),
              ),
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
              if (tags.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: InputChip(
                    avatar: const Icon(Icons.label_outline, size: 16),
                    label: Text(
                      _filter.tag == null
                          ? s.t('Tag', 'Tag')
                          : s.t('Tag: ${_filter.tag}', 'Tag: ${_filter.tag}'),
                    ),
                    selected: _filter.tag != null,
                    onPressed: () => unawaited(_pickTag(tags)),
                    onDeleted: _filter.tag != null
                        ? () => setState(
                            () => _filter = _filter.copyWith(clearTag: true),
                          )
                        : null,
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
              ? EmptyStateView(
                  icon: Icons.search_off_outlined,
                  title: s.t('No matching songs', 'Brak pasujących piosenek'),
                  subtitle: _filter.hasActiveFilters
                      ? s.t(
                          'Try adjusting your search or resetting active filters.',
                          'Spróbuj zmienić frazę lub zresetować aktywne filtry.',
                        )
                      : s.t(
                          'Try a different title, artist, or keyword.',
                          'Spróbuj innego tytułu, artysty lub słowa kluczowego.',
                        ),
                  actionLabel: _filter.hasActiveFilters
                      ? s.t('Reset filters', 'Resetuj filtry')
                      : (_filter.query.isNotEmpty
                            ? s.t('Clear search', 'Wyczyść wyszukiwanie')
                            : null),
                  actionIcon: _filter.hasActiveFilters
                      ? Icons.filter_alt_off_outlined
                      : Icons.clear,
                  onAction: _filter.hasActiveFilters
                      ? () => setState(
                          () => _filter = SongSearchFilter(query: _filter.query),
                        )
                      : (_filter.query.isNotEmpty
                            ? () {
                                _controller.clear();
                                _debounce?.cancel();
                                setState(
                                  () => _filter = _filter.copyWith(query: ''),
                                );
                              }
                            : null),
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
                          openArtist(context, ref, group.name);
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

  Future<void> _pickTag(List<String> tags) async {
    final chosen = await showModalBottomSheet<String?>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) {
        final s = AppStrings.of(sheetContext);
        final colorScheme = Theme.of(sheetContext).colorScheme;
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.65,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 12, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          s.t('Filter by tag', 'Filtruj według tagu'),
                          style: Theme.of(sheetContext).textTheme.titleMedium,
                        ),
                      ),
                      if (_filter.tag != null)
                        TextButton(
                          onPressed: () => Navigator.of(sheetContext).pop(''),
                          child: Text(s.clearLabel),
                        ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      ListTile(
                        title: Text(s.t('Any tag', 'Dowolny tag')),
                        trailing: _filter.tag == null
                            ? Icon(Icons.check, color: colorScheme.primary)
                            : null,
                        onTap: () => Navigator.of(sheetContext).pop(''),
                      ),
                      for (final t in tags)
                        ListTile(
                          title: Text(t),
                          trailing: _filter.tag == t
                              ? Icon(Icons.check, color: colorScheme.primary)
                              : null,
                          onTap: () => Navigator.of(sheetContext).pop(t),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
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

class ArtistsScreen extends ConsumerStatefulWidget {
  const ArtistsScreen({super.key});

  @override
  ConsumerState<ArtistsScreen> createState() => _ArtistsScreenState();
}

class _ArtistsScreenState extends ConsumerState<ArtistsScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  final math.Random _random = math.Random();
  String _artistQuery = '';
  bool _sortByPopular = false;
  bool _navigatedFromList = false;
  bool _isDrawerOpen = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<SongListItem> _sortedArtistSongs(List<SongListItem> songs) {
    if (!_sortByPopular) return songs;
    final copy = List<SongListItem>.of(songs);
    copy.sort((a, b) {
      final byRank = (b.rank ?? -1.0).compareTo(a.rank ?? -1.0);
      if (byRank != 0) return byRank;
      return StringSimplifier.compareStrings(a.title, b.title);
    });
    return copy;
  }

  void _returnToArtistsList() {
    setState(() => _navigatedFromList = false);
    ref.read(selectedArtistProvider.notifier).clear();
  }

  Widget _buildArtistDetailPane({
    required BuildContext context,
    required AppStrings s,
    required ArtistGroup group,
    required bool showAllArtistsButton,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final displayedSongs = _sortedArtistSongs(group.songs);
    return Column(
      children: [
        Material(
          color: colorScheme.surfaceContainerLow,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        group.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(
                        _formatSongCount(s, group.songs.length),
                        style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (showAllArtistsButton)
                  IconButton(
                    tooltip: s.t('All artists', 'Wszyscy artyści'),
                    icon: const Icon(Icons.people_outline),
                    onPressed: _returnToArtistsList,
                  ),
                ActionChip(
                  avatar: Icon(
                    _sortByPopular
                        ? Icons.trending_up
                        : Icons.sort_by_alpha,
                    size: 16,
                  ),
                  label: Text(
                    _sortByPopular
                        ? s.t('Popular', 'Popularne')
                        : 'A-Z',
                  ),
                  visualDensity: VisualDensity.compact,
                  onPressed: () =>
                      setState(() => _sortByPopular = !_sortByPopular),
                ),
                const SizedBox(width: 4),
                IconButton(
                  tooltip: s.t(
                    'Shuffle artist songs',
                    'Losowa piosenka artysty',
                  ),
                  icon: const Icon(Icons.shuffle),
                  onPressed: displayedSongs.isEmpty
                      ? null
                      : () {
                          final picked =
                              displayedSongs[_random.nextInt(
                                displayedSongs.length,
                              )];
                          unawaited(openSong(context, ref, picked.ref));
                        },
                ),
              ],
            ),
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: ListView.separated(
            itemCount: displayedSongs.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, index) =>
                SongListTile(item: displayedSongs[index]),
          ),
        ),
      ],
    );
  }

  Widget _buildArtistsListPane({
    required BuildContext context,
    required AppStrings s,
    required List<ArtistGroup> groups,
    required String? selectedArtist,
    required bool isWide,
    required Set<String> excludedLanguages,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final simplifiedQuery = StringSimplifier.simplify(_artistQuery).trim();
    final filteredGroups = simplifiedQuery.isEmpty
        ? groups
        : groups
              .where(
                (g) => StringSimplifier.simplify(
                  g.name,
                ).contains(simplifiedQuery),
              )
              .toList(growable: false);

    if (groups.isEmpty) {
      return EmptyStateView(
        icon: Icons.people_outline,
        title: s.t('No artists shown', 'Brak wyświetlanych artystów'),
        subtitle: s.t(
          'Your language filter hides all artists in this view.',
          'Filtr języków ukrywa wszystkich artystów w tym widoku.',
        ),
        actionLabel: excludedLanguages.isNotEmpty
            ? s.t('Filter languages', 'Filtruj języki')
            : null,
        actionIcon: Icons.filter_list,
        onAction: excludedLanguages.isNotEmpty
            ? () => unawaited(showLanguageFilterSheet(context, ref))
            : null,
      );
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
          child: TextField(
            controller: _searchCtrl,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: s.t('Filter artists...', 'Filtruj artystów...'),
              border: const OutlineInputBorder(),
              isDense: true,
              suffixIcon: _artistQuery.isEmpty
                  ? null
                  : IconButton(
                      tooltip: s.t('Clear filter', 'Wyczyść filtr'),
                      icon: const Icon(Icons.clear),
                      onPressed: () {
                        _searchCtrl.clear();
                        setState(() => _artistQuery = '');
                      },
                    ),
            ),
            onChanged: (v) => setState(() => _artistQuery = v),
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: filteredGroups.isEmpty
              ? EmptyStateView(
                  icon: Icons.person_search_outlined,
                  title: s.t('No matching artists', 'Brak pasujących artystów'),
                  subtitle: s.t(
                    'Try a different name or clear the artist filter.',
                    'Spróbuj innej nazwy lub wyczyść filtr artystów.',
                  ),
                  actionLabel: s.t('Clear filter', 'Wyczyść filtr'),
                  actionIcon: Icons.clear,
                  onAction: () {
                    _searchCtrl.clear();
                    setState(() => _artistQuery = '');
                  },
                )
              : ListView.separated(
                  key: const PageStorageKey<String>('tab_artists_list'),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  itemCount: filteredGroups.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final group = filteredGroups[index];
                    final isSelected = isWide && selectedArtist == group.name;
                    return ListTile(
                      selected: isSelected,
                      selectedTileColor: colorScheme.secondaryContainer
                          .withValues(alpha: 0.45),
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
                        setState(() => _navigatedFromList = true);
                        ref
                            .read(selectedArtistProvider.notifier)
                            .select(group.name);
                        unawaited(
                          ref
                              .read(libraryControllerProvider.notifier)
                              .recordArtistOpen(group.name),
                        );
                      },
                    );
                  },
                ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final library = ref.watch(libraryControllerProvider);
    final selectedArtist = ref.watch(selectedArtistProvider);
    final excludedCount = library.excludedLanguages.length;
    final isWide = MediaQuery.sizeOf(context).width >= 840;

    final groups = library.isLoading
        ? const <ArtistGroup>[]
        : CatalogSearchEngine.groupByArtist(
            library.allItems,
            excludedLanguages: library.excludedLanguages,
          );

    ArtistGroup? selectedGroup;
    if (!library.isLoading && selectedArtist != null) {
      final needle = selectedArtist.trim().toLowerCase();
      selectedGroup =
          groups
              .where((g) => g.name.trim().toLowerCase() == needle)
              .firstOrNull ??
          CatalogSearchEngine.groupByArtist(library.allItems)
              .where((g) => g.name.trim().toLowerCase() == needle)
              .firstOrNull;
    }

    final handleBackToList = !isWide && selectedGroup != null && _navigatedFromList;

    Widget body;
    if (library.isLoading) {
      body = const Center(child: CircularProgressIndicator());
    } else if (isWide) {
      body = Row(
        children: [
          SizedBox(
            width: 320,
            child: _buildArtistsListPane(
              context: context,
              s: s,
              groups: groups,
              selectedArtist: selectedGroup?.name ?? selectedArtist,
              isWide: true,
              excludedLanguages: library.excludedLanguages,
            ),
          ),
          const VerticalDivider(width: 1, thickness: 1),
          Expanded(
            child: selectedGroup != null
                ? _buildArtistDetailPane(
                    context: context,
                    s: s,
                    group: selectedGroup,
                    showAllArtistsButton: false,
                  )
                : EmptyStateView(
                    icon: Icons.people_outline,
                    title: s.t('Select an artist', 'Wybierz artystę'),
                    subtitle: s.t(
                      'Choose an artist from the list to browse their songs.',
                      'Wybierz artystę z listy, aby przeglądać jego piosenki.',
                    ),
                  ),
          ),
        ],
      );
    } else if (selectedGroup != null) {
      body = _buildArtistDetailPane(
        context: context,
        s: s,
        group: selectedGroup,
        showAllArtistsButton: true,
      );
    } else {
      body = _buildArtistsListPane(
        context: context,
        s: s,
        groups: groups,
        selectedArtist: selectedArtist,
        isWide: false,
        excludedLanguages: library.excludedLanguages,
      );
    }

    final interceptBack = !_isDrawerOpen && handleBackToList;

    return PopScope(
      canPop: !interceptBack,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && interceptBack) {
          _returnToArtistsList();
        }
      },
      child: Scaffold(
        drawer: const SongbookDrawer(),
        drawerEnableOpenDragGesture: false,
        onDrawerChanged: (isOpen) {
          if (_isDrawerOpen != isOpen) {
            setState(() => _isDrawerOpen = isOpen);
          }
        },
        appBar: AppBar(
          leading: Builder(
            builder: (scaffoldCtx) => IconButton(
              tooltip: MaterialLocalizations.of(
                scaffoldCtx,
              ).openAppDrawerTooltip,
              icon: const Icon(Icons.menu),
              onPressed: () => Scaffold.of(scaffoldCtx).openDrawer(),
            ),
          ),
          title: Text(s.tabArtists),
          actions: [
            IconButton(
              tooltip: s.t('Filter languages', 'Filtruj języki'),
              onPressed: () => unawaited(showLanguageFilterSheet(context, ref)),
              icon: Badge(
                isLabelVisible: excludedCount > 0,
                label: Text('$excludedCount'),
                child: const Icon(Icons.filter_list),
              ),
            ),
          ],
        ),
        body: body,
      ),
    );
  }
}

class LatestSongsScreen extends ConsumerWidget {
  const LatestSongsScreen({super.key});

  String _formatLastUpdated(AppStrings s, DateTime dt) {
    final local = dt.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    final stamp =
        '${local.year}-${two(local.month)}-${two(local.day)} '
        '${two(local.hour)}:${two(local.minute)}';
    return s.t('Updated: $stamp', 'Aktualizacja: $stamp');
  }

  Future<void> _refreshCatalog(BuildContext context, WidgetRef ref) async {
    final result = await ref
        .read(libraryControllerProvider.notifier)
        .syncCatalog();
    if (!context.mounted || result == null) return;
    final s = AppStrings.of(context);
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(
            s.t(
              'Songs catalog is up-to-date',
              'Katalog piosenek jest aktualny',
            ),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = AppStrings.of(context);
    final library = ref.watch(libraryControllerProvider);
    final excludedCount = library.excludedLanguages.length;

    Widget buildBody() {
      if (library.isLoading) {
        return const Center(child: CircularProgressIndicator());
      }

      final songs = CatalogSearchEngine.sortLatestSongs(
        library.allItems,
        excludedLanguages: library.excludedLanguages,
      );
      final sync = library.syncState;
      DateTime? lastUpdatedAt = sync.updatedAt;
      if (lastUpdatedAt == null) {
        for (final song in library.publicSongs) {
          final dt = song.updatedAt;
          if (dt != null &&
              (lastUpdatedAt == null || dt.isAfter(lastUpdatedAt))) {
            lastUpdatedAt = dt;
          }
        }
      }
      final colorScheme = Theme.of(context).colorScheme;
      final hasError = library.syncError != null;

      return Column(
        children: [
          Material(
            color: colorScheme.surfaceContainerLow,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Row(
                children: [
                  Icon(
                    hasError
                        ? Icons.cloud_off_outlined
                        : Icons.library_music_outlined,
                    size: 18,
                    color: hasError
                        ? colorScheme.error
                        : colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          hasError
                              ? s.t(
                                  'Could not sync catalog',
                                  'Nie udało się zsynchronizować katalogu',
                                )
                              : s.t(
                                  'Official catalog · ${_formatSongCount(s, library.publicSongs.length)}',
                                  'Oficjalny katalog · ${_formatPolishSongs(library.publicSongs.length)}',
                                ),
                          style: Theme.of(context).textTheme.labelMedium
                              ?.copyWith(
                                color: hasError
                                    ? colorScheme.error
                                    : colorScheme.onSurface,
                              ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (!hasError && lastUpdatedAt != null)
                          Text(
                            _formatLastUpdated(s, lastUpdatedAt),
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(color: colorScheme.onSurfaceVariant),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.tonalIcon(
                    onPressed: library.isSyncing
                        ? null
                        : () => unawaited(_refreshCatalog(context, ref)),
                    icon: library.isSyncing
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.sync, size: 17),
                    label: Text(
                      library.isSyncing
                          ? s.t('Syncing...', 'Synchronizacja...')
                          : (hasError
                                ? s.retryLabel
                                : s.t('Refresh', 'Odśwież')),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => _refreshCatalog(context, ref),
              child: songs.isEmpty
                  ? LayoutBuilder(
                      builder: (context, constraints) => SingleChildScrollView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: constraints.maxHeight,
                          ),
                          child: EmptyStateView(
                            icon: library.excludedLanguages.isNotEmpty
                                ? Icons.filter_list_off
                                : Icons.new_releases_outlined,
                            title: s.t(
                              'No songs shown',
                              'Brak wyświetlanych piosenek',
                            ),
                            subtitle: library.excludedLanguages.isNotEmpty
                                ? s.t(
                                    'No songs match the active language filter.',
                                    'Brak piosenek pasujących do aktywnego filtra języków.',
                                  )
                                : s.t(
                                    'Pull down to check for catalog updates.',
                                    'Pociągnij w dół, aby sprawdzić aktualizacje katalogu.',
                                  ),
                            actionLabel: library.excludedLanguages.isNotEmpty
                                ? s.t('Filter languages', 'Filtruj języki')
                                : null,
                            actionIcon: Icons.filter_list,
                            onAction: library.excludedLanguages.isNotEmpty
                                ? () => unawaited(
                                    showLanguageFilterSheet(context, ref),
                                  )
                                : null,
                          ),
                        ),
                      ),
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

    return Scaffold(
      drawer: const SongbookDrawer(),
      drawerEnableOpenDragGesture: false,
      appBar: AppBar(
        leading: Builder(
          builder: (scaffoldCtx) => IconButton(
            tooltip: MaterialLocalizations.of(
              scaffoldCtx,
            ).openAppDrawerTooltip,
            icon: const Icon(Icons.menu),
            onPressed: () => Scaffold.of(scaffoldCtx).openDrawer(),
          ),
        ),
        title: Text(s.tabLatest),
        actions: [
          IconButton(
            tooltip: s.t('Filter languages', 'Filtruj języki'),
            onPressed: () => unawaited(showLanguageFilterSheet(context, ref)),
            icon: Badge(
              isLabelVisible: excludedCount > 0,
              label: Text('$excludedCount'),
              child: const Icon(Icons.filter_list),
            ),
          ),
        ],
      ),
      body: buildBody(),
    );
  }
}

enum _FavouritesSort { recent, title, artist }

class FavouritesScreen extends ConsumerStatefulWidget {
  const FavouritesScreen({super.key});

  @override
  ConsumerState<FavouritesScreen> createState() => _FavouritesScreenState();
}

class _FavouritesScreenState extends ConsumerState<FavouritesScreen> {
  final math.Random _random = math.Random();
  _FavouritesSort _sort = _FavouritesSort.recent;

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final library = ref.watch(libraryControllerProvider);
    final rawFavs = library.favourites;
    final resolvedEntries = <(SongRef, SongListItem?)>[
      for (final favRef in rawFavs) (favRef, library.resolveRef(favRef)),
    ];

    if (_sort == _FavouritesSort.title) {
      resolvedEntries.sort((a, b) {
        final tA = a.$2?.title ?? a.$1.songId;
        final tB = b.$2?.title ?? b.$1.songId;
        return StringSimplifier.compareStrings(tA, tB);
      });
    } else if (_sort == _FavouritesSort.artist) {
      resolvedEntries.sort((a, b) {
        final artA = a.$2?.artistDisplay ?? '';
        final artB = b.$2?.artistDisplay ?? '';
        final byArtist = StringSimplifier.compareStrings(artA, artB);
        if (byArtist != 0) return byArtist;
        final tA = a.$2?.title ?? a.$1.songId;
        final tB = b.$2?.title ?? b.$1.songId;
        return StringSimplifier.compareStrings(tA, tB);
      });
    }

    final playableFavs = [
      for (final entry in resolvedEntries)
        if (entry.$2 != null) entry.$2!,
    ];

    return Scaffold(
      appBar: AppBar(
        leading: context.canPop()
            ? null
            : IconButton(
                tooltip: s.t('Back to Songbook', 'Wróć do Śpiewnika'),
                icon: const Icon(Icons.home_outlined),
                onPressed: () => context.go(AppRoutes.top),
              ),
        title: Text(s.drawerFavourites),
        actions: [
          if (rawFavs.isNotEmpty) ...[
            PopupMenuButton<_FavouritesSort>(
              tooltip: s.t('Sort favourites', 'Sortuj ulubione'),
              icon: const Icon(Icons.sort),
              onSelected: (next) => setState(() => _sort = next),
              itemBuilder: (menuContext) => [
                CheckedPopupMenuItem<_FavouritesSort>(
                  value: _FavouritesSort.recent,
                  checked: _sort == _FavouritesSort.recent,
                  child: Text(s.t('Recently added', 'Ostatnio dodane')),
                ),
                CheckedPopupMenuItem<_FavouritesSort>(
                  value: _FavouritesSort.title,
                  checked: _sort == _FavouritesSort.title,
                  child: Text(s.t('Title (A-Z)', 'Tytuł (A-Z)')),
                ),
                CheckedPopupMenuItem<_FavouritesSort>(
                  value: _FavouritesSort.artist,
                  checked: _sort == _FavouritesSort.artist,
                  child: Text(s.t('Artist (A-Z)', 'Artysta (A-Z)')),
                ),
              ],
            ),
            IconButton(
              tooltip: s.t('Shuffle favourites', 'Losuj z ulubionych'),
              icon: const Icon(Icons.shuffle),
              onPressed: playableFavs.isEmpty
                  ? null
                  : () {
                      final picked =
                          playableFavs[_random.nextInt(playableFavs.length)];
                      unawaited(openSong(context, ref, picked.ref));
                    },
            ),
          ],
        ],
      ),
      body: library.isLoading
          ? const Center(child: CircularProgressIndicator())
          : resolvedEntries.isEmpty
          ? EmptyStateView(
              icon: Icons.star_outline,
              title: s.t('No favourites yet', 'Brak ulubionych'),
              subtitle: s.t(
                'Use "Manage playlists" on any song to add it to Favourites.',
                'Użyj „Zarządzaj playlistami” przy piosence, aby dodać ją do Ulubionych.',
              ),
              actionLabel: s.t('Browse songs', 'Przeglądaj piosenki'),
              actionIcon: Icons.music_note_outlined,
              onAction: () => context.go(AppRoutes.top),
            )
          : ListView.separated(
              itemCount: resolvedEntries.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final (favRef, resolved) = resolvedEntries[index];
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
                    onPressed: () {
                      final notifier = ref.read(
                        libraryControllerProvider.notifier,
                      );
                      unawaited(notifier.toggleFavourite(favRef));
                      ScaffoldMessenger.of(context)
                        ..clearSnackBars()
                        ..showSnackBar(
                          SnackBar(
                            content: Text(
                              s.t(
                                'Removed from favourites',
                                'Usunięto z ulubionych',
                              ),
                            ),
                            action: SnackBarAction(
                              label: s.t('Undo', 'Cofnij'),
                              onPressed: () =>
                                  unawaited(notifier.toggleFavourite(favRef)),
                            ),
                          ),
                        );
                    },
                  ),
                );
              },
            ),
    );
  }
}

enum _HistoryBucket { today, yesterday, earlier }

/// Confirmation dialog to clear all recently opened songs and artists.
Future<void> confirmClearHistoryDialog(
  BuildContext context,
  WidgetRef ref,
) async {
  final s = AppStrings.of(context);
  final colorScheme = Theme.of(context).colorScheme;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(s.t('Clear open history?', 'Wyczyścić historię?')),
      content: Text(
        s.t(
          'This will remove all recently opened songs and artists from your history list.',
          'Spowoduje to usunięcie wszystkich ostatnio otwieranych piosenek i artystów z historii.',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(s.cancelLabel),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: colorScheme.error,
            foregroundColor: colorScheme.onError,
          ),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(s.t('Clear history', 'Wyczyść historię')),
        ),
      ],
    ),
  );
  if (confirmed == true) {
    await ref.read(libraryControllerProvider.notifier).clearHistory();
  }
}

class OpenHistoryScreen extends ConsumerWidget {
  const OpenHistoryScreen({super.key, this.embeddedInShell = false});

  final bool embeddedInShell;

  _HistoryBucket _bucketFor(DateTime now, int timestampMs) {
    if (timestampMs <= 0) return _HistoryBucket.earlier;
    final local = DateTime.fromMillisecondsSinceEpoch(timestampMs).toLocal();
    final todayStart = DateTime(now.year, now.month, now.day);
    final yesterdayStart = todayStart.subtract(const Duration(days: 1));
    if (!local.isBefore(todayStart)) return _HistoryBucket.today;
    if (!local.isBefore(yesterdayStart)) return _HistoryBucket.yesterday;
    return _HistoryBucket.earlier;
  }

  String _bucketLabel(AppStrings s, _HistoryBucket bucket) {
    return switch (bucket) {
      _HistoryBucket.today => s.t('Today', 'Dzisiaj'),
      _HistoryBucket.yesterday => s.t('Yesterday', 'Wczoraj'),
      _HistoryBucket.earlier => s.t('Earlier', 'Wcześniej'),
    };
  }

  String _formatRelativeTimestamp(AppStrings s, DateTime now, int timestampMs) {
    if (timestampMs <= 0) return '';
    final dt = DateTime.fromMillisecondsSinceEpoch(timestampMs).toLocal();
    final diff = now.difference(dt);
    if (diff.inSeconds < 60 && !diff.isNegative) {
      return s.t('Just now', 'Teraz');
    }
    if (diff.inMinutes < 60 && !diff.isNegative) {
      return s.t('${diff.inMinutes}m ago', '${diff.inMinutes} min');
    }
    if (diff.inHours < 24 && !diff.isNegative) {
      return s.t('${diff.inHours}h ago', '${diff.inHours} godz.');
    }
    if (diff.inDays < 7 && !diff.isNegative) {
      return s.t('${diff.inDays}d ago', '${diff.inDays} dn.');
    }
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(dt.day)}.${two(dt.month)}.${dt.year}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = AppStrings.of(context);
    final library = ref.watch(libraryControllerProvider);
    final history = library.history;
    final colorScheme = Theme.of(context).colorScheme;
    final now = DateTime.now();

    final artistGroupsByKey = <String, ArtistGroup>{};
    if (history.any((e) => e.isArtist)) {
      for (final group in CatalogSearchEngine.groupByArtist(library.allItems)) {
        artistGroupsByKey[group.name.trim().toLowerCase()] = group;
      }
    }

    final rows = <Object>[];
    _HistoryBucket? lastBucket;
    for (final entry in history) {
      final bucket = _bucketFor(now, entry.timestampMs);
      if (bucket != lastBucket) {
        rows.add(bucket);
        lastBucket = bucket;
      }
      rows.add(entry);
    }

    final body = library.isLoading
        ? const Center(child: CircularProgressIndicator())
        : history.isEmpty
        ? EmptyStateView(
            icon: Icons.history,
            title: s.t('No recent songs or artists', 'Brak ostatnich pozycji'),
            subtitle: s.t(
              'Songs and artists you open will appear here for quick access.',
              'Otwierane piosenki i artyści pojawią się tutaj dla szybkiego dostępu.',
            ),
            actionLabel: s.t('Browse songs', 'Przeglądaj piosenki'),
            actionIcon: Icons.music_note_outlined,
            onAction: () => context.go(AppRoutes.top),
          )
        : ListView.builder(
            key: const PageStorageKey<String>('tab_history_list'),
            itemCount: rows.length,
            itemBuilder: (context, index) {
              final row = rows[index];
              if (row is _HistoryBucket) {
                return Container(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
                  color: colorScheme.surfaceContainerLow,
                  child: Text(
                    _bucketLabel(s, row),
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: colorScheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                );
              }
              final entry = row as HistoryEntry;
              final timeLabel = _formatRelativeTimestamp(
                s,
                now,
                entry.timestampMs,
              );
              final Widget tile;
              if (entry.isArtist) {
                final artistName = entry.artistName!;
                final matched =
                    artistGroupsByKey[artistName.trim().toLowerCase()];
                final displayName = matched?.name ?? artistName;
                tile = ListTile(
                  leading: Icon(
                    Icons.person_outline,
                    color: colorScheme.primary,
                  ),
                  title: Text(
                    displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    matched != null
                        ? '${s.t('Artist', 'Artysta')} · '
                              '${_formatSongCount(s, matched.songs.length)}'
                        : s.t('Artist', 'Artysta'),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (timeLabel.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: Text(
                            timeLabel,
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(color: colorScheme.onSurfaceVariant),
                          ),
                        ),
                      Icon(
                        Icons.chevron_right,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                  onTap: () => openArtist(context, ref, displayName),
                );
              } else {
                final resolved = library.resolveRef(entry.songRef);
                tile = resolved != null
                    ? SongListTile(item: resolved, trailingMeta: timeLabel)
                    : ListTile(
                        leading: const Icon(Icons.broken_image_outlined),
                        title: Text(
                          s.t(
                            'Unavailable song (${entry.songRef.songId})',
                            'Niedostępna piosenka (${entry.songRef.songId})',
                          ),
                        ),
                        subtitle: Text(
                          s.t(
                            'Removed from catalog or not yet synced',
                            'Usunięta z katalogu lub jeszcze niezsynchronizowana',
                          ),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (timeLabel.isNotEmpty)
                              Text(
                                timeLabel,
                                style: Theme.of(context).textTheme.labelSmall
                                    ?.copyWith(
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                              ),
                            IconButton(
                              tooltip: s.t('Remove', 'Usuń'),
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () => unawaited(
                                ref
                                    .read(libraryControllerProvider.notifier)
                                    .removeHistoryEntry(entry.storageKey),
                              ),
                            ),
                          ],
                        ),
                      );
              }
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [tile, const Divider(height: 1)],
              );
            },
          );

    if (embeddedInShell) {
      return body;
    }

    return Scaffold(
      appBar: AppBar(
        leading: context.canPop()
            ? null
            : IconButton(
                tooltip: s.t('Back to Songbook', 'Wróć do Śpiewnika'),
                icon: const Icon(Icons.home_outlined),
                onPressed: () => context.go(AppRoutes.top),
              ),
        title: Text(s.drawerHistory),
        actions: [
          if (history.isNotEmpty)
            IconButton(
              tooltip: s.t('Clear history', 'Wyczyść historię'),
              icon: const Icon(Icons.delete_sweep_outlined),
              onPressed: () => unawaited(confirmClearHistoryDialog(context, ref)),
            ),
        ],
      ),
      body: body,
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
