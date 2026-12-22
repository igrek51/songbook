import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../app/router.dart';
import '../../core/api/api_exception.dart';
import '../../core/chords/chords.dart';
import '../../core/models/models.dart';
import '../../l10n/app_strings.dart';
import '../../platform/chord_audio.dart';
import '../../platform/platform_bridge.dart';
import '../catalog/catalog_search_engine.dart';
import '../catalog/library_controller.dart';
import '../catalog/playlists_screen.dart';
import '../catalog/song_actions.dart';
import '../preview/chord_diagrams_screen.dart';
import '../preview/lyrics_canvas.dart';
import '../preview/preview_panels.dart';
import '../preview/strumming_bar.dart';
import '../settings/backup_service.dart';
import 'legacy_share_codec.dart';
import 'sb1_share_codec.dart';
import 'share_service.dart';

/// Creates a deterministic share link (Google Drive `/s2/<fileId>` when signed
/// in, or self-contained `/s#SB1:...` fallback for public songs) and shows a
/// copy dialog. For custom songs (My Songs), Google Drive must be connected;
/// otherwise redirects to Settings -> Sync & Data with an explanatory snackbar.
Future<void> showShareSongDialog(
  BuildContext context,
  WidgetRef ref,
  SongListItem item,
) async {
  final s = AppStrings.of(context);
  if (item.customSong != null) {
    final driveClient = ref.read(shareServiceProvider).driveClient;
    var signedIn = false;
    try {
      signedIn = await driveClient.isSignedIn();
    } catch (_) {
      signedIn = false;
    }
    if (!signedIn) {
      if (!context.mounted) return;
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              s.t(
                'Connect Google Drive in Sync & Data to share custom songs.',
                'Połącz Dysk Google w sekcji Synchronizacja i dane, aby udostępniać własne piosenki.',
              ),
            ),
          ),
        );
      unawaited(context.push('${AppRoutes.settings}?category=backup'));
      return;
    }
  }
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => _CreateShareDialog(
      title: s.t('Share "${item.title}"', 'Udostępnij "${item.title}"'),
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

/// Modal sheet for viewing and revoking public Google Drive shares created by
/// Songbook (displaying name, type, creation date, copy link, and revoke).
Future<void> showManageSharedResourcesSheet(
  BuildContext context,
  WidgetRef ref,
) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => const _ManageSharedResourcesSheet(),
  );
}

class _ManageSharedResourcesSheet extends ConsumerStatefulWidget {
  const _ManageSharedResourcesSheet();

  @override
  ConsumerState<_ManageSharedResourcesSheet> createState() =>
      _ManageSharedResourcesSheetState();
}

