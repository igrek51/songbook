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
import '../../platform/chord_audio.dart';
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

enum _ValidationKind {
  nestedOpenBracket,
  unexpectedCloseBracket,
  missingCloseBracket,
  unknownChord,
  formattingCleanup,
}

class _ValidationIssue {
  const _ValidationIssue({
    required this.kind,
    required this.lineNumber,
    required this.charOffset,
    this.token,
    this.canAutoFix = false,
  });

  final _ValidationKind kind;
  final int lineNumber;
  final int charOffset;
  final String? token;
  final bool canAutoFix;
}

class _SongEditorScreenState extends ConsumerState<SongEditorScreen> {
  static const _uuid = Uuid();
  static const double _splitPreviewBreakpoint = 840;
  static const String _newFolderSentinel = '__create_new_folder__';

  static final RegExp _tabStartRegex = RegExp(
    r'^\s*\{(?:section\s*:\s*tab|start_of_tab|sot)\}\s*$',
    caseSensitive: false,
  );
  static final RegExp _tabEndRegex = RegExp(
    r'^\s*\{(?:/section|end_of_tab|eot)\}\s*$',
    caseSensitive: false,
  );
  static final RegExp _bracketGroupRegex = RegExp(r'\[([^\[\]]+)\]');

  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _artistController = TextEditingController();
  final TextEditingController _lyricsController = TextEditingController();
  final TextEditingController _tempoController = TextEditingController();
  final TextEditingController _metreController = TextEditingController();
  final TextEditingController _strummingController = TextEditingController();
  final TextEditingController _languageController = TextEditingController();
  final TextEditingController _commentController = TextEditingController();

  final EditorUndoHistory _undoHistory = EditorUndoHistory();
  final LyricsCanvasController _previewController = LyricsCanvasController();
  final FocusNode _artistFocusNode = FocusNode();
  final FocusNode _lyricsFocusNode = FocusNode();

  Timer? _typingUndoTimer;
  EditorBufferState _lastSettledBuffer = const EditorBufferState(text: '');
  bool _suppressTypingUndo = false;
  bool _pendingTypingBurst = false;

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
  _ValidationIssue? _validationIssue;
  List<String> _detectedChords = const [];
  Map<String, String> _savedFieldSnapshot = const {};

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

  @override
  void initState() {
    super.initState();
    _driveModifiedTime = widget.initialDriveModifiedTime;
    _lyricsController.addListener(_onLyricsChanged);
    _titleController.addListener(_markDirty);
    _artistController.addListener(_markDirty);
    _tempoController.addListener(_markDirty);
    _metreController.addListener(_markDirty);
    _strummingController.addListener(_markDirty);
    _languageController.addListener(_markDirty);
    _commentController.addListener(_markDirty);
  }

