import '../../models/enums.dart';
import 'chords_editor_transformer.dart';

/// Pure-Dart AI Composer prompt builder and LLM response
/// sanitizer/validator for the Songbook AI Chord Helper.
abstract final class AiChordHelper {
  static const String chordFormatDocsUrl =
      'https://igrek51.github.io/songbook/chord-format/';
  static const String chordNotationsDocsUrl =
      'https://igrek51.github.io/songbook/chord-notations/';

  static String _describeNotation(ChordsNotation notation) {
    return switch (notation) {
      ChordsNotation.english =>
        'English chord notation (e.g. C, Am, F#m, Bb, B)',
      ChordsNotation.german =>
        'German chord notation (major uppercase C, G, H; minor lowercase a, e, h; B = Bb)',
      ChordsNotation.germanIs =>
        'German -is chord notation (e.g. Cis, Fis, gis, H)',
      ChordsNotation.dutch => 'Dutch chord notation (e.g. C, Am, Bes, Fis)',
      ChordsNotation.solfege => 'Solfege chord notation (e.g. Do, Lam, Sol, Sib)',
      ChordsNotation.japanese => 'Japanese chord notation',
    };
  }

  /// Build a unified AI Composer prompt instructing ChatGPT / Gemini / Claude
  /// to either compose a complete song from scratch (when [rawInput] is empty)
  /// or fix/complete existing lyrics and chords (when [rawInput] is provided),
  /// strictly formatted in Songbook inline `[chord]` notation.
  static String buildPrompt({
    required String title,
    String? artist,
    String? rawInput,
    String? extraInstructions,
    ChordsNotation notation = ChordsNotation.english,
  }) {
    final cleanTitle = title.trim().isEmpty ? '(Untitled)' : title.trim();
    final cleanArtist = artist?.trim() ?? '';
    final cleanDraft = rawInput?.trim() ?? '';
    final cleanExtra = extraInstructions?.trim() ?? '';
    final hasDraft = cleanDraft.isNotEmpty;
    final notationDesc = _describeNotation(notation);

    final buf = StringBuffer()
      ..writeln(
        hasDraft
            ? 'Complete, fix, and format the song lyrics and chords below into a clean, accurate Songbook chord sheet.'
            : 'Create a complete, accurate Songbook chord sheet for the following song.',
      )
      ..writeln()
      ..writeln('Song: $cleanTitle')
      ..writeln(
        cleanArtist.isNotEmpty ? 'Artist: $cleanArtist' : 'Artist: (Unknown)',
      )
      ..writeln('Notation: $notationDesc')
      ..writeln()
      ..writeln('Reference docs (consult if you can browse links):')
      ..writeln('- Chord Format Guide: $chordFormatDocsUrl')
      ..writeln('- Chord Notations: $chordNotationsDocsUrl')
      ..writeln()
      ..writeln('Step 1 - Find, verify, or fix lyrics and chords:')
      ..writeln(
        hasDraft
            ? '- Use the existing draft below as a starting point: fix typos or missing verses in the lyrics, and add, verify, or fix the chords.'
            : '- Search the web first for the full verified lyrics AND a high-rated chord chart.',
      );
    if (hasDraft) {
      buf.writeln(
        '- Search the web if needed to verify lyrics and chords rather than guessing.',
      );
    }
    buf
      ..writeln(
        '- Prefer chord charts that show chords on a line above the lyrics so you can match exact syllable timing.',
      )
      ..writeln(
        '- Keep one consistent musical key throughout the song (unless the song genuinely modulates).',
      )
      ..writeln(
        '- If you cannot verify the lyrics or chords online, say so clearly instead of inventing them.',
      )
      ..writeln()
      ..writeln('Step 2 - Convert to Songbook inline bracket format:')
      ..writeln(
        '- Place every chord inline in square brackets RIGHT BEFORE the word or accented syllable where the chord changes, e.g.:',
      )
      ..writeln("  Oh can't you [C]see, you belong to [G]me")
      ..writeln('  How my poor heart [A]aches, with every step you [D]take')
      ..writeln(
        '- If a chord falls mid-word, split at a natural syllable boundary (e.g. "ze[Am]garek"), never awkwardly like "T[Am]he".',
      )
      ..writeln(
        '- Attach chords to the FOLLOWING word, never glued to the end of the previous word ("never [G]gonna", NEVER "never[G] gonna").',
      )
      ..writeln(
        '- NEVER leave chords on separate lines above the lyrics.',
      )
      ..writeln(
        '- Group intro, instrumental, or end-of-line progressions inside one bracket block: [Em C G D].',
      )
      ..writeln(
        '- If a guitar tab section is needed, wrap it in {section:tab} ... {/section}.',
      )
      ..writeln()
      ..writeln('Step 3 - Clean Songbook hygiene:')
      ..writeln(
        '- NEVER put section labels in square brackets (remove [Verse], [Chorus], [Bridge], [Intro], [Outro], [Solo], [x2], [Zwrotka], [Refren]) - Songbook parses every [...] as a chord.',
      )
      ..writeln(
        '- Remove site metadata lines (title/artist header, tuning, capo notes, author credits, difficulty ratings, stray comments).',
      )
      ..writeln(
        '- Expand repeated choruses/verses with their full lyrics and chords rather than writing "[Chorus]".',
      )
      ..writeln(
        '- Use $notationDesc consistently across the entire song.',
      )
      ..writeln(
        '- Separate verses and sections with a single blank line.',
      )
      ..writeln(
        '- Output ONLY the final song lyrics and chords inside a single plain-text code block (no extra commentary inside the block).',
      );

    if (cleanExtra.isNotEmpty) {
      buf
        ..writeln()
        ..writeln('Additional instructions:')
        ..writeln(cleanExtra);
    }

    if (hasDraft) {
      buf
        ..writeln()
        ..writeln('Current lyrics / draft to fix and format:')
        ..writeln(cleanDraft);
    }

    return buf.toString();
  }