class _ManageSharedResourcesSheetState
    extends ConsumerState<_ManageSharedResourcesSheet> {
  bool _loading = true;
  String? _error;
  List<DriveSharedResource> _items = const [];
  final Set<String> _revokingIds = <String>{};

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
      final shareService = ref.read(shareServiceProvider);
      final signedIn = await shareService.driveClient.isSignedIn();
      if (!signedIn) {
        if (!mounted) return;
        final s = AppStrings.of(context);
        setState(() {
          _loading = false;
          _items = const [];
          _error = s.t(
            'Sign in to Google Drive first to view shared resources.',
            'Najpierw zaloguj się na Dysk Google, aby zobaczyć udostępnione zasoby.',
          );
        });
        return;
      }
      final publicSongs = ref.read(libraryControllerProvider).publicSongs;
      final list = await shareService.listDriveSharedResources(
        publicSongs: publicSongs,
      );
      if (!mounted) return;
      setState(() {
        _items = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  String _formatDate(DateTime? dt) {
    if (dt == null) return '';
    final local = dt.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)} '
        '${two(local.hour)}:${two(local.minute)}';
  }

  String _typeLabel(AppStrings s, String type) {
    return switch (type) {
      'playlist' => s.t('Playlist', 'Playlista'),
      'song' => s.t('Song', 'Piosenka'),
      _ => s.t('Shared item', 'Udostępniony zasób'),
    };
  }

  Future<void> _confirmRevoke(DriveSharedResource item) async {
    final s = AppStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(s.t('Revoke share?', 'Cofnąć udostępnienie?')),
        content: Text(
          s.t(
            'Remove "${item.displayName}" from Google Drive shares? Anyone with the link will no longer be able to open it.',
            'Usunąć "${item.displayName}" z udostępnionych na Dysku Google? Osoby z linkiem nie będą mogły go już otworzyć.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(s.cancelLabel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: colorScheme.error,
              foregroundColor: colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(s.t('Revoke', 'Cofnij')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _revokingIds.add(item.fileId));
    try {
      await ref.read(shareServiceProvider).revokeDriveShare(item.fileId);
      if (!mounted) return;
      setState(() {
        _revokingIds.remove(item.fileId);
        _items = _items.where((e) => e.fileId != item.fileId).toList();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            s.t(
              'Revoked share for "${item.displayName}"',
              'Cofnięto udostępnienie "${item.displayName}"',
            ),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _revokingIds.remove(item.fileId));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            s.t(
              'Could not revoke share: $e',
              'Nie udało się cofnąć udostępnienia: $e',
            ),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.78,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.share_outlined),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      s.t('Shared resources', 'Udostępnione zasoby'),
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    tooltip: s.t('Refresh', 'Odśwież'),
                    icon: const Icon(Icons.refresh),
                    onPressed: _loading ? null : _load,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_error != null)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    _error!,
                    style: TextStyle(color: colorScheme.error),
                  ),
                )
              else if (_items.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    s.t(
                      'No public Google Drive shares found. Share a song or playlist to see it listed here.',
                      'Brak publicznych udostępnień na Dysku Google. Udostępnij piosenkę lub playlistę, aby zobaczyć ją tutaj.',
                    ),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: _items.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final entry = _items[index];
                      final isRevoking = _revokingIds.contains(entry.fileId);
                      final dateStr = _formatDate(entry.createdTime);
                      final typeStr = _typeLabel(s, entry.shareType);
                      final subtitle = dateStr.isNotEmpty
                          ? '$typeStr · $dateStr'
                          : typeStr;

                      return ListTile(
                        contentPadding: const EdgeInsets.only(
                          left: 4,
                          right: 0,
                        ),
                        leading: Icon(
                          entry.shareType == 'playlist'
                              ? Icons.queue_music
                              : Icons.music_note_outlined,
                          color: colorScheme.primary,
                        ),
                        title: Text(
                          entry.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              key: ValueKey<String>(
                                'copy_share_${entry.fileId}',
                              ),
                              tooltip: s.t('Copy link', 'Kopiuj link'),
                              icon: const Icon(Icons.copy_outlined, size: 20),
                              onPressed: isRevoking
                                  ? null
                                  : () {
                                      unawaited(
                                        Clipboard.setData(
                                          ClipboardData(text: entry.shareUrl),
                                        ),
                                      );
                                      ScaffoldMessenger.of(context)
                                        ..hideCurrentSnackBar()
                                        ..showSnackBar(
                                          SnackBar(
                                            content: Text(
                                              s.t(
                                                'Share link copied',
                                                'Skopiowano link udostępniania',
                                              ),
                                            ),
                                          ),
                                        );
                                    },
                            ),
                            IconButton(
                              key: ValueKey<String>(
                                'revoke_share_${entry.fileId}',
                              ),
                              tooltip: s.t(
                                'Revoke share',
                                'Cofnij udostępnienie',
                              ),
                              icon: isRevoking
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : Icon(
                                      Icons.delete_outline,
                                      size: 20,
                                      color: colorScheme.error,
                                    ),
                              onPressed: isRevoking
                                  ? null
                                  : () => unawaited(_confirmRevoke(entry)),
                            ),
                          ],
                        ),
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

/// Creates a deterministic share link for a playlist and shows a copy dialog.
Future<void> showSharePlaylistDialog(
  BuildContext context,
  WidgetRef ref,
  Playlist playlist,
) async {
  final s = AppStrings.of(context);
  final library = ref.read(libraryControllerProvider);
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => _CreateShareDialog(
      title: s.t('Share "${playlist.name}"', 'Udostępnij "${playlist.name}"'),
      createShare: () => ref.read(shareServiceProvider).sharePlaylist(
        playlist,
        publicSongs: library.publicSongs,
        customSongs: library.customSongs,
      ),
    ),
  );
}

/// Dialog letting the user paste any Songbook share link (`/s2/...`, `/s#SB1:...`,
/// legacy `/song?d=...`) or raw `SB1:...` share code to open it immediately.
Future<void> showOpenShareLinkDialog(BuildContext context) async {
  final s = AppStrings.of(context);
  final raw = await showDialog<String>(
    context: context,
    builder: (dialogContext) => const _OpenShareCodeDialog(),
  );
  if (raw == null || raw.trim().isEmpty || !context.mounted) return;
  final parsed = Sb1ShareCodec.parseShareInput(raw);
  if (parsed.driveFileId != null) {
    unawaited(
      context.push(
        '${AppRoutes.shareDrive}/${Uri.encodeComponent(parsed.driveFileId!)}',
      ),
    );
    return;
  }
  if (parsed.sb1Code != null) {
    unawaited(
      context.push(
        '${AppRoutes.share}?d=${Uri.encodeQueryComponent(parsed.sb1Code!)}',
      ),
    );
    return;
  }
  if (parsed.legacyEncodedData != null) {
    unawaited(
      context.push(
        '${AppRoutes.song}?d=${Uri.encodeQueryComponent(parsed.legacyEncodedData!)}',
      ),
    );
    return;
  }
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        s.t(
          'Not a recognized Songbook share link or SB1 code.',
          'Nierozpoznany link udostępniania lub kod SB1.',
        ),
      ),
    ),
  );
}

