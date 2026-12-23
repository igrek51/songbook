import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../app/router.dart';
import '../../core/models/models.dart';
import '../../l10n/app_strings.dart';
import '../account/account_screens.dart';
import '../admin/admin_screen.dart';
import '../admin/admin_service.dart';
import '../editor/song_editor_screen.dart';
import '../shares/sb1_share_codec.dart';
import '../shares/share_screens.dart';
import 'catalog_screens.dart';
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

Future<void> openRandomSong(
  BuildContext context,
  WidgetRef ref, {
  String? playlistId,
  SongRef? exclude,
}) async {
  final uri = ref.read(appRouterProvider).routerDelegate.currentConfiguration.uri;
  final isOnSongPreview =
      uri.pathSegments.length >= 3 && uri.pathSegments[0] == 'song';
  final activePlaylistId =
      playlistId ??
      (isOnSongPreview ? uri.queryParameters['playlist'] : null);
  final activeExclude =
      exclude ??
      (isOnSongPreview
          ? SongRef(
              songId: uri.pathSegments[2],
              isCustom: uri.pathSegments[1] == 'custom',
            )
          : null);

  final picked = ref
      .read(libraryControllerProvider.notifier)
      .pickRandomSongWithContext(
        exclude: activeExclude,
        playlistId: activePlaylistId,
      );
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
  if (isOnSongPreview && context.mounted) {
    unawaited(
      ref.read(libraryControllerProvider.notifier).recordSongOpen(picked.item.ref),
    );
    context.pushReplacement(
      songPreviewPath(
        picked.item.ref,
        playlistId: picked.playlistId,
        playlistIndex: picked.playlistIndex,
      ),
    );
    return;
  }
  await openSong(
    context,
    ref,
    picked.item.ref,
    playlistId: picked.playlistId,
    playlistIndex: picked.playlistIndex,
  );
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
    this.secondaryActionLabel,
    this.secondaryActionIcon,
    this.onSecondaryAction,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String? actionLabel;
  final IconData? actionIcon;
  final VoidCallback? onAction;
  final String? secondaryActionLabel;
  final IconData? secondaryActionIcon;
  final VoidCallback? onSecondaryAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasPrimary = actionLabel != null && onAction != null;
    final hasSecondary =
        secondaryActionLabel != null && onSecondaryAction != null;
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
            if (hasPrimary || hasSecondary) ...[
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  if (hasPrimary)
                    actionIcon != null
                        ? FilledButton.tonalIcon(
                            onPressed: onAction,
                            icon: Icon(actionIcon, size: 18),
                            label: Text(actionLabel!),
                          )
                        : FilledButton.tonal(
                            onPressed: onAction,
                            child: Text(actionLabel!),
                          ),
                  if (hasSecondary)
                    secondaryActionIcon != null
                        ? OutlinedButton.icon(
                            onPressed: onSecondaryAction,
                            icon: Icon(secondaryActionIcon, size: 18),
                            label: Text(secondaryActionLabel!),
                          )
                        : OutlinedButton(
                            onPressed: onSecondaryAction,
                            child: Text(secondaryActionLabel!),
                          ),
                ],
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
    this.onTap,
  });

  final SongListItem item;
  final Widget? leading;
  final String? trailingMeta;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = AppStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;

    return ListTile(
      contentPadding: const EdgeInsets.only(left: 10, right: 4),
      horizontalTitleGap: 8,
      minLeadingWidth: 22,
      minVerticalPadding: 9,
      leading:
          leading ??
          Icon(
            item.isCustom ? Icons.edit_note : Icons.music_note_outlined,
            size: 22,
            color: colorScheme.primary,
          ),
      title: Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: _buildSubtitle(context),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (trailingMeta != null && trailingMeta!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(right: 2),
              child: Text(
                trailingMeta!,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          IconButton(
            tooltip: s.t('Song options', 'Opcje piosenki'),
            padding: const EdgeInsets.all(10),
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            icon: const Icon(Icons.more_vert, size: 22),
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
                  const SizedBox(height: 4),
                  Text(
                    s.t(
                      'Applied across Top, Search, Artists, Latest, and Random.',
                      'Działa w Top, Szukaj, Artystach, Najnowszych i Losowej.',
                    ),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 10),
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

Future<CustomSong> saveEphemeralCopyAndNotify(
  BuildContext context,
  WidgetRef ref,
  CustomSong ephemeral,
) async {
  final now = DateTime.now().millisecondsSinceEpoch;
  final copied = ephemeral.copyWith(
    id: const Uuid().v4().replaceAll('-', ''),
    createTimeMs: now,
    updateTimeMs: now,
  );
  await ref
      .read(libraryControllerProvider.notifier)
      .saveCustomSong(copied, recordHistorySnapshot: false);
  if (context.mounted) {
    final s = AppStrings.of(context);
    final router = GoRouter.of(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          s.t(
            'Saved "${copied.title}" to My Songs',
            'Zapisano "${copied.title}" we Własnych',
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

Future<void> confirmDeleteCustomSong(
  BuildContext context,
  WidgetRef ref,
  CustomSong song,
) async {
  final s = AppStrings.of(context);
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(
        s.t('Delete "${song.title}"?', 'Usunąć "${song.title}"?'),
      ),
      content: Text(
        s.t(
          '"${song.title}" will be permanently removed from My Songs.',
          '"${song.title}" zostanie trwale usunięta z Własnych.',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(s.cancelLabel),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(dialogContext).colorScheme.error,
            foregroundColor: Theme.of(dialogContext).colorScheme.onError,
          ),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(s.deleteLabel),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;
  await ref.read(libraryControllerProvider.notifier).deleteCustomSong(song.id);
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        s.t('Deleted "${song.title}"', 'Usunięto "${song.title}"'),
      ),
    ),
  );
}

Future<void> showSongContextMenu(
  BuildContext context,
  WidgetRef ref,
  SongListItem item, {
  VoidCallback? onRemoveFromPlaylist,
  VoidCallback? onMoveToFolder,
  VoidCallback? onExportTxt,
  VoidCallback? onCopyTxt,
}) async {
  final libraryNotifier = ref.read(libraryControllerProvider.notifier);
  final isAdmin = ref.read(adminAuthProvider).isSignedIn;
  final custom = item.customSong;

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) {
      final s = AppStrings.of(sheetContext);
      final errorColor = Theme.of(sheetContext).colorScheme.error;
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
              if (onRemoveFromPlaylist != null)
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
                    onRemoveFromPlaylist();
                  },
                ),
              ListTile(
                leading: const Icon(Icons.queue_music_outlined),
                title: Text(
                  s.t('Manage playlists', 'Zarządzaj playlistami'),
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  unawaited(showManagePlaylistsSheet(context, ref, item.ref));
                },
              ),
              if (custom != null)
                ListTile(
                  leading: const Icon(Icons.edit_outlined),
                  title: Text(s.t('Edit song', 'Edytuj piosenkę')),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    unawaited(
                      context.push(
                        '${AppRoutes.editor}/${Uri.encodeComponent(custom.id)}',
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
              if (custom != null)
                ListTile(
                  leading: const Icon(Icons.history),
                  title: Text(
                    s.t(
                      'Version history (${custom.versionHistory.length})',
                      'Historia wersji (${custom.versionHistory.length})',
                    ),
                  ),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    unawaited(showVersionHistorySheet(context, ref, custom));
                  },
                ),
              if (custom != null && onMoveToFolder != null)
                ListTile(
                  leading: const Icon(Icons.drive_file_move_outlined),
                  title: Text(s.t('Move to folder', 'Przenieś do folderu')),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    onMoveToFolder();
                  },
                ),
              if (custom != null)
                ListTile(
                  leading: const Icon(Icons.publish_outlined),
                  title: Text(
                    custom.originalSongId != null
                        ? s.t(
                            'Propose improvement to catalog',
                            'Zaproponuj poprawkę do katalogu',
                          )
                        : s.t('Propose to catalog', 'Zaproponuj do katalogu'),
                  ),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    unawaited(showProposeSongDialog(context, ref, custom));
                  },
                ),
              if (custom != null && onExportTxt != null)
                ListTile(
                  leading: const Icon(Icons.ios_share_outlined),
                  title: Text(
                    s.t('Export as .txt file', 'Eksportuj jako plik .txt'),
                  ),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    onExportTxt();
                  },
                ),
              if (custom != null && onCopyTxt != null)
                ListTile(
                  leading: const Icon(Icons.copy_outlined),
                  title: Text(
                    s.t(
                      'Copy as .txt (with metadata)',
                      'Kopiuj jako .txt (z metadanymi)',
                    ),
                  ),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    onCopyTxt();
                  },
                ),
              if (isAdmin && item.publicSong != null)
                ListTile(
                  leading: const Icon(Icons.admin_panel_settings_outlined),
                  title: Text(
                    s.t(
                      '[Admin] Edit official song',
                      '[Admin] Edytuj oficjalną piosenkę',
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
              if (custom != null)
                ListTile(
                  leading: Icon(Icons.delete_outline, color: errorColor),
                  title: Text(
                    s.deleteLabel,
                    style: TextStyle(color: errorColor),
                  ),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    unawaited(confirmDeleteCustomSong(context, ref, custom));
                  },
                ),
            ],
          ),
        ),
      );
    },
  );
}

