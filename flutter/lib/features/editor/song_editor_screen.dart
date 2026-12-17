import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../app/router.dart';
import '../../core/chords/chords.dart';
import '../../core/models/models.dart';
import '../../l10n/app_strings.dart';
import '../account/account_screens.dart';
import '../catalog/library_controller.dart';
import '../preview/lyrics_canvas.dart';
import '../preview/preview_panels.dart';
import '../settings/backup_service.dart';
import 'cross_track_service.dart';
import 'gemini_api_client.dart';

String _plChords(int count) {
  final mod10 = count % 10;
  final mod100 = count % 100;
  if (count == 1) return '1 chwyt';
  if (mod10 >= 2 && mod10 <= 4 && (mod100 < 12 || mod100 > 14)) {
    return '$count chwyty';
  }
  return '$count chwytów';
}

String _plSemitones(int step) {
  final abs = step.abs();
  final prefix = step > 0 ? '+$step' : '$step';
  final mod10 = abs % 10;
  final mod100 = abs % 100;
  if (abs == 1) return '$prefix półton';
  if (mod10 >= 2 && mod10 <= 4 && (mod100 < 12 || mod100 > 14)) {
    return '$prefix półtony';
  }
  return '$prefix półtonów';
}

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
/// AI Helper sheet (Smart Prompt + BYOK Gemini), and live Preview (side-by-side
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

  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _artistController = TextEditingController();
  final TextEditingController _lyricsController = TextEditingController();
  final TextEditingController _keyController = TextEditingController();
  final TextEditingController _tempoController = TextEditingController();
  final TextEditingController _metreController = TextEditingController();
  final TextEditingController _strummingController = TextEditingController();
  final TextEditingController _languageController = TextEditingController();
  final TextEditingController _capoController = TextEditingController();
  final TextEditingController _commentController = TextEditingController();

  final EditorUndoHistory _undoHistory = EditorUndoHistory();
  final LyricsCanvasController _previewController = LyricsCanvasController();
  final FocusNode _artistFocusNode = FocusNode();

  Timer? _typingUndoTimer;
  EditorBufferState _lastSettledBuffer = const EditorBufferState(text: '');
  bool _suppressTypingUndo = false;
  bool _pendingTypingBurst = false;

  CustomSong? _editingSong;
  ChordsNotation _notation = ChordsNotation.english;
  String? _folder;
  DateTime? _driveModifiedTime;
  bool _showMobilePreview = false;
  bool _initialized = false;
  bool _isDirty = false;
  String? _validationError;
  Map<String, String> _savedFieldSnapshot = const {};

  Map<String, String> _captureFieldSnapshot() => {
    'title': _titleController.text,
    'artist': _artistController.text,
    'lyrics': _lyricsController.text,
    'key': _keyController.text,
    'tempo': _tempoController.text,
    'metre': _metreController.text,
    'strumming': _strummingController.text,
    'language': _languageController.text,
    'capo': _capoController.text,
    'comment': _commentController.text,
  };

  bool _hasFieldChanges() {
    final now = _captureFieldSnapshot();
    for (final entry in now.entries) {
      if (_savedFieldSnapshot[entry.key] != entry.value) return true;
    }
    return false;
  }

  @override
  void initState() {
    super.initState();
    _driveModifiedTime = widget.initialDriveModifiedTime;
    _lyricsController.addListener(_onLyricsChanged);
    _titleController.addListener(_markDirty);
    _artistController.addListener(_markDirty);
    _keyController.addListener(_markDirty);
    _tempoController.addListener(_markDirty);
    _metreController.addListener(_markDirty);
    _strummingController.addListener(_markDirty);
    _languageController.addListener(_markDirty);
    _capoController.addListener(_markDirty);
    _commentController.addListener(_markDirty);
  }

  void _markDirty() {
    if (!_initialized || _isDirty) return;
    if (!_hasFieldChanges()) return;
    setState(() => _isDirty = true);
  }

  void _loadSongIntoControllers(
    CustomSong song,
    ChordsNotation fallbackNotation,
  ) {
    _suppressTypingUndo = true;
    _editingSong = song;
    _titleController.text = song.title;
    _artistController.text = song.artist ?? '';
    _lyricsController.text = song.content;
    _notation = song.chordsNotation ?? fallbackNotation;
    _folder = song.folder;
    _keyController.text = song.key ?? '';
    _tempoController.text = song.tempoBpm?.toString() ?? '';
    _metreController.text = song.metre ?? '';
    _strummingController.text = song.strummingPattern ?? '';
    _languageController.text = song.language ?? '';
    final capo = (song.metadata['capo'] as num?)?.toInt();
    _capoController.text = capo != null && capo > 0 ? '$capo' : '';
    _commentController.text = song.comment ?? '';
    _suppressTypingUndo = false;
    _undoHistory.clear();
    _lastSettledBuffer = _currentBuffer();
    _savedFieldSnapshot = _captureFieldSnapshot();
    _isDirty = false;
    _runValidation();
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
      _initialized = true;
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
        _initialized = true;
        return;
      }
    }

    _notation = library.settings.chordsNotation;
    _folder = widget.initialFolder;
    _lastSettledBuffer = _currentBuffer();
    _savedFieldSnapshot = _captureFieldSnapshot();
    _isDirty = false;
    _initialized = true;
    _runValidation();
  }

  ChordsEditorTransformer _transformer() {
    final settings = ref.read(libraryControllerProvider).settings;
    return ChordsEditorTransformer(
      chordsNotation: _notation,
      forceSharpNotes: settings.forceSharpNotes,
      trimWhitespaces: settings.trimWhitespaces,
    );
  }

  EditorBufferState _currentBuffer() {
    final sel = _lyricsController.selection;
    final start = sel.isValid ? sel.start : _lyricsController.text.length;
    final end = sel.isValid ? sel.end : _lyricsController.text.length;
    return EditorBufferState(
      text: _lyricsController.text,
      selectionStart: start,
      selectionEnd: end,
    );
  }

  void _applyBuffer(EditorBufferState next, {bool recordUndo = true}) {
    _typingUndoTimer?.cancel();
    _pendingTypingBurst = false;
    if (recordUndo) {
      _undoHistory.push(_currentBuffer());
    }
    final previousText = _lyricsController.text;
    _suppressTypingUndo = true;
    _lyricsController.value = TextEditingValue(
      text: next.text,
      selection: TextSelection(
        baseOffset: next.selectionStart.clamp(0, next.text.length),
        extentOffset: next.selectionEnd.clamp(0, next.text.length),
      ),
    );
    _suppressTypingUndo = false;
    _lastSettledBuffer = _currentBuffer();
    if (next.text != previousText) {
      _isDirty = true;
      _runValidation();
    }
    setState(() {});
  }

  void _moveCursor(int delta) {
    final text = _lyricsController.text;
    final sel = _lyricsController.selection;
    final base = sel.isValid ? sel.baseOffset : text.length;
    final extent = sel.isValid ? sel.extentOffset : text.length;
    if (base != extent) {
      final nextExtent = (extent + delta).clamp(0, text.length);
      _lyricsController.selection = TextSelection(
        baseOffset: base,
        extentOffset: nextExtent,
      );
    } else {
      final nextPos = (base + delta).clamp(0, text.length);
      _lyricsController.selection = TextSelection.collapsed(offset: nextPos);
    }
    setState(() {});
  }

  void _applyTextTransform(String Function(String text) fn) {
    final current = _currentBuffer();
    final updated = fn(current.text);
    if (updated == current.text) return;
    _applyBuffer(
      EditorBufferState(
        text: updated,
        selectionStart: updated.length,
        selectionEnd: updated.length,
      ),
    );
  }

  void _onLyricsChanged() {
    if (!_initialized) return;
    final textChanged = _lyricsController.text != _lastSettledBuffer.text;
    if (!_suppressTypingUndo && textChanged) {
      if (!_pendingTypingBurst) {
        _undoHistory.push(_lastSettledBuffer);
        _pendingTypingBurst = true;
      }
      _typingUndoTimer?.cancel();
      _typingUndoTimer = Timer(const Duration(milliseconds: 600), () {
        _pendingTypingBurst = false;
        if (mounted) {
          _lastSettledBuffer = _currentBuffer();
        }
      });
    }
    if (!textChanged && !_hasFieldChanges()) return;
    _isDirty = _hasFieldChanges();
    _runValidation();
    if (mounted) setState(() {});
  }

  void _runValidation() {
    _validationError = _transformer().quietValidate(_lyricsController.text);
  }

  void _undo() {
    final prev = _undoHistory.undo(_currentBuffer());
    if (prev != null) {
      _applyBuffer(prev, recordUndo: false);
    }
  }

  void _redo() {
    final next = _undoHistory.redo(_currentBuffer());
    if (next != null) {
      _applyBuffer(next, recordUndo: false);
    }
  }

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
    final capo = int.tryParse(_capoController.text.trim());
    if (capo != null && capo > 0) {
      metadata['capo'] = capo;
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
    final key = _keyController.text.trim();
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
      key: key.isEmpty ? null : key,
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
        setState(() {
          _editingSong = song;
          _driveModifiedTime = updatedMeta?.modifiedTime ?? DateTime.now().toUtc();
          _savedFieldSnapshot = _captureFieldSnapshot();
          _isDirty = false;
        });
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
    setState(() {
      _editingSong = saved;
      _savedFieldSnapshot = _captureFieldSnapshot();
      _isDirty = false;
    });
    final keepInSync =
        ref.read(libraryControllerProvider).settings.keepCustomSongsInSync;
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
      setState(() => _isDirty = false);
      if (context.canPop()) context.pop();
      return;
    }
    if (action == 'save') {
      await _saveSong(popOnSuccess: true);
    }
  }

  Future<void> _showChordToolsSheet() async {
    final s = AppStrings.of(context);
    final t = _transformer();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.72,
          maxChildSize: 0.92,
          builder: (context, scrollCtrl) => ListView(
            controller: scrollCtrl,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
            children: [
              Text(
                s.t('Chord Editor Tools', 'Narzędzia edytora chwytów'),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              _ToolTile(
                icon: Icons.auto_fix_high,
                title: s.t(
                  'Detect & move chords inline',
                  'Wykryj i wstaw chwyty w tekst',
                ),
                subtitle: s.t(
                  'Find unmarked chords above lyrics and merge them inline',
                  'Znajdź nieoznaczone chwyty nad tekstem i przenieś je do tekstu',
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _applyTextTransform(t.detectAndMoveChordsAboveToInline);
                },
              ),
              _ToolTile(
                icon: Icons.find_in_page_outlined,
                title: s.t('Detect & mark chords', 'Wykryj i oznacz chwyty'),
                subtitle: s.t(
                  'Wrap recognized unmarked chords in [brackets]',
                  'Oznacz rozpoznane chwyty nawiasami [ ]',
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  final (next, count) = t.detectChords(_lyricsController.text);
                  _applyTextTransform((_) => next);
                  ScaffoldMessenger.of(this.context).showSnackBar(
                    SnackBar(
                      content: Text(
                        s.t(
                          'Marked $count chord(s)',
                          'Oznaczono ${_plChords(count)}',
                        ),
                      ),
                    ),
                  );
                },
              ),
              _ToolTile(
                icon: Icons.vertical_align_center,
                title: s.t(
                  'Move chords above -> inline',
                  'Przenieś chwyty z góry -> w tekst',
                ),
                subtitle: s.t(
                  'Merge marked [chord] lines into the lyric line below',
                  'Scal linie z oznaczonymi [chwytami] z linią tekstu poniżej',
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _applyTextTransform(t.moveChordsAboveToInline);
                },
              ),
              _ToolTile(
                icon: Icons.format_align_right,
                title: s.t(
                  'Move chords above -> right',
                  'Przenieś chwyty z góry -> na prawo',
                ),
                subtitle: s.t(
                  'Append marked [chord] lines to the end of lyric lines',
                  'Dopisz oznaczone [chwyty] na końcu linii tekstu',
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _applyTextTransform(t.moveChordsAboveToRight);
                },
              ),
              _ToolTile(
                icon: Icons.space_bar,
                title: s.t(
                  'Align misplaced mid-word chords',
                  'Wyrównaj chwyty w środku słów',
                ),
                subtitle: s.t(
                  'Move misplaced chords like i[Am]nvalid to [Am]invalid',
                  'Przesuń źle wstawione chwyty, np. s[Am]łowo na [Am]słowo',
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _applyTextTransform(t.alignMisplacedChords);
                },
              ),
              _ToolTile(
                icon: Icons.cleaning_services_outlined,
                title: s.t('Reformat & trim', 'Przeformatuj i wyczyść'),
                subtitle: s.t(
                  'Clean spaces, merge adjacent brackets, preserve tab blocks',
                  'Usuń zbędne spacje, połącz sąsiednie nawiasy, zachowaj tabulatury',
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _applyTextTransform(
                    (text) => t.reformatAndTrim(t.reformatAndTrim(text)),
                  );
                },
              ),
              _ToolTile(
                icon: Icons.exposure,
                title: s.t(
                  'Transpose chords permanently (+1 / -1)',
                  'Transponuj chwyty na stałe (+1 / -1)',
                ),
                subtitle: s.t(
                  'Rewrite all bracketed chords up or down a semitone',
                  'Przepisz wszystkie chwyty w nawiasach wyżej lub niżej o półtony',
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  unawaited(_showPermanentTransposeDialog());
                },
              ),
              _ToolTile(
                icon: Icons.translate,
                title: s.t(
                  'Convert from another notation',
                  'Konwertuj z innej notacji',
                ),
                subtitle: s.t(
                  'Convert German/Solfege/Dutch chords into current notation',
                  'Zamień chwyty z notacji niemieckiej/solmizacyjnej/holenderskiej na bieżącą',
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  unawaited(_showConvertNotationDialog());
                },
              ),
              _ToolTile(
                icon: Icons.tag,
                title: s.t('Convert -is to #', 'Zamień -is na #'),
                subtitle: s.t(
                  'Replace Fis/Cis suffixes with F#/C# inside brackets',
                  'Zamień końcówki Fis/Cis na F#/C# wewnątrz nawiasów',
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _applyTextTransform(t.chordsFisToSharp);
                },
              ),
              _ToolTile(
                icon: Icons.compress,
                title: s.t(
                  'Remove double blank lines',
                  'Usuń podwójne puste linie',
                ),
                subtitle: s.t(
                  'Collapse extra blank lines between verses',
                  'Zredukuj nadmiarowe puste linie między zwrotkami',
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _applyTextTransform(t.removeDoubleEmptyLines);
                },
              ),
              _ToolTile(
                icon: Icons.code_off,
                title: s.t(
                  'Unmark chords (remove [ ])',
                  'Odznacz chwyty (usuń [ ])',
                ),
                subtitle: s.t(
                  'Remove bracket symbols while keeping chord text',
                  'Usuń nawiasy kwadratowe, zachowując nazwy chwytów',
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _applyTextTransform(t.unmarkChords);
                },
              ),
              _ToolTile(
                icon: Icons.delete_sweep_outlined,
                title: s.t('Remove all chords', 'Usuń wszystkie chwyty'),
                subtitle: s.t(
                  'Strip all [chord] brackets and their contents',
                  'Usuń wszystkie nawiasy [chwyt] wraz z zawartością',
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _applyTextTransform(t.removeBracketsContent);
                },
              ),
              _ToolTile(
                icon: Icons.content_copy,
                title: s.t('Duplicate current line', 'Duplikuj bieżącą linię'),
                subtitle: s.t(
                  'Repeat the selected lines or current line below',
                  'Powiel zaznaczone linie lub bieżącą linię poniżej',
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _applyBuffer(t.duplicateSelection(_currentBuffer()));
                },
              ),
              _ToolTile(
                icon: Icons.select_all,
                title: s.t('Select current line', 'Zaznacz bieżącą linię'),
                subtitle: s.t(
                  'Expand selection to cover full line(s)',
                  'Rozszerz zaznaczenie na pełne linie',
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _applyBuffer(
                    t.selectNextLine(_currentBuffer()),
                    recordUndo: false,
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showPermanentTransposeDialog() async {
    final s = AppStrings.of(context);
    final semitones = await showDialog<int>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: Text(
          s.t('Transpose chords permanently', 'Transponuj chwyty na stałe'),
        ),
        children: [
          for (final step in const [-5, -2, -1, 1, 2, 5])
            SimpleDialogOption(
              onPressed: () => Navigator.of(dialogContext).pop(step),
              child: Text(
                s.t(
                  step > 0
                      ? '+$step semitone${step == 1 ? '' : 's'}'
                      : '$step semitone${step == -1 ? '' : 's'}',
                  _plSemitones(step),
                ),
              ),
            ),
        ],
      ),
    );
    if (semitones == null) return;
    _applyTextTransform((text) => _transformer().transposeLyrics(text, semitones));
  }

  Future<void> _showConvertNotationDialog() async {
    final s = AppStrings.of(context);
    final source = await showDialog<ChordsNotation>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: Text(
          s.t('Convert chords from notation', 'Konwertuj chwyty z notacji'),
        ),
        children: [
          for (final n in ChordsNotation.values)
            SimpleDialogOption(
              onPressed: () => Navigator.of(dialogContext).pop(n),
              child: Text(chordsNotationLabel(n, s)),
            ),
        ],
      ),
    );
    if (source == null) return;
    _applyTextTransform(
      (text) => _transformer().convertFromNotation(text, source),
    );
  }

  Future<void> _showAiHelperSheet() async {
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
        onApplyFormatted: (formatted) {
          _applyTextTransform((_) => formatted);
        },
      ),
    );
  }

  @override
  void dispose() {
    _typingUndoTimer?.cancel();
    _lyricsController.removeListener(_onLyricsChanged);
    _titleController.removeListener(_markDirty);
    _artistController.removeListener(_markDirty);
    _keyController.removeListener(_markDirty);
    _tempoController.removeListener(_markDirty);
    _metreController.removeListener(_markDirty);
    _strummingController.removeListener(_markDirty);
    _languageController.removeListener(_markDirty);
    _capoController.removeListener(_markDirty);
    _commentController.removeListener(_markDirty);
    _titleController.dispose();
    _artistController.dispose();
    _artistFocusNode.dispose();
    _lyricsController.dispose();
    _keyController.dispose();
    _tempoController.dispose();
    _metreController.dispose();
    _strummingController.dispose();
    _languageController.dispose();
    _capoController.dispose();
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
        appBar: AppBar(title: Text(s.t('Edit Song', 'Edytuj piosenkę'))),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    final width = MediaQuery.sizeOf(context).width;
    final isSplitDesktop = width >= _splitPreviewBreakpoint;
    final folders = ref
        .read(libraryControllerProvider.notifier)
        .getAllCustomFolders();
    final colorScheme = Theme.of(context).colorScheme;

    final editorPane = Column(
      children: [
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
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _titleController,
                  decoration: InputDecoration(
                    labelText: s.t('Title', 'Tytuł'),
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: RawAutocomplete<String>(
                  textEditingController: _artistController,
                  focusNode: _artistFocusNode,
                  optionsBuilder: (textEditingValue) {
                    final query = textEditingValue.text.trim().toLowerCase();
                    if (query.length < 2) return const Iterable<String>.empty();
                    return _knownArtists(library)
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
                            maxWidth: 260,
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
              ),
            ],
          ),
        ),
        ExpansionTile(
          dense: true,
          tilePadding: const EdgeInsets.symmetric(horizontal: 14),
          childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
          title: Text(
            s.t(
              'Metadata (Key, Tempo, Strumming, Folder)',
              'Metadane (Tonacja, Tempo, Bicie, Folder)',
            ),
            style: Theme.of(context).textTheme.labelLarge,
          ),
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                SizedBox(
                  width: 196,
                  child: DropdownButtonFormField<ChordsNotation>(
                    initialValue: _notation,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: s.t('Notation', 'Notacja'),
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
                          _isDirty = true;
                          _runValidation();
                        });
                      }
                    },
                  ),
                ),
                SizedBox(
                  width: 160,
                  child: DropdownButtonFormField<String?>(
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
                    ],
                    onChanged: (v) => setState(() {
                      _folder = v;
                      _isDirty = true;
                    }),
                  ),
                ),
                SizedBox(
                  width: 90,
                  child: TextField(
                    controller: _keyController,
                    decoration: InputDecoration(
                      labelText: s.t('Key', 'Tonacja'),
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                SizedBox(
                  width: 100,
                  child: TextField(
                    controller: _tempoController,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: s.t('BPM', 'BPM'),
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                SizedBox(
                  width: 85,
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
                SizedBox(
                  width: 85,
                  child: TextField(
                    controller: _capoController,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: s.t('Capo', 'Kapodaster'),
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                SizedBox(
                  width: 90,
                  child: TextField(
                    controller: _languageController,
                    decoration: InputDecoration(
                      labelText: s.t('Lang', 'Język'),
                      hintText: s.t('en', 'pl'),
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                SizedBox(
                  width: 190,
                  child: TextField(
                    controller: _strummingController,
                    decoration: InputDecoration(
                      labelText: s.t('Strumming', 'Bicie'),
                      hintText: 'D - DU - UDU',
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                SizedBox(
                  width: 220,
                  child: TextField(
                    controller: _commentController,
                    decoration: InputDecoration(
                      labelText: s.t('Notes / comment', 'Notatki / komentarz'),
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
        const Divider(height: 1),
        // Compact quick action bar
        Material(
          color: colorScheme.surfaceContainerLow,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Row(
              children: [
                ActionChip(
                  label: const Text('[ ]'),
                  tooltip: s.t(
                    'Wrap selection or insert chord brackets',
                    'Owiń zaznaczenie lub wstaw nawiasy chwytu',
                  ),
                  onPressed: () =>
                      _applyBuffer(_transformer().wrapChord(_currentBuffer())),
                ),
                const SizedBox(width: 6),
                IconButton(
                  tooltip: s.t('Undo', 'Cofnij'),
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.undo, size: 20),
                  onPressed: _undoHistory.canUndo ? _undo : null,
                ),
                IconButton(
                  tooltip: s.t('Redo', 'Ponów'),
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.redo, size: 20),
                  onPressed: _undoHistory.canRedo ? _redo : null,
                ),
                const SizedBox(width: 4),
                ActionChip(
                  avatar: const Icon(Icons.auto_fix_high, size: 16),
                  label: Text(s.t('Detect & Inline', 'Wykryj i wstaw')),
                  onPressed: () => _applyTextTransform(
                    _transformer().detectAndMoveChordsAboveToInline,
                  ),
                ),
                const SizedBox(width: 6),
                ActionChip(
                  avatar: const Icon(Icons.table_rows_outlined, size: 16),
                  label: Text(s.t('+ Tab', '+ Tab')),
                  onPressed: () => _applyBuffer(
                    _transformer().insertTabSection(_currentBuffer()),
                  ),
                ),
                const SizedBox(width: 6),
                ActionChip(
                  avatar: const Icon(Icons.handyman_outlined, size: 16),
                  label: Text(s.t('Tools', 'Narzędzia')),
                  onPressed: () => unawaited(_showChordToolsSheet()),
                ),
                const SizedBox(width: 6),
                ActionChip(
                  label: const Text('['),
                  tooltip: s.t(
                    'Insert opening or closing chord bracket',
                    'Wstaw otwierający lub zamykający nawias chwytu',
                  ),
                  onPressed: () => _applyBuffer(
                    _transformer().addChordSplitter(_currentBuffer()),
                  ),
                ),
                const SizedBox(width: 4),
                IconButton(
                  tooltip: s.t('Cursor left', 'Kursor w lewo'),
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.chevron_left, size: 20),
                  onPressed: () => _moveCursor(-1),
                ),
                IconButton(
                  tooltip: s.t('Cursor right', 'Kursor w prawo'),
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.chevron_right, size: 20),
                  onPressed: () => _moveCursor(1),
                ),
                const SizedBox(width: 6),
                ActionChip(
                  avatar: const Icon(Icons.auto_awesome, size: 16),
                  label: Text(s.t('AI Helper', 'Asystent AI')),
                  onPressed: () => unawaited(_showAiHelperSheet()),
                ),
              ],
            ),
          ),
        ),
        if (_validationError != null)
          Material(
            color: colorScheme.errorContainer.withValues(alpha: 0.45),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    size: 18,
                    color: colorScheme.error,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _validationError!,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      final t = _transformer();
                      _applyTextTransform(
                        (text) => t.reformatAndTrim(t.reformatAndTrim(text)),
                      );
                    },
                    child: Text(s.t('Fix', 'Napraw')),
                  ),
                ],
              ),
            ),
          ),
        const Divider(height: 1),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              controller: _lyricsController,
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
                  'Wpisz tekst z chwytami w nawiasach, np.:\n$kExampleSongSnippet',
                ),
                border: InputBorder.none,
              ),
            ),
          ),
        ),
      ],
    );

    final previewPane = LyricsCanvasWidget(
      controller: _previewController,
      rawContent: _lyricsController.text,
      sourceNotation: _notation,
      targetNotation: library.settings.chordsNotation,
      displayStyle: library.settings.chordsDisplayStyle,
      fontFamily: library.settings.fontFamily,
      fontSize: library.settings.fontSize,
      transposition: 0,
      forceSharps: library.settings.forceSharpNotes,
      horizontalScroll: library.settings.horizontalScroll,
      showEyeFocus: false,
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
        },
        child: Scaffold(
          appBar: AppBar(
            title: Text(
              _editingSong == null
                  ? (_isDirty
                        ? s.t('New Song *', 'Nowa piosenka *')
                        : s.t('New Song', 'Nowa piosenka'))
                  : (_isDirty
                        ? s.t('Edit Song *', 'Edytuj piosenkę *')
                        : s.t('Edit Song', 'Edytuj piosenkę')),
            ),
        actions: [
          if (!isSplitDesktop)
            IconButton(
              tooltip: _showMobilePreview
                  ? s.t('Back to editor', 'Powrót do edytora')
                  : s.t('Live preview', 'Podgląd na żywo'),
              icon: Icon(
                _showMobilePreview ? Icons.edit_outlined : Icons.visibility_outlined,
              ),
              onPressed: () =>
                  setState(() => _showMobilePreview = !_showMobilePreview),
            ),
          if (_editingSong != null && !widget.isDriveLiveEdit)
            IconButton(
              tooltip: s.t('Propose to catalog', 'Zaproponuj do katalogu'),
              icon: const Icon(Icons.publish_outlined),
              onPressed: () {
                final draft = _buildCurrentDraftSong();
                unawaited(showProposeSongDialog(context, ref, draft));
              },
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
                      ref.read(libraryControllerProvider).settings.chordsNotation,
                    );
                  });
                }
              },
            ),
          IconButton(
            tooltip: s.t(
              'Chord format guide',
              'Poradnik formatowania chwytów',
            ),
            icon: const Icon(Icons.school_outlined),
            onPressed: () => unawaited(context.push(AppRoutes.editorTutorial)),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton(
              onPressed: () => unawaited(_saveSong()),
              child: Text(s.saveLabel),
            ),
          ),
        ],
      ),
          body: isSplitDesktop
              ? Row(
                  children: [
                    Expanded(flex: 5, child: editorPane),
                    const VerticalDivider(width: 1, thickness: 1),
                    Expanded(flex: 4, child: previewPane),
                  ],
                )
              : (_showMobilePreview ? previewPane : editorPane),
        ),
      ),
    );
  }
}

