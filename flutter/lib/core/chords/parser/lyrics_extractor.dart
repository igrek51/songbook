import '../model/lyrics_model.dart';

/// Parses raw Songbook text into a structured [LyricsModel] with support for:
/// - Inline `[chords]`
/// - `{comments}`
/// - Monospace guitar tab blocks delimited by `{section:tab}`..`{/section}`
///   or ChordPro-compatible `{start_of_tab}`/`{sot}`..`{end_of_tab}`/`{eot}`.
class LyricsExtractor {
  const LyricsExtractor({this.trimWhitespaces = true});

  final bool trimWhitespaces;

  static final RegExp _tabStartPattern = RegExp(
    r'^\{\s*(section\s*:\s*tab|start_of_tab|sot)\s*\}$',
    caseSensitive: false,
  );

  static final RegExp _tabEndPattern = RegExp(
    r'^\{\s*(/section|end_of_tab|eot)\s*\}$',
    caseSensitive: false,
  );

  LyricsModel parseLyrics(String content, {String? separateTabs}) {
    var source = content;
    if (separateTabs != null && separateTabs.trim().isNotEmpty) {
      final tabBlock = '{section:tab}\n${separateTabs.trimRight()}\n{/section}';
      source = source.trim().isEmpty ? tabBlock : '$source\n\n$tabBlock';
    }

    final normalized = trimWhitespaces ? _normalizeContent(source) : source;
    if (normalized.isEmpty) return LyricsModel();

    final rawLines = normalized.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');
    while (rawLines.isNotEmpty && rawLines.last.isEmpty) {
      rawLines.removeLast();
    }
    return _parseLines(rawLines);
  }

  String _normalizeContent(String content) {
    return content
        .replaceAll('\t', ' ')
        .replaceAll('\u00A0', ' ')
        .trim();
  }

  LyricsModel _parseLines(List<String> rawLines) {
    var inBracket = false;
    var inBrace = false;
    var inTabSection = false;
    final lines = <LyricsLine>[];

    for (var i = 0; i < rawLines.length; i++) {
      final rawLine = rawLines[i];
      final trimmed = rawLine.trim();

      if (!inTabSection && _tabStartPattern.hasMatch(trimmed)) {
        inTabSection = true;
        inBracket = false;
        inBrace = false;
        continue;
      }
      if (inTabSection && _tabEndPattern.hasMatch(trimmed)) {
        inTabSection = false;
        continue;
      }

      if (inTabSection) {
        // Preserve leading alignment in tab lines; only strip trailing spaces.
        final tabText = rawLine.replaceFirst(RegExp(r'[ ]+$'), '');
        lines.add(
          LyricsLine(
            fragments: tabText.isEmpty
                ? <LyricsFragment>[]
                : <LyricsFragment>[LyricsFragment.tab(tabText)],
            primalIndex: lines.length,
            isTab: true,
          ),
        );
        continue;
      }

      final line = trimWhitespaces ? trimmed : rawLine;
      final fragments = <LyricsFragment>[];
      var frameStart = 0;

      void cutOff(int nextIndex) {
        if (nextIndex <= frameStart) return;
        final text = line.substring(frameStart, nextIndex);
        final type = inBrace
            ? LyricsTextType.comment
            : (inBracket ? LyricsTextType.chords : LyricsTextType.regularText);
        fragments.add(LyricsFragment(text: text, type: type));
      }

      for (var c = 0; c < line.length; c++) {
        switch (line[c]) {
          case '[':
            cutOff(c);
            frameStart = c + 1;
            inBracket = true;
          case ']':
            cutOff(c);
            frameStart = c + 1;
            inBracket = false;
          case '{':
            cutOff(c);
            frameStart = c + 1;
            inBrace = true;
          case '}':
            cutOff(c);
            frameStart = c + 1;
            inBrace = false;
        }
      }
      cutOff(line.length);

      lines.add(LyricsLine(fragments: fragments, primalIndex: lines.length));
    }

    while (lines.isNotEmpty && lines.last.isBlank) {
      lines.removeLast();
    }
    return LyricsModel(lines: lines);
  }
}
