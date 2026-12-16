import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../core/models/models.dart';
import '../../l10n/app_strings.dart';
import '../../platform/platform_bridge.dart';
import '../admin/admin_screen.dart';
import '../admin/admin_service.dart';
import '../shares/share_screens.dart';
import 'catalog_search_engine.dart';
import 'library_controller.dart';

String songPreviewPath(
  SongRef ref, {
  String? playlistId,
  int? playlistIndex,
}) {
  final kind = ref.isCustom ? 'custom' : 'public';
  final base = '${AppRoutes.song}/$kind/${Uri.encodeComponent(ref.songId)}';
  if (playlistId != null && playlistId.isNotEmpty) {
    final params = <String, String>{
      'playlist': playlistId,
      if (playlistIndex != null) 'index': '$playlistIndex',
    };
    return Uri(path: base, queryParameters: params).toString();
  }
  return base;
}

Future<void> openSong(
  BuildContext context,
  WidgetRef ref,
  SongRef songRef, {
  String? playlistId,
  int? playlistIndex,
}) async {
  unawaited(ref.read(libraryControllerProvider.notifier).recordSongOpen(songRef));
  if (context.mounted) {
    await context.push(
      songPreviewPath(
        songRef,
        playlistId: playlistId,
        playlistIndex: playlistIndex,
      ),
    );
  }
}

