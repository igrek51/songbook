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
import '../account/account_screens.dart';
import '../catalog/catalog_search_engine.dart';
import '../catalog/library_controller.dart';
import '../catalog/song_actions.dart';
import '../catalog/string_simplifier.dart';
import '../settings/backup_service.dart';
import 'cross_track_service.dart';
import 'cross_track_sheet.dart';
import 'drive_songs_sheet.dart';
import 'song_editor_screen.dart';

class CustomSongsScreen extends ConsumerStatefulWidget {
  const CustomSongsScreen({super.key, this.initialCrossTrackSessionId});

  final String? initialCrossTrackSessionId;

  @override
  ConsumerState<CustomSongsScreen> createState() => _CustomSongsScreenState();
}

class _CustomSongsScreenState extends ConsumerState<CustomSongsScreen> {
  static const _uuid = Uuid();
  String? _openFolder;
  String? _crossTrackSessionId;
  bool _driveSignedIn = false;
  String? _handledCrossTrackLink;
  bool _selectionMode = false;
  final Set<String> _selectedSongIds = <String>{};

  @override
  void initState() {
    super.initState();
    unawaited(_initCrossTrack());
  }

  @override
  void didUpdateWidget(covariant CustomSongsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialCrossTrackSessionId !=
        oldWidget.initialCrossTrackSessionId) {
      unawaited(_handleCrossTrackDeepLink(widget.initialCrossTrackSessionId));
    }
  }

  Future<void> _initCrossTrack() async {
    await _refreshCrossTrackBadge();
    if (widget.initialCrossTrackSessionId != null &&
        widget.initialCrossTrackSessionId!.trim().isNotEmpty) {
      await _handleCrossTrackDeepLink(widget.initialCrossTrackSessionId);
      return;
    }
    if (!mounted) return;
    final driveSignedIn = await ref.read(driveBackupClientProvider).isSignedIn();
    if (mounted && driveSignedIn != _driveSignedIn) {
      setState(() => _driveSignedIn = driveSignedIn);
    }
    if (driveSignedIn) {
      unawaited(
        ref.read(libraryControllerProvider.notifier).syncDriveIfAutoEnabled(),
      );
    }
    final keepInSync =
        ref.read(libraryControllerProvider).settings.keepCustomSongsInSync;
    if (keepInSync) {
      final result = await ref
          .read(crossTrackServiceProvider)
          .syncIfAutoEnabled(keepInSync: true);
      if (result != null && mounted) {
        await ref.read(libraryControllerProvider.notifier).reloadFromStore();
      }
    }
  }

  Future<void> _handleCrossTrackDeepLink(String? sessionId) async {
    final clean = sessionId?.trim();
    if (clean == null || clean.isEmpty || clean == _handledCrossTrackLink) {
      return;
    }
    _handledCrossTrackLink = clean;
    try {
      final service = ref.read(crossTrackServiceProvider);
      await service.joinSession(clean);
      await _refreshCrossTrackBadge();
      final result = await service.syncNow(explicitSessionId: clean);
      if (!mounted) return;
      await ref.read(libraryControllerProvider.notifier).reloadFromStore();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'CrossTrack synced (${result.pulledCount} pulled, ${result.pushedCount} pushed)',
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not join CrossTrack session: $e')),
        );
      }
    }
  }

  Future<void> _refreshCrossTrackBadge() async {
    final id = await ref.read(crossTrackServiceProvider).getActiveSessionId();
    final driveSignedIn = await ref.read(driveBackupClientProvider).isSignedIn();
    if (!mounted) return;
    setState(() {
      _crossTrackSessionId = id;
      _driveSignedIn = driveSignedIn;
    });
  }

  Future<void> _triggerImmediateDriveSync() async {
    try {
      final result = await ref
          .read(libraryControllerProvider.notifier)
          .syncWithDriveNow(forcePull: true);
      if (!mounted || result == null) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.upToDate
                ? 'Google Drive is up to date (${result.customSongsCount} songs)'
                : 'Synced with Google Drive (${result.customSongsCount} songs)',
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Drive sync failed: $e')),
        );
      }
    }
  }

  List<CustomSong> _sortSongs(
    List<CustomSong> songs,
    CustomSongsOrdering ordering,
  ) {
    final list = List<CustomSong>.of(songs);
    switch (ordering) {
      case CustomSongsOrdering.sortByTitle ||
          CustomSongsOrdering.groupCategories ||
          CustomSongsOrdering.groupFolders:
        list.sort((a, b) => StringSimplifier.compareStrings(a.title, b.title));
      case CustomSongsOrdering.sortByArtist:
        list.sort((a, b) {
          final byArtist = StringSimplifier.compareStrings(
            a.artist ?? '',
            b.artist ?? '',
          );
          if (byArtist != 0) return byArtist;
          return StringSimplifier.compareStrings(a.title, b.title);
        });
      case CustomSongsOrdering.sortByLatest:
        list.sort((a, b) => b.updateTimeMs.compareTo(a.updateTimeMs));
      case CustomSongsOrdering.sortByOldest:
        list.sort((a, b) => a.updateTimeMs.compareTo(b.updateTimeMs));
    }
    return list;
  }

  Future<void> _createFolderDialog() async {
    final name = await _promptFolderName(title: 'New folder');
    if (name == null || name.trim().isEmpty) return;
    await ref.read(libraryControllerProvider.notifier).createFolder(name);
  }

  Future<void> _renameFolderDialog(String oldName) async {
    final next = await _promptFolderName(
      title: 'Rename folder',
      initialValue: oldName,
    );
    if (next == null || next.trim().isEmpty) return;
    await ref
        .read(libraryControllerProvider.notifier)
        .renameFolder(oldName, next);
    if (_openFolder == oldName && mounted) {
      setState(() => _openFolder = next.trim());
    }
  }

  Future<void> _deleteFolderDialog(String folderName, int songCount) async {
    final action = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Delete "$folderName"?'),
        content: Text(
          songCount == 0
              ? 'This empty folder will be removed.'
              : 'Choose whether to keep the $songCount song${songCount == 1 ? '' : 's'} as unfiled or delete them too.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          if (songCount > 0)
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop('delete_all'),
              child: const Text('Delete songs too'),
            ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop('keep_songs'),
            child: Text(songCount > 0 ? 'Keep songs unfiled' : 'Delete'),
          ),
        ],
      ),
    );
    if (action == null) return;
    await ref
        .read(libraryControllerProvider.notifier)
        .deleteFolder(folderName, deleteSongs: action == 'delete_all');
    if (_openFolder == folderName && mounted) {
      setState(() => _openFolder = null);
    }
  }

  Future<String?> _promptFolderName({
    required String title,
    String initialValue = '',
  }) {
    return showDialog<String>(
      context: context,
      builder: (dialogContext) => _TextInputDialog(
        title: title,
        labelText: 'Folder name',
        initialValue: initialValue,
        confirmLabel: 'Save',
      ),
    );
  }

  Future<void> _showMoveToFolderDialog(CustomSong song) async {
    final folders = ref
        .read(libraryControllerProvider.notifier)
        .getAllCustomFolders();
    final chosen = await showDialog<String?>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('Move to folder'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.of(dialogContext).pop(''),
            child: const Row(
              children: [
                Icon(Icons.folder_off_outlined, size: 18),
                SizedBox(width: 10),
                Text('No folder (Unfiled)'),
              ],
            ),
          ),
          for (final folder in folders)
            SimpleDialogOption(
              onPressed: () => Navigator.of(dialogContext).pop(folder),
              child: Row(
                children: [
                  const Icon(Icons.folder_outlined, size: 18),
                  const SizedBox(width: 10),
                  Text(folder),
                ],
              ),
            ),
        ],
      ),
    );
    if (chosen == null) return;
    await ref
        .read(libraryControllerProvider.notifier)
        .moveCustomSongToFolder(song.id, chosen.isEmpty ? null : chosen);
  }

  String _titleFromFilename(String filename) {
    final stripped = filename
        .replaceAll(RegExp(r'\.(txt|cho|chordpro|pdf|json)$', caseSensitive: false), '')
        .replaceAll(RegExp(r'[_-]+'), ' ')
        .trim();
    if (stripped.isEmpty) return 'Imported Song';
    return stripped[0].toUpperCase() + stripped.substring(1);
  }

  String _zipExportFilename() {
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    return 'songbook-songs-${now.year}-${two(now.month)}-${two(now.day)}.zip';
  }

  void _enterSelectionMode([String? initialSongId]) {
    setState(() {
      _selectionMode = true;
      if (initialSongId != null) {
        _selectedSongIds.add(initialSongId);
      }
    });
  }

  void _exitSelectionMode() {
    setState(() {
      _selectionMode = false;
      _selectedSongIds.clear();
    });
  }

  void _toggleSongSelection(String songId) {
    setState(() {
      if (!_selectedSongIds.remove(songId)) {
        _selectedSongIds.add(songId);
      }
    });
  }

  void _toggleFolderSelection(List<CustomSong> folderSongs) {
    final folderIds = folderSongs.map((s) => s.id).toSet();
    if (folderIds.isEmpty) return;
    final allSelected = folderIds.every(_selectedSongIds.contains);
    setState(() {
      if (allSelected) {
        _selectedSongIds.removeAll(folderIds);
      } else {
        _selectedSongIds.addAll(folderIds);
      }
    });
  }

  Future<void> _exportSongsAsZip(List<CustomSong> songs) async {
    if (songs.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No songs selected to export.')),
        );
      }
      return;
    }
    try {
      final zipBytes = SongTextCodec.exportSongsZip(songs);
      final filename = _zipExportFilename();
      final saved = await ref
          .read(platformBridgeProvider)
          .saveBinaryFile(
            suggestedName: filename,
            bytes: zipBytes,
            mimeType: 'application/zip',
          );
      if (!mounted) return;
      if (saved) {
        if (_selectionMode) _exitSelectionMode();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Exported ${songs.length} song${songs.length == 1 ? '' : 's'} to $filename',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('ZIP export failed: $e')),
        );
      }
    }
  }

  Future<void> _importFromZipFile() async {
    try {
      final picked = await ref
          .read(platformBridgeProvider)
          .pickOpenBinaryFile(accept: '.zip,application/zip');
      if (picked == null || !mounted) return;
      if (!SongTextCodec.isZipBytes(picked.bytes)) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('"${picked.name}" is not a valid ZIP archive.'),
          ),
        );
        return;
      }
      final imported = SongTextCodec.importSongsZip(
        picked.bytes,
        idGenerator: () => _uuid.v4().replaceAll('-', ''),
        fallbackFolder: _openFolder,
      );
      if (imported.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'No readable .txt song files found in "${picked.name}".',
            ),
          ),
        );
        return;
      }
      final count = await ref
          .read(libraryControllerProvider.notifier)
          .importCustomSongs(imported);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Imported $count song${count == 1 ? '' : 's'} from "${picked.name}"',
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('ZIP import failed: $e')),
        );
      }
    }
  }

  Future<void> _confirmDeleteSelected(List<CustomSong> selectedSongs) async {
    if (selectedSongs.isEmpty) return;
    final count = selectedSongs.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Delete $count selected song${count == 1 ? '' : 's'}?'),
        content: Text(
          count == 1
              ? '"${selectedSongs.first.title}" will be permanently removed from My Songs.'
              : 'All $count selected custom songs will be permanently removed from My Songs.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final deletedCount = await ref
        .read(libraryControllerProvider.notifier)
        .deleteCustomSongs(selectedSongs.map((s) => s.id));
    _exitSelectionMode();

    final keepInSync = ref
        .read(libraryControllerProvider)
        .settings
        .keepCustomSongsInSync;
    if (keepInSync) {
      unawaited(
        ref
            .read(crossTrackServiceProvider)
            .syncIfAutoEnabled(keepInSync: true, ignoreThrottle: true),
      );
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Deleted $deletedCount song${deletedCount == 1 ? '' : 's'}',
          ),
        ),
      );
    }
  }

  Future<void> _importFromFile() async {
    final picked = await ref.read(platformBridgeProvider).pickOpenTextFile();
    if (picked == null || !mounted) return;
    if (picked.content.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No readable text found in the selected file.'),
        ),
      );
      return;
    }
    await _importRawText(
      picked.content,
      fallbackTitle: _titleFromFilename(picked.name),
    );
  }

  Future<void> _importRawText(
    String raw, {
    String fallbackTitle = 'Imported Song',
  }) async {
    final trimmed = raw.trim();
    try {
      if (trimmed.startsWith('{') &&
              !trimmed.startsWith('{title:') &&
              !trimmed.startsWith('{t:') ||
          trimmed.startsWith('[')) {
        final imported = SongTextCodec.importBulkJson(trimmed);
        final count = await ref
            .read(libraryControllerProvider.notifier)
            .importCustomSongs(imported);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Imported $count song${count == 1 ? '' : 's'}'),
            ),
          );
        }
      } else {
        final parsed = SongTextCodec.importSongText(
          trimmed,
          id: _uuid.v4().replaceAll('-', ''),
          fallbackTitle: fallbackTitle,
        );
        final withFolder = _openFolder != null && parsed.folder == null
            ? parsed.copyWith(folder: _openFolder)
            : parsed;
        await ref
            .read(libraryControllerProvider.notifier)
            .saveCustomSong(withFolder, recordHistorySnapshot: false);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Imported "${withFolder.title}"')),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Import failed: $e')),
        );
      }
    }
  }

  Future<void> _showImportDialog() async {
    final raw = await showDialog<String>(
      context: context,
      builder: (dialogContext) => const _TextInputDialog(
        title: 'Import song or JSON',
        hintText:
            'Paste a .txt / .cho / .chordpro song (or pick a .txt / .pdf file) or customsongs.json...',
        confirmLabel: 'Import',
        maxLines: 10,
      ),
    );
    if (raw == null || raw.trim().isEmpty || !mounted) return;
    await _importRawText(raw);
  }

  Future<void> _showCustomSongMenu(CustomSong song) async {
    final item = SongListItem.fromCustom(song);
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                song.title,
                style: Theme.of(sheetContext).textTheme.titleMedium,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: song.artist != null && song.artist!.isNotEmpty
                  ? Text(song.artist!)
                  : null,
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.play_arrow_outlined),
              title: const Text('Open'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                unawaited(openSong(context, ref, item.ref));
              },
            ),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Edit'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                unawaited(context.push('${AppRoutes.editor}/${song.id}'));
              },
            ),
            ListTile(
              leading: const Icon(Icons.history),
              title: Text(
                'Version history (${song.versionHistory.length})',
              ),
              onTap: () {
                Navigator.of(sheetContext).pop();
                unawaited(showVersionHistorySheet(context, ref, song));
              },
            ),
            ListTile(
              leading: const Icon(Icons.drive_file_move_outlined),
              title: const Text('Move to folder'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                unawaited(_showMoveToFolderDialog(song));
              },
            ),
            ListTile(
              leading: const Icon(Icons.publish_outlined),
              title: Text(
                song.originalSongId != null
                    ? 'Propose improvement to catalog'
                    : 'Propose to catalog',
              ),
              onTap: () {
                Navigator.of(sheetContext).pop();
                unawaited(showProposeSongDialog(context, ref, song));
              },
            ),
            ListTile(
              leading: const Icon(Icons.ios_share_outlined),
              title: const Text('Export as .txt file'),
              onTap: () async {
                Navigator.of(sheetContext).pop();
                final exported = SongTextCodec.exportSongText(song);
                final saved = await ref
                    .read(platformBridgeProvider)
                    .saveTextFile(
                      suggestedName: SongTextCodec.suggestedSongFilename(song),
                      content: exported,
                      mimeType: 'text/plain',
                    );
                if (!saved) {
                  await Clipboard.setData(ClipboardData(text: exported));
                }
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        saved
                            ? 'Exported "${song.title}" as .txt'
                            : 'Song exported to clipboard',
                      ),
                    ),
                  );
                }
              },
            ),
            ListTile(
              leading: const Icon(Icons.copy_outlined),
              title: const Text('Copy as .txt (with metadata)'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                final exported = SongTextCodec.exportSongText(song);
                unawaited(Clipboard.setData(ClipboardData(text: exported)));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Song exported to clipboard')),
                );
              },
            ),
            ListTile(
              leading: Icon(
                Icons.delete_outline,
                color: Theme.of(sheetContext).colorScheme.error,
              ),
              title: Text(
                'Delete',
                style: TextStyle(
                  color: Theme.of(sheetContext).colorScheme.error,
                ),
              ),
              onTap: () async {
                Navigator.of(sheetContext).pop();
                await ref
                    .read(libraryControllerProvider.notifier)
                    .deleteCustomSong(song.id);
                final keepInSync = ref
                    .read(libraryControllerProvider)
                    .settings
                    .keepCustomSongsInSync;
                if (keepInSync) {
                  unawaited(
                    ref
                        .read(crossTrackServiceProvider)
                        .syncIfAutoEnabled(
                          keepInSync: true,
                          ignoreThrottle: true,
                        ),
                  );
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(libraryControllerProvider);
    if (library.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    final folders = ref
        .read(libraryControllerProvider.notifier)
        .getAllCustomFolders();
    final ordering = library.settings.customSongsOrdering;
    final colorScheme = Theme.of(context).colorScheme;

    final visibleSongs = _sortSongs(
      _openFolder == null
          ? library.customSongs
                .where((s) => s.folder == null || s.folder!.trim().isEmpty)
                .toList()
          : library.customSongs
                .where((s) => s.folder?.trim() == _openFolder)
                .toList(),
      ordering,
    );

    final existingIds = {for (final s in library.customSongs) s.id};
    final activeSelectedIds = _selectedSongIds.intersection(existingIds);
    final selectedSongs = library.customSongs
        .where((s) => activeSelectedIds.contains(s.id))
        .toList();
    final scopeSongs = _openFolder == null ? library.customSongs : visibleSongs;
    final allInScopeSelected =
        scopeSongs.isNotEmpty &&
        scopeSongs.every((s) => activeSelectedIds.contains(s.id));

    final body = Column(
      children: [
        // Compact CrossTrack & Google Drive Sync status bar at top of My Songs
        if (!_selectionMode) ...[
          Material(
            color: colorScheme.surfaceContainerLow,
            child: InkWell(
              onTap: () async {
                await showCrossTrackSheet(context, ref);
                await _refreshCrossTrackBadge();
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                child: Row(
                  children: [
                    Icon(
                      _driveSignedIn ? Icons.add_to_drive : Icons.sync_alt,
                      size: 18,
                      color: (_driveSignedIn || _crossTrackSessionId != null)
                          ? colorScheme.primary
                          : colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _driveSignedIn
                            ? (library.isDriveSyncing
                                  ? 'Syncing custom songs with Google Drive...'
                                  : 'Google Drive Sync active · tap for options')
                            : (_crossTrackSessionId != null
                                  ? 'CrossTrack guest active · tap to sync'
                                  : 'CrossTrack · sync across devices'),
                        style: Theme.of(context).textTheme.labelMedium
                            ?.copyWith(color: colorScheme.onSurfaceVariant),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (_driveSignedIn)
                      TextButton.icon(
                        onPressed: library.isDriveSyncing
                            ? null
                            : () => unawaited(_triggerImmediateDriveSync()),
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        icon: library.isDriveSyncing
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.sync, size: 16),
                        label: const Text('Sync now'),
                      )
                    else
                      Icon(
                        Icons.chevron_right,
                        size: 18,
                        color: colorScheme.onSurfaceVariant,
                      ),
                  ],
                ),
              ),
            ),
          ),
          const Divider(height: 1),
        ],
        // Selection action bar OR Folder breadcrumb / root actions bar
        if (_selectionMode)
          Material(
            color: colorScheme.secondaryContainer,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Cancel selection',
                    icon: const Icon(Icons.close),
                    onPressed: _exitSelectionMode,
                  ),
                  Expanded(
                    child: Text(
                      '${activeSelectedIds.length} selected',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: colorScheme.onSecondaryContainer,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    tooltip: allInScopeSelected ? 'Clear selection' : 'Select all',
                    icon: Icon(
                      allInScopeSelected ? Icons.deselect : Icons.select_all,
                    ),
                    onPressed: scopeSongs.isEmpty
                        ? null
                        : () {
                            setState(() {
                              if (allInScopeSelected) {
                                _selectedSongIds.removeAll(
                                  scopeSongs.map((s) => s.id),
                                );
                              } else {
                                _selectedSongIds.addAll(
                                  scopeSongs.map((s) => s.id),
                                );
                              }
                            });
                          },
                  ),
                  IconButton(
                    tooltip: 'Export selected as ZIP',
                    icon: const Icon(Icons.archive_outlined),
                    onPressed: selectedSongs.isEmpty
                        ? null
                        : () => unawaited(_exportSongsAsZip(selectedSongs)),
                  ),
                  IconButton(
                    tooltip: 'Delete selected',
                    icon: Icon(
                      Icons.delete_outline,
                      color: selectedSongs.isEmpty ? null : colorScheme.error,
                    ),
                    onPressed: selectedSongs.isEmpty
                        ? null
                        : () => unawaited(
                            _confirmDeleteSelected(selectedSongs),
                          ),
                  ),
                ],
              ),
            ),
          )
        else
          Material(
            color: colorScheme.surface,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                children: [
                  if (_openFolder != null) ...[
                    IconButton(
                      tooltip: 'All folders',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.arrow_back),
                      onPressed: () => setState(() => _openFolder = null),
                    ),
                    const Icon(Icons.folder_open, size: 18),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _openFolder!,
                        style: Theme.of(context).textTheme.titleSmall,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ] else ...[
                    OutlinedButton.icon(
                      onPressed: _createFolderDialog,
                      icon: const Icon(
                        Icons.create_new_folder_outlined,
                        size: 18,
                      ),
                      label: const Text('New folder'),
                    ),
                    const Spacer(),
                  ],
                  PopupMenuButton<CustomSongsOrdering>(
                    tooltip: 'Sort songs',
                    icon: const Icon(Icons.sort, size: 20),
                    onSelected: (next) => unawaited(
                      ref
                          .read(libraryControllerProvider.notifier)
                          .updateSettings(
                            library.settings.copyWith(
                              customSongsOrdering: next,
                            ),
                          ),
                    ),
                    itemBuilder: (context) => const [
                      PopupMenuItem(
                        value: CustomSongsOrdering.sortByTitle,
                        child: Text('Sort by title'),
                      ),
                      PopupMenuItem(
                        value: CustomSongsOrdering.sortByArtist,
                        child: Text('Sort by artist'),
                      ),
                      PopupMenuItem(
                        value: CustomSongsOrdering.sortByLatest,
                        child: Text('Newest first'),
                      ),
                      PopupMenuItem(
                        value: CustomSongsOrdering.sortByOldest,
                        child: Text('Oldest first'),
                      ),
                    ],
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'Import or export',
                    icon: const Icon(Icons.more_vert, size: 20),
                    onSelected: (action) {
                      if (action == 'select_songs') {
                        _enterSelectionMode();
                      } else if (action == 'import_file') {
                        unawaited(_importFromFile());
                      } else if (action == 'import_zip') {
                        unawaited(_importFromZipFile());
                      } else if (action == 'export_zip_all') {
                        unawaited(_exportSongsAsZip(library.customSongs));
                      } else if (action == 'import') {
                        unawaited(_showImportDialog());
                      } else if (action == 'export_json') {
                        final json = SongTextCodec.exportBulkJson(
                          library.customSongs,
                        );
                        final bridge = ref.read(platformBridgeProvider);
                        if (bridge.supportsNativeFilePicker) {
                          unawaited(
                            bridge.saveTextFile(
                              suggestedName: 'customsongs.json',
                              content: json,
                            ),
                          );
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Exported customsongs.json'),
                            ),
                          );
                        } else {
                          unawaited(
                            Clipboard.setData(ClipboardData(text: json)),
                          );
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('All custom songs copied as JSON'),
                            ),
                          );
                        }
                      } else if (action == 'drive') {
                        unawaited(showDriveSongsSheet(context, ref));
                      } else if (action == 'tutorial') {
                        unawaited(context.push(AppRoutes.editorTutorial));
                      }
                    },
                    itemBuilder: (context) => [
                      if (library.customSongs.isNotEmpty)
                        const PopupMenuItem(
                          value: 'select_songs',
                          child: ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.checklist),
                            title: Text('Select songs'),
                          ),
                        ),
                      if (ref.read(platformBridgeProvider).supportsNativeFilePicker)
                        const PopupMenuItem(
                          value: 'import_file',
                          child: ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.folder_open_outlined),
                            title: Text('Import from file (.txt / .pdf / .json)'),
                          ),
                        ),
                      if (ref.read(platformBridgeProvider).supportsNativeFilePicker)
                        const PopupMenuItem(
                          value: 'import_zip',
                          child: ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.unarchive_outlined),
                            title: Text('Import from ZIP (.zip)'),
                          ),
                        ),
                      if (library.customSongs.isNotEmpty)
                        const PopupMenuItem(
                          value: 'export_zip_all',
                          child: ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.archive_outlined),
                            title: Text('Export all as ZIP (.zip)'),
                          ),
                        ),
                      if (ref.read(driveBackupClientProvider).isConfigured)
                        const PopupMenuItem(
                          value: 'drive',
                          child: ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.add_to_drive),
                            title: Text('Open from Google Drive'),
                          ),
                        ),
                      const PopupMenuItem(
                        value: 'import',
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.file_upload_outlined),
                          title: Text('Paste .txt or JSON'),
                        ),
                      ),
                      if (library.customSongs.isNotEmpty)
                        const PopupMenuItem(
                          value: 'export_json',
                          child: ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.file_download_outlined),
                            title: Text('Export all as JSON'),
                          ),
                        ),
                      const PopupMenuItem(
                        value: 'tutorial',
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.school_outlined),
                          title: Text('Chord format guide'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        const Divider(height: 1),
        Expanded(
          child: (_openFolder == null && folders.isEmpty && visibleSongs.isEmpty)
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.library_music_outlined,
                          size: 48,
                          color: colorScheme.outline,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'No personal songs yet',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Tap "New song" below to write your own chords, save a copy of any catalog song, or import a .txt file.',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView(
                  key: PageStorageKey<String>(
                    'tab_custom_songs_${_openFolder ?? 'root'}',
                  ),
                  padding: const EdgeInsets.only(bottom: 84),
                  children: [
                    if (_openFolder == null)
                      for (final folder in folders) ...[
                        Builder(
                          builder: (context) {
                            final folderSongs = library.customSongs
                                .where((s) => s.folder?.trim() == folder)
                                .toList();
                            final count = folderSongs.length;
                            final selectedInFolder = folderSongs
                                .where((s) => activeSelectedIds.contains(s.id))
                                .length;
                            final allFolderSelected =
                                count > 0 && selectedInFolder == count;
                            return ListTile(
                              leading: _selectionMode
                                  ? Checkbox(
                                      tristate: true,
                                      value: selectedInFolder == 0
                                          ? false
                                          : (allFolderSelected ? true : null),
                                      onChanged: count == 0
                                          ? null
                                          : (_) => _toggleFolderSelection(
                                              folderSongs,
                                            ),
                                    )
                                  : Icon(
                                      Icons.folder,
                                      color: colorScheme.primary,
                                    ),
                              title: Text(folder),
                              subtitle: Text(
                                _selectionMode && selectedInFolder > 0
                                    ? '$selectedInFolder / $count selected'
                                    : '$count song${count == 1 ? '' : 's'}',
                              ),
                              trailing: _selectionMode
                                  ? IconButton(
                                      tooltip: 'Open folder',
                                      icon: const Icon(Icons.chevron_right),
                                      onPressed: () =>
                                          setState(() => _openFolder = folder),
                                    )
                                  : PopupMenuButton<String>(
                                      tooltip: 'Folder options',
                                      onSelected: (action) {
                                        if (action == 'rename') {
                                          unawaited(
                                            _renameFolderDialog(folder),
                                          );
                                        } else if (action == 'delete') {
                                          unawaited(
                                            _deleteFolderDialog(folder, count),
                                          );
                                        }
                                      },
                                      itemBuilder: (context) => const [
                                        PopupMenuItem(
                                          value: 'rename',
                                          child: Text('Rename folder'),
                                        ),
                                        PopupMenuItem(
                                          value: 'delete',
                                          child: Text('Delete folder'),
                                        ),
                                      ],
                                    ),
                              onTap: _selectionMode
                                  ? () => _toggleFolderSelection(folderSongs)
                                  : () => setState(() => _openFolder = folder),
                            );
                          },
                        ),
                        const Divider(height: 1),
                      ],
                    if (_openFolder != null && visibleSongs.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(32),
                        child: Center(
                          child: Text(
                            'This folder is empty. Tap "New song" to add one here.',
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                          ),
                        ),
                      ),
                    for (final song in visibleSongs) ...[
                      Builder(
                        builder: (context) {
                          final isSelected = activeSelectedIds.contains(song.id);
                          return ListTile(
                            selected: _selectionMode && isSelected,
                            selectedTileColor: colorScheme.primaryContainer
                                .withValues(alpha: 0.28),
                            leading: _selectionMode
                                ? Checkbox(
                                    value: isSelected,
                                    onChanged: (_) =>
                                        _toggleSongSelection(song.id),
                                  )
                                : Icon(
                                    Icons.edit_note,
                                    color: colorScheme.tertiary,
                                  ),
                            title: Text(
                              song.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle:
                                song.artist != null && song.artist!.isNotEmpty
                                ? Text(
                                    song.artist!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  )
                                : null,
                            trailing: _selectionMode
                                ? null
                                : Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        tooltip: 'Edit song',
                                        icon: const Icon(
                                          Icons.edit_outlined,
                                          size: 20,
                                        ),
                                        onPressed: () => unawaited(
                                          context.push(
                                            '${AppRoutes.editor}/${song.id}',
                                          ),
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: 'Song options',
                                        icon: const Icon(Icons.more_vert),
                                        onPressed: () => unawaited(
                                          _showCustomSongMenu(song),
                                        ),
                                      ),
                                    ],
                                  ),
                            onTap: _selectionMode
                                ? () => _toggleSongSelection(song.id)
                                : () => unawaited(
                                    openSong(
                                      context,
                                      ref,
                                      SongRef(songId: song.id, isCustom: true),
                                    ),
                                  ),
                            onLongPress: _selectionMode
                                ? () => _toggleSongSelection(song.id)
                                : () => _enterSelectionMode(song.id),
                          );
                        },
                      ),
                      const Divider(height: 1),
                    ],
                  ],
                ),
        ),
      ],
    );

    final fab = FloatingActionButton.extended(
      onPressed: () {
        final query = _openFolder != null
            ? '?folder=${Uri.encodeQueryComponent(_openFolder!)}'
            : '';
        unawaited(context.push('${AppRoutes.editor}/new$query'));
      },
      icon: const Icon(Icons.add),
      label: const Text('New song'),
    );

    // Note: wrap custom song rows with custom actions via callback or dedicated tile
    final content = Stack(
      children: [
        body,
        if (!_selectionMode)
          Positioned(
            right: 16,
            bottom: 16,
            child: fab,
          ),
      ],
    );

    if (_selectionMode || _openFolder != null) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          if (_selectionMode) {
            _exitSelectionMode();
          } else if (_openFolder != null) {
            setState(() => _openFolder = null);
          }
        },
        child: content,
      );
    }
    return content;
  }
}

class _TextInputDialog extends StatefulWidget {
  const _TextInputDialog({
    required this.title,
    required this.confirmLabel,
    this.labelText,
    this.hintText,
    this.initialValue = '',
    this.maxLines = 1,
  });

  final String title;
  final String confirmLabel;
  final String? labelText;
  final String? hintText;
  final String initialValue;
  final int maxLines;

  @override
  State<_TextInputDialog> createState() => _TextInputDialogState();
}

class _TextInputDialogState extends State<_TextInputDialog> {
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
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: widget.maxLines > 1 ? 440 : null,
        child: TextField(
          controller: _controller,
          autofocus: true,
          maxLines: widget.maxLines,
          decoration: InputDecoration(
            labelText: widget.labelText,
            hintText: widget.hintText,
            border: const OutlineInputBorder(),
          ),
          onSubmitted: widget.maxLines == 1
              ? (v) => Navigator.of(context).pop(v)
              : null,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}
