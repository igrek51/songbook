import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../core/models/enums.dart';
import '../../l10n/app_strings.dart';
import '../catalog/library_controller.dart';
import 'cast_controller.dart';
import 'cast_service.dart';

String castScrollModeLabel(CastScrollControl mode, [AppStrings? strings]) {
  final s = strings ?? const AppStrings(Locale('en'));
  return switch (mode) {
    CastScrollControl.none => s.t('Off', 'Wył.'),
    CastScrollControl.shareScroll => s.t('Scroll', 'Przewijanie'),
    CastScrollControl.slides1 => s.t('1 line', '1 wers'),
    CastScrollControl.slides2 => s.t('2 lines', '2 wersy'),
    CastScrollControl.slides4 => s.t('4 lines', '4 wersy'),
    CastScrollControl.slides8 => s.t('8 lines', '8 wersów'),
  };
}

String _polishSongsCount(int count) {
  final mod100 = count % 100;
  final mod10 = count % 10;
  if (count == 1) return '1 piosenka';
  if (mod10 >= 2 && mod10 <= 4 && (mod100 < 12 || mod100 > 14)) {
    return '$count piosenki';
  }
  return '$count piosenek';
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
    final s = AppStrings.of(context);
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
                    s.t(
                      'Not connected to a SongCast room',
                      'Nie połączono z pokojem SongCast',
                    ),
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
                FilledButton.tonal(
                  onPressed: onOpenHub,
                  child: Text(s.t('Open SongCast', 'Otwórz SongCast')),
                ),
                IconButton(
                  tooltip: s.t('Close SongCast panel', 'Zamknij panel SongCast'),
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
    final roleLabel = cast.isPresenter
        ? s.t('Presenter', 'Prezenter')
        : s.t('Spectator', 'Widz');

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
                      'SongCast #${cast.shortId} · $roleLabel',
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
                          ? s.t(
                              'Queue (${playlist.songs.length})',
                              'Kolejka (${playlist.songs.length})',
                            )
                          : s.t('Queue', 'Kolejka'),
                    ),
                  ),
                  IconButton(
                    tooltip: s.t(
                      'Close SongCast panel',
                      'Zamknij panel SongCast',
                    ),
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
                      tooltip: s.t('Previous track', 'Poprzedni utwór'),
                      icon: const Icon(Icons.skip_previous),
                      onPressed: playlist?.hasPrevious == true
                          ? () async {
                              await ref
                                  .read(castControllerProvider.notifier)
                                  .previousTrack();
                              if (context.mounted &&
                                  GoRouterState.of(context).uri.path !=
                                      '${AppRoutes.song}/cast/live') {
                                context.pushReplacement(
                                  '${AppRoutes.song}/cast/live',
                                );
                              }
                            }
                          : null,
                    ),
                    const SizedBox(width: 6),
                    IconButton.filledTonal(
                      tooltip: s.t('Next track', 'Następny utwór'),
                      icon: const Icon(Icons.skip_next),
                      onPressed: playlist?.hasNext == true
                          ? () async {
                              await ref
                                  .read(castControllerProvider.notifier)
                                  .nextTrack();
                              if (context.mounted &&
                                  GoRouterState.of(context).uri.path !=
                                      '${AppRoutes.song}/cast/live') {
                                context.pushReplacement(
                                  '${AppRoutes.song}/cast/live',
                                );
                              }
                            }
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
                                  label: Text(castScrollModeLabel(mode, s)),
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
                      label: Text(s.t('Follow scroll', 'Śledź przewijanie')),
                      selected: cast.followScroll,
                      onSelected: (v) => ref
                          .read(castControllerProvider.notifier)
                          .setSpectatorToggles(followScroll: v),
                    ),
                    FilterChip(
                      label: Text(
                        s.t('Follow transpose', 'Śledź transpozycję'),
                      ),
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
                                  s.t(
                                    'Saved "${saved.title}" to My Songs',
                                    'Zapisano "${saved.title}" we Własnych',
                                  ),
                                ),
                              ),
                            );
                          }
                        },
                        icon: const Icon(Icons.save_alt, size: 16),
                        label: Text(s.t('Save song', 'Zapisz piosenkę')),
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

class _CastQueueSheetBody extends ConsumerStatefulWidget {
  const _CastQueueSheetBody();

  @override
  ConsumerState<_CastQueueSheetBody> createState() =>
      _CastQueueSheetBodyState();
}

class _CastQueueSheetBodyState extends ConsumerState<_CastQueueSheetBody> {
  bool _savingPlaylist = false;
  bool _savedPlaylist = false;
  final Set<String> _savingSongIds = <String>{};

