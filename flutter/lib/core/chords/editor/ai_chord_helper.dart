import '../../models/enums.dart';
import 'chords_editor_transformer.dart';

/// Pure-Dart Smart Prompt Builder and response sanitizer/validator for the
/// Songbook AI / Gemini Chord Assistant.
abstract final class AiChordHelper {
  /// Build a ready-to-paste prompt instructing Gemini / ChatGPT / Claude to
  /// output chords strictly in Songbook inline `[chord]` format.
  static String buildPrompt({
    required String title,
    String? artist,
    String? rawInput,
    ChordsNotation notation = ChordsNotation.english,
  }) {
    final notationDesc = switch (notation) {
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

    final buf = StringBuffer()
      ..writeln(
        'Format the song lyrics and chords strictly in Songbook inline bracket format.',
      )
      ..writeln()
      ..writeln('Song: ${title.trim().isEmpty ? '(Untitled)' : title.trim()}')
      ..writeln(
        artist != null && artist.trim().isNotEmpty
            ? 'Artist: ${artist.trim()}'
            : 'Artist: (Unknown)',
      )
      ..writeln('Notation: $notationDesc')
      ..writeln()
      ..writeln('Strict formatting rules:')
      ..writeln(
        '1. Put every chord inline in square brackets RIGHT BEFORE the syllable where the chord changes, e.g.:',
      )
      ..writeln("   Oh can't you [C]see, you belong to [G]me")
      ..writeln('   How my poor heart [A]aches, with every step you [D]take')
      ..writeln(
        '   NEVER put chords on separate lines above the lyrics (they break on narrow screens).',
      )
      ..writeln(
        '2. Group instrumental or end-of-line chord progressions inside one bracket block separated by spaces: [Em C G D].',
      )
      ..writeln(
        '3. If a guitar tab section is needed, wrap it in {section:tab} ... {/section}.',
      )
      ..writeln(
        '4. Output ONLY the formatted lyrics and chords (no markdown fences, no commentary).',
      );

    if (rawInput != null && rawInput.trim().isNotEmpty) {
      buf
        ..writeln()
        ..writeln('Input draft / raw lyrics to format:')
        ..writeln(rawInput.trim());
    }

    return buf.toString();
  }

  /// Strip markdown code fences or preamble wrappers from an LLM response and
  /// run canonical `reformatAndTrim` + `quietValidate`.
  static ({String formatted, String? validationWarning}) sanitizeAndValidate(
    String rawResponse, {
    required ChordsNotation notation,
    bool forceSharpNotes = false,
  }) {
    var cleaned = rawResponse.trim();

    // Strip wrapping ```...``` markdown fences if present.
    final fenceMatch = RegExp(
      r'^```[a-zA-Z0-9_-]*\n([\s\S]*?)\n```$',
    ).firstMatch(cleaned);
    if (fenceMatch != null) {
      cleaned = fenceMatch.group(1)!.trim();
    } else if (cleaned.startsWith('```') && cleaned.endsWith('```')) {
      cleaned = cleaned.substring(3, cleaned.length - 3).trim();
    }

    final transformer = ChordsEditorTransformer(
      chordsNotation: notation,
      forceSharpNotes: forceSharpNotes,
    );
    final formatted = transformer.reformatAndTrim(
      transformer.reformatAndTrim(cleaned),
    );
    final warning = transformer.quietValidate(formatted);
    return (formatted: formatted, validationWarning: warning);
  }
}
