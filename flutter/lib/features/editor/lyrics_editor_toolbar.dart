import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/chords/chords.dart';
import '../../core/models/enums.dart';
import '../../l10n/app_strings.dart';
import '../preview/preview_panels.dart';

String formatPolishChordCount(int count) {
  final mod10 = count % 10;
  final mod100 = count % 100;
  if (count == 1) return '1 akord';
  if (mod10 >= 2 && mod10 <= 4 && (mod100 < 12 || mod100 > 14)) {
    return '$count akordy';
  }
  return '$count akordów';
}

String formatPolishSemitones(int step) {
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

enum EditorValidationKind {
  nestedOpenBracket,
  unexpectedCloseBracket,
  missingCloseBracket,
  unknownChord,
  chordsAboveLyrics,
  formattingCleanup,
}

class EditorValidationIssue {
  const EditorValidationIssue({
    required this.kind,
    required this.lineNumber,
    required this.charOffset,
    this.token,
    this.canAutoFix = false,
  });

  final EditorValidationKind kind;
  final int lineNumber;
  final int charOffset;
  final String? token;
  final bool canAutoFix;
}

/// Shared pure-logic helpers for lyrics editing, validation, and unique chord extraction.
class LyricsEditorUtils {
  LyricsEditorUtils._();

  static final RegExp _tabStartRegex = RegExp(
    r'^\s*\{(?:section\s*:\s*tab|start_of_tab|sot)\}\s*$',
    caseSensitive: false,
  );
  static final RegExp _tabEndRegex = RegExp(
    r'^\s*\{(?:/section|end_of_tab|eot)\}\s*$',
    caseSensitive: false,
  );
  static final RegExp _bracketGroupRegex = RegExp(r'\[(.*?)\]');

  /// Extracts unique bracketed chord sections (e.g. `Am`, `Am F`) outside tab
  /// blocks, preserving order of first appearance.
  static List<String> extractUniqueChords(String text, ChordsNotation notation) {
    if (!text.contains('[')) return const [];
    final parser = ChordParser(notation);
    final seen = <String>{};
    final sections = <String>[];
    var inTab = false;
    for (final line in text.split('\n')) {
      if (_tabStartRegex.hasMatch(line)) {
        inTab = true;
        continue;
      }
      if (_tabEndRegex.hasMatch(line)) {
        inTab = false;
        continue;
      }
      if (inTab) continue;
      for (final match in _bracketGroupRegex.allMatches(line)) {
        final raw = match.group(1)?.trim() ?? '';
        if (raw.isEmpty) continue;
        final normalized = raw.replaceAll(RegExp(r'\s+'), ' ');
        if (seen.contains(normalized)) continue;
        final unknowns = <String>{};
        final fragments = parser.parseChordFragments(normalized, unknowns);
        final hasChord = fragments.any(
          (f) =>
              f.type == ChordFragmentType.singleChord ||
              f.type == ChordFragmentType.compoundChord,
        );
        if (hasChord && unknowns.isEmpty) {
          seen.add(normalized);
          sections.add(normalized);
        }
      }
    }
    return sections;
  }

  static EditorValidationIssue? analyzeValidation(
    String text, {
    required ChordsNotation notation,
    required ChordsEditorTransformer transformer,
  }) {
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
              return EditorValidationIssue(
                kind: EditorValidationKind.nestedOpenBracket,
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
              return EditorValidationIssue(
                kind: EditorValidationKind.unexpectedCloseBracket,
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
      return EditorValidationIssue(
        kind: EditorValidationKind.missingCloseBracket,
        lineNumber: openBracketLine,
        charOffset: openBracketOffset,
        token: openBracketSnippet,
      );
    }

    final parser = ChordParser(notation);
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
            return EditorValidationIssue(
              kind: EditorValidationKind.unknownChord,
              lineNumber: lineNumber,
              charOffset: lineStartOffset + match.start,
              token: unknowns.first,
            );
          }
        }
      }
      lineStartOffset += line.length + 1;
    }

    if (text.trim().isNotEmpty) {
      final chordsAbove = transformer.detectChordsAboveLyrics(text);
      if (chordsAbove.isChordsAbove) {
        return EditorValidationIssue(
          kind: EditorValidationKind.chordsAboveLyrics,
          lineNumber: chordsAbove.firstLineNumber,
          charOffset: chordsAbove.firstCharOffset,
          canAutoFix: true,
        );
      }

      final reformatted = transformer.reformatAndTrim(text);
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
        return EditorValidationIssue(
          kind: EditorValidationKind.formattingCleanup,
          lineNumber: diffLine,
          charOffset: diffOffset,
          canAutoFix: true,
        );
      }
    }

    return null;
  }

  static String validationIssueMessage(
    AppStrings s,
    EditorValidationIssue issue,
    ChordsNotation notation,
  ) {
    final line = issue.lineNumber;
    final token = issue.token ?? '';
    return switch (issue.kind) {
      EditorValidationKind.nestedOpenBracket => s.t(
        'Line $line: Nested "[" before closing previous bracket.',
        'Linia $line: Zagnieżdżony "[" przed zamknięciem poprzedniego nawiasu.',
      ),
      EditorValidationKind.unexpectedCloseBracket => s.t(
        'Line $line: Unexpected "]" without opening "[".',
        'Linia $line: Nieoczekiwany "]" bez otwierającego "[".',
      ),
      EditorValidationKind.missingCloseBracket => s.t(
        'Line $line: Missing closing "]" near "$token".',
        'Linia $line: Brak zamykającego "]" przy "$token".',
      ),
      EditorValidationKind.unknownChord => s.t(
        'Line $line: Unrecognized chord "$token" (${chordsNotationLabel(notation, s)}).',
        'Linia $line: Nierozpoznany akord "$token" (${chordsNotationLabel(notation, s)}).',
      ),
      EditorValidationKind.chordsAboveLyrics => s.t(
        'Chords appear to be on separate lines above the lyrics. Use inline [chords] instead.',
        'Akordy wyglądają na umieszczone w osobnych liniach nad tekstem. Umieść je w tekście jako [akordy].',
      ),
      EditorValidationKind.formattingCleanup => s.t(
        'Line $line: Formatting can be cleaned up.',
        'Linia $line: Można oczyścić formatowanie.',
      ),
    };
  }

  static int mapCursorOffset(String oldText, int oldOffset, String newText) {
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
}

