import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../core/models/models.dart';
import '../../l10n/app_strings.dart';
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
  final params = <String, String>{
    if (playlistId != null && playlistId.isNotEmpty) 'playlist': playlistId,
    if (playlistId != null && playlistId.isNotEmpty && playlistIndex != null)
      'index': '$playlistIndex',
  };
  final uri = Uri(
    pathSegments: <String>['song', kind, ref.songId],
    queryParameters: params.isEmpty ? null : params,
  );
  return '/${uri.toString()}';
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

class EmptyStateView extends StatelessWidget {
  const EmptyStateView({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.actionLabel,
    this.actionIcon,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String? actionLabel;
  final IconData? actionIcon;
  final VoidCallback? onAction;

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
            Text(
              title,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 16),
              if (actionIcon != null)
                FilledButton.tonalIcon(
                  onPressed: onAction,
                  icon: Icon(actionIcon, size: 18),
                  label: Text(actionLabel!),
                )
              else
                FilledButton.tonal(
                  onPressed: onAction,
                  child: Text(actionLabel!),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class SongListTile extends ConsumerWidget {
  const SongListTile({
    super.key,
    required this.item,
    this.leading,
    this.trailingMeta,
    this.showUnstarUndo = true,
    this.onTap,
  });

  final SongListItem item;
  final Widget? leading;
  final String? trailingMeta;
  final bool showUnstarUndo;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = AppStrings.of(context);
    final isFav = ref.watch(
      libraryControllerProvider.select((state) => state.isFavourite(item.ref)),
    );
    final colorScheme = Theme.of(context).colorScheme;

    return ListTile(
      leading:
          leading ??
          Icon(
            item.isCustom ? Icons.edit_note : Icons.music_note_outlined,
            color: colorScheme.primary,
          ),
      title: Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: _buildSubtitle(context),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (trailingMeta != null && trailingMeta!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Text(
                trailingMeta!,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          IconButton(
            tooltip: isFav
                ? s.t('Remove from favourites', 'Usuń z ulubionych')
                : s.t('Add to favourites', 'Dodaj do ulubionych'),
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            padding: EdgeInsets.zero,
            icon: Icon(
              isFav ? Icons.star : Icons.star_border,
              size: 20,
              color: isFav
                  ? colorScheme.primary
                  : colorScheme.onSurfaceVariant.withValues(alpha: 0.45),
            ),
            onPressed: () {
              final notifier = ref.read(libraryControllerProvider.notifier);
              final wasFav = isFav;
              unawaited(notifier.toggleFavourite(item.ref));
              if (wasFav && showUnstarUndo) {
                ScaffoldMessenger.of(context)
                  ..clearSnackBars()
                  ..showSnackBar(
                    SnackBar(
                      content: Text(
                        s.t(
                          'Removed "${item.title}" from favourites',
                          'Usunięto "${item.title}" z ulubionych',
                        ),
                      ),
                      action: SnackBarAction(
                        label: s.t('Undo', 'Cofnij'),
                        onPressed: () =>
                            unawaited(notifier.toggleFavourite(item.ref)),
                      ),
                    ),
                  );
              }
            },
          ),
          IconButton(
            tooltip: s.t('Song options', 'Opcje piosenki'),
            visualDensity: VisualDensity.compact,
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
    final artistText = item.artistDisplay;
    final badges = <String>[
      if (item.tempoBpm != null && item.tempoBpm! > 0) '${item.tempoBpm} BPM',
      if (item.hasTabs) 'TAB',
      if (item.isCustom) s.t('My song', 'Własna'),
    ];
    if (artistText.isEmpty && badges.isEmpty) return null;

    final colorScheme = Theme.of(context).colorScheme;
    final badgeStyle = Theme.of(context).textTheme.labelSmall?.copyWith(
      color: colorScheme.onSurfaceVariant,
      fontSize: 10,
      height: 1.1,
    );

    if (badges.isEmpty) {
      return Text(
        artistText,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (artistText.isNotEmpty)
          Text(
            artistText,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        Padding(
          padding: EdgeInsets.only(top: artistText.isNotEmpty ? 3 : 0),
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

String formatLanguageDisplayName(AppStrings s, String code) {
  final lower = code.trim().toLowerCase();
  final upper = lower.toUpperCase();
  final name = switch (lower) {
    'pl' => s.t('Polish', 'Polski'),
    'en' => s.t('English', 'Angielski'),
    'de' => s.t('German', 'Niemiecki'),
    'es' => s.t('Spanish', 'Hiszpański'),
    'fr' => s.t('French', 'Francuski'),
    'it' => s.t('Italian', 'Włoski'),
    'pt' => s.t('Portuguese', 'Portugalski'),
    'ru' => s.t('Russian', 'Rosyjski'),
    'uk' => s.t('Ukrainian', 'Ukraiński'),
    'cs' => s.t('Czech', 'Czeski'),
    'sk' => s.t('Slovak', 'Słowacki'),
    'hr' => s.t('Croatian', 'Chorwacki'),
    'nl' => s.t('Dutch', 'Holenderski'),
    'sv' => s.t('Swedish', 'Szwedzki'),
    'no' || 'nb' || 'nn' => s.t('Norwegian', 'Norweski'),
    'da' => s.t('Danish', 'Duński'),
    'fi' => s.t('Finnish', 'Fiński'),
    'hu' => s.t('Hungarian', 'Węgierski'),
    'ro' => s.t('Romanian', 'Rumuński'),
    'ja' => s.t('Japanese', 'Japoński'),
    'ko' => s.t('Korean', 'Koreański'),
    'zh' => s.t('Chinese', 'Chiński'),
    'la' => s.t('Latin', 'Łacina'),
    'el' => s.t('Greek', 'Grecki'),
    'tr' => s.t('Turkish', 'Turecki'),
    _ => null,
  };
  return name == null ? upper : '$name ($upper)';
}

Future<void> showLanguageFilterSheet(
  BuildContext context,
  WidgetRef ref,
) async {
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) {
      return Consumer(
        builder: (context, ref, _) {
          final s = AppStrings.of(context);
          final library = ref.watch(libraryControllerProvider);
          final languages = CatalogSearchEngine.extractAvailableLanguages(
            library.allItems,
          );
          final counts = <String, int>{};
          for (final item in library.allItems) {
            for (final lang in item.languages.toSet()) {
              counts[lang] = (counts[lang] ?? 0) + 1;
            }
          }
          final excluded = library.excludedLanguages;

          return SafeArea(
            child: SingleChildScrollView(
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
                            label: Text(
                              '${formatLanguageDisplayName(s, code)} · ${counts[code] ?? 0}',
                            ),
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

Future<CustomSong> savePersonalCopyAndNotify(
  BuildContext context,
  WidgetRef ref,
  Song song,
) async {
  final copied = await ref
      .read(libraryControllerProvider.notifier)
      .copyPublicSongToCustom(song);
  if (context.mounted) {
    final s = AppStrings.of(context);
    final router = GoRouter.of(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          s.t(
            'Saved "${song.title}" to My Songs',
            'Zapisano "${song.title}" we Własnych',
          ),
        ),
        action: SnackBarAction(
          label: s.t('Edit', 'Edytuj'),
          onPressed: () {
            unawaited(
              router.push(
                '${AppRoutes.editor}/${Uri.encodeComponent(copied.id)}',
              ),
            );
          },
        ),
      ),
    );
  }
  return copied;
}

Future<void> showSongContextMenu(
  BuildContext context,
  WidgetRef ref,
  SongListItem item,
) async {
  final libraryNotifier = ref.read(libraryControllerProvider.notifier);
  final library = ref.read(libraryControllerProvider);
  final isFav = library.isFavourite(item.ref);
  final isAdmin = ref.read(adminAuthProvider).isSignedIn;

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) {
      final s = AppStrings.of(sheetContext);
      return SafeArea(
        child: SingleChildScrollView(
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
                leading: Icon(isFav ? Icons.star : Icons.star_outline),
                title: Text(
                  isFav
                      ? s.t('Remove from favourites', 'Usuń z ulubionych')
                      : s.t('Add to favourites', 'Dodaj do ulubionych'),
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  unawaited(libraryNotifier.toggleFavourite(item.ref));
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
                    await savePersonalCopyAndNotify(
                      context,
                      ref,
                      item.publicSong!,
                    );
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
                      unawaited(libraryNotifier.syncCatalog(silent: true));
                    }
                  },
                ),
            ],
          ),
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
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: _controller,
      builder: (context, value, _) {
        final canSave = value.text.trim().isNotEmpty;
        return AlertDialog(
          title: Text(widget.title),
          content: TextField(
            controller: _controller,
            autofocus: true,
            decoration: InputDecoration(
              labelText: s.t('Playlist name', 'Nazwa playlisty'),
              border: const OutlineInputBorder(),
            ),
            onSubmitted: (val) {
              if (val.trim().isNotEmpty) {
                Navigator.of(context).pop(val.trim());
              }
            },
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(s.cancelLabel),
            ),
            FilledButton(
              onPressed: canSave
                  ? () => Navigator.of(context).pop(_controller.text.trim())
                  : null,
              child: Text(s.saveLabel),
            ),
          ],
        );
      },
    );
  }
}

Future<void> showSongDetailsDialog(
  BuildContext context,
  SongListItem item, {
  SongVersion? activeVersion,
  String? detectedKey,
  SongTweak? userPreferences,
}) async {
  final s = AppStrings.of(context);
  final song = item.publicSong;
  final custom = item.customSong;
  final ver = activeVersion ?? song?.defaultVersion;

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
    if (detectedKey != null && detectedKey.trim().isNotEmpty)
      (s.t('Detected key', 'Wykryta tonacja'), detectedKey.trim()),
    if (ver?.tempoBpm != null)
      (s.t('Tempo', 'Tempo'), '${ver!.tempoBpm} BPM'),
    if (custom?.tempoBpm != null)
      (s.t('Tempo', 'Tempo'), '${custom!.tempoBpm} BPM'),
    if (ver?.metre != null && ver!.metre!.isNotEmpty)
      (s.t('Metre', 'Metrum'), ver.metre!),
    if (custom?.metre != null && custom!.metre!.isNotEmpty)
      (s.t('Metre', 'Metrum'), custom.metre!),
    if (ver?.strummingPattern != null && ver!.strummingPattern!.isNotEmpty)
      (s.t('Strumming', 'Bicie'), ver.strummingPattern!),
    if (custom?.strummingPattern != null && custom!.strummingPattern!.isNotEmpty)
      (s.t('Strumming', 'Bicie'), custom.strummingPattern!),
    if (userPreferences != null && !userPreferences.isDefault) ...[
      if (userPreferences.transposition != 0)
        (
          s.t('Transposition', 'Transpozycja'),
          userPreferences.transposition > 0
              ? '+${userPreferences.transposition}'
              : '${userPreferences.transposition}',
        ),
      if (userPreferences.capo != null && userPreferences.capo! > 0)
        (
          s.t('Capo', 'Kapodaster'),
          s.t('Fret ${userPreferences.capo}', 'Próg ${userPreferences.capo}'),
        ),
      if (userPreferences.autoscrollSpeed != null)
        (
          s.t('Autoscroll speed', 'Prędkość przewijania'),
          '${userPreferences.autoscrollSpeed!.toStringAsFixed(2)} /s',
        ),
    ],
    if (song?.author != null && song!.author!.isNotEmpty)
      (s.t('Author', 'Autor'), song.author!),
    if (custom?.author != null && custom!.author!.isNotEmpty)
      (s.t('Author', 'Autor'), custom.author!),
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
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(s.closeLabel),
          ),
        ],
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
