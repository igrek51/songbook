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
import '../../core/storage/storage_providers.dart';
import '../../l10n/app_strings.dart';
import '../../platform/chord_audio.dart';
import '../../platform/platform_bridge.dart';
import '../catalog/library_controller.dart';
import '../preview/lyrics_canvas.dart';
import '../preview/preview_panels.dart';
import '../settings/backup_service.dart';
import 'lyrics_editor_toolbar.dart';

/// Modal bottom sheet showing rolling local version history snapshots for a
/// custom song with line-by-line diff preview and one-tap restore.
Future<CustomSong?> showVersionHistorySheet(
  BuildContext context,
  WidgetRef ref,
  CustomSong song,
) {
  return showModalBottomSheet<CustomSong>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => _VersionHistorySheet(song: song),
  );
}

class _VersionHistorySheet extends ConsumerStatefulWidget {
  const _VersionHistorySheet({required this.song});

  final CustomSong song;

  @override
  ConsumerState<_VersionHistorySheet> createState() =>
      _VersionHistorySheetState();
}

class _VersionHistorySheetState extends ConsumerState<_VersionHistorySheet> {
  int _selectedIdx = 0;

  String _formatTimestamp(AppStrings s, int ms) {
    if (ms <= 0) return s.t('Earlier version', 'Wcześniejsza wersja');
    final dt = DateTime.fromMillisecondsSinceEpoch(ms).toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${dt.year}-${two(dt.month)}-${two(dt.day)} ${two(dt.hour)}:${two(dt.minute)}';
  }

