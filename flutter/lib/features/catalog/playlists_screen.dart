import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/models.dart';
import '../shares/share_screens.dart';
import 'catalog_search_engine.dart';
import 'library_controller.dart';
import 'song_actions.dart';

class PlaylistsScreen extends ConsumerWidget {
  const PlaylistsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playlists = ref.watch(libraryControllerProvider).playlists;

    return Scaffold(
      appBar: AppBar(title: const Text('Playlists')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          final name = await showPlaylistNameDialog(
            context,
            title: 'New playlist',
          );
          if (name != null && name.trim().isNotEmpty) {
            await ref
                .read(libraryControllerProvider.notifier)
                .createPlaylist(name);
          }
        },
        icon: const Icon(Icons.add),
        label: const Text('New playlist'),
      ),
      body: playlists.isEmpty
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
                      'No playlists yet',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Group songs for rehearsals, gigs, or campfire sessions.',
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
                  leading: const Icon(Icons.queue_music),
                  title: Text(playlist.name),
                  subtitle: Text(
                    '${playlist.songs.length} song${playlist.songs.length == 1 ? '' : 's'}',
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      PopupMenuButton<String>(
                        onSelected: (action) async {
                          if (action == 'rename') {
                            final nextName = await showPlaylistNameDialog(
                              context,
                              title: 'Rename playlist',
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
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: 'rename', child: Text('Rename')),
                          PopupMenuItem(value: 'delete', child: Text('Delete')),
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
    final library = ref.watch(libraryControllerProvider);
    final playlist = library.playlists
        .where((p) => p.id == playlistId)
        .firstOrNull;

    if (playlist == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Playlist')),
        body: const Center(child: Text('Playlist not found.')),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(playlist.name),
        actions: [
          if (playlist.songs.isNotEmpty)
            IconButton(
              tooltip: 'Share playlist',
              icon: const Icon(Icons.share_outlined),
              onPressed: () =>
                  unawaited(showSharePlaylistDialog(context, ref, playlist)),
            ),
          IconButton(
            tooltip: 'Add songs',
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
                  const Text('This playlist is empty.'),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            PlaylistFillScreen(playlistId: playlist.id),
                      ),
                    ),
                    icon: const Icon(Icons.add),
                    label: const Text('Add songs'),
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
                    resolved?.title ?? 'Unavailable song (${songRef.songId})',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    resolved != null
                        ? (resolved.artistDisplay.isNotEmpty
                              ? resolved.artistDisplay
                              : (resolved.isCustom ? 'My song' : 'Official'))
                        : 'Removed from catalog or not yet synced',
                  ),
                  trailing: IconButton(
                    tooltip: 'Remove from playlist',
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

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(libraryControllerProvider);
    final playlist = library.playlists
        .where((p) => p.id == widget.playlistId)
        .firstOrNull;
    if (playlist == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Add songs')),
        body: const Center(child: Text('Playlist not found.')),
      );
    }

    final selectedKeys = playlist.songs.map((s) => s.storageKey).toSet();
    final items = CatalogSearchEngine.search(
      library.allItems,
      SongSearchFilter(query: _query),
      excludedLanguages: library.excludedLanguages,
    );

    return Scaffold(
      appBar: AppBar(title: Text('Add to ${playlist.name}')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              onChanged: (v) => setState(() => _query = v),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Filter songs...',
                border: OutlineInputBorder(),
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
