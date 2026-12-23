import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../core/models/models.dart';
import '../../l10n/app_strings.dart';
import '../shares/share_screens.dart';
import 'catalog_search_engine.dart';
import 'library_controller.dart';
import 'song_actions.dart';

class PlaylistsScreen extends ConsumerWidget {
  const PlaylistsScreen({super.key, this.embeddedInShell = false});

  final bool embeddedInShell;

  Future<void> _confirmDeletePlaylist(
    BuildContext context,
    WidgetRef ref,
    Playlist playlist,
  ) async {
    final s = AppStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(s.t('Delete playlist?', 'Usunąć playlistę?')),
        content: Text(
          s.t(
            'Delete "${playlist.name}"? Songs inside will remain in your library.',
            'Usunąć "${playlist.name}"? Piosenki pozostaną w bibliotece.',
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
            child: Text(s.deleteLabel),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ref
          .read(libraryControllerProvider.notifier)
          .deletePlaylist(playlist.id);
    }
  }

  Widget _buildPinnedFavouritesHeader(
    BuildContext context,
    WidgetRef ref,
    AppStrings s,
    LibraryState library,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    final playableFavs = [
      for (final favRef in library.favourites)
        if (library.resolveRef(favRef) != null) library.resolveRef(favRef)!,
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          key: const ValueKey<String>('pinned-favourites-playlist'),
          leading: Icon(Icons.star, color: colorScheme.primary),
          title: Text(s.drawerFavourites),
          subtitle: Text(
            '${_formatSongCount(s, library.favourites.length)} · '
            '${s.t('Automatic playlist', 'Automatyczna playlista')}',
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (playableFavs.isNotEmpty)
                IconButton(
                  tooltip: s.t('Shuffle favorites', 'Losuj z ulubionych'),
                  icon: const Icon(Icons.shuffle),
                  onPressed: () {
                    final picked =
                        playableFavs[math.Random().nextInt(
                          playableFavs.length,
                        )];
                    unawaited(openSong(context, ref, picked.ref));
                  },
                ),
              Icon(Icons.chevron_right, color: colorScheme.onSurfaceVariant),
            ],
          ),
          onTap: () => unawaited(context.push(AppRoutes.favourites)),
        ),
        const Divider(height: 1),
      ],
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = AppStrings.of(context);
    final library = ref.watch(libraryControllerProvider);
    final playlists = library.playlists;
    final pinnedFavourites = _buildPinnedFavouritesHeader(
      context,
      ref,
      s,
      library,
    );