  /// Build a targeted Edit prompt instructing ChatGPT / Gemini / Claude to
  /// apply a custom transformation [instruction] to [currentContent] while
  /// preserving unrelated lyrics, `[chord]` placements, and Songbook syntax.
  static String buildCustomEditPrompt({
    required String currentContent,
    required String instruction,
    String? title,
    String? artist,
    ChordsNotation notation = ChordsNotation.english,
  }) {
    final cleanTitle = title?.trim() ?? '';
    final cleanArtist = artist?.trim() ?? '';
    final cleanInstruction = instruction.trim();
    final cleanContent = currentContent.trim();
    final notationDesc = _describeNotation(notation);

    final buf = StringBuffer()
      ..writeln(
        'Edit the Songbook song below by applying ONLY the requested change.',
      )
      ..writeln();
    if (cleanTitle.isNotEmpty) {
      buf.writeln('Song: $cleanTitle');
    }
    if (cleanArtist.isNotEmpty) {
      buf.writeln('Artist: $cleanArtist');
    }
    buf
      ..writeln('Notation: $notationDesc')
      ..writeln()
      ..writeln('Reference docs (consult if you can browse links):')
      ..writeln('- Chord Format Guide: $chordFormatDocsUrl')
      ..writeln('- Chord Notations: $chordNotationsDocsUrl')
      ..writeln()
      ..writeln('Requested change:')
      ..writeln(cleanInstruction)
      ..writeln()
      ..writeln('Rules:')
      ..writeln(
        '- Keep all other lyrics, [chord] placements, line breaks, blank lines, and {section:tab} blocks unchanged unless the requested change asks to modify them.',
      )
      ..writeln(
        '- Do not search for or replace the song with a different version from the web unless the requested change asks for it.',
      )
      ..writeln(
        '- Preserve valid Songbook inline bracket format: chords right before the syllable/word ("Oh can\'t you [C]see", "never [G]gonna", NEVER "never[G] gonna"), no separate chord lines above lyrics, and no section labels like [Verse]/[Chorus] in square brackets.',
      )
      ..writeln(
        '- Output ONLY the final song lyrics and chords inside a single plain-text code block (no extra commentary inside the block).',
      )
      ..writeln()
      ..writeln('Current song lyrics and chords:')
      ..writeln(cleanContent);

    return buf.toString();
  }

  /// Alias for [buildPrompt] kept for clarity when composing songs.
  static String buildComposerPrompt({
    required String title,
    String? artist,
    String? rawInput,
    String? extraInstructions,
    ChordsNotation notation = ChordsNotation.english,
  }) => buildPrompt(
    title: title,
    artist: artist,
    rawInput: rawInput,
    extraInstructions: extraInstructions,
    notation: notation,
  );

  /// Matches standalone non-chord section headers inside square brackets
  /// (e.g. `[Verse 1]`, `[Chorus]`, `[Pre-Chorus]`, `[Bridge]`, `[Zwrotka 2]`,
  /// `[Refren]`, `[x2]`) that LLMs often emit and that Songbook would otherwise
  /// treat as invalid chords.
  static final RegExp _bracketSectionHeaderLine = RegExp(
    r'^\s*\[\s*(?:'
    r'verse|chorus|pre-?chorus|post-?chorus|bridge|intro|outro|solo|'
    r'instrumental|interlude|refrain|tag|hook|coda|ending|break|riff|'
    r'zwrotka|refren|mostek|wstęp|wstep|zakończenie|zakonczenie|solówka|solowka|'
    r'x\d+|\d+x'
    r')(?:[\s\d:#\-./()]*)\]\s*$',
    caseSensitive: false,
  );

