import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/enums.dart';
import '../catalog/library_controller.dart';
import 'cast_controller.dart';
import 'cast_service.dart';

String castScrollModeLabel(CastScrollControl mode) {
  return switch (mode) {
    CastScrollControl.none => 'Off',
    CastScrollControl.shareScroll => 'Scroll',
    CastScrollControl.slides1 => '1 line',
    CastScrollControl.slides2 => '2 lines',
    CastScrollControl.slides4 => '4 lines',
    CastScrollControl.slides8 => '8 lines',
  };
}

/// Docked non-blocking SongCast bottom bar inside Song Preview (matching
/// Transpose & Autoscroll bars) with Presenter controls or Spectator toggles
/// and quick access to the shared Cast Playlist queue.
class CastDockedPanel extends ConsumerWidget {
  const CastDockedPanel({
    super.key,
    required this.onClose,
    this.onOpenHub,
  });

  final VoidCallback onClose;
  final VoidCallback? onOpenHub;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cast = ref.watch(castControllerProvider);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    if (!cast.isInRoom) {
      return Material(
        color: colorScheme.surfaceContainerHigh,
        elevation: 4,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 8, 12),
            child: Row(
              children: [
                Icon(Icons.cast_outlined, size: 18, color: colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Not connected to a SongCast room',
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
                FilledButton.tonal(
                  onPressed: onOpenHub,
                  child: const Text('Open SongCast'),
                ),
                IconButton(
                  tooltip: 'Close SongCast panel',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: onClose,
                ),
              ],
            ),
          ),
        ),
      );
    }

    final statusColor = switch (cast.status) {
      CastConnectionStatus.connected => Colors.green,
      CastConnectionStatus.connecting ||
      CastConnectionStatus.reconnecting => Colors.amber,
      CastConnectionStatus.disconnected => colorScheme.error,
    };
    final playlist = cast.session?.playlist;

    return Material(
      color: colorScheme.surfaceContainerHigh,
      elevation: 4,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: statusColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'SongCast #${cast.shortId} · ${cast.isPresenter ? 'Presenter' : 'Spectator'}',
                      style: theme.textTheme.titleSmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => unawaited(showCastQueueSheet(context, ref)),
                    icon: const Icon(Icons.queue_music, size: 18),
                    label: Text(
                      playlist != null
                          ? 'Queue (${playlist.songs.length})'
                          : 'Queue',
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close SongCast panel',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.close, size: 20),
                    onPressed: onClose,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              if (cast.isPresenter)
                Row(
                  children: [
                    IconButton.filledTonal(
                      tooltip: 'Previous track',
                      icon: const Icon(Icons.skip_previous),
                      onPressed: playlist?.hasPrevious == true
                          ? () => unawaited(
                              ref
                                  .read(castControllerProvider.notifier)
                                  .previousTrack(),
                            )
                          : null,
                    ),
                    const SizedBox(width: 6),
                    IconButton.filledTonal(
                      tooltip: 'Next track',
                      icon: const Icon(Icons.skip_next),
                      onPressed: playlist?.hasNext == true
                          ? () => unawaited(
                              ref
                                  .read(castControllerProvider.notifier)
                                  .nextTrack(),
                            )
                          : null,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (final mode in CastScrollControl.values)
                              Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: ChoiceChip(
                                  label: Text(castScrollModeLabel(mode)),
                                  selected: cast.scrollMode == mode,
                                  onSelected: (_) => ref
                                      .read(castControllerProvider.notifier)
                                      .setScrollMode(mode),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                )
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    FilterChip(
                      label: const Text('Follow scroll'),
                      selected: cast.followScroll,
                      onSelected: (v) => ref
                          .read(castControllerProvider.notifier)
                          .setSpectatorToggles(followScroll: v),
                    ),
                    FilterChip(
                      label: const Text('Follow transpose'),
                      selected: cast.followTransposition,
                      onSelected: (v) => ref
                          .read(castControllerProvider.notifier)
                          .setSpectatorToggles(followTransposition: v),
                    ),
                    if (cast.session?.song != null)
                      OutlinedButton.icon(
                        onPressed: () async {
                          final saved = await ref
                              .read(castControllerProvider.notifier)
                              .saveCastSongLocally(cast.session!.song!);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  'Saved "${saved.title}" to My Songs',
                                ),
                              ),
                            );
                          }
                        },
                        icon: const Icon(Icons.save_alt, size: 16),
                        label: const Text('Save song'),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Modal bottom sheet showing the shared SongCast playlist queue (for both
/// Presenter track switching/attaching and Spectator one-tap saving).
Future<void> showCastQueueSheet(BuildContext context, WidgetRef ref) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => const _CastQueueSheetBody(),
  );
}

class _CastQueueSheetBody extends ConsumerWidget {
  const _CastQueueSheetBody();

  Future<void> _pickLocalPlaylist(BuildContext context, WidgetRef ref) async {
    final playlists = ref.read(libraryControllerProvider).playlists;
    if (playlists.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Create a playlist first to share a queue.'),
        ),
      );
      return;
    }

    final chosen = await showDialog<String>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('Attach playlist to SongCast'),
        children: [
          for (final pl in playlists)
            SimpleDialogOption(
              onPressed: () => Navigator.of(dialogContext).pop(pl.id),
              child: Text(
                '${pl.name} (${pl.songs.length} song${pl.songs.length == 1 ? '' : 's'})',
              ),
            ),
        ],
      ),
    );
    if (chosen == null) return;
    final pl = playlists.where((p) => p.id == chosen).firstOrNull;
    if (pl != null) {
      await ref.read(castControllerProvider.notifier).attachLocalPlaylist(pl);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cast = ref.watch(castControllerProvider);
    final playlist = cast.session?.playlist;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: SizedBox(
          height: 420,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          playlist?.name ?? 'Cast Queue',
                          style: theme.textTheme.titleLarge,
                        ),
                        Text(
                          playlist != null
                              ? '${playlist.songs.length} song${playlist.songs.length == 1 ? '' : 's'} in live queue'
                              : 'No playlist attached yet',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (cast.isPresenter)
                    FilledButton.tonalIcon(
                      onPressed: cast.isBusy
                          ? null
                          : () => unawaited(_pickLocalPlaylist(context, ref)),
                      icon: const Icon(Icons.playlist_add, size: 18),
                      label: Text(playlist == null ? 'Attach' : 'Change'),
                    )
                  else if (playlist != null && playlist.songs.isNotEmpty)
                    FilledButton.tonalIcon(
                      onPressed: () async {
                        final saved = await ref
                            .read(castControllerProvider.notifier)
                            .saveCastPlaylistLocally();
                        if (context.mounted && saved != null) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                'Saved playlist "${saved.name}" locally',
                              ),
                            ),
                          );
                        }
                      },
                      icon: const Icon(Icons.save_alt, size: 18),
                      label: const Text('Save playlist'),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              const Divider(height: 1),
              Expanded(
                child: playlist == null || playlist.songs.isEmpty
                    ? Center(
                        child: Text(
                          cast.isPresenter
                              ? 'Attach one of your playlists so spectators can follow the setlist and save songs.'
                              : 'The presenter has not shared a playlist queue yet.',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      )
                    : ListView.separated(
                        itemCount: playlist.songs.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (context, index) {
                          final s = playlist.songs[index];
                          final isCurrent = index == playlist.currentIndex;
                          return ListTile(
                            selected: isCurrent,
                            leading: Icon(
                              isCurrent
                                  ? Icons.play_arrow_rounded
                                  : Icons.music_note_outlined,
                              color: isCurrent
                                  ? colorScheme.primary
                                  : colorScheme.onSurfaceVariant,
                            ),
                            title: Text(
                              s.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: s.artist != null && s.artist!.isNotEmpty
                                ? Text(s.artist!)
                                : null,
                            trailing: IconButton(
                              tooltip: 'Save to My Songs',
                              icon: const Icon(Icons.save_alt, size: 20),
                              onPressed: () async {
                                await ref
                                    .read(castControllerProvider.notifier)
                                    .saveCastSongLocally(s);
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        'Saved "${s.title}" to My Songs',
                                      ),
                                    ),
                                  );
                                }
                              },
                            ),
                            onTap: cast.isPresenter
                                ? () => unawaited(
                                    ref
                                        .read(castControllerProvider.notifier)
                                        .selectPlaylistIndex(index),
                                  )
                                : null,
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
