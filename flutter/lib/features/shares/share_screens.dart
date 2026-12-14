import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../app/router.dart';
import '../../core/chords/chords.dart';
import '../../core/models/models.dart';
import '../../platform/platform_bridge.dart';
import '../catalog/catalog_search_engine.dart';
import '../catalog/library_controller.dart';
import '../preview/lyrics_canvas.dart';
import '../preview/strumming_bar.dart';
import 'legacy_share_codec.dart';
import 'share_service.dart';

/// Creates a 30-day unified share link for a song and shows a clean copy dialog.
Future<void> showShareSongDialog(
  BuildContext context,
  WidgetRef ref,
  SongListItem item,
) async {
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => _CreateShareDialog(
      title: 'Share "${item.title}"',
      createShare: () {
        final service = ref.read(shareServiceProvider);
        if (item.customSong != null) {
          return service.shareCustomSong(item.customSong!);
        }
        return service.sharePublicSong(item.publicSong!);
      },
    ),
  );
}

/// Creates a 30-day unified share link for a playlist and shows a clean copy dialog.
Future<void> showSharePlaylistDialog(
  BuildContext context,
  WidgetRef ref,
  Playlist playlist,
) async {
  final library = ref.read(libraryControllerProvider);
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => _CreateShareDialog(
      title: 'Share "${playlist.name}"',
      createShare: () => ref.read(shareServiceProvider).sharePlaylist(
            playlist,
            publicSongs: library.publicSongs,
            customSongs: library.customSongs,
          ),
    ),
  );
}

class _CreateShareDialog extends ConsumerStatefulWidget {
  const _CreateShareDialog({
    required this.title,
    required this.createShare,
  });

  final String title;
  final Future<ShareCreated> Function() createShare;

  @override
  ConsumerState<_CreateShareDialog> createState() => _CreateShareDialogState();
}

class _CreateShareDialogState extends ConsumerState<_CreateShareDialog> {
  ShareCreated? _created;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_run());
  }

  Future<void> _run() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await widget.createShare();
      if (!mounted) return;
      setState(() {
        _created = res;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return AlertDialog(
      title: Text(widget.title),
      content: _loading
          ? const SizedBox(
              height: 72,
              child: Center(child: CircularProgressIndicator()),
            )
          : _error != null
              ? Text(
                  'Could not create share link: $_error',
                  style: TextStyle(color: colorScheme.error),
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Anyone with this link can open and save a copy. Links expire automatically after 30 days.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: colorScheme.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: colorScheme.outlineVariant),
                      ),
                      child: SelectableText(
                        _created!.url,
                        style: const TextStyle(
                          fontFamily: 'RobotoMono',
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                ),
      actions: [
        if (_error != null)
          TextButton(onPressed: _run, child: const Text('Retry')),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
        if (_created != null) ...[
          OutlinedButton.icon(
            onPressed: () {
              unawaited(Clipboard.setData(ClipboardData(text: _created!.url)));
              Navigator.of(context).pop();
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Share link copied')),
              );
            },
            icon: const Icon(Icons.copy, size: 18),
            label: const Text('Copy link'),
          ),
          FilledButton.icon(
            onPressed: () async {
              final url = _created!.url;
              final shared = await ref
                  .read(platformBridgeProvider)
                  .shareText(text: url, subject: widget.title);
              if (!shared) {
                await Clipboard.setData(ClipboardData(text: url));
              }
              if (context.mounted) {
                Navigator.of(context).pop();
                if (!shared) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Share link copied')),
                  );
                }
              }
            },
            icon: const Icon(Icons.share, size: 18),
            label: const Text('Share'),
          ),
        ],
      ],
    );
  }
}

/// Full-screen preview for an incoming `/s/:shortId` share OR legacy `/song?d=`
/// link, with expiry banner and one-tap Save to My Songs / Save Playlist.
class SharedResourceScreen extends ConsumerStatefulWidget {
  const SharedResourceScreen({
    super.key,
    this.shortId,
    this.legacyEncodedData,
  });