class _OpenShareCodeDialog extends StatefulWidget {
  const _OpenShareCodeDialog();

  @override
  State<_OpenShareCodeDialog> createState() => _OpenShareCodeDialogState();
}

class _OpenShareCodeDialogState extends State<_OpenShareCodeDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    return AlertDialog(
      title: Text(
        s.t('Open shared link or code', 'Otwórz udostępniony link lub kod'),
      ),
      content: TextField(
        controller: _controller,
        autofocus: true,
        minLines: 2,
        maxLines: 4,
        decoration: InputDecoration(
          hintText: s.t(
            'Paste https://songbook.igrek.dev/s2/... or SB1:...',
            'Wklej https://songbook.igrek.dev/s2/... lub SB1:...',
          ),
          border: const OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(s.cancelLabel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: Text(s.openLabel),
        ),
      ],
    );
  }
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
    final s = AppStrings.of(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final platformBridge = ref.watch(platformBridgeProvider);
    final created = _created;

    void copyTextAndNotify(String text, String message, {bool close = true}) {
      unawaited(Clipboard.setData(ClipboardData(text: text)));
      if (close) Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );
    }

    return AlertDialog(
      title: Text(widget.title),
      content: _loading
          ? const SizedBox(
              height: 72,
              child: Center(child: CircularProgressIndicator()),
            )
          : _error != null
          ? Text(
              s.t(
                'Could not create share link: $_error',
                'Nie udało się utworzyć linku: $_error',
              ),
              style: TextStyle(color: colorScheme.error),
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  created!.isDriveShortLink
                      ? s.t(
                          'Short link hosted in your Google Drive (Songbook/Shares). Anyone with this link can open it without signing in. Unchanged content reuses the same link.',
                          'Krótki link zapisany na Twoim Dysku Google (Songbook/Shares). Każdy z linkiem może go otworzyć bez logowania. Niezmieniona treść używa tego samego linku.',
                        )
                      : s.t(
                          'Self-contained offline link (no server storage, never expires). Sign in to Google Drive in Settings for shorter links.',
                          'Samodzielny link offline (bez przechowywania na serwerze, nigdy nie wygasa). Zaloguj się do Dysku Google w Ustawieniach, aby tworzyć krótkie linki.',
                        ),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                if (created.fallbackReason != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    s.t(
                      'Google Drive link sharing was unavailable, so a self-contained SB1 link was generated instead.',
                      'Udostępnianie z Dysku Google było niedostępne, więc wygenerowano samodzielny link SB1.',
                    ),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.tertiary,
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  constraints: const BoxConstraints(maxHeight: 120),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: colorScheme.outlineVariant),
                  ),
                  child: SingleChildScrollView(
                    child: SelectableText(
                      created.url,
                      style: const TextStyle(
                        fontFamily: 'RobotoMono',
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                ),
              ],
            ),
      actions: [
        if (_error != null)
          TextButton(onPressed: _run, child: Text(s.retryLabel)),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(s.closeLabel),
        ),
        if (created != null) ...[
          OutlinedButton.icon(
            onPressed: () => copyTextAndNotify(
              created.url,
              s.t('Share link copied', 'Skopiowano link'),
            ),
            icon: const Icon(Icons.copy, size: 18),
            label: Text(s.t('Copy link', 'Kopiuj link')),
          ),
          FilledButton.icon(
            onPressed: () async {
              final url = created.url;
              final shared = await platformBridge.shareText(
                text: url,
                subject: widget.title,
              );
              if (!shared) {
                await Clipboard.setData(ClipboardData(text: url));
              }
              if (context.mounted) {
                Navigator.of(context).pop();
                if (!shared) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        s.t('Share link copied', 'Skopiowano link'),
                      ),
                    ),
                  );
                }
              }
            },
            icon: const Icon(Icons.share, size: 18),
            label: Text(s.shareLabel),
          ),
        ],
      ],
    );
  }
}

enum _ShareError { missingCode, invalidOrUnavailable, networkError }

String _polishSongsCount(int count) {
  final mod100 = count % 100;
  final mod10 = count % 10;
  if (count == 1) return '1 piosenka';
  if (mod10 >= 2 && mod10 <= 4 && (mod100 < 12 || mod100 > 14)) {
    return '$count piosenki';
  }
  return '$count piosenek';
}