/// Reusable lyrics buffer controller wrapping undo/redo, focus-preserving
/// selection updates, chord-chip insertion, and live validation.
class LyricsEditorSession {
  LyricsEditorSession({
    required this.textController,
    required this.focusNode,
    required this.getNotation,
    required this.getForceSharpNotes,
    required this.getTrimWhitespaces,
    required this.onStateChanged,
    this.isMounted,
  }) : _lastSettledBuffer = EditorBufferState(
         text: textController.text,
         selectionStart: textController.text.length,
         selectionEnd: textController.text.length,
       );

  final TextEditingController textController;
  final FocusNode focusNode;
  final ChordsNotation Function() getNotation;
  final bool Function() getForceSharpNotes;
  final bool Function() getTrimWhitespaces;
  final VoidCallback onStateChanged;
  final bool Function()? isMounted;

  final EditorUndoHistory undoHistory = EditorUndoHistory();
  EditorBufferState _lastSettledBuffer;
  Timer? _typingUndoTimer;
  bool _pendingTypingBurst = false;
  bool _suppressTypingUndo = false;

  EditorValidationIssue? validationIssue;
  List<String> detectedChords = const [];

  bool get canUndo => undoHistory.canUndo;
  bool get canRedo => undoHistory.canRedo;

  ChordsEditorTransformer transformer() => ChordsEditorTransformer(
    chordsNotation: getNotation(),
    forceSharpNotes: getForceSharpNotes(),
    trimWhitespaces: getTrimWhitespaces(),
  );

  EditorBufferState currentBuffer() {
    final sel = textController.selection;
    final len = textController.text.length;
    return EditorBufferState(
      text: textController.text,
      selectionStart: sel.isValid ? sel.start.clamp(0, len) : len,
      selectionEnd: sel.isValid ? sel.end.clamp(0, len) : len,
    );
  }

  void resetTracking() {
    _typingUndoTimer?.cancel();
    _pendingTypingBurst = false;
    undoHistory.clear();
    _lastSettledBuffer = currentBuffer();
    runValidation();
  }

  void dispose() {
    _typingUndoTimer?.cancel();
  }

  void runValidation() {
    final text = textController.text;
    validationIssue = LyricsEditorUtils.analyzeValidation(
      text,
      notation: getNotation(),
      transformer: transformer(),
    );
    detectedChords = LyricsEditorUtils.extractUniqueChords(text, getNotation());
  }

  void handleTextFieldChanged() {
    final textChanged = textController.text != _lastSettledBuffer.text;
    if (!_suppressTypingUndo && textChanged) {
      if (!_pendingTypingBurst) {
        undoHistory.push(_lastSettledBuffer);
        _pendingTypingBurst = true;
      }
      _typingUndoTimer?.cancel();
      _typingUndoTimer = Timer(const Duration(milliseconds: 600), () {
        _pendingTypingBurst = false;
        if (isMounted == null || isMounted!()) {
          _lastSettledBuffer = currentBuffer();
        }
      });
    }
    runValidation();
    onStateChanged();
  }