Future<void> showManagePlaylistsSheet(
  BuildContext context,
  WidgetRef ref,
  SongRef songRef,
) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) {
      return Consumer(
        builder: (context, ref, _) {
          final s = AppStrings.of(context);
          final library = ref.watch(libraryControllerProvider);
          final notifier = ref.read(libraryControllerProvider.notifier);
          final colorScheme = Theme.of(context).colorScheme;
          final resolved = library.resolveRef(songRef);
          final isFav = library.isFavourite(songRef);
          final playlists = library.playlists;

          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.78,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 12, 10),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                s.t(
                                  'Manage playlists',
                                  'Zarządzaj playlistami',
                                ),
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              if (resolved != null)
                                Text(
                                  resolved.artistDisplay.isNotEmpty
                                      ? '${resolved.title} · ${resolved.artistDisplay}'
                                      : resolved.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.bodySmall
                                      ?.copyWith(
                                        color: colorScheme.onSurfaceVariant,
                                      ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.tonalIcon(
                          onPressed: () async {
                            final name = await showPlaylistNameDialog(
                              context,
                              title: s.t('New playlist', 'Nowa playlista'),
                            );
                            if (name != null && name.trim().isNotEmpty) {
                              final created = await notifier.createPlaylist(
                                name,
                              );
                              await notifier.toggleSongInPlaylist(
                                created.id,
                                songRef,
                              );
                            }
                          },
                          icon: const Icon(Icons.add, size: 18),
                          label: Text(s.t('New playlist', 'Nowa playlista')),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        CheckboxListTile(
                          key: const ValueKey<String>(
                            'manage-playlists-favourites',
                          ),
                          secondary: Icon(
                            isFav ? Icons.star : Icons.star_outline,
                            color: colorScheme.primary,
                          ),
                          value: isFav,
                          title: Text(s.drawerFavourites),
                          subtitle: Text(
                            '${_formatSongCount(s, library.favourites.length)} · '
                            '${s.t('Automatic playlist', 'Automatyczna playlista')}',
                          ),
                          onChanged: (_) =>
                              unawaited(notifier.toggleFavourite(songRef)),
                        ),
                        const Divider(height: 1),
                        if (playlists.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 16,
                            ),
                            child: Text(
                              s.t(
                                'No custom playlists yet. Create one above to organize your setlists.',
                                'Nie masz jeszcze własnych playlist. Utwórz nową powyżej, aby uporządkować utwory.',
                              ),
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                            ),
                          )
                        else
                          for (final pl in playlists)
                            CheckboxListTile(
                              key: ValueKey<String>(
                                'manage-playlists-${pl.id}',
                              ),
                              secondary: Icon(
                                Icons.queue_music,
                                color: colorScheme.primary,
                              ),
                              value: pl.songs.any(
                                (song) => song.storageKey == songRef.storageKey,
                              ),
                              title: Text(
                                pl.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(
                                _formatSongCount(s, pl.songs.length),
                              ),
                              onChanged: (_) => unawaited(
                                notifier.toggleSongInPlaylist(pl.id, songRef),
                              ),
                            ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                    child: FilledButton(
                      onPressed: () => Navigator.of(sheetContext).pop(),
                      child: Text(s.doneLabel),
                    ),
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
  bool isOfficialKey = false,
  SongTweak? userPreferences,
  bool isEphemeral = false,
}) async {
  final s = AppStrings.of(context);
  final song = item.publicSong;
  final custom = item.customSong;
  final ver = activeVersion ?? song?.defaultVersion;
  final officialCapo = ver?.capo ?? song?.capo ?? custom?.capo;
  final artistNames = item.artistNames
      .map((a) => a.trim())
      .where((a) => a.isNotEmpty)
      .toList(growable: false);

  DateTime? lastUpdatedAt;
  if (ver?.updatedAt != null && song?.updatedAt != null) {
    lastUpdatedAt = ver!.updatedAt!.isAfter(song!.updatedAt!)
        ? ver.updatedAt
        : song.updatedAt;
  } else {
    lastUpdatedAt = ver?.updatedAt ?? song?.updatedAt;
  }
  if (lastUpdatedAt == null && custom != null && custom.updateTimeMs > 0) {
    lastUpdatedAt = DateTime.fromMillisecondsSinceEpoch(custom.updateTimeMs);
  }
  if (lastUpdatedAt == null && item.updatedAtMs > 0) {
    lastUpdatedAt = DateTime.fromMillisecondsSinceEpoch(item.updatedAtMs);
  }

  String formatDateTime(DateTime dt) {
    final local = dt.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)} '
        '${two(local.hour)}:${two(local.minute)}';
  }

  final rows = <(String, String, bool)>[
    (
      s.t('Source', 'Źródło'),
      isEphemeral
          ? s.t('Ephemeral', 'Tymczasowa')
          : (item.isCustom
                ? s.t('My Songs (Custom)', 'Moje piosenki (własna)')
                : s.t('Official Catalog', 'Oficjalny katalog')),
      false,
    ),
    if (lastUpdatedAt != null)
      (
        s.t('Last updated', 'Ostatnia aktualizacja'),
        formatDateTime(lastUpdatedAt),
        true,
      ),
    if (song?.rank != null)
      (s.t('Rank', 'Ranking'), song!.rank!.toStringAsFixed(2), false),
    if (song != null && song.versions.length > 1)
      (
        s.t('Versions', 'Wersje'),
        s.t(
          '${song.versions.length} arrangements',
          _formatPolishVersions(song.versions.length),
        ),
        false,
      ),
    if (item.languages.isNotEmpty)
      (
        s.t('Languages', 'Języki'),
        item.languages.join(', ').toUpperCase(),
        false,
      ),
    if (detectedKey != null && detectedKey.trim().isNotEmpty)
      (
        isOfficialKey
            ? s.t('Key', 'Tonacja')
            : s.t('Detected key', 'Wykryta tonacja'),
        detectedKey.trim(),
        false,
      ),
    if (officialCapo != null && officialCapo > 0)
      (
        s.t('Capo (song)', 'Kapodaster (piosenka)'),
        s.t('Fret $officialCapo', 'Próg $officialCapo'),
        false,
      ),
    if (ver?.tempoBpm != null)
      (s.t('Tempo', 'Tempo'), '${ver!.tempoBpm} BPM', false),
    if (custom?.tempoBpm != null)
      (s.t('Tempo', 'Tempo'), '${custom!.tempoBpm} BPM', false),
    if (ver?.metre != null && ver!.metre!.isNotEmpty)
      (s.t('Metre', 'Metrum'), ver.metre!, false),
    if (custom?.metre != null && custom!.metre!.isNotEmpty)
      (s.t('Metre', 'Metrum'), custom.metre!, false),
    if (ver?.strummingPattern != null && ver!.strummingPattern!.isNotEmpty)
      (s.t('Strumming', 'Bicie'), ver.strummingPattern!, false),
    if (custom?.strummingPattern != null && custom!.strummingPattern!.isNotEmpty)
      (s.t('Strumming', 'Bicie'), custom.strummingPattern!, false),
    if (userPreferences != null && !userPreferences.isDefault) ...[
      if (userPreferences.transposition != 0)
        (
          s.t('Transposition', 'Transpozycja'),
          userPreferences.transposition > 0
              ? '+${userPreferences.transposition}'
              : '${userPreferences.transposition}',
          false,
        ),
      if (userPreferences.capo != null)
        (
          s.t('Capo', 'Kapodaster'),
          userPreferences.capo! > 0
              ? s.t(
                  'Fret ${userPreferences.capo}',
                  'Próg ${userPreferences.capo}',
                )
              : s.t('Off', 'Brak'),
          false,
        ),
      if (userPreferences.autoscrollSpeed != null)
        (
          s.t('Autoscroll speed', 'Prędkość przewijania'),
          '${userPreferences.autoscrollSpeed!.toStringAsFixed(2)} /s',
          false,
        ),
    ],
    if (song?.author != null && song!.author!.isNotEmpty)
      (s.t('Author', 'Autor'), song.author!, false),
    if (custom?.author != null && custom!.author!.isNotEmpty)
      (s.t('Author', 'Autor'), custom.author!, false),
    if (song?.comment != null && song!.comment!.isNotEmpty)
      (s.t('Comment', 'Komentarz'), song.comment!, false),
    if (custom?.comment != null && custom!.comment!.isNotEmpty)
      (s.t('Comment', 'Komentarz'), custom.comment!, false),
    if (item.tags.isNotEmpty)
      (s.t('Tags', 'Tagi'), item.tags.join(', '), false),
    if (item.hasTabs)
      (
        s.t('Tabs', 'Tabulatury'),
        s.t('Includes guitar tabs', 'Zawiera tabulatury gitarowe'),
        false,
      ),
  ];

  final songHash = custom != null
      ? Sb1ShareCodec.hashCustomSong(custom)
      : Sb1ShareCodec.hashCustomSongFields(
          title: item.title,
          artist: artistNames.isEmpty ? null : artistNames.join(', '),
          content: ver?.content ?? '',
          chordsNotation: ver?.chordsNotation,
          language:
              ver?.language ??
              (item.languages.isEmpty ? null : item.languages.first),
          metadata: <String, Object?>{
            if (song != null) ...song.metadata,
            if (ver != null) ...ver.metadata,
          },
        );

  await showDialog<void>(
    context: context,
    builder: (dialogContext) {
      return Consumer(
        builder: (consumerContext, ref, _) {
          final theme = Theme.of(consumerContext);
          final colorScheme = theme.colorScheme;
          final labelStyle = theme.textTheme.labelMedium?.copyWith(
            color: colorScheme.onSurfaceVariant,
          );
          final linkStyle = theme.textTheme.bodyMedium?.copyWith(
            color: colorScheme.primary,
            decoration: TextDecoration.underline,
            decorationColor: colorScheme.primary,
            fontWeight: FontWeight.w500,
          );

          void copyWithFeedback(String value, String feedback) {
            unawaited(Clipboard.setData(ClipboardData(text: value)));
            ScaffoldMessenger.of(consumerContext)
              ..hideCurrentSnackBar()
              ..showSnackBar(
                SnackBar(
                  duration: const Duration(seconds: 2),
                  content: Text(feedback),
                ),
              );
          }

          Widget buildCopyButton({
            required Key key,
            required String tooltip,
            required String value,
            required String feedback,
          }) {
            return IconButton(
              key: key,
              tooltip: tooltip,
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.all(4),
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              icon: Icon(
                Icons.copy_outlined,
                size: 16,
                color: colorScheme.onSurfaceVariant,
              ),
              onPressed: () => copyWithFeedback(value, feedback),
            );
          }

          Widget buildRow(
            String label,
            Widget valueChild, {
            Widget? trailing,
          }) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 104,
                    child: Text(label, style: labelStyle),
                  ),
                  const SizedBox(width: 6),
                  Expanded(child: valueChild),
                  if (trailing != null) ...[
                    const SizedBox(width: 4),
                    trailing,
                  ],
                ],
              ),
            );
          }

          final songId = item.ref.songId;

          return AlertDialog(
            scrollable: true,
            title: Text(s.t('Song info', 'Informacje o piosence')),
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                buildRow(
                  s.t('Title', 'Tytuł'),
                  SelectableText(item.title),
                  trailing: buildCopyButton(
                    key: const ValueKey<String>('song_info_copy_title_btn'),
                    tooltip: s.t('Copy title', 'Kopiuj tytuł'),
                    value: item.title,
                    feedback: s.t('Title copied', 'Skopiowano tytuł'),
                  ),
                ),
                if (artistNames.isNotEmpty)
                  buildRow(
                    artistNames.length == 1
                        ? s.t('Artist', 'Artysta')
                        : s.t('Artists', 'Artyści'),
                    SelectionArea(
                      child: Wrap(
                        spacing: 4,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          for (var i = 0; i < artistNames.length; i++)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(4),
                                    onTap: () {
                                      final artist = artistNames[i];
                                      ref
                                          .read(selectedArtistProvider.notifier)
                                          .select(artist);
                                      unawaited(
                                        ref
                                            .read(
                                              libraryControllerProvider
                                                  .notifier,
                                            )
                                            .recordArtistOpen(artist),
                                      );
                                      Navigator.of(dialogContext).pop();
                                      if (context.mounted &&
                                          GoRouterState.of(context).uri.path !=
                                              AppRoutes.artists) {
                                        unawaited(
                                          context.push(AppRoutes.artists),
                                        );
                                      }
                                    },
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 1,
                                        horizontal: 2,
                                      ),
                                      child: Text(
                                        artistNames[i],
                                        style: linkStyle,
                                      ),
                                    ),
                                  ),
                                ),
                                if (i < artistNames.length - 1)
                                  const Text(','),
                              ],
                            ),
                        ],
                      ),
                    ),
                    trailing: buildCopyButton(
                      key: const ValueKey<String>('song_info_copy_artists_btn'),
                      tooltip: artistNames.length == 1
                          ? s.t('Copy artist', 'Kopiuj artystę')
                          : s.t('Copy artists', 'Kopiuj artystów'),
                      value: artistNames.join(', '),
                      feedback: artistNames.length == 1
                          ? s.t('Artist copied', 'Skopiowano artystę')
                          : s.t('Artists copied', 'Skopiowano artystów'),
                    ),
                  ),
                for (final (label, value, selectable) in rows)
                  buildRow(
                    label,
                    selectable ? SelectableText(value) : Text(value),
                  ),
                if (songId.isNotEmpty)
                  buildRow(
                    s.t('ID', 'ID'),
                    SelectableText(
                      songId,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontFamily: 'RobotoMono',
                      ),
                    ),
                    trailing: buildCopyButton(
                      key: const ValueKey<String>('song_info_copy_id_btn'),
                      tooltip: s.t('Copy ID', 'Kopiuj ID'),
                      value: songId,
                      feedback: s.t('Song ID copied', 'Skopiowano ID piosenki'),
                    ),
                  ),
                buildRow(
                  s.t('Hash', 'Hash'),
                  SelectableText(
                    songHash,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontFamily: 'RobotoMono',
                    ),
                  ),
                  trailing: buildCopyButton(
                    key: const ValueKey<String>('song_info_copy_hash_btn'),
                    tooltip: s.t('Copy hash', 'Kopiuj hash'),
                    value: songHash,
                    feedback: s.t('Song hash copied', 'Skopiowano hash piosenki'),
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