/// Full-screen preview for an incoming Google Drive `/s2/:fileId` share,
/// self-contained `/s#SB1:...` share, or legacy `/song?d=` link, with
/// content-hash detection of already-saved local songs & playlists.
class SharedResourceScreen extends ConsumerStatefulWidget {
  const SharedResourceScreen({
    super.key,
    this.driveFileId,
    this.sb1Payload,
    this.legacyEncodedData,
    this.legacyShortId,
  });

  final String? driveFileId;
  final String? sb1Payload;
  final String? legacyEncodedData;
  final String? legacyShortId;

  @override
  ConsumerState<SharedResourceScreen> createState() =>
      _SharedResourceScreenState();
}

class _SharedResourceScreenState extends ConsumerState<SharedResourceScreen> {
  static const _uuid = Uuid();
  final LyricsCanvasController _canvasController = LyricsCanvasController();

  bool _loading = true;
  bool _loadStarted = false;
  _ShareError? _error;
  ShareResolution? _resolution;
  int? _previewingPlaylistIndex;
  bool _savingSong = false;
  bool _savingPlaylist = false;
  int _transposition = 0;
  bool _showTransposeBar = false;
  double? _localFontSize;
  List<String> _uniqueChords = const [];
  String? _detectedKeyLabel;

  void _selectPlaylistEntry(int? index) {
    _canvasController.resetScroll();
    setState(() {
      _previewingPlaylistIndex = index;
      _transposition = 0;
      _uniqueChords = const [];
      _detectedKeyLabel = null;
    });
  }

  List<int> _availablePlaylistIndices(ResolvedSharedPlaylist playlist) {
    return [
      for (var i = 0; i < playlist.entries.length; i++)
        if (!playlist.entries[i].unavailable &&
            playlist.entries[i].song != null)
          i,
    ];
  }

  @override
  void initState() {
    super.initState();
    if (!ref.read(libraryControllerProvider).isLoading) {
      unawaited(_load());
    }
  }