  Future<void> _pickLocalPlaylist() async {
    final s = AppStrings.of(context);
    final playlists = ref.read(libraryControllerProvider).playlists;
    if (playlists.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            s.t(
              'Create a playlist first to share a queue.',
              'Najpierw utwórz playlistę, aby udostępnić kolejkę.',
            ),
          ),
        ),
      );
      return;
    }

    final chosen = await showDialog<String>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: Text(
          s.t('Attach playlist to SongCast', 'Podepnij playlistę do SongCast'),
        ),
        children: [
          for (final pl in playlists)
            SimpleDialogOption(
              onPressed: () => Navigator.of(dialogContext).pop(pl.id),
              child: Text(
                s.t(
                  '${pl.name} (${pl.songs.length} song${pl.songs.length == 1 ? '' : 's'})',
                  '${pl.name} (${_polishSongsCount(pl.songs.length)})',
                ),
              ),
            ),
        ],
      ),
    );
    if (chosen == null || !mounted) return;
    final pl = playlists.where((p) => p.id == chosen).firstOrNull;
    if (pl != null) {
      await ref.read(castControllerProvider.notifier).attachLocalPlaylist(pl);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cast = ref.watch(castControllerProvider);
    final s = AppStrings.of(context);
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
                          playlist?.name ?? s.t('Cast Queue', 'Kolejka SongCast'),
                          style: theme.textTheme.titleLarge,
                        ),
                        Text(
                          playlist != null
                              ? s.t(
                                  '${playlist.songs.length} song${playlist.songs.length == 1 ? '' : 's'} in live queue',
                                  '${_polishSongsCount(playlist.songs.length)} w kolejce na żywo',
                                )
                              : s.t(
                                  'No playlist attached yet',
                                  'Nie podpięto jeszcze playlisty',
                                ),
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
                          : () => unawaited(_pickLocalPlaylist()),
                      icon: const Icon(Icons.playlist_add, size: 18),
                      label: Text(
                        playlist == null
                            ? s.t('Attach', 'Podepnij')
                            : s.t('Change', 'Zmień'),
                      ),
                    )
                  else if (playlist != null && playlist.songs.isNotEmpty)
                    FilledButton.tonalIcon(
                      onPressed: (_savingPlaylist || _savedPlaylist)
                          ? null
                          : () async {
                              final messenger = ScaffoldMessenger.of(context);
                              setState(() => _savingPlaylist = true);
                              try {
                                final saved = await ref
                                    .read(castControllerProvider.notifier)
                                    .saveCastPlaylistLocally();
                                if (!mounted) return;
                                setState(() {
                                  _savingPlaylist = false;
                                  if (saved != null) _savedPlaylist = true;
                                });
                                if (saved != null) {
                                  messenger.showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        s.t(
                                          'Saved playlist "${saved.name}" locally',
                                          'Zapisano playlistę "${saved.name}" lokalnie',
                                        ),
                                      ),
                                    ),
                                  );
                                }
                              } catch (_) {
                                if (mounted) {
                                  setState(() => _savingPlaylist = false);
                                }
                              }
                            },
                      icon: Icon(
                        _savedPlaylist ? Icons.check : Icons.save_alt,
                        size: 18,
                      ),
                      label: Text(
                        _savedPlaylist
                            ? s.t('Saved', 'Zapisano')
                            : s.t('Save playlist', 'Zapisz playlistę'),
                      ),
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
                              ? s.t(
                                  'Attach one of your playlists so spectators can follow the setlist and save songs.',
                                  'Podepnij jedną ze swoich playlist, aby widzowie widzieli listę utworów i mogli zapisywać piosenki.',
                                )
                              : s.t(
                                  'The presenter has not shared a playlist queue yet.',
                                  'Prezenter nie udostępnił jeszcze kolejki playlisty.',
                                ),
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
                          final song = playlist.songs[index];
                          final isCurrent = index == playlist.currentIndex;
                          final savingSong = _savingSongIds.contains(song.id);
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
                              song.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle:
                                song.artist != null && song.artist!.isNotEmpty
                                ? Text(song.artist!)
                                : null,
                            trailing: IconButton(
                              tooltip: s.t(
                                'Save to My Songs',
                                'Zapisz we Własnych',
                              ),
                              icon: const Icon(Icons.save_alt, size: 20),
                              onPressed: savingSong
                                  ? null
                                  : () async {
                                      setState(
                                        () => _savingSongIds.add(song.id),
                                      );
                                      try {
                                        await ref
                                            .read(
                                              castControllerProvider.notifier,
                                            )
                                            .saveCastSongLocally(song);
                                        if (!mounted) return;
                                        ScaffoldMessenger.of(
                                          this.context,
                                        ).showSnackBar(
                                          SnackBar(
                                            content: Text(
                                              s.t(
                                                'Saved "${song.title}" to My Songs',
                                                'Zapisano "${song.title}" we Własnych',
                                              ),
                                            ),
                                          ),
                                        );
                                      } finally {
                                        if (mounted) {
                                          setState(
                                            () =>
                                                _savingSongIds.remove(song.id),
                                          );
                                        }
                                      }
                                    },
                            ),
                            onTap: cast.isPresenter
                                ? () async {
                                    await ref
                                        .read(castControllerProvider.notifier)
                                        .selectPlaylistIndex(index);
                                    if (!mounted) return;
                                    final nav = Navigator.of(this.context);
                                    nav.pop();
                                    if (this.context.mounted &&
                                        GoRouterState.of(this.context)
                                                .uri
                                                .path !=
                                            '${AppRoutes.song}/cast/live') {
                                      this.context.pushReplacement(
                                        '${AppRoutes.song}/cast/live',
                                      );
                                    }
                                  }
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