class _ToolTile extends StatelessWidget {
  const _ToolTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(icon),
      title: Text(title),
      subtitle: Text(subtitle),
      onTap: onTap,
    );
  }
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
  final ValueChanged<String> onApplyFormatted;

  @override
  ConsumerState<_AiHelperSheet> createState() => _AiHelperSheetState();
}

class _AiHelperSheetState extends ConsumerState<_AiHelperSheet> {
  final TextEditingController _pasteResultController = TextEditingController();
  final TextEditingController _apiKeyController = TextEditingController();
  bool _callingGemini = false;
  String? _statusMessage;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    unawaited(_loadSavedKey());
  }

  Future<void> _loadSavedKey() async {
    final saved = await ref.read(geminiByokClientProvider).readApiKey();
    if (saved != null && mounted) {
      _apiKeyController.text = saved;
    }
  }

  Future<void> _runGemini() async {
    setState(() {
      _callingGemini = true;
      _errorMessage = null;
      _statusMessage = null;
    });
    try {
      final client = ref.read(geminiByokClientProvider);
      await client.writeApiKey(_apiKeyController.text.trim());
      final result = await client.formatWithGemini(
        title: widget.title,
        artist: widget.artist,
        rawInput: widget.currentLyrics,
        notation: widget.notation,
        forceSharpNotes: widget.forceSharps,
      );
      if (!mounted) return;
      final s = AppStrings.of(context);
      widget.onApplyFormatted(result.formatted);
      setState(() {
        _callingGemini = false;
        _statusMessage =
            result.validationWarning ??
            s.t(
              'Formatted and applied cleanly.',
              'Sformatowano i zastosowano.',
            );
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _callingGemini = false;
        _errorMessage = e.toString();
      });
    }
  }

  @override
  void dispose() {
    _pasteResultController.dispose();
    _apiKeyController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final prompt = AiChordHelper.buildPrompt(
      title: widget.title,
      artist: widget.artist,
      rawInput: widget.currentLyrics,
      notation: widget.notation,
    );
    final viewInsets = MediaQuery.viewInsetsOf(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return DefaultTabController(
      length: 2,
      child: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + viewInsets.bottom),
          child: SizedBox(
            height: 460,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  s.t('AI Chord Helper', 'Asystent chwytów AI'),
                  style: theme.textTheme.titleLarge,
                ),
                const SizedBox(height: 6),
                TabBar(
                  tabs: [
                    Tab(
                      text: s.t(
                        'Smart Prompt (Free)',
                        'Gotowy prompt (darmowy)',
                      ),
                    ),
                    Tab(
                      text: s.t(
                        'Gemini API (BYOK)',
                        'API Gemini (własny klucz)',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: TabBarView(
                    children: [
                      // Mode 1: Zero-config Smart Prompt Builder
                      ListView(
                        children: [
                          Text(
                            s.t(
                              'Copy this ready-made prompt into Gemini, ChatGPT, or Claude, then paste the formatted output below.',
                              'Skopiuj gotowy prompt do Gemini, ChatGPT lub Claude, a następnie wklej sformatowany wynik poniżej.',
                            ),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 10),
                          FilledButton.tonalIcon(
                            onPressed: () {
                              unawaited(
                                Clipboard.setData(ClipboardData(text: prompt)),
                              );
                              setState(
                                () => _statusMessage = s.t(
                                  'Prompt copied to clipboard.',
                                  'Skopiowano prompt do schowka.',
                                ),
                              );
                            },
                            icon: const Icon(Icons.copy, size: 18),
                            label: Text(
                              s.t(
                                'Copy formatting prompt',
                                'Kopiuj prompt formatujący',
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _pasteResultController,
                            maxLines: 6,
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
                            onPressed: () {
                              final raw = _pasteResultController.text;
                              if (raw.trim().isEmpty) return;
                              final res = AiChordHelper.sanitizeAndValidate(
                                raw,
                                notation: widget.notation,
                                forceSharpNotes: widget.forceSharps,
                              );
                              widget.onApplyFormatted(res.formatted);
                              Navigator.of(context).pop();
                            },
                            icon: const Icon(Icons.check),
                            label: Text(
                              s.t('Apply & validate', 'Zastosuj i sprawdź'),
                            ),
                          ),
                        ],
                      ),
                      // Mode 2: Optional Bring-Your-Own-Key Gemini API
                      ListView(
                        children: [
                          Text(
                            s.t(
                              'Use your own free Google AI Studio API key. Stored only on this device and sent directly to Google Gemini, never to Songbook servers.',
                              'Użyj własnego darmowego klucza API Google AI Studio. Jest zapisywany wyłącznie na tym urządzeniu i wysyłany bezpośrednio do Google Gemini, nigdy na serwery Songbook.',
                            ),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: _apiKeyController,
                            obscureText: true,
                            decoration: InputDecoration(
                              labelText: s.t(
                                'Google AI Studio API key',
                                'Klucz API Google AI Studio',
                              ),
                              border: const OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                          const SizedBox(height: 12),
                          FilledButton.icon(
                            onPressed: _callingGemini ? null : _runGemini,
                            icon: _callingGemini
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.auto_awesome),
                            label: Text(
                              _callingGemini
                                  ? s.t(
                                      'Formatting with Gemini...',
                                      'Formatowanie w Gemini...',
                                    )
                                  : s.t(
                                      'Format with Gemini',
                                      'Formatuj z Gemini',
                                    ),
                            ),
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
    );
  }
}