  void applyBuffer(
    EditorBufferState next, {
    bool recordUndo = true,
    bool restoreFocus = true,
  }) {
    if (recordUndo) {
      undoHistory.push(currentBuffer());
    }
    final targetSelection = TextSelection(
      baseOffset: next.selectionStart.clamp(0, next.text.length),
      extentOffset: next.selectionEnd.clamp(0, next.text.length),
    );
    _suppressTypingUndo = true;
    textController.value = TextEditingValue(
      text: next.text,
      selection: targetSelection,
    );
    _suppressTypingUndo = false;
    _lastSettledBuffer = currentBuffer();
    runValidation();
    if (restoreFocus) {
      focusNode.requestFocus();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (isMounted != null && !isMounted!()) return;
        if (textController.text == next.text &&
            textController.selection != targetSelection) {
          textController.selection = targetSelection;
        }
      });
    }
    onStateChanged();
  }

  void applyTextTransform(
    String Function(String text) fn, {
    bool restoreFocus = true,
  }) {
    final current = currentBuffer();
    final updated = fn(current.text);
    if (updated == current.text) {
      if (restoreFocus) focusNode.requestFocus();
      return;
    }
    final mappedOffset = LyricsEditorUtils.mapCursorOffset(
      current.text,
      current.selectionStart,
      updated,
    );
    applyBuffer(
      EditorBufferState(
        text: updated,
        selectionStart: mappedOffset,
        selectionEnd: mappedOffset,
      ),
      restoreFocus: restoreFocus,
    );
  }

  void wrapChord() {
    applyBuffer(transformer().wrapChord(currentBuffer()), restoreFocus: true);
  }

  void addChordSplitter() {
    applyBuffer(
      transformer().addChordSplitter(currentBuffer()),
      restoreFocus: true,
    );
  }

  void insertTabSection() {
    applyBuffer(
      transformer().insertTabSection(currentBuffer()),
      restoreFocus: true,
    );
  }

  void reformat([BuildContext? context]) {
    final t = transformer();
    final current = currentBuffer();
    final updated = t.reformatAndTrim(t.reformatAndTrim(current.text));
    if (updated == current.text) {
      if (context != null && context.mounted) {
        final s = AppStrings.of(context);
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              duration: const Duration(seconds: 2),
              content: Text(
                s.t('Formatting is all good', 'Formatowanie jest w porządku'),
              ),
            ),
          );
      }
      return;
    }
    final mappedOffset = LyricsEditorUtils.mapCursorOffset(
      current.text,
      current.selectionStart,
      updated,
    );
    applyBuffer(
      EditorBufferState(
        text: updated,
        selectionStart: mappedOffset,
        selectionEnd: mappedOffset,
      ),
      restoreFocus: true,
    );
  }

  void selectLine() {
    applyBuffer(
      transformer().selectNextLine(currentBuffer()),
      recordUndo: false,
      restoreFocus: true,
    );
  }

  void duplicate() {
    applyBuffer(
      transformer().duplicateSelection(currentBuffer()),
      restoreFocus: true,
    );
  }

  void deleteSelectionOrLine() {
    final current = currentBuffer();
    final next = transformer().deleteSelectionOrLine(current);
    if (next.text == current.text) {
      focusNode.requestFocus();
      return;
    }
    applyBuffer(next, restoreFocus: true);
  }

  Future<void> copySelection(BuildContext context) async {
    final current = currentBuffer();
    final len = current.text.length;
    final a = current.selectionStart.clamp(0, len);
    final b = current.selectionEnd.clamp(0, len);
    final start = a <= b ? a : b;
    final end = a <= b ? b : a;
    if (start == end) {
      focusNode.requestFocus();
      if (context.mounted) {
        final s = AppStrings.of(context);
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              duration: const Duration(seconds: 2),
              content: Text(
                s.t('Select text to copy', 'Zaznacz tekst do skopiowania'),
              ),
            ),
          );
      }
      return;
    }
    final selected = current.text.substring(start, end);
    await Clipboard.setData(ClipboardData(text: selected));
    if (isMounted != null && !isMounted!()) return;
    focusNode.requestFocus();
    if (context.mounted) {
      final s = AppStrings.of(context);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 2),
            content: Text(
              s.t('Copied to clipboard', 'Skopiowano do schowka'),
            ),
          ),
        );
    }
  }

  Future<void> pasteFromClipboard(BuildContext context) async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (isMounted != null && !isMounted!()) return;
    final pasted = data?.text ?? '';
    if (pasted.isEmpty) {
      focusNode.requestFocus();
      return;
    }
    final current = currentBuffer();
    final len = current.text.length;
    final a = current.selectionStart.clamp(0, len);
    final b = current.selectionEnd.clamp(0, len);
    final start = a <= b ? a : b;
    final end = a <= b ? b : a;
    final nextText =
        '${current.text.substring(0, start)}$pasted${current.text.substring(end)}';
    final nextOffset = start + pasted.length;
    applyBuffer(
      EditorBufferState(
        text: nextText,
        selectionStart: nextOffset,
        selectionEnd: nextOffset,
      ),
      restoreFocus: true,
    );
  }

  void insertChordAtCursor(String chord) {
    final current = currentBuffer();
    final len = current.text.length;
    final a = current.selectionStart.clamp(0, len);
    final b = current.selectionEnd.clamp(0, len);
    final start = a <= b ? a : b;
    final end = a <= b ? b : a;
    final insertion = '[$chord]';
    final nextText =
        '${current.text.substring(0, start)}$insertion${current.text.substring(end)}';
    final nextOffset = start + insertion.length;
    applyBuffer(
      EditorBufferState(
        text: nextText,
        selectionStart: nextOffset,
        selectionEnd: nextOffset,
      ),
      restoreFocus: true,
    );
  }

  void moveCursor(int delta) {
    final text = textController.text;
    final sel = textController.selection;
    final base = sel.isValid ? sel.baseOffset : text.length;
    final extent = sel.isValid ? sel.extentOffset : text.length;
    final TextSelection targetSelection;
    if (base != extent) {
      final nextExtent = (extent + delta).clamp(0, text.length);
      targetSelection = TextSelection(
        baseOffset: base,
        extentOffset: nextExtent,
      );
    } else {
      final nextPos = (base + delta).clamp(0, text.length);
      targetSelection = TextSelection.collapsed(offset: nextPos);
    }
    textController.selection = targetSelection;
    focusNode.requestFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (isMounted != null && !isMounted!()) return;
      if (textController.text == text &&
          textController.selection != targetSelection) {
        textController.selection = targetSelection;
      }
    });
    onStateChanged();
  }

  void undo() {
    final prev = undoHistory.undo(currentBuffer());
    if (prev != null) {
      applyBuffer(prev, recordUndo: false, restoreFocus: true);
    }
  }

  void redo() {
    final next = undoHistory.redo(currentBuffer());
    if (next != null) {
      applyBuffer(next, recordUndo: false, restoreFocus: true);
    }
  }

  void jumpToValidationIssue(EditorValidationIssue issue) {
    final textLen = textController.text.length;
    final offset = issue.charOffset.clamp(0, textLen);
    final target = TextSelection.collapsed(offset: offset);
    focusNode.requestFocus();
    textController.selection = target;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (isMounted != null && !isMounted!()) return;
      if (textController.selection != target && offset <= textController.text.length) {
        textController.selection = target;
      }
    });
  }

  void tryAutoFixValidation(BuildContext context) {
    final issue = validationIssue;
    if (issue == null) return;
    final s = AppStrings.of(context);
    if (!issue.canAutoFix) {
      jumpToValidationIssue(issue);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            s.t(
              'Manual edit needed on line ${issue.lineNumber}. Check brackets or chord spelling.',
              'Wymagana ręczna poprawka w linii ${issue.lineNumber}. Sprawdź nawiasy lub pisownię akordu.',
            ),
          ),
        ),
      );
      return;
    }

    final before = textController.text;
    final t = transformer();
    final String cleaned;
    if (issue.kind == EditorValidationKind.chordsAboveLyrics) {
      final detection = t.detectChordsAboveLyrics(before);
      final moved =
          detection.hasBracketedPairs && !detection.hasUnmarkedPairs
          ? t.moveChordsAboveToInline(before)
          : t.detectAndMoveChordsAboveToInline(before);
      cleaned = t.reformatAndTrim(t.reformatAndTrim(moved));
    } else {
      cleaned = t.reformatAndTrim(t.reformatAndTrim(before));
    }
    if (cleaned != before) {
      applyTextTransform((_) => cleaned);
    }
    final remaining = validationIssue;
    if (remaining != null && !remaining.canAutoFix) {
      jumpToValidationIssue(remaining);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            s.t(
              'Manual bracket or chord edit still needed on line ${remaining.lineNumber}.',
              'Nadal wymagana ręczna poprawka nawiasów lub akordu w linii ${remaining.lineNumber}.',
            ),
          ),
        ),
      );
    }
  }

  Future<void> showChordToolsSheet(BuildContext context) async {
    final s = AppStrings.of(context);
    final t = transformer();
    final hostContext = context;
    await showModalBottomSheet<void>(
      context: hostContext,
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
                s.t('Chord Editor Tools', 'Narzędzia edytora akordów'),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              _EditorToolTile(
                icon: Icons.auto_fix_high,
                title: s.t(
                  'Detect & move chords inline',
                  'Wykryj i wstaw akordy w tekst',
                ),
                subtitle: s.t(
                  'Find unmarked chords above lyrics and merge them inline',
                  'Znajdź nieoznaczone akordy nad tekstem i przenieś je do tekstu',
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  applyTextTransform(t.detectAndMoveChordsAboveToInline);
                },
              ),
              _EditorToolTile(
                icon: Icons.find_in_page_outlined,
                title: s.t('Detect & mark chords', 'Wykryj i oznacz akordy'),
                subtitle: s.t(
                  'Wrap recognized unmarked chords in [brackets]',
                  'Oznacz rozpoznane akordy nawiasami [ ]',
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  final (next, count) = t.detectChords(textController.text);
                  applyTextTransform((_) => next);
                  if (hostContext.mounted) {
                    ScaffoldMessenger.of(hostContext).showSnackBar(
                      SnackBar(
                        content: Text(
                          s.t(
                            'Marked $count chord(s)',
                            'Oznaczono ${formatPolishChordCount(count)}',
                          ),
                        ),
                      ),
                    );
                  }
                },
              ),
              _EditorToolTile(
                icon: Icons.vertical_align_center,
                title: s.t(
                  'Move chords above -> inline',
                  'Przenieś akordy z góry -> w tekst',
                ),
                subtitle: s.t(
                  'Merge marked [chord] lines into the lyric line below',
                  'Scal linie z oznaczonymi [akordami] z linią tekstu poniżej',
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  applyTextTransform(t.moveChordsAboveToInline);
                },
              ),
              _EditorToolTile(
                icon: Icons.format_align_right,
                title: s.t(
                  'Move chords above -> right',
                  'Przenieś akordy z góry -> na prawo',
                ),
                subtitle: s.t(
                  'Append marked [chord] lines to the end of lyric lines',
                  'Dopisz oznaczone [akordy] na końcu linii tekstu',
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  applyTextTransform(t.moveChordsAboveToRight);
                },
              ),
              _EditorToolTile(
                icon: Icons.space_bar,
                title: s.t(
                  'Align misplaced mid-word chords',
                  'Wyrównaj akordy w środku słów',
                ),
                subtitle: s.t(
                  'Move misplaced chords like i[Am]nvalid to [Am]invalid',
                  'Przesuń źle wstawione akordy, np. s[Am]łowo na [Am]słowo',
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  applyTextTransform(t.alignMisplacedChords);
                },
              ),
              _EditorToolTile(
                icon: Icons.cleaning_services_outlined,
                title: s.t('Reformat & trim', 'Przeformatuj i wyczyść'),
                subtitle: s.t(
                  'Clean spaces, merge adjacent brackets, preserve tab blocks',
                  'Usuń zbędne spacje, połącz sąsiednie nawiasy, zachowaj tabulatury',
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  reformat(hostContext);
                },
              ),
              _EditorToolTile(
                leading: const TransposeIcon(),
                title: s.t(
                  'Transpose chords permanently (+1 / -1)',
                  'Transponuj akordy na stałe (+1 / -1)',
                ),
                subtitle: s.t(
                  'Rewrite all bracketed chords up or down a semitone',
                  'Przepisz wszystkie akordy w nawiasach wyżej lub niżej o półtony',
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  unawaited(showPermanentTransposeDialog(hostContext));
                },
              ),
              _EditorToolTile(
                icon: Icons.translate,
                title: s.t(
                  'Convert from another notation',
                  'Konwertuj z innej notacji',
                ),
                subtitle: s.t(
                  'Convert German/Solfege/Dutch chords into current notation',
                  'Zamień akordy z notacji niemieckiej/solmizacyjnej/holenderskiej na bieżącą',
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  unawaited(showConvertNotationDialog(hostContext));
                },
              ),
              _EditorToolTile(
                icon: Icons.tag,
                title: s.t('Convert -is to #', 'Zamień -is na #'),
                subtitle: s.t(
                  'Replace Fis/Cis suffixes with F#/C# inside brackets',
                  'Zamień końcówki Fis/Cis na F#/C# wewnątrz nawiasów',
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  applyTextTransform(t.chordsFisToSharp);
                },
              ),
              _EditorToolTile(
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
                  applyTextTransform(t.removeDoubleEmptyLines);
                },
              ),
              _EditorToolTile(
                icon: Icons.code_off,
                title: s.t(
                  'Unmark chords (remove [ ])',
                  'Odznacz akordy (usuń [ ])',
                ),
                subtitle: s.t(
                  'Remove bracket symbols while keeping chord text',
                  'Usuń nawiasy kwadratowe, zachowując nazwy akordów',
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  applyTextTransform(t.unmarkChords);
                },
              ),
              _EditorToolTile(
                icon: Icons.delete_sweep_outlined,
                title: s.t('Remove all chords', 'Usuń wszystkie akordy'),
                subtitle: s.t(
                  'Strip all [chord] brackets and their contents',
                  'Usuń wszystkie nawiasy [akord] wraz z zawartością',
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  applyTextTransform(t.removeBracketsContent);
                },
              ),
              _EditorToolTile(
                icon: Icons.content_copy,
                title: s.t('Duplicate current line', 'Duplikuj bieżącą linię'),
                subtitle: s.t(
                  'Repeat the selected lines or current line below',
                  'Powiel zaznaczone linie lub bieżącą linię poniżej',
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  applyBuffer(t.duplicateSelection(currentBuffer()));
                },
              ),
              _EditorToolTile(
                icon: Icons.select_all,
                title: s.t('Select current line', 'Zaznacz bieżącą linię'),
                subtitle: s.t(
                  'Expand selection to cover full line(s)',
                  'Rozszerz zaznaczenie na pełne linie',
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  applyBuffer(
                    t.selectNextLine(currentBuffer()),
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

  Future<void> showPermanentTransposeDialog(BuildContext context) async {
    final s = AppStrings.of(context);
    final semitones = await showDialog<int>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: Text(
          s.t('Transpose chords permanently', 'Transponuj akordy na stałe'),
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
                  formatPolishSemitones(step),
                ),
              ),
            ),
        ],
      ),
    );
    if (semitones == null) return;
    applyTextTransform((text) => transformer().transposeLyrics(text, semitones));
  }

  Future<void> showConvertNotationDialog(BuildContext context) async {
    final s = AppStrings.of(context);
    final source = await showDialog<ChordsNotation>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: Text(
          s.t('Convert chords from notation', 'Konwertuj akordy z notacji'),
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
    applyTextTransform(
      (text) => transformer().convertFromNotation(text, source),
    );
  }
}