    return Scaffold(
      appBar: embeddedInShell
          ? null
          : AppBar(
              leading: context.canPop()
                  ? null
                  : IconButton(
                      tooltip: s.t('Back to Songbook', 'Wróć do Śpiewnika'),
                      icon: const Icon(Icons.home_outlined),
                      onPressed: () => context.go(AppRoutes.top),
                    ),
              title: Text(s.drawerPlaylists),
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          final name = await showPlaylistNameDialog(
            context,
            title: s.t('New playlist', 'Nowa playlista'),
          );
          if (name != null && name.trim().isNotEmpty) {
            await ref
                .read(libraryControllerProvider.notifier)
                .createPlaylist(name);
          }
        },
        icon: const Icon(Icons.add),
        label: Text(s.t('New playlist', 'Nowa playlista')),
      ),
      body: library.isLoading
          ? const Center(child: CircularProgressIndicator())
          : playlists.isEmpty
          ? Column(
              children: [
                pinnedFavourites,
                Expanded(
                  child: EmptyStateView(
                    icon: Icons.queue_music_outlined,
                    title: s.t('No custom playlists yet', 'Brak własnych playlist'),
                    subtitle: s.t(
                      'Group songs for rehearsals, gigs, or campfire sessions.',
                      'Grupuj piosenki na próby, koncerty lub ogniska.',
                    ),
                  ),
                ),
              ],
            )
          : ReorderableListView.builder(
              key: const PageStorageKey<String>('tab_playlists_list'),
              header: pinnedFavourites,
              buildDefaultDragHandles: false,
              padding: const EdgeInsets.only(bottom: 88),
              itemCount: playlists.length,
              onReorderItem: (oldIndex, newIndex) => unawaited(
                ref
                    .read(libraryControllerProvider.notifier)
                    .reorderPlaylists(oldIndex, newIndex, isAdjusted: true),
              ),
              itemBuilder: (context, index) {
                final playlist = playlists[index];
                return Column(
                  key: ValueKey('playlist-${playlist.id}'),
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ListTile(
                      contentPadding: const EdgeInsets.only(left: 10, right: 4),
                      leading: Icon(
                        Icons.queue_music,
                        size: 22,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      title: Text(playlist.name),
                      subtitle: Text(_formatSongCount(s, playlist.songs.length)),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          PopupMenuButton<String>(
                            padding: const EdgeInsets.all(10),
                            icon: const Icon(Icons.more_vert, size: 22),
                            onSelected: (action) async {
                              if (action == 'share') {
                                if (playlist.songs.isEmpty) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        s.t(
                                          'Add at least one song before sharing this playlist.',
                                          'Dodaj co najmniej jedną piosenkę przed udostępnieniem playlisty.',
                                        ),
                                      ),
                                    ),
                                  );
                                  return;
                                }
                                await showSharePlaylistDialog(
                                  context,
                                  ref,
                                  playlist,
                                );
                              } else if (action == 'rename') {
                                final nextName = await showPlaylistNameDialog(
                                  context,
                                  title: s.t(
                                    'Rename playlist',
                                    'Zmień nazwę playlisty',
                                  ),
                                  initialValue: playlist.name,
                                );
                                if (nextName != null &&
                                    nextName.trim().isNotEmpty) {
                                  await ref
                                      .read(libraryControllerProvider.notifier)
                                      .renamePlaylist(playlist.id, nextName);
                                }
                              } else if (action == 'delete') {
                                await _confirmDeletePlaylist(
                                  context,
                                  ref,
                                  playlist,
                                );
                              }
                            },
                            itemBuilder: (_) => [
                              PopupMenuItem<String>(
                                value: 'share',
                                child: ListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  leading: const Icon(
                                    Icons.share_outlined,
                                    size: 20,
                                  ),
                                  title: Text(s.shareLabel),
                                ),
                              ),
                              PopupMenuItem<String>(
                                value: 'rename',
                                child: ListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  leading: const Icon(
                                    Icons.edit_outlined,
                                    size: 20,
                                  ),
                                  title: Text(s.renameLabel),
                                ),
                              ),
                              PopupMenuItem<String>(
                                value: 'delete',
                                child: ListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  leading: const Icon(
                                    Icons.delete_outline,
                                    size: 20,
                                  ),
                                  title: Text(s.deleteLabel),
                                ),
                              ),
                            ],
                          ),
                          ReorderableDragStartListener(
                            index: index,
                            child: const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 4),
                              child: Icon(Icons.drag_handle),
                            ),
                          ),
                        ],
                      ),
                      onTap: () => unawaited(
                        context.push('${AppRoutes.playlists}/${playlist.id}'),
                      ),
                    ),
                    const Divider(height: 1),
                  ],
                );
              },
            ),
    );
  }
}

/// Reusable single top bar for [PlaylistDetailScreen] (used directly by
/// [SongbookAppShell] so there is only one AppBar with both hamburger menu and
/// back navigation while keeping the Playlists tab focused).
class PlaylistDetailAppBar extends ConsumerWidget
    implements PreferredSizeWidget {
  const PlaylistDetailAppBar({
    super.key,
    required this.playlistId,
    required this.leading,
    this.leadingWidth,
    this.titleSpacing,
  });

  final String playlistId;
  final Widget leading;
  final double? leadingWidth;
  final double? titleSpacing;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = AppStrings.of(context);
    final library = ref.watch(libraryControllerProvider);
    final playlist = library.playlists
        .where((p) => p.id == playlistId)
        .firstOrNull;

    if (playlist == null) {
      return AppBar(
        leadingWidth: leadingWidth,
        titleSpacing: titleSpacing,
        leading: leading,
        title: Text(s.t('Playlist', 'Playlista')),
      );
    }

    return AppBar(
      leadingWidth: leadingWidth,
      titleSpacing: titleSpacing,
      leading: leading,
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            playlist.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          Text(
            _formatSongCount(s, playlist.songs.length),
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: Colors.white70,
            ),
          ),
        ],
      ),
      actions: [
        IconButton(
          tooltip: s.t('Add songs', 'Dodaj piosenki'),
          icon: const Icon(Icons.playlist_add),
          onPressed: () => Navigator.of(context, rootNavigator: true).push(
            MaterialPageRoute<void>(
              builder: (_) => PlaylistFillScreen(playlistId: playlist.id),
            ),
          ),
        ),
      ],
    );
  }
}

class PlaylistDetailScreen extends ConsumerWidget {
  const PlaylistDetailScreen({
    super.key,
    required this.playlistId,
    this.embeddedInShell = false,
  });

  final String playlistId;
  final bool embeddedInShell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = AppStrings.of(context);
    final library = ref.watch(libraryControllerProvider);
    final playlist = library.playlists
        .where((p) => p.id == playlistId)
        .firstOrNull;

