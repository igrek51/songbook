import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../core/models/models.dart';
import 'catalog_search_engine.dart';
import 'library_controller.dart';

String songPreviewPath(SongRef ref) {
  final kind = ref.isCustom ? 'custom' : 'public';
  return '${AppRoutes.song}/$kind/${Uri.encodeComponent(ref.songId)}';
}

Future<void> openSong(
  BuildContext context,
  WidgetRef ref,
  SongRef songRef,
) async {
  unawaited(ref.read(libraryControllerProvider.notifier).recordSongOpen(songRef));
  if (context.mounted) {
    await context.push(songPreviewPath(songRef));
  }
}

Future<void> openRandomSong(BuildContext context, WidgetRef ref) async {
  final picked = ref.read(libraryControllerProvider.notifier).pickRandomSong();
  if (picked == null) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No songs match your current filters.')),
      );
    }
    return;
  }
  await openSong(context, ref, picked.ref);
}

class SongListTile extends ConsumerWidget {
  const SongListTile({
    super.key,
    required this.item,
    this.leading,
    this.onTap,
  });

  final SongListItem item;
  final Widget? leading;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(libraryControllerProvider);
    final isFav = library.isFavourite(item.ref);
    final colorScheme = Theme.of(context).colorScheme;

    return ListTile(
      leading: leading ??
          Icon(
            item.isCustom ? Icons.edit_note : Icons.music_note_outlined,
            color: item.isCustom ? colorScheme.tertiary : colorScheme.primary,
          ),
      title: Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: _buildSubtitle(context),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isFav)
            Icon(Icons.star, size: 18, color: colorScheme.primary),
          IconButton(
            tooltip: 'Song options',
            icon: const Icon(Icons.more_vert),
            onPressed: () => showSongContextMenu(context, ref, item),
          ),
        ],
      ),
      onTap: onTap ?? () => unawaited(openSong(context, ref, item.ref)),
      onLongPress: () => showSongContextMenu(context, ref, item),
    );
  }

  Widget? _buildSubtitle(BuildContext context) {
    final parts = <String>[
      if (item.artistDisplay.isNotEmpty) item.artistDisplay,
      if (item.languages.isNotEmpty) item.languages.join('/').toUpperCase(),
      if (item.isCustom) 'My song',
      if (item.hasTabs) 'TAB',
    ];
    if (parts.isEmpty) return null;
    return Text(
      parts.join(' · '),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

class LanguageFilterBar extends ConsumerWidget {
  const LanguageFilterBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(libraryControllerProvider);
    final languages = CatalogSearchEngine.extractAvailableLanguages(
      library.allItems,
    );
    if (languages.isEmpty) return const SizedBox.shrink();

    final excluded = library.excludedLanguages;
    return SizedBox(
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        children: [
          for (final code in languages)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilterChip(
                label: Text(code.toUpperCase()),
                selected: !excluded.contains(code),
                onSelected: (_) => unawaited(
                  ref
                      .read(libraryControllerProvider.notifier)
                      .toggleLanguageExclusion(code),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

Future<void> showSongContextMenu(
  BuildContext context,
  WidgetRef ref,
  SongListItem item,
) async {
  final library = ref.read(libraryControllerProvider);
  final isFav = library.isFavourite(item.ref);

  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) {
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                item.title,
                style: Theme.of(sheetContext).textTheme.titleMedium,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: item.artistDisplay.isNotEmpty
                  ? Text(item.artistDisplay)
                  : null,
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.play_arrow_outlined),
              title: const Text('Open song'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                unawaited(openSong(context, ref, item.ref));
              },
            ),
            ListTile(
              leading: Icon(isFav ? Icons.star : Icons.star_outline),
              title: Text(
                isFav ? 'Remove from Favourites' : 'Add to Favourites',
              ),
              onTap: () {
                Navigator.of(sheetContext).pop();
                unawaited(
                  ref
                      .read(libraryControllerProvider.notifier)
                      .toggleFavourite(item.ref),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.playlist_add),
              title: const Text('Add to playlist'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                unawaited(showAddToPlaylistDialog(context, ref, item.ref));
              },
            ),
            if (item.publicSong != null)
              ListTile(
                leading: const Icon(Icons.copy_outlined),
                title: const Text('Copy to My Songs'),
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  await ref
                      .read(libraryControllerProvider.notifier)
                      .copyPublicSongToCustom(item.publicSong!);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Copied "${item.title}" to My Songs'),
                      ),
                    );
                  }
                },
              ),
            ListTile(
              leading: const Icon(Icons.info_outline),
              title: const Text('Song details'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                unawaited(showSongDetailsDialog(context, item));
              },
            ),
          ],
        ),
      );
    },
  );
}