/// Standalone inline validation banner for the lyrics editor. Placed below
/// the text field so appearing/disappearing errors never shift the lyrics
/// text, while staying docked above the mobile virtual keyboard.
class SongLyricsValidationBanner extends StatelessWidget {
  const SongLyricsValidationBanner({
    super.key,
    required this.session,
    this.enabled = true,
  });

  final LyricsEditorSession session;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final issue = session.validationIssue;
    if (issue == null) return const SizedBox.shrink();
    final s = AppStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final keyboardVisible = MediaQuery.viewInsetsOf(context).bottom > 0;

    return ExcludeFocus(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Divider(height: 1),
          Material(
            key: const ValueKey<String>('editor_validation_banner'),
            color: colorScheme.errorContainer.withValues(alpha: 0.45),
            child: SafeArea(
              top: false,
              bottom: !keyboardVisible,
              child: InkWell(
                onTap: enabled
                    ? () => session.jumpToValidationIssue(issue)
                    : null,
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
                          LyricsEditorUtils.validationIssueMessage(
                            s,
                            issue,
                            session.getNotation(),
                          ),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                      if (issue.canAutoFix)
                        TextButton(
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: enabled
                              ? () => session.tryAutoFixValidation(context)
                              : null,
                          child: Text(s.t('Fix', 'Napraw')),
                        )
                      else
                        TextButton(
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: enabled
                              ? () => session.tryAutoFixValidation(context)
                              : null,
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
          ),
        ],
      ),
    );
  }
}