  List<(String, int)> _computeSimpleDiff(
    AppStrings s,
    String oldText,
    String newText,
  ) {
    final oldLines = oldText.split('\n');
    final newLines = newText.split('\n');
    final oldSet = oldLines.toSet();
    final newSet = newLines.toSet();
    final rows = <(String, int)>[];
    for (final line in oldLines) {
      if (!newSet.contains(line)) {
        rows.add(('- $line', -1));
      }
    }
    for (final line in newLines) {
      if (!oldSet.contains(line)) {
        rows.add(('+ $line', 1));
      }
    }
    if (rows.isEmpty) {
      rows.add((
        s.t('(No lyric line differences)', '(Brak różnic w tekście)'),
        0,
      ));
    }
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final history = widget.song.versionHistory;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: history.isEmpty
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    s.t('Version History', 'Historia wersji'),
                    style: theme.textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    s.t(
                      'No previous versions yet. Every time you save edits, Songbook keeps up to 10 snapshots automatically.',
                      'Brak wcześniejszych wersji. Przy każdym zapisie Songbook automatycznie zachowuje do 10 kopii.',
                    ),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              )
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      s.t('Version History', 'Historia wersji'),
                      style: theme.textTheme.titleLarge,
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 44,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: history.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 8),
                        itemBuilder: (context, idx) => ChoiceChip(
                          label: Text(
                            _formatTimestamp(s, history[idx].savedAtMs),
                          ),
                          selected: idx == _selectedIdx,
                          onSelected: (_) => setState(() => _selectedIdx = idx),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Builder(
                      builder: (context) {
                        final snap = history[_selectedIdx.clamp(
                          0,
                          history.length - 1,
                        )];
                        final diff = _computeSimpleDiff(
                          s,
                          snap.content,
                          widget.song.content,
                        );
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              s.t(
                                'Changes since this snapshot',
                                'Zmiany od tej wersji',
                              ),
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Container(
                              constraints: const BoxConstraints(maxHeight: 220),
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: colorScheme.surfaceContainerLow,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: colorScheme.outlineVariant,
                                ),
                              ),
                              child: SingleChildScrollView(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    for (final (line, sign) in diff)
                                      Text(
                                        line,
                                        style: TextStyle(
                                          fontFamily: 'RobotoMono',
                                          fontSize: 12,
                                          color: sign < 0
                                              ? colorScheme.error
                                              : (sign > 0
                                                    ? colorScheme.primary
                                                    : colorScheme
                                                          .onSurfaceVariant),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            FilledButton.icon(
                              onPressed: () async {
                                final restored = await ref
                                    .read(libraryControllerProvider.notifier)
                                    .restoreCustomSongSnapshot(
                                      widget.song.id,
                                      snap,
                                    );
                                if (context.mounted) {
                                  Navigator.of(context).pop(restored);
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        s.t(
                                          'Previous version restored',
                                          'Przywrócono wcześniejszą wersję',
                                        ),
                                      ),
                                    ),
                                  );
                                }
                              },
                              icon: const Icon(Icons.restore),
                              label: Text(
                                s.t(
                                  'Restore this version',
                                  'Przywróć tę wersję',
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}

/// Full-featured Song Editor screen with collapsible Metadata card, monospace
/// lyrics area, live validation, compact shortcut bar + 11 Chord Tools sheet,
/// AI Composer sheet (Compose & Edit prompt builder), and live Preview (side-by-side
/// on wide screens).
class SongEditorScreen extends ConsumerStatefulWidget {
  const SongEditorScreen({
    super.key,
    this.songId,
    this.initialFolder,
    this.driveFileId,
    this.driveFileName,
    this.initialDriveText,
    this.initialDriveModifiedTime,
  });

  final String? songId;
  final String? initialFolder;
  final String? driveFileId;
  final String? driveFileName;
  final String? initialDriveText;
  final DateTime? initialDriveModifiedTime;

  bool get isDriveLiveEdit =>
      driveFileId != null && driveFileId!.trim().isNotEmpty;

  @override
  ConsumerState<SongEditorScreen> createState() => _SongEditorScreenState();
}

class _SongEditorScreenState extends ConsumerState<SongEditorScreen> {
  static const _uuid = Uuid();
  static const double _splitPreviewBreakpoint = 840;
  static const String _newFolderSentinel = '__create_new_folder__';

  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _artistController = TextEditingController();
  final TextEditingController _lyricsController = TextEditingController();
  final TextEditingController _tempoController = TextEditingController();
  final TextEditingController _metreController = TextEditingController();
  final TextEditingController _strummingController = TextEditingController();
  final TextEditingController _languageController = TextEditingController();
  final TextEditingController _commentController = TextEditingController();

  final LyricsCanvasController _previewController = LyricsCanvasController();
  final FocusNode _artistFocusNode = FocusNode();
  final FocusNode _lyricsFocusNode = FocusNode();
  late final LyricsEditorSession _editorSession;

  CustomSong? _editingSong;
  ChordsNotation _notation = ChordsNotation.english;
  String? _folder;
  int? _key;
  int? _capo;
  DateTime? _driveModifiedTime;
  bool _showMobilePreview = false;
  ChordsDisplayStyle? _previewStyleOverride;
  bool _initialized = false;
  bool _isDirty = false;
  bool _isApplyingDraft = false;
  String? _draftStorageKey;
  Timer? _draftSaveTimer;
  AppLifecycleListener? _lifecycleListener;
  ({int savedAtMs, Map<String, String> fields})? _pendingDraft;
  Map<String, String> _savedFieldSnapshot = const {};

  static const Duration _draftAutosaveDelay = Duration(milliseconds: 800);

  static String editorDraftKeyForSong({
    String? songId,
    String? driveFileId,
  }) {
    if (driveFileId != null && driveFileId.trim().isNotEmpty) {
      return 'songbook.editor_draft_v1:drive:${driveFileId.trim()}';
    }
    if (songId != null && songId.isNotEmpty && songId != 'new') {
      return 'songbook.editor_draft_v1:song:$songId';
    }
    return 'songbook.editor_draft_v1:new';
  }

  Map<String, String> _captureFieldSnapshot() => {
    'title': _titleController.text,
    'artist': _artistController.text,
    'lyrics': _lyricsController.text,
    'tempo': _tempoController.text,
    'metre': _metreController.text,
    'strumming': _strummingController.text,
    'language': _languageController.text,
    'comment': _commentController.text,
    'folder': _folder ?? '',
    'key': _key?.toString() ?? '',
    'capo': _capo?.toString() ?? '',
    'notation': _notation.name,
  };

  bool _hasFieldChanges() {
    final now = _captureFieldSnapshot();
    for (final entry in now.entries) {
      if (_savedFieldSnapshot[entry.key] != entry.value) return true;
    }
    return false;
  }

  static bool _snapshotsEqual(
    Map<String, String> a,
    Map<String, String> b,
  ) {
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      if (b[entry.key] != entry.value) return false;
    }
    return true;
  }

  void _syncDirtyAndDraft({bool triggerSetState = true}) {
    if (!_initialized || _isApplyingDraft) return;
    final dirty = _hasFieldChanges();
    _isDirty = dirty;
    if (dirty && _pendingDraft != null) {
      _pendingDraft = null;
    }
    if (triggerSetState && mounted) {
      setState(() {});
    }
    if (ref.read(libraryControllerProvider).settings.editorAutosaveDrafts) {
      _scheduleDraftSave();
    }
  }

  void _scheduleDraftSave() {
    _draftSaveTimer?.cancel();
    _draftSaveTimer = Timer(_draftAutosaveDelay, () {
      unawaited(_persistOrClearDraftNow());
    });
  }

  Future<void> _persistOrClearDraftNow() async {
    _draftSaveTimer?.cancel();
    _draftSaveTimer = null;
    if (!_initialized || !mounted) return;
    final key = _draftStorageKey;
    if (key == null) return;
    if (!ref.read(libraryControllerProvider).settings.editorAutosaveDrafts) {
      return;
    }
    final kv = ref.read(secureKvStoreProvider);
    if (!_hasFieldChanges()) {
      await kv.delete(key);
      return;
    }
    final payload = jsonEncode({
      'saved_at_ms': DateTime.now().millisecondsSinceEpoch,
      'fields': _captureFieldSnapshot(),
    });
    await kv.write(key, payload);
  }

  Future<void> _clearStoredDraft(String? key) async {
    _draftSaveTimer?.cancel();
    _draftSaveTimer = null;
    if (key == null) return;
    try {
      await ref.read(secureKvStoreProvider).delete(key);
    } catch (_) {}
  }

  Future<void> _loadPendingDraftIfEnabled() async {
    final key = _draftStorageKey;
    if (key == null) return;
    if (!ref.read(libraryControllerProvider).settings.editorAutosaveDrafts) {
      return;
    }
    try {
      final raw = await ref.read(secureKvStoreProvider).read(key);
      if (raw == null || raw.isEmpty || !mounted) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final rawFields = decoded['fields'];
      if (rawFields is! Map) return;
      final fields = rawFields.map(
        (k, v) => MapEntry(k.toString(), v?.toString() ?? ''),
      );
      if (_snapshotsEqual(fields, _savedFieldSnapshot)) {
        await _clearStoredDraft(key);
        return;
      }
      if (!mounted || _hasFieldChanges()) return;
      final savedAtMs = (decoded['saved_at_ms'] as num?)?.toInt() ?? 0;
      setState(() {
        _pendingDraft = (savedAtMs: savedAtMs, fields: fields);
      });
    } catch (_) {
      // Ignore malformed draft blobs safely.
    }
  }

  void _restorePendingDraft() {
    final draft = _pendingDraft;
    if (draft == null) return;
    final fields = draft.fields;
    _isApplyingDraft = true;
    try {
      _titleController.text = fields['title'] ?? '';
      _artistController.text = fields['artist'] ?? '';
      _lyricsController.text = fields['lyrics'] ?? '';
      _tempoController.text = fields['tempo'] ?? '';
      _metreController.text = fields['metre'] ?? '';
      _strummingController.text = fields['strumming'] ?? '';
      _languageController.text = fields['language'] ?? '';
      _commentController.text = fields['comment'] ?? '';
      final folder = fields['folder'] ?? '';
      _folder = folder.isEmpty ? null : folder;
      _key = int.tryParse(fields['key'] ?? '');
      _capo = int.tryParse(fields['capo'] ?? '');
      final notationName = fields['notation'];
      if (notationName != null && notationName.isNotEmpty) {
        for (final candidate in ChordsNotation.values) {
          if (candidate.name == notationName) {
            _notation = candidate;
            break;
          }
        }
      }
      _editorSession.resetTracking();
      _editorSession.runValidation();
    } finally {
      _isApplyingDraft = false;
    }
    setState(() {
      _pendingDraft = null;
      _isDirty = _hasFieldChanges();
    });
  }

  void _discardPendingDraft() {
    final key = _draftStorageKey;
    setState(() => _pendingDraft = null);
    unawaited(_clearStoredDraft(key));
  }

  String _formatDraftTime(AppStrings s, int savedAtMs) {
    if (savedAtMs <= 0) {
      return s.t('Unsaved draft available', 'Dostępny niezapisany szkic');
    }
    final dt = DateTime.fromMillisecondsSinceEpoch(savedAtMs).toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    final stamp = '${two(dt.hour)}:${two(dt.minute)}';
    return s.t(
      'Unsaved draft from $stamp',
      'Niezapisany szkic z $stamp',
    );
  }

  @override
  void initState() {
    super.initState();
    _driveModifiedTime = widget.initialDriveModifiedTime;
    try {
      _lifecycleListener = AppLifecycleListener(
        onInactive: () => unawaited(_persistOrClearDraftNow()),
        onPause: () => unawaited(_persistOrClearDraftNow()),
        onDetach: () => unawaited(_persistOrClearDraftNow()),
      );
    } catch (_) {
      // Non-binding test environments may not initialize WidgetsBinding.
    }
    _editorSession = LyricsEditorSession(
      textController: _lyricsController,
      focusNode: _lyricsFocusNode,
      getNotation: () => _notation,
      getForceSharpNotes: () =>
          ref.read(libraryControllerProvider).settings.forceSharpNotes,
      getTrimWhitespaces: () =>
          ref.read(libraryControllerProvider).settings.trimWhitespaces,
      isMounted: () => mounted,
      onStateChanged: () => _syncDirtyAndDraft(),
    );
    _lyricsController.addListener(_onLyricsChanged);
    _titleController.addListener(_markDirty);
    _artistController.addListener(_markDirty);
    _tempoController.addListener(_markDirty);
    _metreController.addListener(_markDirty);
    _strummingController.addListener(_markDirty);
    _languageController.addListener(_markDirty);
    _commentController.addListener(_markDirty);
  }

  void _markDirty() => _syncDirtyAndDraft();

  void _loadSongIntoControllers(
    CustomSong song,
    ChordsNotation fallbackNotation,
  ) {
    _editingSong = song;
    _titleController.text = song.title;
    _artistController.text = song.artist ?? '';
    _lyricsController.text = song.content;
    _notation = song.chordsNotation ?? fallbackNotation;
    _folder = song.folder;
    _key = song.key;
    _capo = song.capo;
    _tempoController.text = song.tempoBpm?.toString() ?? '';
    _metreController.text = song.metre ?? '';
    _strummingController.text = song.strummingPattern ?? '';
    _languageController.text = song.language ?? '';
    _commentController.text = song.comment ?? '';
    _editorSession.resetTracking();
    _savedFieldSnapshot = _captureFieldSnapshot();
    _isDirty = false;
  }

  void _initFromLibrary(LibraryState library) {
    if (_initialized) return;

    if (widget.isDriveLiveEdit) {
      final fallbackTitle = (widget.driveFileName ?? 'Drive Song')
          .replaceAll(RegExp(r'\.(txt|cho|chordpro)$', caseSensitive: false), '')
          .replaceAll(RegExp(r'[_-]+'), ' ')
          .trim();
      final parsed = SongTextCodec.importSongText(
        widget.initialDriveText ?? '',
        id: 'drive-${widget.driveFileId}',
        fallbackTitle: fallbackTitle.isEmpty ? 'Drive Song' : fallbackTitle,
      );
      _loadSongIntoControllers(parsed, library.settings.chordsNotation);
      _draftStorageKey = editorDraftKeyForSong(driveFileId: widget.driveFileId);
      _initialized = true;
      unawaited(_loadPendingDraftIfEnabled());
      return;
    }

    // Wait for local store hydration on cold-open / deep-link to `/editor/:id`.
    if (library.isLoading) return;

    if (widget.songId != null && widget.songId != 'new') {
      final found = library.customSongs
          .where((s) => s.id == widget.songId)
          .firstOrNull;
      if (found != null) {
        _loadSongIntoControllers(found, library.settings.chordsNotation);
        _draftStorageKey = editorDraftKeyForSong(songId: found.id);
        _initialized = true;
        unawaited(_loadPendingDraftIfEnabled());
        return;
      }
    }

    _notation = library.settings.chordsNotation;
    _folder = widget.initialFolder;
    _editorSession.resetTracking();
    _savedFieldSnapshot = _captureFieldSnapshot();
    _isDirty = false;
    _draftStorageKey = editorDraftKeyForSong(songId: widget.songId);
    _initialized = true;
    unawaited(_loadPendingDraftIfEnabled());
  }

  void _onLyricsChanged() {
    if (!_initialized || _isApplyingDraft) return;
    _editorSession.handleTextFieldChanged();
  }

  void _toggleMobilePreview() {
    final next = !_showMobilePreview;
    if (next) {
      FocusScope.of(context).unfocus();
    }
    setState(() => _showMobilePreview = next);
  }

  void _toggleDesktopPreview() {
    final settings = ref.read(libraryControllerProvider).settings;
    unawaited(
      ref
          .read(libraryControllerProvider.notifier)
          .updateSettings(
            settings.copyWith(editorShowPreview: !settings.editorShowPreview),
          ),
    );
  }

  void _undo() => _editorSession.undo();

  void _redo() => _editorSession.redo();

  CustomSong _buildCurrentDraftSong() {
    final metadata = Map<String, Object?>.of(_editingSong?.metadata ?? const {});
    final bpm = int.tryParse(_tempoController.text.trim());
    if (bpm != null && bpm > 0) {
      metadata['tempo_bpm'] = bpm;
    } else {
      metadata.remove('tempo_bpm');
    }
    final metre = _metreController.text.trim();
    if (metre.isNotEmpty) {
      metadata['metre'] = metre;
    } else {
      metadata.remove('metre');
    }
    final strum = _strummingController.text.trim();
    if (strum.isNotEmpty) {
      metadata['strumming_pattern'] = strum;
    } else {
      metadata.remove('strumming_pattern');
    }
    if (_key != null && _key! >= 0 && _key! <= 11) {
      metadata['key'] = _key;
    } else {
      metadata.remove('key');
    }
    if (_capo != null && _capo! >= 1 && _capo! <= 12) {
      metadata['capo'] = _capo;
    } else {
      metadata.remove('capo');
    }
    final comment = _commentController.text.trim();
    if (comment.isNotEmpty) {
      metadata['comment'] = comment;
    } else {
      metadata.remove('comment');
    }

    final title = _titleController.text.trim();
    final artist = _artistController.text.trim();
    final language = _languageController.text.trim().toLowerCase();

    return CustomSong(
      id: _editingSong?.id ?? _uuid.v4().replaceAll('-', ''),
      title: title,
      artist: artist.isEmpty ? null : artist,
      content: _lyricsController.text,
      folder: _folder != null && _folder!.trim().isNotEmpty
          ? _folder!.trim()
          : null,
      versionNumber: _editingSong?.versionNumber ?? 1,
      createTimeMs: _editingSong?.createTimeMs ?? 0,
      updateTimeMs: DateTime.now().millisecondsSinceEpoch,
      chordsNotation: _notation,
      language: language.isEmpty ? null : language,
      metadata: metadata,
      originalSongId: _editingSong?.originalSongId,
      originalSongLegacyId: _editingSong?.originalSongLegacyId,
      versionHistory: _editingSong?.versionHistory ?? const [],
    );
  }

  Future<bool> _saveSong({bool popOnSuccess = true}) async {
    final s = AppStrings.of(context);
    final title = _titleController.text.trim();
    if (title.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            s.t('Please enter a song title.', 'Podaj tytuł piosenki.'),
          ),
        ),
      );
      unawaited(_showMetadataSheet());
      return false;
    }

    final song = _buildCurrentDraftSong();

    if (widget.isDriveLiveEdit) {
      try {
        final driveClient = ref.read(driveBackupClientProvider);
        if (_driveModifiedTime != null) {
          final remoteMeta = await driveClient.getDriveFileMetadata(
            widget.driveFileId!,
          );
          if (remoteMeta?.modifiedTime != null &&
              remoteMeta!.modifiedTime!.isAfter(_driveModifiedTime!) &&
              mounted) {
            final overwrite = await showDialog<bool>(
              context: context,
              builder: (dialogContext) => AlertDialog(
                title: Text(
                  s.t('File changed on Google Drive', 'Plik został zmieniony na Dysku'),
                ),
                content: Text(
                  s.t(
                    'This file was modified on Google Drive after you opened it. Overwrite with your local edits?',
                    'Ten plik został zmodyfikowany na Dysku Google po jego otwarciu. Nadpisać lokalnymi zmianami?',
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(dialogContext).pop(false),
                    child: Text(s.cancelLabel),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.of(dialogContext).pop(true),
                    child: Text(s.t('Overwrite', 'Nadpisz')),
                  ),
                ],
              ),
            );
            if (overwrite != true || !mounted) return false;
          }
        }
        final exported = SongTextCodec.exportSongText(song);
        await driveClient.saveDriveFileInPlace(widget.driveFileId!, exported);
        final updatedMeta = await driveClient.getDriveFileMetadata(
          widget.driveFileId!,
        );
        if (!mounted) return false;
        final prevDraftKey = _draftStorageKey;
        setState(() {
          _editingSong = song;
          _driveModifiedTime = updatedMeta?.modifiedTime ?? DateTime.now().toUtc();
          _savedFieldSnapshot = _captureFieldSnapshot();
          _isDirty = false;
          _pendingDraft = null;
        });
        unawaited(_clearStoredDraft(prevDraftKey));
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              s.t(
                'Saved "${widget.driveFileName ?? song.title}" to Google Drive',
                'Zapisano "${widget.driveFileName ?? song.title}" na Dysku Google',
              ),
            ),
          ),
        );
        if (popOnSuccess && context.canPop()) {
          context.pop();
        }
        return true;
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                s.t(
                  'Failed to save to Google Drive: $e',
                  'Nie udało się zapisać na Dysku Google: $e',
                ),
              ),
            ),
          );
        }
        return false;
      }
    }

    final saved = await ref
        .read(libraryControllerProvider.notifier)
        .saveCustomSong(song);
    if (!mounted) return false;
    final prevDraftKey = _draftStorageKey;
    setState(() {
      _editingSong = saved;
      _draftStorageKey = editorDraftKeyForSong(songId: saved.id);
      _savedFieldSnapshot = _captureFieldSnapshot();
      _isDirty = false;
      _pendingDraft = null;
    });
    unawaited(_clearStoredDraft(prevDraftKey));
    if (prevDraftKey != _draftStorageKey) {
      unawaited(_clearStoredDraft(_draftStorageKey));
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          s.t('Saved "${saved.title}"', 'Zapisano "${saved.title}"'),
        ),
      ),
    );
    if (popOnSuccess && context.canPop()) {
      context.pop();
    }
    return true;
  }

  Future<void> _handleBackWithUnsavedChanges() async {
    final s = AppStrings.of(context);
    final action = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(s.t('Unsaved changes', 'Niezapisane zmiany')),
        content: Text(
          s.t(
            'You have unsaved edits in this song. Save before leaving?',
            'Masz niezapisane zmiany w tej piosence. Zapisać przed wyjściem?',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop('keep'),
            child: Text(s.t('Keep editing', 'Edytuj dalej')),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop('discard'),
            child: Text(
              s.t('Discard', 'Odrzuć'),
              style: TextStyle(color: Theme.of(dialogContext).colorScheme.error),
            ),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop('save'),
            child: Text(s.saveLabel),
          ),
        ],
      ),
    );
    if (!mounted || action == null || action == 'keep') return;
    if (action == 'discard') {
      final draftKey = _draftStorageKey;
      setState(() {
        _isDirty = false;
        _pendingDraft = null;
      });
      unawaited(_clearStoredDraft(draftKey));
      if (context.canPop()) {
        context.pop();
      } else {
        context.go(AppRoutes.customSongs);
      }
      return;
    }
    if (action == 'save') {
      final saved = await _saveSong(popOnSuccess: true);
      if (saved && mounted && !context.canPop()) {
        context.go(AppRoutes.customSongs);
      }
    }
  }

  Future<String?> _promptNewFolderName() async {
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => const _NewFolderDialog(),
    );
    final trimmed = result?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    return trimmed;
  }

  List<String> _metadataSummaryParts(AppStrings s, LibraryState library) {
    final parts = <String>[];
    final title = _titleController.text.trim();
    final artist = _artistController.text.trim();
    if (title.isNotEmpty && artist.isNotEmpty) {
      parts.add('$title - $artist');
    } else if (title.isNotEmpty) {
      parts.add(title);
    } else if (artist.isNotEmpty) {
      parts.add(artist);
    }
    if (_key != null && _key! >= 0 && _key! <= 11) {
      final keyLabel = ChordNames.formatMajorKeyPair(
        library.settings.chordsNotation,
        MajorKey.fromTonic(_key!),
        forceSharps: library.settings.forceSharpNotes,
      );
      parts.add(s.t('Key: $keyLabel', 'Tonacja: $keyLabel'));
    }
    if (_capo != null && _capo! >= 1 && _capo! <= 12) {
      parts.add(s.t('Capo $_capo', 'Kapo $_capo'));
    }
    final tempo = _tempoController.text.trim();
    if (tempo.isNotEmpty) {
      parts.add('$tempo BPM');
    }
    final metre = _metreController.text.trim();
    if (metre.isNotEmpty) {
      parts.add(metre);
    }
    final strum = _strummingController.text.trim();
    if (strum.isNotEmpty) {
      parts.add(strum);
    }
    final lang = _languageController.text.trim();
    if (lang.isNotEmpty) {
      parts.add(lang.toUpperCase());
    }
    final folder = _folder?.trim();
    if (folder != null && folder.isNotEmpty) {
      parts.add(s.t('Folder: $folder', 'Folder: $folder'));
    }
    if (_notation != library.settings.chordsNotation) {
      parts.add(chordsNotationLabel(_notation, s));
    }
    if (_commentController.text.trim().isNotEmpty) {
      parts.add(s.t('Notes', 'Notatki'));
    }
    return parts;
  }

  Future<void> _showMetadataSheet() async {
    final s = AppStrings.of(context);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, sheetSetState) {
          final folders = ref
              .read(libraryControllerProvider.notifier)
              .getAllCustomFolders();
          final viewInsets = MediaQuery.viewInsetsOf(sheetContext);
          return Padding(
            padding: EdgeInsets.only(bottom: viewInsets.bottom),
            child: SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            s.t('Song metadata', 'Metadane piosenki'),
                            style: Theme.of(sheetContext).textTheme.titleLarge,
                          ),
                        ),
                        FilledButton.tonal(
                          onPressed: () => Navigator.of(sheetContext).pop(),
                          child: Text(s.doneLabel),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _titleController,
                      decoration: InputDecoration(
                        labelText: s.t('Title', 'Tytuł'),
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    RawAutocomplete<String>(
                      textEditingController: _artistController,
                      focusNode: _artistFocusNode,
                      optionsBuilder: (textEditingValue) {
                        final query = textEditingValue.text.trim().toLowerCase();
                        if (query.length < 2) {
                          return const Iterable<String>.empty();
                        }
                        final lib = ref.read(libraryControllerProvider);
                        return _knownArtists(lib)
                            .where((a) => a.toLowerCase().contains(query))
                            .take(8);
                      },
                      fieldViewBuilder: (context, ctrl, focusNode, onSubmitted) {
                        return TextField(
                          controller: ctrl,
                          focusNode: focusNode,
                          decoration: InputDecoration(
                            labelText: s.t('Artist', 'Artysta'),
                            border: const OutlineInputBorder(),
                            isDense: true,
                          ),
                        );
                      },
                      optionsViewBuilder: (context, onSelected, options) {
                        return Align(
                          alignment: Alignment.topLeft,
                          child: Material(
                            elevation: 4,
                            borderRadius: BorderRadius.circular(8),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(
                                maxHeight: 200,
                                maxWidth: 280,
                              ),
                              child: ListView.builder(
                                padding: EdgeInsets.zero,
                                shrinkWrap: true,
                                itemCount: options.length,
                                itemBuilder: (context, index) {
                                  final opt = options.elementAt(index);
                                  return ListTile(
                                    dense: true,
                                    title: Text(opt),
                                    onTap: () => onSelected(opt),
                                  );
                                },
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 10),
                    Builder(
                      builder: (ctx) {
                        final libSettings = ref
                            .read(libraryControllerProvider)
                            .settings;
                        return Row(
                          children: [
                            Expanded(
                              child: DropdownButtonFormField<int?>(
                                initialValue: _key,
                                isExpanded: true,
                                decoration: InputDecoration(
                                  labelText: s.t('Key', 'Tonacja'),
                                  border: const OutlineInputBorder(),
                                  isDense: true,
                                ),
                                items: [
                                  DropdownMenuItem<int?>(
                                    value: null,
                                    child: Text(
                                      s.t('Auto-detect', 'Automatyczna'),
                                    ),
                                  ),
                                  for (var i = 0; i < 12; i++)
                                    DropdownMenuItem<int?>(
                                      value: i,
                                      child: Text(
                                        ChordNames.formatMajorKeyPair(
                                          libSettings.chordsNotation,
                                          MajorKey.fromTonic(i),
                                          forceSharps:
                                              libSettings.forceSharpNotes,
                                        ),
                                      ),
                                    ),
                                ],
                                onChanged: (v) {
                                  setState(() {
                                    _key = v;
                                    _syncDirtyAndDraft(triggerSetState: false);
                                  });
                                  sheetSetState(() {});
                                },
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: DropdownButtonFormField<int?>(
                                initialValue: _capo,
                                isExpanded: true,
                                decoration: InputDecoration(
                                  labelText: s.t('Capo', 'Kapodaster'),
                                  border: const OutlineInputBorder(),
                                  isDense: true,
                                ),
                                items: [
                                  DropdownMenuItem<int?>(
                                    value: null,
                                    child: Text(s.t('None', 'Brak')),
                                  ),
                                  for (var fret = 1; fret <= 12; fret++)
                                    DropdownMenuItem<int?>(
                                      value: fret,
                                      child: Text(
                                        s.t('Fret $fret', 'Próg $fret'),
                                      ),
                                    ),
                                ],
                                onChanged: (v) {
                                  setState(() {
                                    _capo = v;
                                    _syncDirtyAndDraft(triggerSetState: false);
                                  });
                                  sheetSetState(() {});
                                },
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _tempoController,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText: s.t('Tempo (BPM)', 'Tempo (BPM)'),
                              hintText: '120',
                              border: const OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _metreController,
                            decoration: InputDecoration(
                              labelText: s.t('Metre', 'Metrum'),
                              hintText: '4/4',
                              border: const OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _languageController,
                            decoration: InputDecoration(
                              labelText: s.t('Language', 'Język'),
                              hintText: s.t('en', 'pl'),
                              border: const OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _strummingController,
                      decoration: InputDecoration(
                        labelText: s.t('Strumming pattern', 'Schemat bicia'),
                        hintText: 'D - DU - UDU',
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String?>(
                      key: ValueKey<String>(
                        'folder_${_folder ?? ''}_${folders.length}',
                      ),
                      initialValue: folders.contains(_folder) ? _folder : null,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: s.t('Folder', 'Folder'),
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: [
                        DropdownMenuItem<String?>(
                          value: null,
                          child: Text(s.t('Unfiled', 'Bez folderu')),
                        ),
                        for (final f in folders)
                          DropdownMenuItem<String?>(value: f, child: Text(f)),
                        DropdownMenuItem<String?>(
                          value: _newFolderSentinel,
                          child: Row(
                            children: [
                              Icon(
                                Icons.create_new_folder_outlined,
                                size: 18,
                                color: Theme.of(sheetContext)
                                    .colorScheme
                                    .primary,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                s.t('+ New folder', '+ Nowy folder'),
                                style: TextStyle(
                                  color: Theme.of(sheetContext)
                                      .colorScheme
                                      .primary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      onChanged: (v) async {
                        if (v == _newFolderSentinel) {
                          final created = await _promptNewFolderName();
                          if (created == null || !mounted) {
                            sheetSetState(() {});
                            return;
                          }
                          await ref
                              .read(libraryControllerProvider.notifier)
                              .createFolder(created);
                          if (!mounted) return;
                          setState(() {
                            _folder = created;
                            _syncDirtyAndDraft(triggerSetState: false);
                          });
                          sheetSetState(() {});
                          return;
                        }
                        setState(() {
                          _folder = v;
                          _syncDirtyAndDraft(triggerSetState: false);
                        });
                        sheetSetState(() {});
                      },
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<ChordsNotation>(
                      initialValue: _notation,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: s.t('Chord notation', 'Notacja akordów'),
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: [
                        for (final n in ChordsNotation.values)
                          DropdownMenuItem(
                            value: n,
                            child: Text(chordsNotationLabel(n, s)),
                          ),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          setState(() {
                            _notation = v;
                            _syncDirtyAndDraft(triggerSetState: false);
                            _editorSession.runValidation();
                          });
                          sheetSetState(() {});
                        }
                      },
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _commentController,
                      maxLines: 2,
                      decoration: InputDecoration(
                        labelText: s.t(
                          'Notes / comment',
                          'Notatki / komentarz',
                        ),
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    if (mounted) {
      _syncDirtyAndDraft();
    }
  }

  Future<void> _showAiHelperSheet() async {
    final s = AppStrings.of(context);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => _AiHelperSheet(
        title: _titleController.text,
        artist: _artistController.text,
        currentLyrics: _lyricsController.text,
        notation: _notation,
        forceSharps: ref.read(libraryControllerProvider).settings.forceSharpNotes,
        onApplyFormatted: (
          formatted, {
          warning,
          showUndo = false,
          composedTitle,
          composedArtist,
        }) {
          if (composedTitle != null &&
              composedTitle.trim().isNotEmpty &&
              _titleController.text.trim().isEmpty) {
            _titleController.text = composedTitle.trim();
          }
          if (composedArtist != null &&
              composedArtist.trim().isNotEmpty &&
              _artistController.text.trim().isEmpty) {
            _artistController.text = composedArtist.trim();
          }
          _editorSession.applyTextTransform((_) => formatted);
          if (!mounted) return;
          if (showUndo || warning != null) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  warning ??
                      s.t(
                        'Applied AI result.',
                        'Zastosowano wynik AI.',
                      ),
                ),
                action: showUndo
                    ? SnackBarAction(
                        label: s.t('Undo', 'Cofnij'),
                        onPressed: _undo,
                      )
                    : null,
              ),
            );
          }
        },
      ),
    );
  }

  @override
  void dispose() {
    _lifecycleListener?.dispose();
    _draftSaveTimer?.cancel();
    _editorSession.dispose();
    _lyricsController.removeListener(_onLyricsChanged);
    _titleController.removeListener(_markDirty);
    _artistController.removeListener(_markDirty);
    _tempoController.removeListener(_markDirty);
    _metreController.removeListener(_markDirty);
    _strummingController.removeListener(_markDirty);
    _languageController.removeListener(_markDirty);
    _commentController.removeListener(_markDirty);
    _titleController.dispose();
    _artistController.dispose();
    _artistFocusNode.dispose();
    _lyricsFocusNode.dispose();
    _lyricsController.dispose();
    _tempoController.dispose();
    _metreController.dispose();
    _strummingController.dispose();
    _languageController.dispose();
    _commentController.dispose();
    _previewController.dispose();
    super.dispose();
  }

  List<String> _knownArtists(LibraryState library) {
    final names = <String>{};
    for (final s in library.publicSongs) {
      for (final a in s.artists) {
        if (a.name.trim().isNotEmpty) names.add(a.name.trim());
      }
    }
    for (final c in library.customSongs) {
      if (c.artist != null && c.artist!.trim().isNotEmpty) {
        names.add(c.artist!.trim());
      }
    }
    final list = names.toList()..sort();
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final library = ref.watch(libraryControllerProvider);
    _initFromLibrary(library);
    if (!_initialized) {
      return Scaffold(
        appBar: AppBar(
          leading: context.canPop()
              ? null
              : IconButton(
                  tooltip: s.t('Back to My Songs', 'Wróć do Własnych'),
                  icon: const Icon(Icons.home_outlined),
                  onPressed: () => context.go(AppRoutes.customSongs),
                ),
          title: Text(s.t('Song Editor', 'Edytor piosenek')),
        ),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    final width = MediaQuery.sizeOf(context).width;
    final isSplitDesktop = width >= _splitPreviewBreakpoint;
    final showDesktopPreview = library.settings.editorShowPreview;
    final colorScheme = Theme.of(context).colorScheme;
    final metadataParts = _metadataSummaryParts(s, library);

    final editorPane = Column(
      children: [
        if (_pendingDraft != null)
          Material(
            key: const ValueKey<String>('editor_draft_recovery_banner'),
            color: colorScheme.tertiaryContainer,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                children: [
                  Icon(
                    Icons.restore,
                    size: 18,
                    color: colorScheme.onTertiaryContainer,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _formatDraftTime(s, _pendingDraft!.savedAtMs),
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: colorScheme.onTertiaryContainer,
                      ),
                    ),
                  ),
                  TextButton(
                    key: const ValueKey<String>('editor_draft_discard_btn'),
                    onPressed: _discardPendingDraft,
                    child: Text(s.t('Discard', 'Odrzuć')),
                  ),
                  FilledButton.tonal(
                    key: const ValueKey<String>('editor_draft_restore_btn'),
                    onPressed: _restorePendingDraft,
                    child: Text(s.t('Restore', 'Przywróć')),
                  ),
                ],
              ),
            ),
          ),
        if (widget.isDriveLiveEdit)
          Material(
            color: colorScheme.secondaryContainer,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                children: [
                  Icon(
                    Icons.add_to_drive,
                    size: 16,
                    color: colorScheme.onSecondaryContainer,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      s.t(
                        'Editing on Google Drive: ${widget.driveFileName ?? widget.driveFileId}',
                        'Edycja na Dysku Google: ${widget.driveFileName ?? widget.driveFileId}',
                      ),
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: colorScheme.onSecondaryContainer,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
        InkWell(
          onTap: () => unawaited(_showMetadataSheet()),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            child: Row(
              children: [
                Icon(
                  Icons.tune,
                  size: 16,
                  color: metadataParts.isNotEmpty
                      ? colorScheme.primary
                      : colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    metadataParts.isNotEmpty
                        ? metadataParts.join(' · ')
                        : s.t(
                            'Add title, artist, key, capo, tempo...',
                            'Dodaj tytuł, artystę, tonację, kapo, tempo...',
                          ),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: metadataParts.isNotEmpty
                          ? colorScheme.onSurface
                          : colorScheme.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  s.t('Edit metadata', 'Edytuj metadane'),
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Icon(
                  Icons.chevron_right,
                  size: 16,
                  color: colorScheme.primary,
                ),
              ],
            ),
          ),
        ),
        const Divider(height: 1),
        SongLyricsToolbar(
          session: _editorSession,
          onOpenAiHelper: _showAiHelperSheet,
          showValidationBanner: false,
        ),
        const Divider(height: 1),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              controller: _lyricsController,
              focusNode: _lyricsFocusNode,
              maxLines: null,
              expands: true,
              textAlignVertical: TextAlignVertical.top,
              style: TextStyle(
                fontFamily: library.settings.editorFontFamily.fontFamily,
                fontSize: 15,
                height: 1.4,
              ),
              decoration: InputDecoration(
                hintText: s.t(
                  'Write lyrics with inline chords, e.g.:\n$kExampleSongSnippet',
                  'Wpisz tekst z akordami w nawiasach, np.:\n$kExampleSongSnippet',
                ),
                border: InputBorder.none,
              ),
            ),
          ),
        ),
        SongLyricsValidationBanner(session: _editorSession),
      ],
    );

    final effectivePreviewStyle =
        _previewStyleOverride ?? library.settings.chordsDisplayStyle;
    final previewTitle = _titleController.text.trim();
    final previewArtist = _artistController.text.trim();

    final previewPane = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: colorScheme.surfaceContainerLow,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        previewTitle.isNotEmpty
                            ? (previewArtist.isNotEmpty
                                  ? '$previewTitle · $previewArtist'
                                  : previewTitle)
                            : s.t('Untitled song', 'Bez tytułu'),
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          color: previewTitle.isNotEmpty
                              ? colorScheme.onSurface
                              : colorScheme.onSurfaceVariant,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (isSplitDesktop)
                      IconButton(
                        key: const ValueKey<String>(
                          'editor_hide_preview_pane_btn',
                        ),
                        tooltip: s.t('Hide preview', 'Ukryj podgląd'),
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints(
                          minWidth: 32,
                          minHeight: 32,
                        ),
                        padding: EdgeInsets.zero,
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: _toggleDesktopPreview,
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final style in const [
                        ChordsDisplayStyle.chordsAbove,
                        ChordsDisplayStyle.chordsInline,
                        ChordsDisplayStyle.lyricsOnly,
                      ]) ...[
                        ChoiceChip(
                          visualDensity: const VisualDensity(
                            horizontal: -2,
                            vertical: -3,
                          ),
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                          label: Text(displayStyleLabel(style, s)),
                          selected: effectivePreviewStyle == style,
                          onSelected: (_) => setState(
                            () => _previewStyleOverride = style,
                          ),
                        ),
                        const SizedBox(width: 6),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: _lyricsController.text.trim().isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.music_note_outlined,
                          size: 40,
                          color: colorScheme.outline,
                        ),
                        const SizedBox(height: 10),
                        Text(
                          s.t(
                            'Live preview will appear here as you type lyrics and [chords]',
                            'Podgląd na żywo pojawi się tutaj podczas pisania tekstu i [akordów]',
                          ),
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                )
              : LyricsCanvasWidget(
                  controller: _previewController,
                  rawContent: _lyricsController.text,
                  sourceNotation: _notation,
                  targetNotation: library.settings.chordsNotation,
                  displayStyle: effectivePreviewStyle,
                  fontFamily: library.settings.fontFamily,
                  fontSize: library.settings.fontSize,
                  transposition: 0,
                  officialKey: _key,
                  forceSharps: library.settings.forceSharpNotes,
                  horizontalScroll: library.settings.horizontalScroll,
                  showEyeFocus: false,
                  onChordTap: library.settings.playChordOnTap
                      ? (chordName) => ref
                            .read(chordAudioPlayerProvider)
                            .playChordName(
                              chordName,
                              notation: library.settings.chordsNotation,
                            )
                      : null,
                ),
        ),
      ],
    );

    return PopScope(
      canPop: !_isDirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _isDirty) {
          unawaited(_handleBackWithUnsavedChanges());
        }
      },
      child: CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          const SingleActivator(LogicalKeyboardKey.keyS, control: true): () =>
              unawaited(_saveSong(popOnSuccess: false)),
          const SingleActivator(LogicalKeyboardKey.keyS, meta: true): () =>
              unawaited(_saveSong(popOnSuccess: false)),
          const SingleActivator(LogicalKeyboardKey.keyZ, control: true): _undo,
          const SingleActivator(LogicalKeyboardKey.keyZ, meta: true): _undo,
          const SingleActivator(
            LogicalKeyboardKey.keyZ,
            control: true,
            shift: true,
          ): _redo,
          const SingleActivator(
            LogicalKeyboardKey.keyZ,
            meta: true,
            shift: true,
          ): _redo,
          const SingleActivator(LogicalKeyboardKey.keyY, control: true): _redo,
          const SingleActivator(LogicalKeyboardKey.keyY, meta: true): _redo,
          const SingleActivator(LogicalKeyboardKey.keyP, control: true):
              isSplitDesktop ? _toggleDesktopPreview : _toggleMobilePreview,
          const SingleActivator(LogicalKeyboardKey.keyP, meta: true):
              isSplitDesktop ? _toggleDesktopPreview : _toggleMobilePreview,
        },
        child: Scaffold(
          appBar: AppBar(
            leading: context.canPop()
                ? null
                : IconButton(
                    tooltip: s.t('Back to My Songs', 'Wróć do Własnych'),
                    icon: const Icon(Icons.home_outlined),
                    onPressed: () {
                      if (_isDirty) {
                        unawaited(_handleBackWithUnsavedChanges());
                      } else {
                        context.go(AppRoutes.customSongs);
                      }
                    },
                  ),
            title: Text(
              _editingSong == null
                  ? (_isDirty
                        ? s.t('New Song *', 'Nowa piosenka *')
                        : s.t('New Song', 'Nowa piosenka'))
                  : (_isDirty
                        ? s.t('Song Editor *', 'Edytor piosenek *')
                        : s.t('Song Editor', 'Edytor piosenek')),
            ),
            actions: [
              IconButton(
                key: const ValueKey<String>('editor_toggle_preview_btn'),
                tooltip: isSplitDesktop
                    ? (showDesktopPreview
                          ? s.t('Hide preview', 'Ukryj podgląd')
                          : s.t('Show preview', 'Pokaż podgląd'))
                    : (_showMobilePreview
                          ? s.t('Back to editor', 'Powrót do edytora')
                          : s.t('Live preview', 'Podgląd na żywo')),
                icon: Icon(
                  isSplitDesktop
                      ? (showDesktopPreview
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined)
                      : (_showMobilePreview
                            ? Icons.edit_outlined
                            : Icons.visibility_outlined),
                ),
                onPressed: isSplitDesktop
                    ? _toggleDesktopPreview
                    : _toggleMobilePreview,
              ),
              if (_editingSong != null && !widget.isDriveLiveEdit)
                IconButton(
                  tooltip: s.t('Version history', 'Historia wersji'),
                  icon: const Icon(Icons.history),
                  onPressed: () async {
                    final restored = await showVersionHistorySheet(
                      context,
                      ref,
                      _editingSong!,
                    );
                    if (restored != null && mounted) {
                      setState(() {
                        _loadSongIntoControllers(
                          restored,
                          ref
                              .read(libraryControllerProvider)
                              .settings
                              .chordsNotation,
                        );
                      });
                    }
                  },
                ),
              IconButton(
                tooltip: s.t(
                  'Chord format guide',
                  'Poradnik formatowania akordów',
                ),
                icon: const Icon(Icons.school_outlined),
                onPressed: () =>
                    unawaited(context.push(AppRoutes.editorTutorial)),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: const Color(0xFF1564C0),
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                  ),
                  onPressed: () => unawaited(_saveSong()),
                  child: Text(
                    s.saveLabel,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ),
          body: isSplitDesktop
              ? (showDesktopPreview
                    ? Row(
                        children: [
                          Expanded(flex: 5, child: editorPane),
                          const VerticalDivider(width: 1, thickness: 1),
                          Expanded(flex: 4, child: previewPane),
                        ],
                      )
                    : editorPane)
              : (_showMobilePreview ? previewPane : editorPane),
        ),
      ),
    );
  }
}

class _NewFolderDialog extends StatefulWidget {
  const _NewFolderDialog();

  @override
  State<_NewFolderDialog> createState() => _NewFolderDialogState();
}

class _NewFolderDialogState extends State<_NewFolderDialog> {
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
      title: Text(s.t('New folder', 'Nowy folder')),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: InputDecoration(
          labelText: s.t('Folder name', 'Nazwa folderu'),
          border: const OutlineInputBorder(),
        ),
        onSubmitted: (v) => Navigator.of(context).pop(v),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(s.cancelLabel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: Text(s.createLabel),
        ),
      ],
    );
  }
}

/// Opens the unified AI Chord Helper / AI Composer modal sheet so custom song
/// editors and admin editors share the exact same AI formatting & composing tools.
Future<void> showAiChordHelperSheet(
  BuildContext context, {
  required String title,
  required String artist,
  required String currentLyrics,
  required ChordsNotation notation,
  required bool forceSharps,
  required void Function(
    String formatted, {
    String? warning,
    bool showUndo,
    String? composedTitle,
    String? composedArtist,
  })
  onApplyFormatted,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => _AiHelperSheet(
      title: title,
      artist: artist,
      currentLyrics: currentLyrics,
      notation: notation,
      forceSharps: forceSharps,
      onApplyFormatted: onApplyFormatted,
    ),
  );
}

class _AiHelperSheet extends ConsumerStatefulWidget {
  const _AiHelperSheet({
    required this.title,
    required this.artist,
    required this.currentLyrics,
    required this.notation,
    required this.forceSharps,
    required this.onApplyFormatted,
  });

  final String title;
  final String artist;
  final String currentLyrics;
  final ChordsNotation notation;
  final bool forceSharps;
  final void Function(
    String formatted, {
    String? warning,
    bool showUndo,
    String? composedTitle,
    String? composedArtist,
  })
  onApplyFormatted;

  @override
  ConsumerState<_AiHelperSheet> createState() => _AiHelperSheetState();
}

class _AiPreset {
  const _AiPreset({
    required this.labelEn,
    required this.labelPl,
    required this.promptEn,
    required this.promptPl,
  });

  final String labelEn;
  final String labelPl;
  final String promptEn;
  final String promptPl;
}

const List<_AiPreset> _kAiEditPresets = [
  _AiPreset(
    labelEn: 'Fix Polish diacritics',
    labelPl: 'Popraw polskie znaki',
    promptEn:
        'Fix missing or broken Polish diacritical marks (ą, ć, ę, ł, ń, ó, ś, ź, ż) and obvious typos. Keep all chords and line breaks unchanged.',
    promptPl:
        'Popraw brakujące lub błędne polskie znaki (ą, ć, ę, ł, ń, ó, ś, ź, ż) i oczywiste literówki. Nie zmieniaj akordów ani układu wersów.',
  ),
  _AiPreset(
    labelEn: 'Fix spelling & typos',
    labelPl: 'Popraw literówki',
    promptEn:
        'Fix spelling errors and punctuation in the lyrics. Keep all chords and line breaks unchanged.',
    promptPl:
        'Popraw literówki i interpunkcję w tekście. Nie zmieniaj akordów ani układu wersów.',
  ),
  _AiPreset(
    labelEn: 'Simplify chords',
    labelPl: 'Uprość akordy',
    promptEn:
        'Simplify complex chords (e.g. 7, maj7, add9, sus, slash chords) to basic chords while keeping the same key and syllable timing.',
    promptPl:
        'Uprość trudne akordy (np. 7, maj7, add9, sus, z basem) do podstawowych akordów, zachowując tonację i rozmieszczenie względem sylab.',
  ),
  _AiPreset(
    labelEn: 'Add missing chords',
    labelPl: 'Uzupełnij akordy',
    promptEn:
        'Add missing chords where lyrics have no chords yet, matching the existing key and style of the song.',
    promptPl:
        'Uzupełnij brakujące akordy w miejscach, gdzie ich brakuje, zgodnie z tonacją i stylem piosenki.',
  ),
  _AiPreset(
    labelEn: 'Format for Songbook',
    labelPl: 'Sformatuj do Songbook',
    promptEn:
        'Convert to strict Songbook inline [chord] format, remove bracketed section labels like [Verse]/[Chorus], and fix misplaced chords without changing the lyrics.',
    promptPl:
        'Przekształć do formatu Songbook [akord] w tekście, usuń etykiety sekcji typu [Zwrotka]/[Refren] i popraw umiejscowienie akordów bez zmiany słów.',
  ),
  _AiPreset(
    labelEn: 'Remove extra notes',
    labelPl: 'Usuń komentarze',
    promptEn:
        'Remove site metadata, headers, capo notes, ratings, and stray comments; keep only lyrics and chords.',
    promptPl:
        'Usuń metadane ze stron, nagłówki, opisy kapo, oceny i zbędne komentarze; zostaw tylko tekst i akordy.',
  ),
];

const List<({String label, String url})> _kAiChatTargets = [
  (label: 'ChatGPT', url: 'https://chatgpt.com/'),
  (label: 'Gemini', url: 'https://gemini.google.com/'),
  (label: 'Claude', url: 'https://claude.ai/new'),
];

class _AiHelperSheetState extends ConsumerState<_AiHelperSheet> {
  final TextEditingController _pasteResultController = TextEditingController();
  late final TextEditingController _titleController;
  late final TextEditingController _artistController;
  final TextEditingController _extraInstructionsController =
      TextEditingController();
  final TextEditingController _editInstructionController =
      TextEditingController();
  String? _statusMessage;
  String? _errorMessage;

  bool get _hasDraftLyrics => widget.currentLyrics.trim().isNotEmpty;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.title.trim());
    _artistController = TextEditingController(text: widget.artist.trim());
    _pasteResultController.addListener(_onInputChanged);
    _titleController.addListener(_onInputChanged);
    _artistController.addListener(_onInputChanged);
    _extraInstructionsController.addListener(_onInputChanged);
    _editInstructionController.addListener(_onInputChanged);
  }

  void _onInputChanged() {
    if (mounted) setState(() {});
  }

  String? _buildComposePrompt(AppStrings s) {
    final cleanTitle = _titleController.text.trim();
    if (cleanTitle.isEmpty && !_hasDraftLyrics) {
      setState(() {
        _errorMessage = s.t(
          'Enter a song title or some lyrics first.',
          'Najpierw podaj tytuł piosenki lub wpisz tekst.',
        );
        _statusMessage = null;
      });
      return null;
    }
    return AiChordHelper.buildPrompt(
      title: cleanTitle,
      artist: _artistController.text,
      rawInput: widget.currentLyrics,
      extraInstructions: _extraInstructionsController.text,
      notation: widget.notation,
    );
  }

  String? _buildEditPrompt(AppStrings s) {
    if (!_hasDraftLyrics) {
      setState(() {
        _errorMessage = s.t(
          'Add some lyrics or chords in the editor first.',
          'Najpierw wpisz tekst lub akordy w edytorze.',
        );
        _statusMessage = null;
      });
      return null;
    }
    final cleanInstruction = _editInstructionController.text.trim();
    if (cleanInstruction.isEmpty) {
      setState(() {
        _errorMessage = s.t(
          'Describe the change or pick a preset first.',
          'Najpierw opisz zmianę lub wybierz gotowy szablon.',
        );
        _statusMessage = null;
      });
      return null;
    }
    return AiChordHelper.buildCustomEditPrompt(
      currentContent: widget.currentLyrics,
      instruction: cleanInstruction,
      title: _titleController.text,
      artist: _artistController.text,
      notation: widget.notation,
    );
  }

  void _copyPrompt(String? prompt, AppStrings s) {
    if (prompt == null) return;
    unawaited(Clipboard.setData(ClipboardData(text: prompt)));
    setState(() {
      _statusMessage = s.t(
        'Prompt copied to clipboard.',
        'Skopiowano prompt do schowka.',
      );
      _errorMessage = null;
    });
  }

  Future<void> _openAiChat(
    String? prompt,
    String label,
    String url,
    AppStrings s,
  ) async {
    if (prompt == null) return;
    unawaited(Clipboard.setData(ClipboardData(text: prompt)));
    setState(() {
      _statusMessage = s.t(
        'Prompt copied. Opening $label...',
        'Skopiowano prompt. Otwieranie $label...',
      );
      _errorMessage = null;
    });
    final opened = await ref.read(platformBridgeProvider).openExternalUrl(url);
    if (!mounted || opened) return;
    setState(() {
      _errorMessage = s.t(
        'Could not open $label. Prompt is copied to your clipboard.',
        'Nie udało się otworzyć $label. Prompt jest w schowku.',
      );
    });
  }

  Future<void> _pasteFromClipboard() async {
    final s = AppStrings.of(context);
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    final pasted = data?.text ?? '';
    if (pasted.trim().isEmpty) {
      setState(() {
        _statusMessage = s.t('Clipboard is empty.', 'Schowek jest pusty.');
        _errorMessage = null;
      });
      return;
    }
    _pasteResultController.text = pasted;
    setState(() {
      _statusMessage = s.t(
        'Pasted from clipboard.',
        'Wklejono ze schowka.',
      );
      _errorMessage = null;
    });
  }

  void _appendPreset(_AiPreset preset, AppStrings s) {
    final text = s.t(preset.promptEn, preset.promptPl);
    final current = _editInstructionController.text.trim();
    if (current.contains(text)) return;
    final next = current.isEmpty ? text : '$current\n$text';
    _editInstructionController.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
    setState(() {
      _errorMessage = null;
    });
  }

  void _applyResult({required bool includeMetadata}) {
    final raw = _pasteResultController.text;
    final res = AiChordHelper.sanitizeAndValidate(
      raw,
      notation: widget.notation,
      forceSharpNotes: widget.forceSharps,
    );
    widget.onApplyFormatted(
      res.formatted,
      warning: res.validationWarning,
      composedTitle: includeMetadata ? _titleController.text : null,
      composedArtist: includeMetadata ? _artistController.text : null,
    );
    Navigator.of(context).pop();
  }

  Widget _buildPromptActions(
    BuildContext context, {
    required AppStrings s,
    required String? Function() buildPrompt,
    required bool includeMetadata,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final hasPasted = _pasteResultController.text.trim().isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: FilledButton.tonalIcon(
                onPressed: () => _copyPrompt(buildPrompt(), s),
                icon: const Icon(Icons.copy, size: 18),
                label: Text(s.t('Copy prompt', 'Kopiuj prompt')),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: () => unawaited(_pasteFromClipboard()),
              icon: const Icon(Icons.content_paste, size: 18),
              label: Text(s.t('Paste', 'Wklej')),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          s.t(
            'Open a new chat (copies prompt first):',
            'Otwórz nowy czat (najpierw kopiuje prompt):',
          ),
          style: theme.textTheme.labelSmall?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final target in _kAiChatTargets)
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: () => unawaited(
                  _openAiChat(buildPrompt(), target.label, target.url, s),
                ),
                icon: const Icon(Icons.open_in_new, size: 16),
                label: Text(target.label),
              ),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _pasteResultController,
          maxLines: 5,
          decoration: InputDecoration(
            labelText: s.t(
              'Paste AI result here',
              'Wklej tutaj wynik z AI',
            ),
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 10),
        FilledButton.icon(
          onPressed: hasPasted
              ? () => _applyResult(includeMetadata: includeMetadata)
              : null,
          icon: const Icon(Icons.check),
          label: Text(s.t('Apply & validate', 'Zastosuj i sprawdź')),
        ),
      ],
    );
  }

  @override
  void dispose() {
    _pasteResultController.removeListener(_onInputChanged);
    _titleController.removeListener(_onInputChanged);
    _artistController.removeListener(_onInputChanged);
    _extraInstructionsController.removeListener(_onInputChanged);
    _editInstructionController.removeListener(_onInputChanged);
    _pasteResultController.dispose();
    _titleController.dispose();
    _artistController.dispose();
    _extraInstructionsController.dispose();
    _editInstructionController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final viewInsets = MediaQuery.viewInsetsOf(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return DefaultTabController(
      length: 2,
      initialIndex: _hasDraftLyrics ? 1 : 0,
      child: Padding(
        padding: EdgeInsets.only(bottom: viewInsets.bottom),
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: viewInsets.bottom > 0 ? 0.92 : 0.80,
          minChildSize: 0.45,
          maxChildSize: 0.94,
          builder: (sheetContext, _) => SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    s.t('AI Composer', 'Kompozytor AI'),
                    style: theme.textTheme.titleLarge,
                  ),
                  const SizedBox(height: 6),
                  TabBar(
                    onTap: (_) {
                      if (_statusMessage != null || _errorMessage != null) {
                        setState(() {
                          _statusMessage = null;
                          _errorMessage = null;
                        });
                      }
                    },
                    tabs: [
                      Tab(text: s.t('Compose', 'Komponuj')),
                      Tab(text: s.t('Edit', 'Edytuj')),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: TabBarView(
                      children: [
                        // Tab 1: Compose from scratch or fix/complete draft using Songbook format rules
                        ListView(
                          children: [
                            Text(
                              _hasDraftLyrics
                                  ? s.t(
                                      'Copy a prompt to complete, fix, and format your current lyrics and chords, then paste the result below.',
                                      'Skopiuj prompt, aby uzupełnić, poprawić i sformatować obecny tekst i akordy, a potem wklej wynik poniżej.',
                                    )
                                  : s.t(
                                      'Enter the title and artist, copy the prompt into ChatGPT, Gemini, or Claude to look up verified lyrics and chords, then paste the result below.',
                                      'Podaj tytuł i wykonawcę, skopiuj prompt do ChatGPT, Gemini lub Claude, aby wyszukać sprawdzone teksty i akordy, a potem wklej wynik poniżej.',
                                    ),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 10),
                            TextField(
                              controller: _titleController,
                              textInputAction: TextInputAction.next,
                              decoration: InputDecoration(
                                labelText: s.t('Song title', 'Tytuł piosenki'),
                                border: const OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                            const SizedBox(height: 8),
                            TextField(
                              controller: _artistController,
                              textInputAction: TextInputAction.next,
                              decoration: InputDecoration(
                                labelText: s.t('Artist', 'Wykonawca'),
                                border: const OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                            const SizedBox(height: 8),
                            TextField(
                              controller: _extraInstructionsController,
                              textInputAction: TextInputAction.done,
                              decoration: InputDecoration(
                                labelText: s.t(
                                  'Extra instructions (optional)',
                                  'Dodatkowe wskazówki (opcjonalnie)',
                                ),
                                hintText: s.t(
                                  'e.g. keep key of Am, easy chords',
                                  'np. zachowaj tonację a-moll, proste akordy',
                                ),
                                border: const OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                            const SizedBox(height: 10),
                            _buildPromptActions(
                              context,
                              s: s,
                              buildPrompt: () => _buildComposePrompt(s),
                              includeMetadata: true,
                            ),
                          ],
                        ),
                        // Tab 2: Custom prompted edit/transform on current lyrics and chords
                        ListView(
                          children: [
                            Text(
                              _hasDraftLyrics
                                  ? s.t(
                                      'Ask AI to apply a specific change to your current lyrics and chords while keeping everything else unchanged.',
                                      'Poproś AI o konkretne zmiany w obecnym tekście i akordach, pozostawiając resztę bez zmian.',
                                    )
                                  : s.t(
                                      'Add some lyrics or chords in the editor first to run custom edit prompts.',
                                      'Najpierw wpisz tekst lub akordy w edytorze, aby użyć własnych poleceń edycji.',
                                    ),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: _hasDraftLyrics
                                    ? colorScheme.onSurfaceVariant
                                    : colorScheme.error,
                              ),
                            ),
                            const SizedBox(height: 10),
                            TextField(
                              controller: _editInstructionController,
                              maxLines: 3,
                              decoration: InputDecoration(
                                labelText: s.t(
                                  'What should AI change?',
                                  'Co AI ma zmienić?',
                                ),
                                hintText: s.t(
                                  'e.g. fix Polish characters and typos, keep all chords',
                                  'np. popraw polskie znaki i literówki, nie ruszaj akordów',
                                ),
                                border: const OutlineInputBorder(),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (final preset in _kAiEditPresets)
                                  ActionChip(
                                    visualDensity: VisualDensity.compact,
                                    label: Text(
                                      s.t(preset.labelEn, preset.labelPl),
                                    ),
                                    onPressed: () => _appendPreset(preset, s),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            _buildPromptActions(
                              context,
                              s: s,
                              buildPrompt: () => _buildEditPrompt(s),
                              includeMetadata: false,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (_statusMessage != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        _statusMessage!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.primary,
                        ),
                      ),
                    ),
                  if (_errorMessage != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        _errorMessage!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.error,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
