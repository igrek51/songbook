import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../core/models/enums.dart';
import '../../l10n/app_strings.dart';
import '../catalog/library_controller.dart';
import 'cast_controller.dart';
import 'cast_models.dart';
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
class CastDockedPanel extends ConsumerStatefulWidget {
  const CastDockedPanel({
    super.key,
    required this.onClose,
    this.onOpenHub,
    this.canToggleSpectatorSlideView = false,
    this.spectatorShowingSlides = false,
    this.onToggleSpectatorSlideView,
  });

  final VoidCallback onClose;
  final VoidCallback? onOpenHub;
  final bool canToggleSpectatorSlideView;
  final bool spectatorShowingSlides;
  final VoidCallback? onToggleSpectatorSlideView;

  @override
  ConsumerState<CastDockedPanel> createState() => _CastDockedPanelState();
}

class _CastDockedPanelState extends ConsumerState<CastDockedPanel> {
  final Set<String> _savingSongIds = <String>{};
  final Set<String> _savedSongIds = <String>{};

  String _castSongKey(CastSong song) =>
      '${song.id}|${song.title}|${song.artist ?? ''}';

  Future<void> _saveCurrentSong(CastSong song) async {
    final key = _castSongKey(song);
    if (_savingSongIds.contains(key) || _savedSongIds.contains(key)) return;
    final s = AppStrings.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _savingSongIds.add(key));
    try {
      final saved = await ref
          .read(castControllerProvider.notifier)
          .saveCastSongLocally(song);
      if (!mounted) return;
      setState(() {
        _savingSongIds.remove(key);
        _savedSongIds.add(key);
      });
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            s.t(
              'Saved "${saved.title}" to My Songs',
              'Zapisano "${saved.title}" we Własnych',
            ),
          ),
        ),
      );
    } catch (_) {
      if (mounted) {
        setState(() => _savingSongIds.remove(key));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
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
                  onPressed: widget.onOpenHub,
                  child: Text(s.t('Open SongCast', 'Otwórz SongCast')),
                ),
                IconButton(
                  tooltip: s.t('Close SongCast panel', 'Zamknij panel SongCast'),
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: widget.onClose,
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
    final hasNavigablePlaylist = playlist != null && playlist.songs.length > 1;
    final currentSong = cast.session?.song;
    final currentSongKey = currentSong != null
        ? _castSongKey(currentSong)
        : null;
    final isCurrentSongSaving =
        currentSongKey != null && _savingSongIds.contains(currentSongKey);
    final isCurrentSongSaved =
        currentSongKey != null && _savedSongIds.contains(currentSongKey);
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
                  Expanded(
                    child: Tooltip(
                      message: s.t(
                        'Open SongCast room hub',
                        'Otwórz panel pokoju SongCast',
                      ),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: widget.onOpenHub,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: 4,
                            horizontal: 2,
                          ),
                          child: Row(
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
                              Flexible(
                                child: Text(
                                  'SongCast #${cast.shortId} · $roleLabel',
                                  style: theme.textTheme.titleSmall,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (widget.onOpenHub != null) ...[
                                const SizedBox(width: 4),
                                Icon(
                                  Icons.chevron_right,
                                  size: 18,
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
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
                    onPressed: widget.onClose,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              if (cast.isPresenter)
                Row(
                  children: [
                    if (hasNavigablePlaylist) ...[
                      IconButton.filledTonal(
                        tooltip: s.t('Previous track', 'Poprzedni utwór'),
                        icon: const Icon(Icons.skip_previous),
                        onPressed: playlist.hasPrevious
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
                        onPressed: playlist.hasNext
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
                    ],
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: Text(
                                s.t('Sync:', 'Synch.:'),
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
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
                    if (widget.canToggleSpectatorSlideView &&
                        widget.onToggleSpectatorSlideView != null)
                      OutlinedButton.icon(
                        key: const ValueKey<String>(
                          'cast_spectator_slide_toggle_btn',
                        ),
                        onPressed: widget.onToggleSpectatorSlideView,
                        icon: Icon(
                          widget.spectatorShowingSlides
                              ? Icons.article_outlined
                              : Icons.slideshow_outlined,
                          size: 16,
                        ),
                        label: Text(
                          widget.spectatorShowingSlides
                              ? s.t('Full lyrics', 'Pełny tekst')
                              : s.t('Slide view', 'Widok slajdów'),
                        ),
                      ),
                    if (currentSong != null)
                      OutlinedButton.icon(
                        onPressed: (isCurrentSongSaving || isCurrentSongSaved)
                            ? null
                            : () => unawaited(_saveCurrentSong(currentSong)),
                        icon: Icon(
                          isCurrentSongSaved ? Icons.check : Icons.save_alt,
                          size: 16,
                        ),
                        label: Text(
                          isCurrentSongSaved
                              ? s.t('Saved', 'Zapisano')
                              : s.t('Save song', 'Zapisz piosenkę'),
                        ),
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
  final Set<String> _savedSongIds = <String>{};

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
                          final songKey =
                              '${song.id}|${song.title}|${song.artist ?? ''}';
                          final savingSong = _savingSongIds.contains(songKey);
                          final savedSong = _savedSongIds.contains(songKey);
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
                              tooltip: savedSong
                                  ? s.t('Saved', 'Zapisano')
                                  : s.t(
                                      'Save to My Songs',
                                      'Zapisz we Własnych',
                                    ),
                              icon: Icon(
                                savedSong ? Icons.check : Icons.save_alt,
                                size: 20,
                                color: savedSong ? colorScheme.primary : null,
                              ),
                              onPressed: (savingSong || savedSong)
                                  ? null
                                  : () async {
                                      setState(
                                        () => _savingSongIds.add(songKey),
                                      );
                                      try {
                                        await ref
                                            .read(
                                              castControllerProvider.notifier,
                                            )
                                            .saveCastSongLocally(song);
                                        if (!mounted) return;
                                        setState(() {
                                          _savedSongIds.add(songKey);
                                        });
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
                                                _savingSongIds.remove(songKey),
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