/// Shared full chord editor toolbar: horizontally scrollable action strip in
/// order (Undo, Redo, Tools, Reformat, Detect & Inline, AI Composer, + Tab,
/// `[ ]`, `[`, cursor Left/Right, Duplicate, Select Line, Copy, Paste) plus
/// existing-chords quick-insert bar and optional inline validation banner.
/// Reused across My Songs, Admin Proposal Review, and Admin Official Song editors.
class SongLyricsToolbar extends StatelessWidget {
  const SongLyricsToolbar({
    super.key,
    required this.session,
    this.onOpenAiHelper,
    this.enabled = true,
    this.showValidationBanner = true,
  });

  final LyricsEditorSession session;
  final Future<void> Function()? onOpenAiHelper;
  final bool enabled;
  final bool showValidationBanner;

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final detectedChords = session.detectedChords;

    return ExcludeFocus(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Material(
            color: colorScheme.surfaceContainerLow,
            child: _DesktopHorizontalScrollStrip(
              scrollKey: const ValueKey<String>('editor_toolbar_scroll'),
              leftButtonKey: const ValueKey<String>(
                'editor_toolbar_scroll_left_btn',
              ),
              rightButtonKey: const ValueKey<String>(
                'editor_toolbar_scroll_right_btn',
              ),
              backgroundColor: colorScheme.surfaceContainerLow,
              padding: const EdgeInsets.fromLTRB(8, 4, 24, 4),
              desktopPadding: const EdgeInsets.symmetric(
                horizontal: 6,
                vertical: 4,
              ),
              leftTooltip: s.t('Scroll toolbar left', 'Przewiń pasek w lewo'),
              rightTooltip: s.t(
                'Scroll toolbar right',
                'Przewiń pasek w prawo',
              ),
              child: Row(
                children: [
                  IconButton(
                    key: const ValueKey<String>('editor_undo_btn'),
                    tooltip: s.t('Undo', 'Cofnij'),
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.undo, size: 20),
                    onPressed: enabled && session.canUndo ? session.undo : null,
                  ),
                  IconButton(
                    key: const ValueKey<String>('editor_redo_btn'),
                    tooltip: s.t('Redo', 'Ponów'),
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.redo, size: 20),
                    onPressed: enabled && session.canRedo ? session.redo : null,
                  ),
                  const SizedBox(width: 4),
                  ActionChip(
                    key: const ValueKey<String>('editor_tools_btn'),
                    avatar: const Icon(Icons.handyman_outlined, size: 16),
                    visualDensity: VisualDensity.compact,
                    label: Text(s.t('Tools', 'Narzędzia')),
                    onPressed: enabled
                        ? () => unawaited(session.showChordToolsSheet(context))
                        : null,
                  ),
                  const SizedBox(width: 6),
                  ActionChip(
                    key: const ValueKey<String>('editor_reformat_btn'),
                    avatar: const Icon(
                      Icons.cleaning_services_outlined,
                      size: 16,
                    ),
                    visualDensity: VisualDensity.compact,
                    tooltip: s.t('Reformat & trim', 'Przeformatuj i wyczyść'),
                    label: Text(s.t('Reformat', 'Przeformatuj')),
                    onPressed: enabled ? () => session.reformat(context) : null,
                  ),
                  const SizedBox(width: 6),
                  ActionChip(
                    key: const ValueKey<String>('editor_detect_inline_btn'),
                    avatar: const Icon(Icons.auto_fix_high, size: 16),
                    visualDensity: VisualDensity.compact,
                    label: Text(s.t('Detect & Inline', 'Wykryj i wstaw')),
                    onPressed: enabled
                        ? () => session.applyTextTransform(
                            session.transformer().detectAndMoveChordsAboveToInline,
                          )
                        : null,
                  ),
                  if (onOpenAiHelper != null) ...[
                    const SizedBox(width: 6),
                    ActionChip(
                      key: const ValueKey<String>('editor_ai_helper_btn'),
                      avatar: const Icon(Icons.auto_awesome, size: 16),
                      visualDensity: VisualDensity.compact,
                      label: Text(s.t('AI Composer', 'Kompozytor AI')),
                      onPressed: enabled
                          ? () => unawaited(onOpenAiHelper!())
                          : null,
                    ),
                  ],
                  const SizedBox(width: 6),
                  ActionChip(
                    key: const ValueKey<String>('editor_add_tab_btn'),
                    avatar: const Icon(Icons.table_rows_outlined, size: 16),
                    visualDensity: VisualDensity.compact,
                    label: Text(s.t('+ Tab', '+ Tab')),
                    onPressed: enabled ? session.insertTabSection : null,
                  ),
                  const SizedBox(width: 6),
                  ActionChip(
                    key: const ValueKey<String>('editor_wrap_brackets_btn'),
                    label: const Text('[ ]'),
                    visualDensity: VisualDensity.compact,
                    tooltip: s.t(
                      'Wrap selection or insert chord brackets',
                      'Owiń zaznaczenie lub wstaw nawiasy akordu',
                    ),
                    onPressed: enabled ? session.wrapChord : null,
                  ),
                  const SizedBox(width: 6),
                  ActionChip(
                    key: const ValueKey<String>('editor_open_bracket_btn'),
                    label: const Text('['),
                    visualDensity: VisualDensity.compact,
                    tooltip: s.t(
                      'Insert opening or closing chord bracket',
                      'Wstaw otwierający lub zamykający nawias akordu',
                    ),
                    onPressed: enabled ? session.addChordSplitter : null,
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    key: const ValueKey<String>('editor_cursor_left_btn'),
                    tooltip: s.t('Cursor left', 'Kursor w lewo'),
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.chevron_left, size: 20),
                    onPressed: enabled ? () => session.moveCursor(-1) : null,
                  ),
                  IconButton(
                    key: const ValueKey<String>('editor_cursor_right_btn'),
                    tooltip: s.t('Cursor right', 'Kursor w prawo'),
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.chevron_right, size: 20),
                    onPressed: enabled ? () => session.moveCursor(1) : null,
                  ),
                  const SizedBox(width: 4),
                  ActionChip(
                    key: const ValueKey<String>('editor_duplicate_btn'),
                    avatar: const Icon(Icons.control_point_duplicate, size: 16),
                    visualDensity: VisualDensity.compact,
                    tooltip: s.t(
                      'Repeat selected lines or current line below',
                      'Powiel zaznaczone linie lub bieżącą linię poniżej',
                    ),
                    label: Text(s.t('Duplicate', 'Duplikuj')),
                    onPressed: enabled ? session.duplicate : null,
                  ),
                  const SizedBox(width: 6),
                  ActionChip(
                    key: const ValueKey<String>('editor_select_line_btn'),
                    avatar: const Icon(Icons.select_all, size: 16),
                    visualDensity: VisualDensity.compact,
                    tooltip: s.t(
                      'Select current line or expand selection to full lines',
                      'Zaznacz bieżącą linię lub rozszerz na pełne linie',
                    ),
                    label: Text(s.t('Select Line', 'Zaznacz linię')),
                    onPressed: enabled ? session.selectLine : null,
                  ),
                  const SizedBox(width: 6),
                  ActionChip(
                    key: const ValueKey<String>('editor_copy_btn'),
                    avatar: const Icon(Icons.content_copy, size: 16),
                    visualDensity: VisualDensity.compact,
                    tooltip: s.t(
                      'Copy selection to clipboard',
                      'Kopiuj zaznaczenie do schowka',
                    ),
                    label: Text(s.t('Copy', 'Kopiuj')),
                    onPressed: enabled
                        ? () => unawaited(session.copySelection(context))
                        : null,
                  ),
                  const SizedBox(width: 6),
                  ActionChip(
                    key: const ValueKey<String>('editor_paste_btn'),
                    avatar: const Icon(Icons.content_paste, size: 16),
                    visualDensity: VisualDensity.compact,
                    tooltip: s.t('Paste from clipboard', 'Wklej ze schowka'),
                    label: Text(s.t('Paste', 'Wklej')),
                    onPressed: enabled
                        ? () => unawaited(session.pasteFromClipboard(context))
                        : null,
                  ),
                  const SizedBox(width: 6),
                  ActionChip(
                    key: const ValueKey<String>('editor_delete_btn'),
                    avatar: const Icon(Icons.delete_outline, size: 16),
                    visualDensity: VisualDensity.compact,
                    tooltip: s.t(
                      'Delete selection or current line',
                      'Usuń zaznaczenie lub bieżącą linię',
                    ),
                    label: Text(s.t('Delete', 'Usuń')),
                    onPressed: enabled ? session.deleteSelectionOrLine : null,
                  ),
                ],
              ),
            ),
          ),
          if (detectedChords.isNotEmpty) ...[
            const Divider(height: 1),
            Material(
              color: colorScheme.surfaceContainerLowest,
              child: _DesktopHorizontalScrollStrip(
                backgroundColor: colorScheme.surfaceContainerLowest,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 3,
                ),
                desktopPadding: const EdgeInsets.symmetric(
                  horizontal: 6,
                  vertical: 3,
                ),
                leftTooltip: s.t('Scroll chords left', 'Przewiń akordy w lewo'),
                rightTooltip: s.t(
                  'Scroll chords right',
                  'Przewiń akordy w prawo',
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.music_note,
                      size: 14,
                      color: colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 6),
                    for (final chord in detectedChords) ...[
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
                        onPressed: enabled
                            ? () => session.insertChordAtCursor(chord)
                            : null,
                      ),
                      const SizedBox(width: 4),
                    ],
                  ],
                ),
              ),
            ),
          ],
          if (showValidationBanner)
            SongLyricsValidationBanner(session: session, enabled: enabled),
        ],
      ),
    );
  }
}