  /// Matches trailing-word chord attachment (`word[G] next` -> `word [G]next`),
  /// while leaving valid mid-word syllable chords (`ze[Am]garek`) untouched.
  static final RegExp _trailingWordChord = RegExp(
    r'([^\s\[\]])(\[[^\[\]]+\])([ \t]+)([^\s\[\]])',
  );

  /// Matches a fenced code block anywhere in an LLM reply (handling optional
  /// brief preamble or postscript text around the code block).
  static final RegExp _fencedBlockRegex = RegExp(
    r'```[a-zA-Z0-9_-]*[ \t]*\r?\n([\s\S]*?)\r?\n```',
  );

  /// Strip markdown code fences or surrounding commentary, clean common LLM
  /// formatting issues (stray `[Verse]`/`[Chorus]` brackets, chords glued to
  /// the end of the preceding word, chords-above-lyrics fallback), and run
  /// canonical `reformatAndTrim` + `quietValidate`.
  static ({String formatted, String? validationWarning}) sanitizeAndValidate(
    String rawResponse, {
    required ChordsNotation notation,
    bool forceSharpNotes = false,
  }) {
    var cleaned = rawResponse.replaceAll('\r\n', '\n').trim();

    // 1. Extract content from a single fenced code block if present.
    final fences = _fencedBlockRegex.allMatches(cleaned).toList();
    if (fences.length == 1) {
      cleaned = fences.first.group(1)!.trim();
    } else if (cleaned.startsWith('```') && cleaned.endsWith('```')) {
      cleaned = cleaned.substring(3, cleaned.length - 3).trim();
    }

    // 2. Remove standalone non-chord bracket section header lines.
    final filteredLines = <String>[];
    for (final line in cleaned.split('\n')) {
      if (_bracketSectionHeaderLine.hasMatch(line)) {
        // Preserve stanza break if we removed a header between verses.
        if (filteredLines.isNotEmpty && filteredLines.last.trim().isNotEmpty) {
          filteredLines.add('');
        }
        continue;
      }
      filteredLines.add(line);
    }
    cleaned = filteredLines.join('\n').trim();

    // 3. Fix chords accidentally glued to the end of the preceding word
    //    (`never[G] gonna` -> `never [G]gonna`) without touching `ze[Am]garek`.
    cleaned = cleaned
        .split('\n')
        .map((line) {
          var updated = line;
          while (_trailingWordChord.hasMatch(updated)) {
            updated = updated.replaceAllMapped(
              _trailingWordChord,
              (m) => '${m.group(1)}${m.group(3)}${m.group(2)}${m.group(4)}',
            );
          }
          return updated;
        })
        .join('\n');

    final transformer = ChordsEditorTransformer(
      chordsNotation: notation,
      forceSharpNotes: forceSharpNotes,
    );

    // 4. If the AI still returned chords-above-lyrics (unbracketed or bracketed
    //    chord-only lines above plain lyric lines), auto-convert inline.
    if (_looksLikeChordsAboveLyrics(cleaned, transformer)) {
      cleaned = transformer.detectAndMoveChordsAboveToInline(cleaned);
    }

    final formatted = transformer.reformatAndTrim(
      transformer.reformatAndTrim(cleaned),
    );
    final warning = transformer.quietValidate(formatted);
    return (formatted: formatted, validationWarning: warning);
  }

  static bool _looksLikeChordsAboveLyrics(
    String text,
    ChordsEditorTransformer transformer,
  ) {
    final lines = text.split('\n');
    if (lines.length < 2) return false;
    var hasInlineChord = false;
    var chordAbovePairs = 0;

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      final stripped = trimmed.replaceAll(RegExp(r'\[[^\[\]]+\]'), '').trim();
      if (trimmed.contains('[') && stripped.isNotEmpty) {
        hasInlineChord = true;
      }
      if (i + 1 < lines.length) {
        final nextTrimmed = lines[i + 1].trim();
        if (nextTrimmed.isNotEmpty && !nextTrimmed.contains('[')) {
          final (marked, count) = transformer.detectChords(
            line,
            keepIndentation: false,
          );
          if (count > 0 &&
              marked.replaceAll(RegExp(r'\[[^\[\]]+\]'), '').trim().isEmpty) {
            chordAbovePairs++;
          }
        }
      }
    }
    return !hasInlineChord && chordAbovePairs >= 1;
  }
}
