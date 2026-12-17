import 'dart:async';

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
  const PlaylistsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = AppStrings.of(context);
    final library = ref.watch(libraryControllerProvider);
    final playlists = library.playlists;

    return Scaffold(
      appBar: AppBar(
        leading: context.canPop()
            ? null
            : IconButton(
                tooltip: s.t('Back to Songbook', 'Wróć do Songbook'),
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
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.queue_music_outlined,
                      size: 48,
                      color: Theme.of(context).colorScheme.outline,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      s.t('No playlists yet', 'Brak playlist'),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      s.t(
                        'Group songs for rehearsals, gigs, or campfire sessions.',
                        'Grupuj piosenki na próby, koncerty lub ogniska.',
                      ),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            )
          : ReorderableListView.builder(
              itemCount: playlists.length,
              onReorderItem: (oldIndex, newIndex) => unawaited(
                ref
                    .read(libraryControllerProvider.notifier)
                    .reorderPlaylists(oldIndex, newIndex, isAdjusted: true),
              ),
              itemBuilder: (context, index) {
                final playlist = playlists[index];
                return ListTile(
                  key: ValueKey('playlist-${playlist.id}'),
                  leading: Icon(
                    Icons.queue_music,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  title: Text(playlist.name),
                  subtitle: Text(_formatSongCount(s, playlist.songs.length)),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      PopupMenuButton<String>(
                        onSelected: (action) async {
                          if (action == 'rename') {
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
                            await ref
                                .read(libraryControllerProvider.notifier)
                                .deletePlaylist(playlist.id);
                          }
                        },
                        itemBuilder: (_) => [
                          PopupMenuItem<String>(
                            value: 'rename',
                            child: Text(s.renameLabel),
                          ),
                          PopupMenuItem<String>(
                            value: 'delete',
                            child: Text(s.deleteLabel),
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
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          PlaylistDetailScreen(playlistId: playlist.id),
                    ),
                  ),
                );
              },
            ),
    );
  }
}

class PlaylistDetailScreen extends ConsumerWidget {
  const PlaylistDetailScreen({super.key, required this.playlistId});

  final String playlistId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = AppStrings.of(context);
    final library = ref.watch(libraryControllerProvider);
    final playlist = library.playlists
        .where((p) => p.id == playlistId)
        .firstOrNull;

    if (playlist == null) {
      return Scaffold(
        appBar: AppBar(title: Text(s.t('Playlist', 'Playlista'))),
        body: Center(
          child: Text(s.t('Playlist not found.', 'Nie znaleziono playlisty.')),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(playlist.name),
        actions: [
          if (playlist.songs.isNotEmpty)
            IconButton(
              tooltip: s.t('Share playlist', 'Udostępnij playlistę'),
              icon: const Icon(Icons.share_outlined),
              onPressed: () =>
                  unawaited(showSharePlaylistDialog(context, ref, playlist)),
            ),
          IconButton(
            tooltip: s.t('Add songs', 'Dodaj piosenki'),
            icon: const Icon(Icons.playlist_add),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => PlaylistFillScreen(playlistId: playlist.id),
              ),
            ),
          ),
        ],
      ),
      body: playlist.songs.isEmpty
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    s.t('This playlist is empty.', 'Ta playlista jest pusta.'),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            PlaylistFillScreen(playlistId: playlist.id),
                      ),
                    ),
                    icon: const Icon(Icons.add),
                    label: Text(s.t('Add songs', 'Dodaj piosenki')),
                  ),
                ],
              ),
            )
          : ReorderableListView.builder(
              itemCount: playlist.songs.length,
              onReorderItem: (oldIndex, newIndex) => unawaited(
                ref
                    .read(libraryControllerProvider.notifier)
                    .reorderPlaylistSong(playlist.id, oldIndex, newIndex),
              ),
              itemBuilder: (context, index) {
                final songRef = playlist.songs[index];
                final resolved = library.resolveRef(songRef);
                return ListTile(
                  key: ValueKey<String>('${songRef.storageKey}#$index'),
                  leading: ReorderableDragStartListener(
                    index: index,
                    child: const Icon(Icons.drag_handle),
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
                  trailing: IconButton(
                    tooltip: s.t('Remove from playlist', 'Usuń z playlisty'),
                    icon: const Icon(Icons.close),
                    onPressed: () {
                      final next = List<SongRef>.of(playlist.songs)
                        ..removeAt(index);
                      unawaited(
                        ref
                            .read(libraryControllerProvider.notifier)
                            .setPlaylistSongs(playlist.id, next),
                      );
                    },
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
  String _query = '';
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 160), () {
      if (!mounted) return;
      setState(() => _query = value);
    });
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
        title: Text(
          s.t('Add to ${playlist.name}', 'Dodaj do: ${playlist.name}'),
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              onChanged: _onQueryChanged,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: s.t('Filter songs...', 'Filtruj piosenki...'),
                border: const OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView.separated(
              itemCount: items.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final item = items[index];
                final checked = selectedKeys.contains(item.ref.storageKey);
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