/// Horizontally scrollable strip that renders flanking left/right scroll arrow
/// buttons (and vertical-wheel-to-horizontal scrolling) on desktop platforms
/// when the content overflows horizontally, while staying touch-only on mobile.
class _DesktopHorizontalScrollStrip extends StatefulWidget {
  const _DesktopHorizontalScrollStrip({
    this.scrollKey,
    this.leftButtonKey,
    this.rightButtonKey,
    required this.backgroundColor,
    required this.padding,
    required this.desktopPadding,
    required this.leftTooltip,
    required this.rightTooltip,
    required this.child,
  });

  final Key? scrollKey;
  final Key? leftButtonKey;
  final Key? rightButtonKey;
  final Color backgroundColor;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry desktopPadding;
  final String leftTooltip;
  final String rightTooltip;
  final Widget child;

  @override
  State<_DesktopHorizontalScrollStrip> createState() =>
      _DesktopHorizontalScrollStripState();
}

class _DesktopHorizontalScrollStripState
    extends State<_DesktopHorizontalScrollStrip> {
  static const double _arrowButtonWidth = 34;

  final ScrollController _controller = ScrollController();
  bool _hasOverflow = false;
  bool _canScrollLeft = false;
  bool _canScrollRight = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_syncMetrics);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncMetrics());
  }

  @override
  void didUpdateWidget(covariant _DesktopHorizontalScrollStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncMetrics());
  }

  @override
  void dispose() {
    _controller.removeListener(_syncMetrics);
    _controller.dispose();
    super.dispose();
  }

  bool _isDesktopPlatform(BuildContext context) {
    final platform = Theme.of(context).platform;
    return platform == TargetPlatform.linux ||
        platform == TargetPlatform.macOS ||
        platform == TargetPlatform.windows;
  }

  void _syncMetrics() {
    if (!mounted || !_controller.hasClients) return;
    final pos = _controller.position;
    final maxExtent = pos.maxScrollExtent;
    final offset = pos.pixels;
    final neededOverflow = _hasOverflow ? (2 * _arrowButtonWidth + 1.0) : 0.5;
    final nextHasOverflow = maxExtent > neededOverflow;
    final nextCanLeft = nextHasOverflow && offset > 1.0;
    final nextCanRight = nextHasOverflow && offset < maxExtent - 1.0;
    if (nextHasOverflow != _hasOverflow ||
        nextCanLeft != _canScrollLeft ||
        nextCanRight != _canScrollRight) {
      setState(() {
        _hasOverflow = nextHasOverflow;
        _canScrollLeft = nextCanLeft;
        _canScrollRight = nextCanRight;
      });
    }
  }

  void _scrollBy(int direction) {
    if (!_controller.hasClients) return;
    final pos = _controller.position;
    final step = (pos.viewportDimension * 0.65).clamp(140.0, 260.0);
    final target = (pos.pixels + direction * step).clamp(
      0.0,
      pos.maxScrollExtent,
    );
    unawaited(
      _controller.animateTo(
        target,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop = _isDesktopPlatform(context);
    final colorScheme = Theme.of(context).colorScheme;
    final showArrows = isDesktop && _hasOverflow;

    final scrollView = NotificationListener<ScrollMetricsNotification>(
      onNotification: (_) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _syncMetrics());
        return false;
      },
      child: SingleChildScrollView(
        key: widget.scrollKey,
        controller: _controller,
        scrollDirection: Axis.horizontal,
        padding: showArrows ? widget.desktopPadding : widget.padding,
        child: widget.child,
      ),
    );

    if (!isDesktop) {
      return Stack(
        children: [
          scrollView,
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
                      widget.backgroundColor.withValues(alpha: 0),
                      widget.backgroundColor,
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }

    return Listener(
      onPointerSignal: (event) {
        if (event is! PointerScrollEvent) return;
        if (event.scrollDelta.dx != 0 || event.scrollDelta.dy == 0) return;
        if (!_controller.hasClients ||
            _controller.position.maxScrollExtent <= 0) {
          return;
        }
        final target = (_controller.offset + event.scrollDelta.dy).clamp(
          0.0,
          _controller.position.maxScrollExtent,
        );
        if (target != _controller.offset) {
          _controller.jumpTo(target);
        }
      },
      child: Row(
        children: [
          if (showArrows)
            _ToolbarScrollArrowButton(
              key: widget.leftButtonKey,
              icon: Icons.chevron_left,
              tooltip: widget.leftTooltip,
              dividerColor: colorScheme.outlineVariant,
              dividerOnRight: true,
              onPressed: _canScrollLeft ? () => _scrollBy(-1) : null,
            ),
          Expanded(child: scrollView),
          if (showArrows)
            _ToolbarScrollArrowButton(
              key: widget.rightButtonKey,
              icon: Icons.chevron_right,
              tooltip: widget.rightTooltip,
              dividerColor: colorScheme.outlineVariant,
              dividerOnRight: false,
              onPressed: _canScrollRight ? () => _scrollBy(1) : null,
            ),
        ],
      ),
    );
  }
}

class _ToolbarScrollArrowButton extends StatelessWidget {
  const _ToolbarScrollArrowButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.dividerColor,
    required this.dividerOnRight,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final Color dividerColor;
  final bool dividerOnRight;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: _DesktopHorizontalScrollStripState._arrowButtonWidth,
      decoration: BoxDecoration(
        border: Border(
          left: dividerOnRight
              ? BorderSide.none
              : BorderSide(color: dividerColor.withValues(alpha: 0.6)),
          right: dividerOnRight
              ? BorderSide(color: dividerColor.withValues(alpha: 0.6))
              : BorderSide.none,
        ),
      ),
      child: IconButton(
        tooltip: tooltip,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(minWidth: 32, minHeight: 36),
        visualDensity: VisualDensity.compact,
        icon: Icon(icon, size: 20),
        onPressed: onPressed,
      ),
    );
  }
}

class _EditorToolTile extends StatelessWidget {
  const _EditorToolTile({
    this.icon,
    this.leading,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData? icon;
  final Widget? leading;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: leading ?? Icon(icon),
      title: Text(title),
      subtitle: Text(subtitle),
      onTap: onTap,
    );
  }
}