    if (playlist == null) {
      return Scaffold(
        appBar: embeddedInShell
            ? null
            : AppBar(title: Text(s.t('Playlist', 'Playlista'))),
        body: Center(
          child: Text(s.t('Playlist not found.', 'Nie znaleziono playlisty.')),
        ),
      );
    }

    return Scaffold(
      appBar: embeddedInShell
          ? null
          : PlaylistDetailAppBar(
              playlistId: playlistId,
              leadingWidth: 56,
              leading: IconButton(
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                icon: const Icon(Icons.arrow_back),
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ),
      body: playlist.songs.isEmpty
          ? EmptyStateView(
              icon: Icons.queue_music_outlined,
              title: s.t('This playlist is empty', 'Ta playlista jest pusta'),
              subtitle: s.t(
                'Add songs from the catalog or My Songs to build your setlist.',
                'Dodaj piosenki z katalogu lub Własnych, aby utworzyć listę.',
              ),
              actionLabel: s.t('Add songs', 'Dodaj piosenki'),
              actionIcon: Icons.add,
              onAction: () => unawaited(
                Navigator.of(context, rootNavigator: true).push(
                  MaterialPageRoute<void>(
                    builder: (_) => PlaylistFillScreen(playlistId: playlist.id),
                  ),
                ),
              ),
            )
          : ReorderableListView.builder(
              buildDefaultDragHandles: false,
              itemCount: playlist.songs.length,
              onReorderItem: (oldIndex, newIndex) => unawaited(
                ref
                    .read(libraryControllerProvider.notifier)
                    .reorderPlaylistSong(playlist.id, oldIndex, newIndex),
              ),
              itemBuilder: (context, index) {
                final songRef = playlist.songs[index];
                final resolved = library.resolveRef(songRef);
                final colorScheme = Theme.of(context).colorScheme;

                void removeSongFromPlaylist() {
                  final removedIndex = index;
                  final removedRef = songRef;
                  final removedTitle = resolved?.title ?? removedRef.songId;
                  final next = List<SongRef>.of(playlist.songs)
                    ..removeAt(removedIndex);
                  final notifier = ref.read(libraryControllerProvider.notifier);
                  unawaited(notifier.setPlaylistSongs(playlist.id, next));
                  ScaffoldMessenger.of(context)
                    ..clearSnackBars()
                    ..showSnackBar(
                      SnackBar(
                        content: Text(
                          s.t(
                            'Removed "$removedTitle" from playlist',
                            'Usunięto "$removedTitle" z playlisty',
                          ),
                        ),
                        action: SnackBarAction(
                          label: s.t('Undo', 'Cofnij'),
                          onPressed: () {
                            final currentPl = ref
                                .read(libraryControllerProvider)
                                .playlists
                                .where((p) => p.id == playlist.id)
                                .firstOrNull;
                            if (currentPl == null) return;
                            final restored = List<SongRef>.of(currentPl.songs);
                            final insertAt = removedIndex.clamp(
                              0,
                              restored.length,
                            );
                            restored.insert(insertAt, removedRef);
                            unawaited(
                              notifier.setPlaylistSongs(playlist.id, restored),
                            );
                          },
                        ),
                      ),
                    );
                }

                void openItemMenu() {
                  if (resolved != null) {
                    unawaited(
                      showSongContextMenu(
                        context,
                        ref,
                        resolved,
                        onRemoveFromPlaylist: removeSongFromPlaylist,
                      ),
                    );
                    return;
                  }
                  unawaited(
                    showModalBottomSheet<void>(
                      context: context,
                      showDragHandle: true,
                      builder: (sheetContext) => SafeArea(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ListTile(
                              leading: const Icon(Icons.playlist_remove),
                              title: Text(
                                s.t(
                                  'Remove from this playlist',
                                  'Usuń z tej playlisty',
                                ),
                              ),
                              onTap: () {
                                Navigator.of(sheetContext).pop();
                                removeSongFromPlaylist();
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }

                return ListTile(
                  key: ValueKey<String>('${songRef.storageKey}#$index'),
                  leading: Icon(
                    resolved == null
                        ? Icons.broken_image_outlined
                        : (resolved.isCustom
                              ? Icons.edit_note
                              : Icons.music_note_outlined),
                    color: resolved == null
                        ? colorScheme.outline
                        : colorScheme.primary,
                  ),
                  title: Text(
                    resolved?.title ??
                        s.t(
                          'Unavailable song (${songRef.songId})',
                          'Niedostępna piosenka (${songRef.songId})',
                        ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    resolved != null
                        ? (resolved.artistDisplay.isNotEmpty
                              ? resolved.artistDisplay
                              : (resolved.isCustom
                                    ? s.t('My song', 'Własna')
                                    : s.t('Official', 'Oficjalna')))
                        : s.t(
                            'Removed from catalog or not yet synced',
                            'Usunięta z katalogu lub jeszcze niezsynchronizowana',
                          ),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: s.t('Song options', 'Opcje piosenki'),
                        padding: const EdgeInsets.all(10),
                        constraints: const BoxConstraints(
                          minWidth: 44,
                          minHeight: 44,
                        ),
                        icon: const Icon(Icons.more_vert, size: 22),
                        onPressed: openItemMenu,
                      ),
                      ReorderableDragStartListener(
                        index: index,
                        child: const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 4),
                          child: Icon(Icons.drag_handle),
                        ),
                      ),
                    ],
                  ),
                  onTap: resolved == null
                      ? null
                      : () => unawaited(
                          openSong(
                            context,
                            ref,
                            resolved.ref,
                            playlistId: playlist.id,
                            playlistIndex: index,
                          ),
                        ),
                  onLongPress: openItemMenu,
                );
              },
            ),
    );
  }
}

class PlaylistFillScreen extends ConsumerStatefulWidget {
  const PlaylistFillScreen({super.key, required this.playlistId});

  final String playlistId;

  @override
  ConsumerState<PlaylistFillScreen> createState() => _PlaylistFillScreenState();
}

class _PlaylistFillScreenState extends ConsumerState<PlaylistFillScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 160), () {
      if (!mounted) return;
      setState(() => _query = value);
    });
  }

  void _clearQuery() {
    _debounce?.cancel();
    _searchCtrl.clear();
    setState(() => _query = '');
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final library = ref.watch(libraryControllerProvider);
    final playlist = library.playlists
        .where((p) => p.id == widget.playlistId)
        .firstOrNull;
    if (playlist == null) {
      return Scaffold(
        appBar: AppBar(title: Text(s.t('Add songs', 'Dodaj piosenki'))),
        body: Center(
          child: Text(s.t('Playlist not found.', 'Nie znaleziono playlisty.')),
        ),
      );
    }

    final selectedKeys = playlist.songs.map((song) => song.storageKey).toSet();
    final items = CatalogSearchEngine.search(
      library.allItems,
      SongSearchFilter(
        query: _query,
        includeLyricsSearch: library.settings.songLyricsSearch,
      ),
      excludedLanguages: library.excludedLanguages,
    );

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              s.t('Add to ${playlist.name}', 'Dodaj do: ${playlist.name}'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              s.t(
                '${playlist.songs.length} selected',
                'Wybrano: ${playlist.songs.length}',
              ),
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: Colors.white70,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            onPressed: () => Navigator.of(context).pop(),
            child: Text(s.doneLabel),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: ValueListenableBuilder<TextEditingValue>(
              valueListenable: _searchCtrl,
              builder: (context, value, _) => TextField(
                controller: _searchCtrl,
                onChanged: _onQueryChanged,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: s.t('Filter songs...', 'Filtruj piosenki...'),
                  border: const OutlineInputBorder(),
                  isDense: true,
                  suffixIcon: value.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: s.t('Clear search', 'Wyczyść wyszukiwanie'),
                          icon: const Icon(Icons.clear),
                          onPressed: _clearQuery,
                        ),
                ),
              ),
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: items.isEmpty
                ? EmptyStateView(
                    icon: Icons.search_off_outlined,
                    title: s.t('No matching songs', 'Brak pasujących piosenek'),
                    subtitle: s.t(
                      'Try a different search term or clear the filter.',
                      'Spróbuj innej frazy lub wyczyść filtr.',
                    ),
                    actionLabel: _query.isNotEmpty
                        ? s.t('Clear search', 'Wyczyść wyszukiwanie')
                        : null,
                    actionIcon: Icons.clear,
                    onAction: _query.isNotEmpty ? _clearQuery : null,
                  )
                : ListView.separated(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    itemCount: items.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final item = items[index];
                      final checked = selectedKeys.contains(
                        item.ref.storageKey,
                      );
                      return CheckboxListTile(
                        value: checked,
                        title: Text(item.title),
                        subtitle: item.artistDisplay.isNotEmpty
                            ? Text(item.artistDisplay)
                            : null,
                        onChanged: (_) => unawaited(
                          ref
                              .read(libraryControllerProvider.notifier)
                              .toggleSongInPlaylist(playlist.id, item.ref),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

String _formatSongCount(AppStrings s, int count) {
  String pl() {
    if (count == 1) return '1 piosenka';
    final mod10 = count % 10;
    final mod100 = count % 100;
    if (mod10 >= 2 && mod10 <= 4 && (mod100 < 12 || mod100 > 14)) {
      return '$count piosenki';
    }
    return '$count piosenek';
  }

  return s.t('$count song${count == 1 ? '' : 's'}', pl());
}