  final String? shortId;
  final String? legacyEncodedData;

  @override
  ConsumerState<SharedResourceScreen> createState() =>
      _SharedResourceScreenState();
}

class _SharedResourceScreenState extends ConsumerState<SharedResourceScreen> {
  static const _uuid = Uuid();
  final LyricsCanvasController _canvasController = LyricsCanvasController();

  bool _loading = true;
  String? _error;
  ShareResolution? _resolution;
  SharedSongData? _previewingPlaylistSong;
  bool _saved = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      if (widget.legacyEncodedData != null &&
          widget.legacyEncodedData!.trim().isNotEmpty) {
        final legacy = LegacyShareCodec.decode(widget.legacyEncodedData!);
        if (!mounted) return;
        setState(() {
          _resolution = ShareResolution(
            type: 'song',
            song: SharedSongData(
              title: legacy.title,
              artistDisplay: legacy.artist ?? '',
              content: legacy.content,
              chordsNotation: legacy.chordsNotation,
            ),
          );
          _loading = false;
        });
        return;
      }

      if (widget.shortId == null || widget.shortId!.trim().isEmpty) {
        setState(() {
          _error = 'Missing share link code.';
          _loading = false;
        });
        return;
      }

      final resolved = await ref
          .read(shareServiceProvider)
          .resolveShare(widget.shortId!.trim());
      if (!mounted) return;
      setState(() {
        _resolution = resolved;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'This share link is invalid or has expired.';
        _loading = false;
      });
    }
  }

  Future<void> _saveSharedSong(SharedSongData song) async {
    final custom = song.toCustomSong(id: _uuid.v4().replaceAll('-', ''));
    await ref
        .read(libraryControllerProvider.notifier)
        .saveCustomSong(custom, recordHistorySnapshot: false);
    if (!mounted) return;
    setState(() => _saved = true);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Saved "${song.title}" to My Songs')),
    );
  }

  Future<void> _saveSharedPlaylist(ResolvedSharedPlaylist playlist) async {
    final notifier = ref.read(libraryControllerProvider.notifier);
    final refs = <SongRef>[];
    var savedCustomCount = 0;

    for (final entry in playlist.entries) {
      if (entry.unavailable || entry.song == null) continue;
      if (entry.type == 'catalog' && entry.song!.catalogSongId != null) {
        refs.add(SongRef(songId: entry.song!.catalogSongId!, isCustom: false));
      } else {
        final custom = entry.song!.toCustomSong(
          id: _uuid.v4().replaceAll('-', ''),
        );
        await notifier.saveCustomSong(custom, recordHistorySnapshot: false);
        refs.add(SongRef(songId: custom.id, isCustom: true));
        savedCustomCount++;
      }
    }

    final created = await notifier.createPlaylist(playlist.name);
    await notifier.setPlaylistSongs(created.id, refs);

    if (!mounted) return;
    setState(() => _saved = true);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Saved playlist "${playlist.name}" (${refs.length} songs'
          '${savedCustomCount > 0 ? ', $savedCustomCount added to My Songs' : ''})',
        ),
      ),
    );
  }

  String _formatExpiry(DateTime? expiresAt) {
    if (expiresAt == null) return 'Shared by link';
    final local = expiresAt.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return 'Shared by link · expires ${local.year}-${two(local.month)}-${two(local.day)}';
  }

  @override
  void dispose() {
    _canvasController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(
      libraryControllerProvider.select((s) => s.settings),
    );
    final colorScheme = Theme.of(context).colorScheme;

    final homeLeading = context.canPop()
        ? null
        : IconButton(
            tooltip: 'Back to Songbook',
            icon: const Icon(Icons.home_outlined),
            onPressed: () => context.go(AppRoutes.top),
          );

    if (_loading) {
      return Scaffold(
        appBar: AppBar(leading: homeLeading, title: const Text('Shared Link')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    if (_error != null || _resolution == null) {
      return Scaffold(
        appBar: AppBar(leading: homeLeading, title: const Text('Shared Link')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.link_off, size: 48, color: colorScheme.outline),
                const SizedBox(height: 12),
                Text(
                  _error ?? 'Share unavailable',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                FilledButton.tonal(
                  onPressed: _load,
                  child: const Text('Try again'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final activeSong =
        _previewingPlaylistSong ?? (_resolution!.isSong ? _resolution!.song : null);

    if (activeSong != null) {
      final strumming =
          activeSong.strummingPattern != null &&
              activeSong.strummingPattern!.trim().isNotEmpty
          ? StrummingPattern.parse(
              activeSong.strummingPattern!,
              tempoBpm: activeSong.tempoBpm,
              metre: activeSong.metre,
            )
          : null;

      return Scaffold(
        appBar: AppBar(
          leading: _previewingPlaylistSong != null
              ? IconButton(
                  tooltip: 'Back to playlist',
                  icon: const Icon(Icons.arrow_back),
                  onPressed: () =>
                      setState(() => _previewingPlaylistSong = null),
                )
              : homeLeading,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                activeSong.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              if (activeSong.artistDisplay.isNotEmpty)
                Text(
                  activeSong.artistDisplay,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
        body: Column(
          children: [
            Material(
              color: colorScheme.secondaryContainer.withValues(alpha: 0.45),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _formatExpiry(activeSong.expiresAt),
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
                    ),
                    FilledButton.icon(
                      onPressed: () => unawaited(_saveSharedSong(activeSong)),
                      icon: Icon(_saved ? Icons.check : Icons.save_alt, size: 18),
                      label: Text(_saved ? 'Saved' : 'Save to My Songs'),
                    ),
                  ],
                ),
              ),
            ),
            if (strumming != null && !strumming.isEmpty)
              StrummingBarWidget(pattern: strumming),
            Expanded(
              child: LyricsCanvasWidget(
                controller: _canvasController,
                rawContent: activeSong.content,
                separateTabs: activeSong.tabs,
                sourceNotation: activeSong.chordsNotation,
                targetNotation: settings.chordsNotation,
                displayStyle: settings.chordsDisplayStyle,
                fontFamily: settings.fontFamily,
                fontSize: settings.fontSize,
                transposition: 0,
                forceSharps: settings.forceSharpNotes,
                horizontalScroll: settings.horizontalScroll,
                showEyeFocus: false,
              ),
            ),
          ],
        ),
      );
    }

    // Shared Playlist view
    final playlist = _resolution!.playlist!;
    return Scaffold(
      appBar: AppBar(leading: homeLeading, title: Text(playlist.name)),
      body: Column(
        children: [
          Material(
            color: colorScheme.secondaryContainer.withValues(alpha: 0.45),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _formatExpiry(playlist.expiresAt),
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: () => unawaited(_saveSharedPlaylist(playlist)),
                    icon: Icon(_saved ? Icons.check : Icons.playlist_add, size: 18),
                    label: Text(_saved ? 'Saved' : 'Save Playlist'),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: ListView.separated(
              itemCount: playlist.entries.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final entry = playlist.entries[index];
                if (entry.unavailable || entry.song == null) {
                  return const ListTile(
                    leading: Icon(Icons.broken_image_outlined),
                    title: Text('Unavailable song'),
                    subtitle: Text('Expired or removed by owner'),
                  );
                }
                final s = entry.song!;
                return ListTile(
                  leading: Icon(
                    entry.type == 'catalog'
                        ? Icons.music_note_outlined
                        : Icons.edit_note,
                    color: colorScheme.primary,
                  ),
                  title: Text(s.title),
                  subtitle: s.artistDisplay.isNotEmpty
                      ? Text(s.artistDisplay)
                      : null,
                  trailing: IconButton(
                    tooltip: 'Save to My Songs',
                    icon: const Icon(Icons.save_alt),
                    onPressed: () => unawaited(_saveSharedSong(s)),
                  ),
                  onTap: () => setState(() => _previewingPlaylistSong = s),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