Future<void> openRandomSong(BuildContext context, WidgetRef ref) async {
  final picked = ref.read(libraryControllerProvider.notifier).pickRandomSong();
  if (picked == null) {
    if (context.mounted) {
      final s = AppStrings.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            s.t(
              'No songs match your current filters.',
              'Żadna piosenka nie pasuje do bieżących filtrów.',
            ),
          ),
        ),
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
    final s = AppStrings.of(context);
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
            tooltip: s.t('Song options', 'Opcje piosenki'),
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
    final s = AppStrings.of(context);
    final textParts = <String>[
      if (item.artistDisplay.isNotEmpty) item.artistDisplay,
      if (item.languages.isNotEmpty) item.languages.join('/').toUpperCase(),
    ];
    final primaryKey = item.primaryKey;
    final hasValidKey =
        primaryKey != null &&
        primaryKey.isNotEmpty &&
        RegExp(r'^[A-Za-z]').hasMatch(primaryKey);
    final badges = <String>[
      if (hasValidKey) s.t('Key $primaryKey', 'Tonacja $primaryKey'),
      if (item.tempoBpm != null && item.tempoBpm! > 0) '${item.tempoBpm} BPM',
      if (item.capo != null && item.capo! > 0)
        s.t('Capo ${item.capo}', 'Kapo ${item.capo}'),
      if (item.hasTabs) 'TAB',
      if (item.isCustom) s.t('My song', 'Własna'),
    ];
    if (textParts.isEmpty && badges.isEmpty) return null;

    final colorScheme = Theme.of(context).colorScheme;
    final badgeStyle = Theme.of(context).textTheme.labelSmall?.copyWith(
      color: colorScheme.onSurfaceVariant,
      fontSize: 10,
      height: 1.1,
    );

    if (badges.isEmpty) {
      return Text(
        textParts.join(' · '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (textParts.isNotEmpty)
          Text(
            textParts.join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        Padding(
          padding: EdgeInsets.only(top: textParts.isNotEmpty ? 3 : 0),
          child: Wrap(
            spacing: 4,
            runSpacing: 2,
            children: [
              for (final badge in badges)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 1.5,
                  ),
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(badge, style: badgeStyle),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

Future<void> showLanguageFilterSheet(
  BuildContext context,
  WidgetRef ref,
) async {
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) {
      return Consumer(
        builder: (context, ref, _) {
          final s = AppStrings.of(context);
          final library = ref.watch(libraryControllerProvider);
          final languages = CatalogSearchEngine.extractAvailableLanguages(
            library.allItems,
          );
          final excluded = library.excludedLanguages;

          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          s.t('Filter by language', 'Filtruj według języka'),
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      if (excluded.isNotEmpty)
                        TextButton(
                          onPressed: () => unawaited(
                            ref
                                .read(libraryControllerProvider.notifier)
                                .updateSettings(
                                  library.settings.copyWith(
                                    excludedLanguages: const [],
                                  ),
                                ),
                          ),
                          child: Text(s.t('Show all', 'Pokaż wszystkie')),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (languages.isEmpty)
                    Text(
                      s.t(
                        'No language metadata available.',
                        'Brak informacji o językach.',
                      ),
                    )
                  else
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final code in languages)
                          FilterChip(
                            label: Text(code.toUpperCase()),
                            selected: !excluded.contains(code),
                            onSelected: (_) => unawaited(
                              ref
                                  .read(libraryControllerProvider.notifier)
                                  .toggleLanguageExclusion(code),
                            ),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

Future<void> showSongContextMenu(
  BuildContext context,
  WidgetRef ref,
  SongListItem item,
) async {
  final library = ref.read(libraryControllerProvider);
  final isFav = library.isFavourite(item.ref);
  final isAdmin = ref.read(adminAuthProvider).isSignedIn;

  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) {
      final s = AppStrings.of(sheetContext);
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
              title: Text(s.openLabel),
              onTap: () {
                Navigator.of(sheetContext).pop();
                unawaited(openSong(context, ref, item.ref));
              },
            ),
            ListTile(
              leading: Icon(isFav ? Icons.star : Icons.star_outline),
              title: Text(
                isFav
                    ? s.t('Remove from favourites', 'Usuń z ulubionych')
                    : s.t('Add to favourites', 'Dodaj do ulubionych'),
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
              title: Text(s.t('Add to playlist', 'Dodaj do playlisty')),
              onTap: () {
                Navigator.of(sheetContext).pop();
                unawaited(showAddToPlaylistDialog(context, ref, item.ref));
              },
            ),
            if (item.customSong != null)
              ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: Text(s.t('Edit song', 'Edytuj piosenkę')),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  unawaited(
                    context.push(
                      '${AppRoutes.editor}/${Uri.encodeComponent(item.customSong!.id)}',
                    ),
                  );
                },
              ),
            if (item.publicSong != null)
              ListTile(
                leading: const Icon(Icons.copy_outlined),
                title: Text(
                  s.t('Save a personal copy', 'Zapisz własną kopię'),
                ),
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  await ref
                      .read(libraryControllerProvider.notifier)
                      .copyPublicSongToCustom(item.publicSong!);
                  if (context.mounted) {
                    final ctxStrings = AppStrings.of(context);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          ctxStrings.t(
                            'Saved "${item.title}" to My Songs',
                            'Zapisano "${item.title}" we Własnych',
                          ),
                        ),
                      ),
                    );
                  }
                },
              ),
            ListTile(
              leading: const Icon(Icons.share_outlined),
              title: Text(s.t('Share link', 'Udostępnij link')),
              onTap: () {
                Navigator.of(sheetContext).pop();
                unawaited(showShareSongDialog(context, ref, item));
              },
            ),
            ListTile(
              leading: const Icon(Icons.info_outline),
              title: Text(s.t('Song info', 'Informacje o piosence')),
              onTap: () {
                Navigator.of(sheetContext).pop();
                unawaited(showSongDetailsDialog(context, item));
              },
            ),
            if (isAdmin && item.publicSong != null)
              ListTile(
                leading: const Icon(Icons.admin_panel_settings_outlined),
                title: Text(
                  s.t(
                    'Admin: Edit catalog song',
                    'Admin: Edytuj piosenkę w katalogu',
                  ),
                ),
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  final changed = await showAdminEditSongDialog(
                    context,
                    item.publicSong!,
                  );
                  if (changed == true) {
                    unawaited(
                      ref
                          .read(libraryControllerProvider.notifier)
                          .syncCatalog(silent: true),
                    );
                  }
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
          final s = AppStrings.of(context);
          final playlists = ref.watch(libraryControllerProvider).playlists;
          return AlertDialog(
            scrollable: true,
            title: Text(s.t('Add to playlist', 'Dodaj do playlisty')),
            content: playlists.isEmpty
                ? Text(
                    s.t(
                      'No playlists yet. Create one below.',
                      'Nie masz jeszcze playlist. Utwórz nową poniżej.',
                    ),
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final pl in playlists)
                        CheckboxListTile(
                          value: pl.songs.any(
                            (song) => song.storageKey == songRef.storageKey,
                          ),
                          title: Text(pl.name),
                          subtitle: Text(_formatSongCount(s, pl.songs.length)),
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
                    title: s.t('New playlist', 'Nowa playlista'),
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
                child: Text(s.t('New playlist', 'Nowa playlista')),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: Text(s.doneLabel),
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
}) {
  return showDialog<String>(
    context: context,
    builder: (dialogContext) => _PlaylistNameDialog(
      title: title,
      initialValue: initialValue,
    ),
  );
}

class _PlaylistNameDialog extends StatefulWidget {
  const _PlaylistNameDialog({
    required this.title,
    required this.initialValue,
  });

  final String title;
  final String initialValue;

  @override
  State<_PlaylistNameDialog> createState() => _PlaylistNameDialogState();
}

class _PlaylistNameDialogState extends State<_PlaylistNameDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: InputDecoration(
          labelText: s.t('Playlist name', 'Nazwa playlisty'),
          border: const OutlineInputBorder(),
        ),
        onSubmitted: (val) => Navigator.of(context).pop(val),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(s.cancelLabel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: Text(s.saveLabel),
        ),
      ],
    );
  }
}

Future<void> showSongDetailsDialog(
  BuildContext context,
  SongListItem item,
) async {
  final s = AppStrings.of(context);
  final song = item.publicSong;
  final custom = item.customSong;
  final ver = song?.defaultVersion;

  final rows = <(String, String)>[
    (s.t('Title', 'Tytuł'), item.title),
    if (item.artistDisplay.isNotEmpty)
      (s.t('Artists', 'Artyści'), item.artistDisplay),
    (
      s.t('Source', 'Źródło'),
      item.isCustom
          ? s.t('My Song (Custom)', 'Własna piosenka')
          : s.t('Official Catalog', 'Oficjalny katalog'),
    ),
    if (song?.rank != null)
      (s.t('Rank', 'Ranking'), song!.rank!.toStringAsFixed(2)),
    if (song != null && song.versions.length > 1)
      (
        s.t('Versions', 'Wersje'),
        s.t(
          '${song.versions.length} arrangements',
          _formatPolishVersions(song.versions.length),
        ),
      ),
    if (item.languages.isNotEmpty)
      (s.t('Languages', 'Języki'), item.languages.join(', ').toUpperCase()),
    if (ver?.key != null && ver!.key!.isNotEmpty)
      (s.t('Key', 'Tonacja'), ver.key!),
    if (custom?.key != null && custom!.key!.isNotEmpty)
      (s.t('Key', 'Tonacja'), custom.key!),
    if (ver?.tempoBpm != null)
      (s.t('Tempo', 'Tempo'), '${ver!.tempoBpm} BPM'),
    if (custom?.tempoBpm != null)
      (s.t('Tempo', 'Tempo'), '${custom!.tempoBpm} BPM'),
    if (ver?.metre != null && ver!.metre!.isNotEmpty)
      (s.t('Metre', 'Metrum'), ver.metre!),
    if (ver?.strummingPattern != null && ver!.strummingPattern!.isNotEmpty)
      (s.t('Strumming', 'Bicie'), ver.strummingPattern!),
    if (ver?.capo != null)
      (
        s.t('Capo', 'Kapodaster'),
        s.t('Fret ${ver!.capo}', 'Próg ${ver.capo}'),
      ),
    if (song?.author != null && song!.author!.isNotEmpty)
      (s.t('Author', 'Autor'), song.author!),
    if (song?.comment != null && song!.comment!.isNotEmpty)
      (s.t('Comment', 'Komentarz'), song.comment!),
    if (custom?.comment != null && custom!.comment!.isNotEmpty)
      (s.t('Comment', 'Komentarz'), custom.comment!),
    if (item.tags.isNotEmpty) (s.t('Tags', 'Tagi'), item.tags.join(', ')),
    if (item.hasTabs)
      (
        s.t('Tabs', 'Tabulatury'),
        s.t('Includes guitar tabs', 'Zawiera tabulatury gitarowe'),
      ),
  ];

  await showDialog<void>(
    context: context,
    builder: (dialogContext) {
      return Consumer(
        builder: (context, ref, _) {
          final ytQuery = Uri.encodeQueryComponent(
            '${item.artistDisplay} ${item.title}'.trim(),
          );
          final ytUrl = 'https://www.youtube.com/results?search_query=$ytQuery';
          return AlertDialog(
            scrollable: true,
            title: Text(s.t('Song info', 'Informacje o piosence')),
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
              TextButton.icon(
                onPressed: () {
                  unawaited(
                    ref.read(platformBridgeProvider).openExternalUrl(ytUrl),
                  );
                },
                icon: const Icon(Icons.play_circle_outline, size: 18),
                label: const Text('YouTube'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: Text(s.closeLabel),
              ),
            ],
          );
        },
      );
    },
  );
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

String _formatPolishVersions(int count) {
  if (count == 1) return '1 wersja';
  final mod10 = count % 10;
  final mod100 = count % 100;
  if (mod10 >= 2 && mod10 <= 4 && (mod100 < 12 || mod100 > 14)) {
    return '$count wersje';
  }
  return '$count wersji';
}
