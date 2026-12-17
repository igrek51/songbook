import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../app/router.dart';
import '../../core/chords/chords.dart';
import '../../core/models/models.dart';
import '../../l10n/app_strings.dart';
import '../../platform/platform_bridge.dart';
import '../account/account_screens.dart';
import '../catalog/catalog_screens.dart';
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
  late final CustomSongsBackHandlerNotifier _backHandlerNotifier;

  @override
  void initState() {
    super.initState();
    _backHandlerNotifier = ref.read(customSongsBackHandlerProvider.notifier);
    unawaited(_initCrossTrack());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _backHandlerNotifier.setHandler(_handleBack);
    });
  }

  bool _handleBack() {
    if (!mounted) return false;
    if (_selectionMode) {
      _exitSelectionMode();
      return true;
    }
    if (_openFolder != null) {
      setState(() => _openFolder = null);
      return true;
    }
    return false;
  }

  @override
  void dispose() {
    Future<void>.microtask(() => _backHandlerNotifier.clearIf(_handleBack));
    super.dispose();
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
    final driveClient = ref.read(driveBackupClientProvider);
    await driveClient.resolveConfiguration();
    final driveSignedIn = await driveClient.isSignedIn();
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

  String _plSongs(int count) {
    final mod10 = count % 10;
    final mod100 = count % 100;
    if (count == 1) return '1 piosenka';
    if (mod10 >= 2 && mod10 <= 4 && (mod100 < 12 || mod100 > 14)) {
      return '$count piosenki';
    }
    return '$count piosenek';
  }

  String _plSongsAcc(int count) {
    final mod10 = count % 10;
    final mod100 = count % 100;
    if (count == 1) return '1 piosenkę';
    if (mod10 >= 2 && mod10 <= 4 && (mod100 < 12 || mod100 > 14)) {
      return '$count piosenki';
    }
    return '$count piosenek';
  }

  String _plSelectedSongs(int count) {
    final mod10 = count % 10;
    final mod100 = count % 100;
    if (count == 1) return '1 zaznaczoną piosenkę';
    if (mod10 >= 2 && mod10 <= 4 && (mod100 < 12 || mod100 > 14)) {
      return '$count zaznaczone piosenki';
    }
    return '$count zaznaczonych piosenek';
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
      final s = AppStrings.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            s.t(
              'CrossTrack synced (${result.pulledCount} pulled, ${result.pushedCount} pushed)',
              'CrossTrack zsynchronizowany (pobrano ${result.pulledCount}, wysłano ${result.pushedCount})',
            ),
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        final s = AppStrings.of(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              s.t(
                'Could not join CrossTrack session: $e',
                'Nie udało się dołączyć do sesji CrossTrack: $e',
              ),
            ),
          ),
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
      final s = AppStrings.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.upToDate
                ? s.t(
                    'Google Drive is up to date (${result.customSongsCount} songs)',
                    'Dysk Google jest aktualny (${_plSongs(result.customSongsCount)})',
                  )
                : s.t(
                    'Synced with Google Drive (${result.customSongsCount} songs)',
                    'Zsynchronizowano z Dyskiem Google (${_plSongs(result.customSongsCount)})',
                  ),
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        final s = AppStrings.of(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              s.t('Drive sync failed: $e', 'Błąd synchronizacji z Dyskiem: $e'),
            ),
          ),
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
    final s = AppStrings.of(context);
    final name = await _promptFolderName(
      title: s.t('New folder', 'Nowy folder'),
    );
    if (name == null || name.trim().isEmpty) return;
    await ref.read(libraryControllerProvider.notifier).createFolder(name);
  }

  Future<void> _renameFolderDialog(String oldName) async {
    final s = AppStrings.of(context);
    final next = await _promptFolderName(
      title: s.t('Rename folder', 'Zmień nazwę folderu'),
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
    final s = AppStrings.of(context);
    final action = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(s.t('Delete "$folderName"?', 'Usunąć "$folderName"?')),
        content: Text(
          songCount == 0
              ? s.t(
                  'This empty folder will be removed.',
                  'Ten pusty folder zostanie usunięty.',
                )
              : s.t(
                  'Choose whether to keep the $songCount song${songCount == 1 ? '' : 's'} as unfiled or delete them too.',
                  'Wybierz, czy przenieść ${_plSongsAcc(songCount)} poza foldery, czy również usunąć.',
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(s.cancelLabel),
          ),
          if (songCount > 0)
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop('delete_all'),
              child: Text(s.t('Delete songs too', 'Usuń też piosenki')),
            ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop('keep_songs'),
            child: Text(
              songCount > 0
                  ? s.t('Keep songs unfiled', 'Zachowaj bez folderu')
                  : s.deleteLabel,
            ),
          ),
        ],
      ),
    );
    if (action == null) return;
    await ref
        .read(libraryControllerProvider.notifier)
        .deleteFolder(folderName, deleteSongs: action == 'delete_all');
    if (!mounted) return;
    if (action == 'delete_all' &&
        ref.read(libraryControllerProvider).settings.keepCustomSongsInSync) {
      unawaited(
        ref
            .read(crossTrackServiceProvider)
            .syncIfAutoEnabled(keepInSync: true, ignoreThrottle: true),
      );
    }
    if (_openFolder == folderName && mounted) {
      setState(() => _openFolder = null);
    }
  }

  Future<String?> _promptFolderName({
    required String title,
    String initialValue = '',
  }) {
    final s = AppStrings.of(context);
    return showDialog<String>(
      context: context,
      builder: (dialogContext) => _TextInputDialog(
        title: title,
        labelText: s.t('Folder name', 'Nazwa folderu'),
        initialValue: initialValue,
        confirmLabel: s.saveLabel,
      ),
    );
  }

  Future<void> _showMoveToFolderDialog(CustomSong song) async {
    final s = AppStrings.of(context);
    final folders = ref
        .read(libraryControllerProvider.notifier)
        .getAllCustomFolders();
    final chosen = await showDialog<String?>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: Text(s.t('Move to folder', 'Przenieś do folderu')),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.of(dialogContext).pop(''),
            child: Row(
              children: [
                const Icon(Icons.folder_off_outlined, size: 18),
                const SizedBox(width: 10),
                Text(s.t('No folder (Unfiled)', 'Bez folderu')),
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

  String _titleFromFilename(String filename, AppStrings s) {
    final stripped = filename
        .replaceAll(RegExp(r'\.(txt|cho|chordpro|pdf|json)$', caseSensitive: false), '')
        .replaceAll(RegExp(r'[_-]+'), ' ')
        .trim();
    if (stripped.isEmpty) {
      return s.t('Imported Song', 'Zaimportowana piosenka');
    }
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
    final s = AppStrings.of(context);
    if (songs.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              s.t(
                'No songs selected to export.',
                'Nie wybrano piosenek do eksportu.',
              ),
            ),
          ),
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
              s.t(
                'Exported ${songs.length} song${songs.length == 1 ? '' : 's'} to $filename',
                'Wyeksportowano ${_plSongsAcc(songs.length)} do $filename',
              ),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              s.t('ZIP export failed: $e', 'Błąd eksportu ZIP: $e'),
            ),
          ),
        );
      }
    }
  }

  Future<void> _importFromZipFile() async {
    final s = AppStrings.of(context);
    try {
      final picked = await ref
          .read(platformBridgeProvider)
          .pickOpenBinaryFile(accept: '.zip,application/zip');
      if (picked == null || !mounted) return;
      if (!SongTextCodec.isZipBytes(picked.bytes)) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              s.t(
                '"${picked.name}" is not a valid ZIP archive.',
                '"${picked.name}" nie jest prawidłowym archiwum ZIP.',
              ),
            ),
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
              s.t(
                'No readable .txt song files found in "${picked.name}".',
                'Nie znaleziono czytelnych plików .txt z piosenkami w "${picked.name}".',
              ),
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
            s.t(
              'Imported $count song${count == 1 ? '' : 's'} from "${picked.name}"',
              'Zaimportowano ${_plSongsAcc(count)} z "${picked.name}"',
            ),
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              s.t('ZIP import failed: $e', 'Błąd importu ZIP: $e'),
            ),
          ),
        );
      }
    }
  }

  Future<void> _confirmDeleteSelected(List<CustomSong> selectedSongs) async {
    if (selectedSongs.isEmpty) return;
    final s = AppStrings.of(context);
    final count = selectedSongs.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          s.t(
            'Delete $count selected song${count == 1 ? '' : 's'}?',
            'Usunąć ${_plSelectedSongs(count)}?',
          ),
        ),
        content: Text(
          count == 1
              ? s.t(
                  '"${selectedSongs.first.title}" will be permanently removed from My Songs.',
                  '"${selectedSongs.first.title}" zostanie trwale usunięta z Własnych.',
                )
              : s.t(
                  'All $count selected custom songs will be permanently removed from My Songs.',
                  'Wszystkie zaznaczone piosenki ($count) zostaną trwale usunięte z Własnych.',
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
    if (confirmed != true || !mounted) return;

    final deletedCount = await ref
        .read(libraryControllerProvider.notifier)
        .deleteCustomSongs(selectedSongs.map((s) => s.id));
    if (!mounted) return;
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
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          s.t(
            'Deleted $deletedCount song${deletedCount == 1 ? '' : 's'}',
            'Usunięto ${_plSongsAcc(deletedCount)}',
          ),
        ),
      ),
    );
  }

  Future<void> _importFromFile() async {
    final s = AppStrings.of(context);
    final picked = await ref.read(platformBridgeProvider).pickOpenTextFile();
    if (picked == null || !mounted) return;
    if (picked.content.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            s.t(
              'No readable text found in the selected file.',
              'Nie znaleziono czytelnego tekstu w wybranym pliku.',
            ),
          ),
        ),
      );
      return;
    }
    await _importRawText(
      picked.content,
      fallbackTitle: _titleFromFilename(picked.name, s),
    );
  }

  Future<void> _importRawText(
    String raw, {
    String? fallbackTitle,
  }) async {
    final s = AppStrings.of(context);
    final resolvedFallback =
        fallbackTitle ?? s.t('Imported Song', 'Zaimportowana piosenka');
    final trimmed = raw.trim();
    try {
      var isBulkJson = false;
      if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
        try {
          final decoded = jsonDecode(trimmed);
          isBulkJson =
              decoded is List ||
              (decoded is Map &&
                  (decoded['songs'] is List ||
                      decoded['custom_songs'] is List));
        } catch (_) {
          // Not JSON (e.g. song starting with `[Am]` or `{artist:...}`).
          isBulkJson = false;
        }
      }
      if (isBulkJson) {
        final imported = SongTextCodec.importBulkJson(trimmed);
        final count = await ref
            .read(libraryControllerProvider.notifier)
            .importCustomSongs(imported);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                s.t(
                  'Imported $count song${count == 1 ? '' : 's'}',
                  'Zaimportowano ${_plSongsAcc(count)}',
                ),
              ),
            ),
          );
        }
      } else {
        final parsed = SongTextCodec.importSongText(
          trimmed,
          id: _uuid.v4().replaceAll('-', ''),
          fallbackTitle: resolvedFallback,
        );
        final withFolder = _openFolder != null && parsed.folder == null
            ? parsed.copyWith(folder: _openFolder)
            : parsed;
        await ref
            .read(libraryControllerProvider.notifier)
            .saveCustomSong(withFolder, recordHistorySnapshot: false);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                s.t(
                  'Imported "${withFolder.title}"',
                  'Zaimportowano "${withFolder.title}"',
                ),
              ),
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(s.t('Import failed: $e', 'Błąd importu: $e')),
          ),
        );
      }
    }
  }

  Future<void> _showImportDialog() async {
    final s = AppStrings.of(context);
    final raw = await showDialog<String>(
      context: context,
      builder: (dialogContext) => _TextInputDialog(
        title: s.t('Import song or JSON', 'Importuj piosenkę lub JSON'),
        hintText: s.t(
          'Paste a .txt / .cho / .chordpro song (or pick a .txt / .pdf file) or customsongs.json...',
          'Wklej piosenkę .txt / .cho / .chordpro (lub wybierz plik .txt / .pdf) albo customsongs.json...',
        ),
        confirmLabel: s.t('Import', 'Importuj'),
        maxLines: 10,
      ),
    );
    if (raw == null || raw.trim().isEmpty || !mounted) return;
    await _importRawText(raw);
  }

  Future<void> _showCustomSongMenu(CustomSong song) async {
    final s = AppStrings.of(context);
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
              title: Text(s.openLabel),
              onTap: () {
                Navigator.of(sheetContext).pop();
                unawaited(openSong(context, ref, item.ref));
              },
            ),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: Text(s.editLabel),
              onTap: () {
                Navigator.of(sheetContext).pop();
                unawaited(context.push('${AppRoutes.editor}/${song.id}'));
              },
            ),
            ListTile(
              leading: const Icon(Icons.history),
              title: Text(
                s.t(
                  'Version history (${song.versionHistory.length})',
                  'Historia wersji (${song.versionHistory.length})',
                ),
              ),
              onTap: () {
                Navigator.of(sheetContext).pop();
                unawaited(showVersionHistorySheet(context, ref, song));
              },
            ),
            ListTile(
              leading: const Icon(Icons.drive_file_move_outlined),
              title: Text(s.t('Move to folder', 'Przenieś do folderu')),
              onTap: () {
                Navigator.of(sheetContext).pop();
                unawaited(_showMoveToFolderDialog(song));
              },
            ),
            ListTile(
              leading: const Icon(Icons.publish_outlined),
              title: Text(
                song.originalSongId != null
                    ? s.t(
                        'Propose improvement to catalog',
                        'Zaproponuj poprawkę do katalogu',
                      )
                    : s.t('Propose to catalog', 'Zaproponuj do katalogu'),
              ),
              onTap: () {
                Navigator.of(sheetContext).pop();
                unawaited(showProposeSongDialog(context, ref, song));
              },
            ),
            ListTile(
              leading: const Icon(Icons.ios_share_outlined),
              title: Text(
                s.t('Export as .txt file', 'Eksportuj jako plik .txt'),
              ),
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
                            ? s.t(
                                'Exported "${song.title}" as .txt',
                                'Wyeksportowano "${song.title}" jako .txt',
                              )
                            : s.t(
                                'Song exported to clipboard',
                                'Skopiowano piosenkę do schowka',
                              ),
                      ),
                    ),
                  );
                }
              },
            ),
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
                final exported = SongTextCodec.exportSongText(song);
                unawaited(Clipboard.setData(ClipboardData(text: exported)));
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      s.t(
                        'Song exported to clipboard',
                        'Skopiowano piosenkę do schowka',
                      ),
                    ),
                  ),
                );
              },
            ),
            ListTile(
              leading: Icon(
                Icons.delete_outline,
                color: Theme.of(sheetContext).colorScheme.error,
              ),
              title: Text(
                s.deleteLabel,
                style: TextStyle(
                  color: Theme.of(sheetContext).colorScheme.error,
                ),
              ),
              onTap: () async {
                Navigator.of(sheetContext).pop();
                await ref
                    .read(libraryControllerProvider.notifier)
                    .deleteCustomSong(song.id);
                if (!mounted) return;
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
    final s = AppStrings.of(context);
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
                                  ? s.t(
                                      'Syncing custom songs with Google Drive...',
                                      'Synchronizowanie własnych piosenek z Dyskiem Google...',
                                    )
                                  : s.t(
                                      'Google Drive Sync active · tap for options',
                                      'Dysk Google aktywny · stuknij po opcje',
                                    ))
                            : (_crossTrackSessionId != null
                                  ? s.t(
                                      'CrossTrack guest active · tap to sync',
                                      'Sesja gościa CrossTrack · stuknij, aby zsynchronizować',
                                    )
                                  : s.t(
                                      'CrossTrack · sync across devices',
                                      'CrossTrack · synchronizacja między urządzeniami',
                                    )),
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
                        label: Text(s.syncNowLabel),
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
                    tooltip: s.t('Cancel selection', 'Anuluj zaznaczenie'),
                    icon: const Icon(Icons.close),
                    onPressed: _exitSelectionMode,
                  ),
                  Expanded(
                    child: Text(
                      s.t(
                        '${activeSelectedIds.length} selected',
                        'Zaznaczono: ${activeSelectedIds.length}',
                      ),
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: colorScheme.onSecondaryContainer,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    tooltip: allInScopeSelected
                        ? s.t('Clear selection', 'Odznacz wszystko')
                        : s.t('Select all', 'Zaznacz wszystko'),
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
                    tooltip: s.t(
                      'Export selected as ZIP',
                      'Eksportuj zaznaczone jako ZIP',
                    ),
                    icon: const Icon(Icons.archive_outlined),
                    onPressed: selectedSongs.isEmpty
                        ? null
                        : () => unawaited(_exportSongsAsZip(selectedSongs)),
                  ),
                  IconButton(
                    tooltip: s.t('Delete selected', 'Usuń zaznaczone'),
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
                      tooltip: s.t('All folders', 'Wszystkie foldery'),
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
                      label: Text(s.t('New folder', 'Nowy folder')),
                    ),
                    const Spacer(),
                  ],
                  PopupMenuButton<CustomSongsOrdering>(
                    tooltip: s.t('Sort songs', 'Sortuj piosenki'),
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
                    itemBuilder: (context) => [
                      PopupMenuItem(
                        value: CustomSongsOrdering.sortByTitle,
                        child: Text(s.t('Sort by title', 'Sortuj wg tytułu')),
                      ),
                      PopupMenuItem(
                        value: CustomSongsOrdering.sortByArtist,
                        child: Text(
                          s.t('Sort by artist', 'Sortuj wg artysty'),
                        ),
                      ),
                      PopupMenuItem(
                        value: CustomSongsOrdering.sortByLatest,
                        child: Text(s.t('Newest first', 'Od najnowszych')),
                      ),
                      PopupMenuItem(
                        value: CustomSongsOrdering.sortByOldest,
                        child: Text(s.t('Oldest first', 'Od najstarszych')),
                      ),
                    ],
                  ),
                  PopupMenuButton<String>(
                    tooltip: s.t('Import or export', 'Import lub eksport'),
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
                          final messenger = ScaffoldMessenger.of(context);
                          unawaited(
                            bridge
                                .saveTextFile(
                                  suggestedName: 'customsongs.json',
                                  content: json,
                                )
                                .then((saved) {
                                  if (!saved || !mounted) return;
                                  messenger.showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        s.t(
                                          'Exported customsongs.json',
                                          'Wyeksportowano customsongs.json',
                                        ),
                                      ),
                                    ),
                                  );
                                }),
                          );
                        } else {
                          unawaited(
                            Clipboard.setData(ClipboardData(text: json)),
                          );
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                s.t(
                                  'All custom songs copied as JSON',
                                  'Skopiowano wszystkie własne piosenki jako JSON',
                                ),
                              ),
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
                        PopupMenuItem(
                          value: 'select_songs',
                          child: ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.checklist),
                            title: Text(s.t('Select songs', 'Zaznacz piosenki')),
                          ),
                        ),
                      if (ref.read(platformBridgeProvider).supportsNativeFilePicker)
                        PopupMenuItem(
                          value: 'import_file',
                          child: ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.folder_open_outlined),
                            title: Text(
                              s.t(
                                'Import from file (.txt / .pdf / .json)',
                                'Importuj z pliku (.txt / .pdf / .json)',
                              ),
                            ),
                          ),
                        ),
                      if (ref.read(platformBridgeProvider).supportsNativeFilePicker)
                        PopupMenuItem(
                          value: 'import_zip',
                          child: ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.unarchive_outlined),
                            title: Text(
                              s.t(
                                'Import from ZIP (.zip)',
                                'Importuj z archiwum ZIP (.zip)',
                              ),
                            ),
                          ),
                        ),
                      if (library.customSongs.isNotEmpty)
                        PopupMenuItem(
                          value: 'export_zip_all',
                          child: ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.archive_outlined),
                            title: Text(
                              s.t(
                                'Export all as ZIP (.zip)',
                                'Eksportuj wszystko jako ZIP (.zip)',
                              ),
                            ),
                          ),
                        ),
                      if (ref.read(driveBackupClientProvider).isConfigured)
                        PopupMenuItem(
                          value: 'drive',
                          child: ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.add_to_drive),
                            title: Text(
                              s.t(
                                'Open from Google Drive',
                                'Otwórz z Dysku Google',
                              ),
                            ),
                          ),
                        ),
                      PopupMenuItem(
                        value: 'import',
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.file_upload_outlined),
                          title: Text(
                            s.t('Paste .txt or JSON', 'Wklej .txt lub JSON'),
                          ),
                        ),
                      ),
                      if (library.customSongs.isNotEmpty)
                        PopupMenuItem(
                          value: 'export_json',
                          child: ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.file_download_outlined),
                            title: Text(
                              s.t(
                                'Export all as JSON',
                                'Eksportuj wszystko jako JSON',
                              ),
                            ),
                          ),
                        ),
                      PopupMenuItem(
                        value: 'tutorial',
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.school_outlined),
                          title: Text(
                            s.t(
                              'Chord format guide',
                              'Poradnik formatowania chwytów',
                            ),
                          ),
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
                          s.t(
                            'No personal songs yet',
                            'Brak własnych piosenek',
                          ),
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          s.t(
                            'Tap "New song" below to write your own chords, save a copy of any catalog song, or import a .txt file.',
                            'Stuknij "Nowa piosenka" poniżej, aby napisać własne chwyty, zapisać kopię piosenki z katalogu lub zaimportować plik .txt.',
                          ),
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
                                    ? s.t(
                                        '$selectedInFolder / $count selected',
                                        'Zaznaczono $selectedInFolder / $count',
                                      )
                                    : s.t(
                                        '$count song${count == 1 ? '' : 's'}',
                                        _plSongs(count),
                                      ),
                              ),
                              trailing: _selectionMode
                                  ? IconButton(
                                      tooltip: s.t(
                                        'Open folder',
                                        'Otwórz folder',
                                      ),
                                      icon: const Icon(Icons.chevron_right),
                                      onPressed: () =>
                                          setState(() => _openFolder = folder),
                                    )
                                  : PopupMenuButton<String>(
                                      tooltip: s.t(
                                        'Folder options',
                                        'Opcje folderu',
                                      ),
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
                                      itemBuilder: (context) => [
                                        PopupMenuItem(
                                          value: 'rename',
                                          child: Text(
                                            s.t(
                                              'Rename folder',
                                              'Zmień nazwę folderu',
                                            ),
                                          ),
                                        ),
                                        PopupMenuItem(
                                          value: 'delete',
                                          child: Text(
                                            s.t(
                                              'Delete folder',
                                              'Usuń folder',
                                            ),
                                          ),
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
                            s.t(
                              'This folder is empty. Tap "New song" to add one here.',
                              'Ten folder jest pusty. Stuknij "Nowa piosenka", aby dodać piosenkę.',
                            ),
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
                                    color: colorScheme.primary,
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
                                        tooltip: s.t(
                                          'Edit song',
                                          'Edytuj piosenkę',
                                        ),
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
                                        tooltip: s.t(
                                          'Song options',
                                          'Opcje piosenki',
                                        ),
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
      label: Text(s.t('New song', 'Nowa piosenka')),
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
          child: Text(AppStrings.of(context).cancelLabel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}