  void _markDirty() {
    if (!_initialized) return;
    final dirty = _hasFieldChanges();
    if (mounted) {
      setState(() => _isDirty = dirty);
    }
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
    _key = song.key;
    _capo = song.capo;
    _tempoController.text = song.tempoBpm?.toString() ?? '';
    _metreController.text = song.metre ?? '';
    _strummingController.text = song.strummingPattern ?? '';
    _languageController.text = song.language ?? '';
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

  int _mapCursorOffset(String oldText, int oldOffset, String newText) {
    if (newText.isEmpty) return 0;
    final clamped = oldOffset.clamp(0, oldText.length);
    final oldLines = oldText.split('\n');
    final newLines = newText.split('\n');

    var lineIdx = 0;
    var lineStart = 0;
    for (var i = 0; i < clamped; i++) {
      if (oldText.codeUnitAt(i) == 10) {
        lineIdx++;
        lineStart = i + 1;
      }
    }
    final col = clamped - lineStart;

    final int targetLine;
    if (oldLines.length == newLines.length) {
      targetLine = lineIdx.clamp(0, newLines.length - 1);
    } else if (oldLines.length <= 1 || newLines.length <= 1) {
      targetLine = 0;
    } else {
      targetLine = ((lineIdx * (newLines.length - 1)) / (oldLines.length - 1))
          .round()
          .clamp(0, newLines.length - 1);
    }

    var newOffset = 0;
    for (var i = 0; i < targetLine; i++) {
      newOffset += newLines[i].length + 1;
    }
    newOffset += col.clamp(0, newLines[targetLine].length);
    return newOffset.clamp(0, newText.length);
  }

  void _applyTextTransform(String Function(String text) fn) {
    final current = _currentBuffer();
    final updated = fn(current.text);
    if (updated == current.text) return;
    final mappedOffset = _mapCursorOffset(
      current.text,
      current.selectionStart,
      updated,
    );
    _applyBuffer(
      EditorBufferState(
        text: updated,
        selectionStart: mappedOffset,
        selectionEnd: mappedOffset,
      ),
    );
  }

  void _insertChordAtCursor(String chord) {
    final current = _currentBuffer();
    final len = current.text.length;
    final a = current.selectionStart.clamp(0, len);
    final b = current.selectionEnd.clamp(0, len);
    final start = a <= b ? a : b;
    final end = a <= b ? b : a;
    final insertion = '[$chord]';
    final nextText =
        '${current.text.substring(0, start)}$insertion${current.text.substring(end)}';
    final nextOffset = start + insertion.length;
    _applyBuffer(
      EditorBufferState(
        text: nextText,
        selectionStart: nextOffset,
        selectionEnd: nextOffset,
      ),
    );
    _lyricsFocusNode.requestFocus();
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

  List<String> _extractUniqueChords(String text) {
    if (!text.contains('[')) return const [];
    final model = const LyricsExtractor(trimWhitespaces: false).parseLyrics(
      text,
    );
    ChordParser(_notation).parseAndFillChords(model);
    return const UniqueChordsFinder()
        .findUniqueChordNamesInLyrics(model)
        .toList(growable: false);
  }

  _ValidationIssue? _analyzeValidation(String text) {
    final lines = text.split('\n');
    var inBracket = false;
    var openBracketLine = 1;
    var openBracketOffset = 0;
    var openBracketSnippet = '[';
    var inTab = false;
    var lineStartOffset = 0;

    for (var lineIdx = 0; lineIdx < lines.length; lineIdx++) {
      final line = lines[lineIdx];
      final lineNumber = lineIdx + 1;
      if (_tabStartRegex.hasMatch(line)) {
        inTab = true;
        lineStartOffset += line.length + 1;
        continue;
      }
      if (_tabEndRegex.hasMatch(line)) {
        inTab = false;
        lineStartOffset += line.length + 1;
        continue;
      }
      if (!inTab) {
        for (var i = 0; i < line.length; i++) {
          final ch = line[i];
          if (ch == '[') {
            if (inBracket) {
              return _ValidationIssue(
                kind: _ValidationKind.nestedOpenBracket,
                lineNumber: lineNumber,
                charOffset: lineStartOffset + i,
                token: '[',
              );
            }
            inBracket = true;
            openBracketLine = lineNumber;
            openBracketOffset = lineStartOffset + i;
            final endPreview = (i + 12).clamp(i, line.length);
            openBracketSnippet = line.substring(i, endPreview).trim();
          } else if (ch == ']') {
            if (!inBracket) {
              return _ValidationIssue(
                kind: _ValidationKind.unexpectedCloseBracket,
                lineNumber: lineNumber,
                charOffset: lineStartOffset + i,
                token: ']',
              );
            }
            inBracket = false;
          }
        }
      }
      lineStartOffset += line.length + 1;
    }

    if (inBracket) {
      return _ValidationIssue(
        kind: _ValidationKind.missingCloseBracket,
        lineNumber: openBracketLine,
        charOffset: openBracketOffset,
        token: openBracketSnippet,
      );
    }

    final parser = ChordParser(_notation);
    inTab = false;
    lineStartOffset = 0;
    for (var lineIdx = 0; lineIdx < lines.length; lineIdx++) {
      final line = lines[lineIdx];
      final lineNumber = lineIdx + 1;
      if (_tabStartRegex.hasMatch(line)) {
        inTab = true;
        lineStartOffset += line.length + 1;
        continue;
      }
      if (_tabEndRegex.hasMatch(line)) {
        inTab = false;
        lineStartOffset += line.length + 1;
        continue;
      }
      if (!inTab) {
        for (final match in _bracketGroupRegex.allMatches(line)) {
          final group = match.group(1)!;
          if (group.trim().isEmpty) continue;
          final unknowns = <String>{};
          parser.parseChordFragments(group, unknowns);
          if (unknowns.isNotEmpty) {
            return _ValidationIssue(
              kind: _ValidationKind.unknownChord,
              lineNumber: lineNumber,
              charOffset: lineStartOffset + match.start,
              token: unknowns.first,
            );
          }
        }
      }
      lineStartOffset += line.length + 1;
    }

    final t = _transformer();
    if (text.trim().isNotEmpty) {
      final reformatted = t.reformatAndTrim(text);
      if (text != reformatted) {
        final normalized = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
        final rawLines = normalized.split('\n');
        final cleanLines = reformatted.split('\n');
        var diffLine = 1;
        var diffOffset = 0;
        var runningOffset = 0;
        for (var i = 0; i < rawLines.length; i++) {
          if (i >= cleanLines.length || rawLines[i] != cleanLines[i]) {
            diffLine = i + 1;
            diffOffset = runningOffset;
            break;
          }
          runningOffset += rawLines[i].length + 1;
        }
        return _ValidationIssue(
          kind: _ValidationKind.formattingCleanup,
          lineNumber: diffLine,
          charOffset: diffOffset,
          canAutoFix: true,
        );
      }
    }

    return null;
  }

  String _validationIssueMessage(AppStrings s, _ValidationIssue issue) {
    final line = issue.lineNumber;
    final token = issue.token ?? '';
    return switch (issue.kind) {
      _ValidationKind.nestedOpenBracket => s.t(
        'Line $line: Nested "[" before closing previous bracket.',
        'Linia $line: Zagnieżdżony "[" przed zamknięciem poprzedniego nawiasu.',
      ),
      _ValidationKind.unexpectedCloseBracket => s.t(
        'Line $line: Unexpected "]" without opening "[".',
        'Linia $line: Nieoczekiwany "]" bez otwierającego "[".',
      ),
      _ValidationKind.missingCloseBracket => s.t(
        'Line $line: Missing closing "]" near "$token".',
        'Linia $line: Brak zamykającego "]" przy "$token".',
      ),
      _ValidationKind.unknownChord => s.t(
        'Line $line: Unrecognized chord "$token" (${chordsNotationLabel(_notation, s)}).',
        'Linia $line: Nierozpoznany chwyt "$token" (${chordsNotationLabel(_notation, s)}).',
      ),
      _ValidationKind.formattingCleanup => s.t(
        'Line $line: Formatting can be cleaned up.',
        'Linia $line: Można oczyścić formatowanie.',
      ),
    };
  }

  void _jumpToValidationIssue(_ValidationIssue issue) {
    final textLen = _lyricsController.text.length;
    final offset = issue.charOffset.clamp(0, textLen);
    _lyricsFocusNode.requestFocus();
    _lyricsController.selection = TextSelection.collapsed(offset: offset);
  }

  void _tryAutoFixValidation() {
    final issue = _validationIssue;
    if (issue == null) return;
    final s = AppStrings.of(context);
    if (!issue.canAutoFix) {
      _jumpToValidationIssue(issue);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            s.t(
              'Manual edit needed on line ${issue.lineNumber}. Check brackets or chord spelling.',
              'Wymagana ręczna poprawka w linii ${issue.lineNumber}. Sprawdź nawiasy lub pisownię chwytu.',
            ),
          ),
        ),
      );
      return;
    }