Future<void> showAddToPlaylistDialog(
  BuildContext context,
  WidgetRef ref,
  SongRef songRef,
) async {
  await showDialog<void>(
    context: context,
    builder: (dialogContext) {
      return Consumer(
        builder: (context, ref, _) {
          final playlists = ref.watch(libraryControllerProvider).playlists;
          return AlertDialog(
            scrollable: true,
            title: const Text('Add to playlist'),
            content: playlists.isEmpty
                ? const Text('No playlists yet. Create one below.')
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final pl in playlists)
                        CheckboxListTile(
                          value: pl.songs.any(
                            (s) => s.storageKey == songRef.storageKey,
                          ),
                          title: Text(pl.name),
                          subtitle: Text('${pl.songs.length} songs'),
                          onChanged: (_) => unawaited(
                            ref
                                .read(libraryControllerProvider.notifier)
                                .toggleSongInPlaylist(pl.id, songRef),
                          ),
                        ),
                    ],
                  ),
            actions: [
              TextButton(
                onPressed: () async {
                  final name = await showPlaylistNameDialog(
                    context,
                    title: 'New playlist',
                  );
                  if (name != null && name.trim().isNotEmpty) {
                    final created = await ref
                        .read(libraryControllerProvider.notifier)
                        .createPlaylist(name);
                    await ref
                        .read(libraryControllerProvider.notifier)
                        .toggleSongInPlaylist(created.id, songRef);
                  }
                },
                child: const Text('New playlist'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Done'),
              ),
            ],
          );
        },
      );
    },
  );
}

Future<String?> showPlaylistNameDialog(
  BuildContext context, {
  required String title,
  String initialValue = '',
}) async {
  final controller = TextEditingController(text: initialValue);
  final result = await showDialog<String>(
    context: context,
    builder: (dialogContext) {
      return AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Playlist name',
            border: OutlineInputBorder(),
          ),
          onSubmitted: (val) => Navigator.of(dialogContext).pop(val),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(controller.text),
            child: const Text('Save'),
          ),
        ],
      );
    },
  );
  controller.dispose();
  return result;
}

Future<void> showSongDetailsDialog(
  BuildContext context,
  SongListItem item,
) async {
  final song = item.publicSong;
  final custom = item.customSong;
  final ver = song?.defaultVersion;

  final rows = <(String, String)>[
    ('Title', item.title),
    if (item.artistDisplay.isNotEmpty) ('Artists', item.artistDisplay),
    ('Source', item.isCustom ? 'My Song (Custom)' : 'Official Catalog'),
    if (song?.rank != null) ('Rank', song!.rank!.toStringAsFixed(2)),
    if (song != null && song.versions.length > 1)
      ('Versions', '${song.versions.length} arrangements'),
    if (item.languages.isNotEmpty)
      ('Languages', item.languages.join(', ').toUpperCase()),
    if (ver?.key != null && ver!.key!.isNotEmpty) ('Key', ver.key!),
    if (custom?.key != null && custom!.key!.isNotEmpty) ('Key', custom.key!),
    if (ver?.tempoBpm != null) ('Tempo', '${ver!.tempoBpm} BPM'),
    if (custom?.tempoBpm != null) ('Tempo', '${custom!.tempoBpm} BPM'),
    if (ver?.metre != null && ver!.metre!.isNotEmpty) ('Metre', ver.metre!),
    if (ver?.strummingPattern != null && ver!.strummingPattern!.isNotEmpty)
      ('Strumming', ver.strummingPattern!),
    if (ver?.capo != null) ('Capo', 'Fret ${ver!.capo}'),
    if (song?.author != null && song!.author!.isNotEmpty)
      ('Author', song.author!),
    if (song?.comment != null && song!.comment!.isNotEmpty)
      ('Comment', song.comment!),
    if (custom?.comment != null && custom!.comment!.isNotEmpty)
      ('Comment', custom.comment!),
    if (item.tags.isNotEmpty) ('Tags', item.tags.join(', ')),
    if (item.hasTabs) ('Tabs', 'Includes guitar tabs'),
  ];

  await showDialog<void>(
    context: context,
    builder: (dialogContext) {
      return AlertDialog(
        scrollable: true,
        title: const Text('Song details'),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (label, value) in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 96,
                      child: Text(
                        label,
                        style: Theme.of(dialogContext).textTheme.labelMedium
                            ?.copyWith(
                              color: Theme.of(
                                dialogContext,
                              ).colorScheme.onSurfaceVariant,
                            ),
                      ),
                    ),
                    Expanded(child: Text(value)),
                  ],
                ),
              ),
          ],
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
        ],
      );
    },
  );
}