  @override
  void didUpdateWidget(covariant SharedResourceScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.driveFileId != oldWidget.driveFileId ||
        widget.sb1Payload != oldWidget.sb1Payload ||
        widget.legacyEncodedData != oldWidget.legacyEncodedData ||
        widget.legacyShortId != oldWidget.legacyShortId) {
      _canvasController.resetScroll();
      _previewingPlaylistIndex = null;
      _transposition = 0;
      _showTransposeBar = false;
      _localFontSize = null;
      _uniqueChords = const [];
      _detectedKeyLabel = null;
      _loadStarted = false;
      if (!ref.read(libraryControllerProvider).isLoading) {
        unawaited(_load());
      }
    }
  }

  Future<void> _load() async {
    _loadStarted = true;
    if (!_loading || _error != null) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    try {
      final publicSongs = ref.read(libraryControllerProvider).publicSongs;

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
            isSelfContained: true,
          );
          _loading = false;
        });
        return;
      }

      if (widget.sb1Payload != null && widget.sb1Payload!.trim().isNotEmpty) {
        final resolved = await ref
            .read(shareServiceProvider)
            .resolveSb1Payload(
              widget.sb1Payload!.trim(),
              publicSongs: publicSongs,
            );
        if (!mounted) return;
        setState(() {
          _resolution = resolved;
          _loading = false;
        });
        return;
      }

      if (widget.driveFileId != null && widget.driveFileId!.trim().isNotEmpty) {
        final resolved = await ref
            .read(shareServiceProvider)
            .resolveDriveShare(
              widget.driveFileId!.trim(),
              publicSongs: publicSongs,
            );
        if (!mounted) return;
        setState(() {
          _resolution = resolved;
          _loading = false;
        });
        return;
      }

      if (widget.legacyShortId != null &&
          widget.legacyShortId!.trim().startsWith(Sb1ShareCodec.prefix)) {
        final resolved = await ref
            .read(shareServiceProvider)
            .resolveSb1Payload(
              widget.legacyShortId!.trim(),
              publicSongs: publicSongs,
            );
        if (!mounted) return;
        setState(() {
          _resolution = resolved;
          _loading = false;
        });
        return;
      }

      setState(() {
        _error = widget.legacyShortId != null &&
                widget.legacyShortId!.trim().isNotEmpty
            ? _ShareError.invalidOrUnavailable
            : _ShareError.missingCode;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      final isMissing =
          e.statusCode == 404 || e.statusCode == 410 || e.statusCode == 422;
      setState(() {
        _error = isMissing
            ? _ShareError.invalidOrUnavailable
            : _ShareError.networkError;
        _loading = false;
      });
    } on FormatException {
      if (!mounted) return;
      setState(() {
        _error = _ShareError.invalidOrUnavailable;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = _ShareError.networkError;
        _loading = false;
      });
    }
  }

  /// Finds an existing local custom song matching [song] by deterministic content hash.
  CustomSong? _findMatchingLocalCustomSong(
    SharedSongData song,
    List<CustomSong> localCustomSongs,
  ) {
    final targetHash = song.effectiveContentHash;
    for (final local in localCustomSongs) {
      if (Sb1ShareCodec.hashCustomSong(local) == targetHash) {
        return local;
      }
    }
    return null;
  }

  /// Finds an existing local playlist matching [playlist] by deterministic content hash.
  Playlist? _findMatchingLocalPlaylist(
    ResolvedSharedPlaylist playlist,
    LibraryState library,
  ) {
    final customById = {for (final c in library.customSongs) c.id: c};
    for (final local in library.playlists) {
      final localHash = Sb1ShareCodec.hashLocalPlaylist(
        local,
        customById: customById,
      );
      if (localHash == playlist.contentHash) {
        return local;
      }
    }
    return null;
  }

  Future<void> _saveSharedSong(SharedSongData song) async {
    if (_savingSong) return;
    final library = ref.read(libraryControllerProvider);
    final existing = _findMatchingLocalCustomSong(song, library.customSongs);
    if (existing != null) return;

    final s = AppStrings.of(context);
    setState(() => _savingSong = true);
    try {
      final custom = song.toCustomSong(id: _uuid.v4().replaceAll('-', ''));
      await ref
          .read(libraryControllerProvider.notifier)
          .saveCustomSong(custom, recordHistorySnapshot: false);
      if (!mounted) return;
      setState(() => _savingSong = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            s.t(
              'Saved "${song.title}" to My Songs',
              'Zapisano "${song.title}" we Własnych',
            ),
          ),
          action: SnackBarAction(
            label: s.openLabel,
            onPressed: () {
              if (!mounted) return;
              unawaited(
                openSong(
                  context,
                  ref,
                  SongRef(songId: custom.id, isCustom: true),
                ),
              );
            },
          ),
        ),
      );
    } finally {
      if (mounted && _savingSong) {
        setState(() => _savingSong = false);
      }
    }
  }

  Future<void> _saveSharedPlaylist(ResolvedSharedPlaylist playlist) async {
    if (_savingPlaylist) return;
    final library = ref.read(libraryControllerProvider);
    if (_findMatchingLocalPlaylist(playlist, library) != null) return;

    final s = AppStrings.of(context);
    setState(() => _savingPlaylist = true);
    try {
      final notifier = ref.read(libraryControllerProvider.notifier);
      final localCustomByHash = <String, CustomSong>{
        for (final c in library.customSongs) Sb1ShareCodec.hashCustomSong(c): c,
      };
      final refs = <SongRef>[];
      var addedCustomCount = 0;
      var reusedCustomCount = 0;

      for (final entry in playlist.entries) {
        if (entry.unavailable || entry.song == null) continue;
        if (entry.isCatalog && entry.song!.catalogSongId != null) {
          refs.add(
            SongRef(songId: entry.song!.catalogSongId!, isCustom: false),
          );
        } else {
          final hash = entry.song!.effectiveContentHash;
          final existing = localCustomByHash[hash];
          if (existing != null) {
            refs.add(SongRef(songId: existing.id, isCustom: true));
            reusedCustomCount++;
          } else {
            final custom = entry.song!.toCustomSong(
              id: _uuid.v4().replaceAll('-', ''),
            );
            await notifier.saveCustomSong(custom, recordHistorySnapshot: false);
            localCustomByHash[hash] = custom;
            refs.add(SongRef(songId: custom.id, isCustom: true));
            addedCustomCount++;
          }
        }
      }

      if (refs.isEmpty) {
        if (!mounted) return;
        setState(() => _savingPlaylist = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              s.t(
                'No available songs to save in this playlist.',
                'Brak dostępnych piosenek do zapisania na tej playliście.',
              ),
            ),
          ),
        );
        return;
      }

      final created = await notifier.createPlaylist(playlist.name);
      await notifier.setPlaylistSongs(created.id, refs);

      if (!mounted) return;
      setState(() => _savingPlaylist = false);

      final customSummaryEn = [
        if (addedCustomCount > 0) '$addedCustomCount added to My Songs',
        if (reusedCustomCount > 0) '$reusedCustomCount already in My Songs',
      ].join(', ');
      final customSummaryPl = [
        if (addedCustomCount > 0) '$addedCustomCount dodano do Własnych',
        if (reusedCustomCount > 0) '$reusedCustomCount już we Własnych',
      ].join(', ');

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            s.t(
              'Saved playlist "${playlist.name}" (${refs.length} songs'
                  '${customSummaryEn.isNotEmpty ? ', $customSummaryEn' : ''})',
              'Zapisano playlistę "${playlist.name}" (${_polishSongsCount(refs.length)}'
                  '${customSummaryPl.isNotEmpty ? ', $customSummaryPl' : ''})',
            ),
          ),
          action: SnackBarAction(
            label: s.openLabel,
            onPressed: () {
              if (!mounted) return;
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => PlaylistDetailScreen(playlistId: created.id),
                ),
              );
            },
          ),
        ),
      );
    } finally {
      if (mounted && _savingPlaylist) {
        setState(() => _savingPlaylist = false);
      }
    }
  }

  String _shareOriginLabel(AppStrings s, ShareResolution resolution) {
    if (resolution.isDriveBacked) {
      return s.t(
        'Shared via Google Drive link',
        'Udostępniono linkiem Dysku Google',
      );
    }
    return s.t('Shared via self-contained link', 'Udostępniono linkiem SB1');
  }

  @override
  void dispose() {
    _canvasController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<bool>(
      libraryControllerProvider.select((st) => st.isLoading),
      (prev, next) {
        if (!next && !_loadStarted) {
          unawaited(_load());
        }
      },
    );
    final s = AppStrings.of(context);
    final library = ref.watch(libraryControllerProvider);
    if (!library.isLoading && !_loadStarted) {
      _loadStarted = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_load());
      });
    }
    final settings = library.settings;
    final colorScheme = Theme.of(context).colorScheme;

    final homeLeading = context.canPop()
        ? null
        : IconButton(
            tooltip: s.t('Back to Songbook', 'Wróć do Śpiewnika'),
            icon: const Icon(Icons.home_outlined),
            onPressed: () => context.go(AppRoutes.top),
          );

    if (_loading) {
      return Scaffold(
        appBar: AppBar(
          leading: homeLeading,
          title: Text(s.t('Shared Link', 'Udostępniony link')),
        ),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    if (_error != null || _resolution == null) {
      final errorText = switch (_error) {
        _ShareError.missingCode => s.t(
          'Missing share link or SB1 code.',
          'Brak linku udostępniania lub kodu SB1.',
        ),
        _ShareError.invalidOrUnavailable => s.t(
          'This share link is invalid, private, or no longer available.',
          'Ten link udostępniania jest nieprawidłowy, prywatny lub niedostępny.',
        ),
        _ShareError.networkError => s.t(
          'Could not load shared file. Check your internet connection and try again.',
          'Nie udało się pobrać udostępnionego pliku. Sprawdź połączenie z internetem i spróbuj ponownie.',
        ),
        null => s.t('Share unavailable', 'Udostępnienie niedostępne'),
      };
      return Scaffold(
        appBar: AppBar(
          leading: homeLeading,
          title: Text(s.t('Shared Link', 'Udostępniony link')),
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.link_off, size: 48, color: colorScheme.outline),
                const SizedBox(height: 12),
                Text(
                  errorText,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                FilledButton.tonal(
                  onPressed: _load,
                  child: Text(s.t('Try again', 'Spróbuj ponownie')),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final resolution = _resolution!;
    final sharedPlaylist = resolution.playlist;
    final previewingPlaylistSong =
        (sharedPlaylist != null &&
            _previewingPlaylistIndex != null &&
            _previewingPlaylistIndex! >= 0 &&
            _previewingPlaylistIndex! < sharedPlaylist.entries.length)
        ? sharedPlaylist.entries[_previewingPlaylistIndex!].song
        : null;
    final activeSong =
        previewingPlaylistSong ??
        (resolution.isSong ? resolution.song : null);

    if (activeSong != null) {
      final matchingLocalCustom = _findMatchingLocalCustomSong(
        activeSong,
        library.customSongs,
      );
      final isOfficialInCatalog =
          activeSong.isFromOfficialCatalog &&
          activeSong.catalogSongId != null &&
          library.publicSongs.any((p) => p.id == activeSong.catalogSongId);
      final strumming =
          activeSong.strummingPattern != null &&
              activeSong.strummingPattern!.trim().isNotEmpty
          ? StrummingPattern.parse(
              activeSong.strummingPattern!,
              tempoBpm: activeSong.tempoBpm,
              metre: activeSong.metre,
            )
          : null;

      final availableIndices = sharedPlaylist != null
          ? _availablePlaylistIndices(sharedPlaylist)
          : const <int>[];
      final currentAvailPos =
          (_previewingPlaylistIndex != null && availableIndices.isNotEmpty)
          ? availableIndices.indexOf(_previewingPlaylistIndex!)
          : -1;
      final prevPlaylistIndex = currentAvailPos > 0
          ? availableIndices[currentAvailPos - 1]
          : null;
      final nextPlaylistIndex =
          (currentAvailPos >= 0 &&
              currentAvailPos + 1 < availableIndices.length)
          ? availableIndices[currentAvailPos + 1]
          : null;

      Widget buildActionButton() {
        if (matchingLocalCustom != null) {
          return FilledButton.tonalIcon(
            key: const ValueKey<String>('shared_song_already_saved_btn'),
            onPressed: () => unawaited(
              openSong(
                context,
                ref,
                SongRef(songId: matchingLocalCustom.id, isCustom: true),
              ),
            ),
            icon: const Icon(Icons.check_circle_outline, size: 18),
            label: Text(s.t('Saved in My Songs', 'Zapisano we Własnych')),
          );
        }
        if (isOfficialInCatalog) {
          return FilledButton.tonalIcon(
            key: const ValueKey<String>('shared_song_open_catalog_btn'),
            onPressed: () => unawaited(
              openSong(
                context,
                ref,
                SongRef(songId: activeSong.catalogSongId!, isCustom: false),
              ),
            ),
            icon: const Icon(Icons.library_music_outlined, size: 18),
            label: Text(s.t('In Catalog · Open', 'W katalogu · Otwórz')),
          );
        }
        return FilledButton.icon(
          key: const ValueKey<String>('shared_song_save_btn'),
          onPressed: _savingSong
              ? null
              : () => unawaited(_saveSharedSong(activeSong)),
          icon: const Icon(Icons.save_alt, size: 18),
          label: Text(s.t('Save to My Songs', 'Zapisz we Własnych')),
        );
      }

      return Scaffold(
        appBar: AppBar(
          leading: previewingPlaylistSong != null
              ? IconButton(
                  tooltip: s.t('Back to playlist', 'Wróć do playlisty'),
                  icon: const Icon(Icons.arrow_back),
                  onPressed: () => _selectPlaylistEntry(null),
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
          actions: [
            IconButton(
              tooltip: s.t('Transpose', 'Transpozycja'),
              isSelected: _showTransposeBar,
              icon: Badge(
                isLabelVisible: _transposition != 0,
                label: Text(
                  _transposition > 0 ? '+$_transposition' : '$_transposition',
                ),
                child: const TransposeIcon(),
              ),
              onPressed: () =>
                  setState(() => _showTransposeBar = !_showTransposeBar),
            ),
          ],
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
                        _shareOriginLabel(s, resolution),
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
                    ),
                    const SizedBox(width: 8),
                    buildActionButton(),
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
                fontSize: _localFontSize ?? settings.fontSize,
                transposition: _transposition,
                forceSharps: settings.forceSharpNotes,
                horizontalScroll: settings.horizontalScroll,
                showEyeFocus: false,
                onFontSizeChanged: (next) =>
                    setState(() => _localFontSize = next.clamp(12.0, 48.0)),
                onChordTap:
                    (!settings.playChordOnTap &&
                        !settings.openChordDiagramOnTap)
                    ? null
                    : (chord) {
                        if (settings.playChordOnTap) {
                          ref
                              .read(chordAudioPlayerProvider)
                              .playChordName(
                                chord,
                                notation: settings.chordsNotation,
                              );
                        }
                        if (settings.openChordDiagramOnTap) {
                          unawaited(
                            showSongChordsSheet(
                              context,
                              ref,
                              uniqueChords: _uniqueChords,
                              initialChord: chord,
                            ),
                          );
                        }
                      },
                onPipelineUpdated: (result) {
                  final unique = result.uniqueChordNames.toList(
                    growable: false,
                  );
                  final keyNote = settings.forceSharpNotes
                      ? convertToSharp(
                          result.detectedKey.baseMajorNote,
                          settings.chordsNotation,
                        )
                      : result.detectedKey.baseMajorNote;
                  final key = unique.isEmpty
                      ? null
                      : ChordNames.formatNoteName(
                          settings.chordsNotation,
                          keyNote,
                          minor: false,
                        );
                  if (!mounted) return;
                  if (unique.length != _uniqueChords.length ||
                      key != _detectedKeyLabel ||
                      !_listEquals(unique, _uniqueChords)) {
                    setState(() {
                      _uniqueChords = unique;
                      _detectedKeyLabel = key;
                    });
                  }
                },
              ),
            ),
            if (_showTransposeBar)
              TransposeDockedPanel(
                transposition: _transposition,
                detectedKeyLabel: _detectedKeyLabel,
                onTransposeDelta: (d) => setState(
                  () => _transposition = (_transposition + d).remainder(12),
                ),
                onReset: () => setState(() => _transposition = 0),
                onClose: () => setState(() => _showTransposeBar = false),
              )
            else if (previewingPlaylistSong != null &&
                sharedPlaylist != null &&
                availableIndices.length > 1 &&
                currentAvailPos >= 0)
              _SharedPlaylistNavBar(
                playlistName: sharedPlaylist.name,
                currentPosition: currentAvailPos,
                totalCount: availableIndices.length,
                onPrevious: prevPlaylistIndex != null
                    ? () => _selectPlaylistEntry(prevPlaylistIndex)
                    : null,
                onNext: nextPlaylistIndex != null
                    ? () => _selectPlaylistEntry(nextPlaylistIndex)
                    : null,
              ),
          ],
        ),
      );
    }

    // Shared Playlist view
    final playlist = resolution.playlist;
    if (playlist == null) {
      return Scaffold(
        appBar: AppBar(
          leading: homeLeading,
          title: Text(s.t('Shared Link', 'Udostępniony link')),
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.link_off, size: 48, color: colorScheme.outline),
                const SizedBox(height: 12),
                Text(
                  s.t(
                    'This share link is invalid or unsupported.',
                    'Ten link udostępniania jest nieprawidłowy lub nieobsługiwany.',
                  ),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ],
            ),
          ),
        ),
      );
    }

    final matchingLocalPlaylist = _findMatchingLocalPlaylist(playlist, library);
    final localCustomHashes = <String>{
      for (final c in library.customSongs) Sb1ShareCodec.hashCustomSong(c),
    };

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
                      _shareOriginLabel(s, resolution),
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (matchingLocalPlaylist != null)
                    FilledButton.tonalIcon(
                      key: const ValueKey<String>(
                        'shared_playlist_already_saved_btn',
                      ),
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => PlaylistDetailScreen(
                            playlistId: matchingLocalPlaylist.id,
                          ),
                        ),
                      ),
                      icon: const Icon(Icons.check_circle_outline, size: 18),
                      label: Text(
                        s.t('Already saved · Open', 'Już zapisano · Otwórz'),
                      ),
                    )
                  else
                    FilledButton.icon(
                      key: const ValueKey<String>('shared_playlist_save_btn'),
                      onPressed: _savingPlaylist
                          ? null
                          : () => unawaited(_saveSharedPlaylist(playlist)),
                      icon: const Icon(Icons.playlist_add, size: 18),
                      label: Text(s.t('Save Playlist', 'Zapisz playlistę')),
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
                  return ListTile(
                    leading: const Icon(Icons.broken_image_outlined),
                    title: Text(
                      entry.fallbackTitle?.isNotEmpty == true
                          ? entry.fallbackTitle!
                          : s.t('Unavailable song', 'Niedostępna piosenka'),
                    ),
                    subtitle: Text(
                      s.t(
                        'Official song not found locally. Sync catalog to load.',
                        'Nie znaleziono oficjalnej piosenki lokalnie. Zsynchronizuj katalog.',
                      ),
                    ),
                  );
                }
                final song = entry.song!;
                final isCustom = !entry.isCatalog;
                final isAlreadySavedCustom =
                    isCustom &&
                    localCustomHashes.contains(song.effectiveContentHash);
                return ListTile(
                  leading: Icon(
                    entry.isCatalog
                        ? Icons.music_note_outlined
                        : Icons.edit_note,
                    color: colorScheme.primary,
                  ),
                  title: Text(song.title),
                  subtitle: song.artistDisplay.isNotEmpty
                      ? Text(song.artistDisplay)
                      : null,
                  trailing: entry.isCatalog
                      ? Tooltip(
                          message: s.t(
                            'Official catalog song',
                            'Oficjalna piosenka z katalogu',
                          ),
                          child: Icon(
                            Icons.library_music_outlined,
                            size: 20,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        )
                      : IconButton(
                          tooltip: isAlreadySavedCustom
                              ? s.t(
                                  'Already in My Songs',
                                  'Już we Własnych',
                                )
                              : s.t(
                                  'Save to My Songs',
                                  'Zapisz we Własnych',
                                ),
                          icon: Icon(
                            isAlreadySavedCustom
                                ? Icons.check_circle_outline
                                : Icons.save_alt,
                            color: isAlreadySavedCustom
                                ? colorScheme.primary
                                : null,
                          ),
                          onPressed: (_savingSong || isAlreadySavedCustom)
                              ? null
                              : () => unawaited(_saveSharedSong(song)),
                        ),
                  onTap: () => _selectPlaylistEntry(index),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  static bool _listEquals(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

class _SharedPlaylistNavBar extends StatelessWidget {
  const _SharedPlaylistNavBar({
    required this.playlistName,
    required this.currentPosition,
    required this.totalCount,
    this.onPrevious,
    this.onNext,
  });

  final String playlistName;
  final int currentPosition;
  final int totalCount;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: colorScheme.surfaceContainerHigh,
      elevation: 2,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Row(
            children: [
              IconButton(
                tooltip: s.t(
                  'Previous song in playlist',
                  'Poprzednia piosenka na playliście',
                ),
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.skip_previous),
                onPressed: onPrevious,
              ),
              Expanded(
                child: Text(
                  '$playlistName · ${currentPosition + 1} / $totalCount',
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              IconButton(
                tooltip: s.t(
                  'Next song in playlist',
                  'Następna piosenka na playliście',
                ),
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.skip_next),
                onPressed: onNext,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