    final before = _lyricsController.text;
    final t = _transformer();
    final cleaned = t.reformatAndTrim(t.reformatAndTrim(before));
    if (cleaned != before) {
      _applyTextTransform((_) => cleaned);
    }
    final remaining = _validationIssue;
    if (remaining != null && !remaining.canAutoFix) {
      _jumpToValidationIssue(remaining);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            s.t(
              'Manual bracket or chord edit still needed on line ${remaining.lineNumber}.',
              'Nadal wymagana ręczna poprawka nawiasów lub chwytu w linii ${remaining.lineNumber}.',
            ),
          ),
        ),
      );
    }
  }

  void _runValidation() {
    final text = _lyricsController.text;
    _validationIssue = _analyzeValidation(text);
    _detectedChords = _extractUniqueChords(text);
  }

  void _toggleMobilePreview() {
    final next = !_showMobilePreview;
    if (next) {
      FocusScope.of(context).unfocus();
    }
    setState(() => _showMobilePreview = next);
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
                leading: const TransposeIcon(),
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
                                    _isDirty = _hasFieldChanges();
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
                                    _isDirty = _hasFieldChanges();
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
                            _isDirty = _hasFieldChanges();
                          });
                          sheetSetState(() {});
                          return;
                        }
                        setState(() {
                          _folder = v;
                          _isDirty = _hasFieldChanges();
                        });
                        sheetSetState(() {});
                      },
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<ChordsNotation>(
                      initialValue: _notation,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: s.t('Chord notation', 'Notacja chwytów'),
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
                            _isDirty = _hasFieldChanges();
                            _runValidation();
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
      setState(() => _isDirty = _hasFieldChanges());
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
          _applyTextTransform((_) => formatted);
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
    _typingUndoTimer?.cancel();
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
          title: Text(s.t('Edit Song', 'Edytuj piosenkę')),
        ),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    final width = MediaQuery.sizeOf(context).width;
    final isSplitDesktop = width >= _splitPreviewBreakpoint;
    final colorScheme = Theme.of(context).colorScheme;
    final metadataParts = _metadataSummaryParts(s, library);
    final issue = _validationIssue;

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
                  s.editLabel,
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
        // Compact quick action bar with right-edge scroll fade
        Material(
          color: colorScheme.surfaceContainerLow,
          child: Stack(
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(8, 4, 24, 4),
                child: Row(
                  children: [
                    ActionChip(
                      label: const Text('[ ]'),
                      visualDensity: VisualDensity.compact,
                      tooltip: s.t(
                        'Wrap selection or insert chord brackets',
                        'Owiń zaznaczenie lub wstaw nawiasy chwytu',
                      ),
                      onPressed: () => _applyBuffer(
                        _transformer().wrapChord(_currentBuffer()),
                      ),
                    ),
                    const SizedBox(width: 4),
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
                      visualDensity: VisualDensity.compact,
                      label: Text(s.t('Detect & Inline', 'Wykryj i wstaw')),
                      onPressed: () => _applyTextTransform(
                        _transformer().detectAndMoveChordsAboveToInline,
                      ),
                    ),
                    const SizedBox(width: 6),
                    ActionChip(
                      avatar: const Icon(Icons.handyman_outlined, size: 16),
                      visualDensity: VisualDensity.compact,
                      label: Text(s.t('Tools', 'Narzędzia')),
                      onPressed: () => unawaited(_showChordToolsSheet()),
                    ),
                    const SizedBox(width: 6),
                    ActionChip(
                      avatar: const Icon(Icons.auto_awesome, size: 16),
                      visualDensity: VisualDensity.compact,
                      label: Text(s.t('AI Helper', 'Asystent AI')),
                      onPressed: () => unawaited(_showAiHelperSheet()),
                    ),
                    const SizedBox(width: 6),
                    ActionChip(
                      avatar: const Icon(Icons.table_rows_outlined, size: 16),
                      visualDensity: VisualDensity.compact,
                      label: Text(s.t('+ Tab', '+ Tab')),
                      onPressed: () => _applyBuffer(
                        _transformer().insertTabSection(_currentBuffer()),
                      ),
                    ),
                    const SizedBox(width: 6),
                    ActionChip(
                      label: const Text('['),
                      visualDensity: VisualDensity.compact,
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
                  ],
                ),
              ),
              Positioned(
                top: 0,
                right: 0,
                bottom: 0,
                width: 24,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                        colors: [
                          colorScheme.surfaceContainerLow.withValues(alpha: 0),
                          colorScheme.surfaceContainerLow,
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (_detectedChords.isNotEmpty) ...[
          const Divider(height: 1),
          Material(
            color: colorScheme.surfaceContainerLowest,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              child: Row(
                children: [
                  Icon(
                    Icons.music_note,
                    size: 14,
                    color: colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 6),
                  for (final chord in _detectedChords) ...[
                    ActionChip(
                      visualDensity: const VisualDensity(
                        horizontal: -3,
                        vertical: -4,
                      ),
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      label: Text(
                        '[$chord]',
                        style: const TextStyle(
                          fontFamily: 'RobotoMono',
                          fontSize: 12,
                        ),
                      ),
                      tooltip: s.t(
                        'Insert [$chord] at cursor',
                        'Wstaw [$chord] przy kursorze',
                      ),
                      onPressed: () => _insertChordAtCursor(chord),
                    ),
                    const SizedBox(width: 4),
                  ],
                ],
              ),
            ),
          ),
        ],
        if (issue != null)
          Material(
            color: colorScheme.errorContainer.withValues(alpha: 0.45),
            child: InkWell(
              onTap: () => _jumpToValidationIssue(issue),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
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
                        _validationIssueMessage(s, issue),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                    if (issue.canAutoFix)
                      TextButton(
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: _tryAutoFixValidation,
                        child: Text(s.t('Fix', 'Napraw')),
                      )
                    else
                      TextButton(
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: _tryAutoFixValidation,
                        child: Text(
                          s.t(
                            'Line ${issue.lineNumber}',
                            'Linia ${issue.lineNumber}',
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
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
                  'Wpisz tekst z chwytami w nawiasach, np.:\n$kExampleSongSnippet',
                ),
                border: InputBorder.none,
              ),
            ),
          ),
        ),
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
                            'Podgląd na żywo pojawi się tutaj podczas pisania tekstu i [chwytów]',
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
          if (!isSplitDesktop) ...{
            const SingleActivator(LogicalKeyboardKey.keyP, control: true):
                _toggleMobilePreview,
            const SingleActivator(LogicalKeyboardKey.keyP, meta: true):
                _toggleMobilePreview,
          },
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
                    _showMobilePreview
                        ? Icons.edit_outlined
                        : Icons.visibility_outlined,
                  ),
                  onPressed: _toggleMobilePreview,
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
                  'Poradnik formatowania chwytów',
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

class _ToolTile extends StatelessWidget {
  const _ToolTile({
    this.icon,
    this.leading,
    required this.title,
    required this.subtitle,
    required this.onTap,
  }) : assert(icon != null || leading != null);

  final IconData? icon;
  final Widget? leading;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: leading ?? Icon(icon),
      title: Text(title),
      subtitle: Text(subtitle),
      onTap: onTap,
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

class _AiHelperSheetState extends ConsumerState<_AiHelperSheet> {
  final TextEditingController _pasteResultController = TextEditingController();
  late final TextEditingController _titleController;
  late final TextEditingController _artistController;
  final TextEditingController _apiKeyController = TextEditingController();
  bool _callingGemini = false;
  bool _obscureApiKey = true;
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
    _apiKeyController.addListener(_onInputChanged);
    unawaited(_loadSavedKey());
  }

  void _onInputChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadSavedKey() async {
    final saved = await ref.read(geminiByokClientProvider).readApiKey();
    if (saved != null && mounted) {
      _apiKeyController.text = saved;
    }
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

  Future<void> _runGemini() async {
    final s = AppStrings.of(context);
    final cleanTitle = _titleController.text.trim();
    final cleanArtist = _artistController.text.trim();
    if (cleanTitle.isEmpty && !_hasDraftLyrics) {
      setState(() {
        _errorMessage = s.t(
          'Enter a song title or some lyrics first.',
          'Najpierw podaj tytuł piosenki lub wpisz tekst.',
        );
        _statusMessage = null;
      });
      return;
    }
    setState(() {
      _callingGemini = true;
      _errorMessage = null;
      _statusMessage = null;
    });
    try {
      final client = ref.read(geminiByokClientProvider);
      await client.writeApiKey(_apiKeyController.text.trim());
      final result = await client.composeWithGemini(
        title: cleanTitle,
        artist: cleanArtist,
        rawInput: widget.currentLyrics,
        notation: widget.notation,
        forceSharpNotes: widget.forceSharps,
      );
      if (!mounted) return;
      widget.onApplyFormatted(
        result.formatted,
        warning: result.validationWarning,
        showUndo: true,
        composedTitle: cleanTitle,
        composedArtist: cleanArtist,
      );
      Navigator.of(context).pop();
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
    _pasteResultController.removeListener(_onInputChanged);
    _titleController.removeListener(_onInputChanged);
    _artistController.removeListener(_onInputChanged);
    _apiKeyController.removeListener(_onInputChanged);
    _pasteResultController.dispose();
    _titleController.dispose();
    _artistController.dispose();
    _apiKeyController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final viewInsets = MediaQuery.viewInsetsOf(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final hasPasted = _pasteResultController.text.trim().isNotEmpty;

    return DefaultTabController(
      length: 2,
      child: Padding(
        padding: EdgeInsets.only(bottom: viewInsets.bottom),
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: viewInsets.bottom > 0 ? 0.92 : 0.78,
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
                    s.t('AI Chord Helper', 'Asystent chwytów AI'),
                    style: theme.textTheme.titleLarge,
                  ),
                  const SizedBox(height: 6),
                  TabBar(
                    tabs: [
                      Tab(
                        text: s.t(
                          'AI Composer (Free)',
                          'Kompozytor AI (darmowy)',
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
                        // Mode 1: Unified AI Composer (compose from scratch or fix/complete draft)
                        ListView(
                          children: [
                            Text(
                              _hasDraftLyrics
                                  ? s.t(
                                      'Copy this prompt into ChatGPT, Gemini, or Claude to complete or fix your current lyrics and chords, then paste the result below.',
                                      'Skopiuj ten prompt do ChatGPT, Gemini lub Claude, aby uzupełnić lub poprawić obecny tekst i chwyty, a potem wklej wynik poniżej.',
                                    )
                                  : s.t(
                                      'Enter the title and artist, copy the prompt into ChatGPT, Gemini, or Claude to look up verified lyrics and chords, then paste the result below.',
                                      'Podaj tytuł i wykonawcę, skopiuj prompt do ChatGPT, Gemini lub Claude, aby wyszukać sprawdzone teksty i chwyty, a potem wklej wynik poniżej.',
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
                              textInputAction: TextInputAction.done,
                              decoration: InputDecoration(
                                labelText: s.t('Artist', 'Wykonawca'),
                                border: const OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: FilledButton.tonalIcon(
                                    onPressed: () {
                                      final cleanTitle =
                                          _titleController.text.trim();
                                      if (cleanTitle.isEmpty &&
                                          !_hasDraftLyrics) {
                                        setState(() {
                                          _errorMessage = s.t(
                                            'Enter a song title or some lyrics first.',
                                            'Najpierw podaj tytuł piosenki lub wpisz tekst.',
                                          );
                                          _statusMessage = null;
                                        });
                                        return;
                                      }
                                      final prompt = AiChordHelper.buildPrompt(
                                        title: cleanTitle,
                                        artist: _artistController.text,
                                        rawInput: widget.currentLyrics,
                                        notation: widget.notation,
                                      );
                                      unawaited(
                                        Clipboard.setData(
                                          ClipboardData(text: prompt),
                                        ),
                                      );
                                      setState(() {
                                        _statusMessage = s.t(
                                          'Prompt copied to clipboard.',
                                          'Skopiowano prompt do schowka.',
                                        );
                                        _errorMessage = null;
                                      });
                                    },
                                    icon: const Icon(Icons.copy, size: 18),
                                    label: Text(
                                      s.t('Copy prompt', 'Kopiuj prompt'),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                OutlinedButton.icon(
                                  onPressed: () =>
                                      unawaited(_pasteFromClipboard()),
                                  icon: const Icon(
                                    Icons.content_paste,
                                    size: 18,
                                  ),
                                  label: Text(s.t('Paste', 'Wklej')),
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
                                  ? () {
                                      final raw = _pasteResultController.text;
                                      final res =
                                          AiChordHelper.sanitizeAndValidate(
                                            raw,
                                            notation: widget.notation,
                                            forceSharpNotes: widget.forceSharps,
                                          );
                                      widget.onApplyFormatted(
                                        res.formatted,
                                        warning: res.validationWarning,
                                        composedTitle: _titleController.text,
                                        composedArtist: _artistController.text,
                                      );
                                      Navigator.of(context).pop();
                                    }
                                  : null,
                              icon: const Icon(Icons.check),
                              label: Text(
                                s.t('Apply & validate', 'Zastosuj i sprawdź'),
                              ),
                            ),
                          ],
                        ),
                        // Mode 2: Optional Bring-Your-Own-Key Gemini API (with Web Search grounding)
                        ListView(
                          children: [
                            Text(
                              s.t(
                                'Use your own free Google AI Studio API key (with Google Search grounding). Stored only on this device and sent directly to Google Gemini, never to Songbook servers.',
                                'Użyj własnego darmowego klucza API Google AI Studio (z wyszukiwarką Google). Jest zapisywany wyłącznie na tym urządzeniu i wysyłany bezpośrednio do Google Gemini, nigdy na serwery Songbook.',
                              ),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 10),
                            TextField(
                              controller: _titleController,
                              enabled: !_callingGemini,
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
                              enabled: !_callingGemini,
                              textInputAction: TextInputAction.next,
                              decoration: InputDecoration(
                                labelText: s.t('Artist', 'Wykonawca'),
                                border: const OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                            const SizedBox(height: 10),
                            TextField(
                              controller: _apiKeyController,
                              obscureText: _obscureApiKey,
                              decoration: InputDecoration(
                                labelText: s.t(
                                  'Google AI Studio API key',
                                  'Klucz API Google AI Studio',
                                ),
                                helperText: s.t(
                                  'Get a free key at aistudio.google.com',
                                  'Darmowy klucz uzyskasz na aistudio.google.com',
                                ),
                                border: const OutlineInputBorder(),
                                isDense: true,
                                suffixIcon: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      tooltip: _obscureApiKey
                                          ? s.t('Show API key', 'Pokaż klucz')
                                          : s.t('Hide API key', 'Ukryj klucz'),
                                      icon: Icon(
                                        _obscureApiKey
                                            ? Icons.visibility_outlined
                                            : Icons.visibility_off_outlined,
                                        size: 20,
                                      ),
                                      onPressed: () => setState(
                                        () => _obscureApiKey = !_obscureApiKey,
                                      ),
                                    ),
                                    if (_apiKeyController.text.isNotEmpty)
                                      IconButton(
                                        tooltip: s.clearLabel,
                                        icon: const Icon(
                                          Icons.clear,
                                          size: 20,
                                        ),
                                        onPressed: () {
                                          _apiKeyController.clear();
                                          unawaited(
                                            ref
                                                .read(geminiByokClientProvider)
                                                .writeApiKey(null),
                                          );
                                          setState(() {});
                                        },
                                      ),
                                  ],
                                ),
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
                                    ? (_hasDraftLyrics
                                          ? s.t(
                                              'Fixing with Gemini...',
                                              'Poprawianie w Gemini...',
                                            )
                                          : s.t(
                                              'Composing with Gemini...',
                                              'Komponowanie w Gemini...',
                                            ))
                                    : (_hasDraftLyrics
                                          ? s.t(
                                              'Fix & format with Gemini',
                                              'Popraw i formatuj z Gemini',
                                            )
                                          : s.t(
                                              'Compose with Gemini',
                                              'Komponuj z Gemini',
                                            )),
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
      ),
    );
  }
}
