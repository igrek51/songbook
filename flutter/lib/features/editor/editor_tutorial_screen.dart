import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../core/models/enums.dart';
import '../../l10n/app_strings.dart';
import '../../platform/platform_bridge.dart';
import '../preview/preview_panels.dart';

/// Interactive chord formatting guide using "Every Breath You Take" to explain
/// why inline `[chord]` placement works across all screen sizes and display styles.
class EditorTutorialScreen extends ConsumerStatefulWidget {
  const EditorTutorialScreen({super.key});

  @override
  ConsumerState<EditorTutorialScreen> createState() =>
      _EditorTutorialScreenState();
}

class _EditorTutorialScreenState extends ConsumerState<EditorTutorialScreen> {
  static const String _chordFormatDocsUrl =
      'https://igrek51.github.io/songbook/chord-format/';
  ChordsDisplayStyle _previewStyle = ChordsDisplayStyle.chordsInline;

  static const String _goodExample = kExampleSongSnippet;

  static const String _badExample =
      '             C                  G\n'
      "Oh can't you see, you belong to me\n"
      '                  A                         D\n'
      'How my poor heart aches, with every step you take';

  static final RegExp _inlineChordTokenRegex = RegExp(r'\[[^\]]+\]');

  TextSpan _buildRecommendedCodeSpan({
    required Color baseTextColor,
    required Color chordColor,
    required Color chordBgColor,
  }) {
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final match in _inlineChordTokenRegex.allMatches(_goodExample)) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: _goodExample.substring(cursor, match.start)));
      }
      spans.add(
        TextSpan(
          text: match.group(0),
          style: TextStyle(
            color: chordColor,
            fontWeight: FontWeight.w700,
            backgroundColor: chordBgColor,
          ),
        ),
      );
      cursor = match.end;
    }
    if (cursor < _goodExample.length) {
      spans.add(TextSpan(text: _goodExample.substring(cursor)));
    }
    return TextSpan(
      style: TextStyle(
        fontFamily: 'RobotoMono',
        fontSize: 13,
        height: 1.5,
        color: baseTextColor,
      ),
      children: spans,
    );
  }

  TextSpan _buildAvoidCodeSpan({
    required Color baseTextColor,
    required Color chordLineColor,
  }) {
    final lines = _badExample.split('\n');
    final spans = <InlineSpan>[];
    for (var i = 0; i < lines.length; i++) {
      final isChordLine = i.isEven;
      spans.add(
        TextSpan(
          text: i < lines.length - 1 ? '${lines[i]}\n' : lines[i],
          style: isChordLine
              ? TextStyle(color: chordLineColor, fontWeight: FontWeight.w700)
              : null,
        ),
      );
    }
    return TextSpan(
      style: TextStyle(
        fontFamily: 'RobotoMono',
        fontSize: 12.5,
        height: 1.45,
        color: baseTextColor,
      ),
      children: spans,
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    // High-contrast semantic palettes for both Dark (including AMOLED) and Light themes.
    final avoidCardBg = isDark
        ? const Color(0xFF2B1519)
        : const Color(0xFFFDF0F0);
    final avoidBorder = isDark
        ? const Color(0xFFE55353)
        : const Color(0xFFD32F2F);
    final avoidAccent = isDark
        ? const Color(0xFFFF8080)
        : const Color(0xFFC62828);

    final recCardBg = isDark
        ? const Color(0xFF12271B)
        : const Color(0xFFECF9F0);
    final recBorder = isDark
        ? const Color(0xFF3FB950)
        : const Color(0xFF2E7D32);
    final recAccent = isDark
        ? const Color(0xFF6EE787)
        : const Color(0xFF1B7A37);

    final codeBg = isDark ? const Color(0xFF0B0E14) : const Color(0xFF1E222B);
    final codeBorder = isDark
        ? Colors.white.withValues(alpha: 0.16)
        : const Color(0xFF343B4A);
    const codeBaseText = Color(0xFFE6EDF3);
    const codeChordHighlight = Color(0xFFFF7B7B);
    final codeChordBg = const Color(0xFFFF7B7B).withValues(alpha: 0.16);
    const codeAvoidChordLine = Color(0xFFFFA657);

    return Scaffold(
      appBar: AppBar(
        leading: context.canPop()
            ? null
            : IconButton(
                tooltip: s.t('Back to Songbook', 'Wróć do Songbook'),
                icon: const Icon(Icons.home_outlined),
                onPressed: () => context.go(AppRoutes.top),
              ),
        title: Text(
          s.t('Chord Format Guide', 'Poradnik formatowania chwytów'),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            s.t(
              'How Songbook Formats Chords',
              'Jak Songbook formatuje chwyty',
            ),
            style: theme.textTheme.headlineSmall,
          ),
          const SizedBox(height: 8),
          Text(
            s.t(
              'Songbook places chords inline inside square brackets right before the syllable where the chord changes. That lets the app transpose chords, wrap long lines cleanly, and switch between Chords Above, Inline, Right-Aligned, or Lyrics Only on any screen size.',
              'Songbook umieszcza chwyty w tekście w nawiasach kwadratowych, bezpośrednio przed sylabą zmiany akordu. Dzięki temu aplikacja może transponować chwyty, estetycznie zawijać długie wersy i przełączać układ (nad tekstem, w tekście, po prawej lub sam tekst) na każdym ekranie.',
            ),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          Card(
            key: const ValueKey<String>('tutorial_avoid_card'),
            color: avoidCardBg,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(
                color: avoidBorder.withValues(alpha: isDark ? 0.72 : 0.55),
                width: 1.25,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.cancel_outlined, color: avoidAccent, size: 22),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          s.t(
                            'Avoid: Separate chord lines (breaks on phones)',
                            'Unikaj: osobnych linii z chwytami (rozjeżdżają się na telefonach)',
                          ),
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: avoidAccent,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  _ExampleCodeBlock(
                    key: const ValueKey<String>('tutorial_avoid_code'),
                    backgroundColor: codeBg,
                    borderColor: codeBorder,
                    accentColor: avoidBorder,
                    child: Text.rich(
                      _buildAvoidCodeSpan(
                        baseTextColor: codeBaseText,
                        chordLineColor: codeAvoidChordLine,
                      ),
                      softWrap: false,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    s.t(
                      'Space-aligned chords above lyrics drift off the words when text wraps, zooms, or uses a different font. Proposals submitted in this format are rejected.',
                      'Chwyty wyrównywane spacjami nad tekstem przesuwają się względem słów przy zawijaniu wierszy, powiększaniu lub zmianie czcionki. Propozycje w tym formacie są odrzucane.',
                    ),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurface.withValues(alpha: 0.88),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            key: const ValueKey<String>('tutorial_recommended_card'),
            color: recCardBg,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(
                color: recBorder.withValues(alpha: isDark ? 0.72 : 0.55),
                width: 1.25,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.check_circle_outline,
                        color: recAccent,
                        size: 22,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          s.t(
                            'Recommended: Inline [chord] syntax ("Every Breath You Take")',
                            'Zalecane: składnia [chwyt] w tekście ("Every Breath You Take")',
                          ),
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: recAccent,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  _ExampleCodeBlock(
                    key: const ValueKey<String>('tutorial_recommended_code'),
                    backgroundColor: codeBg,
                    borderColor: codeBorder,
                    accentColor: recBorder,
                    child: SelectableText.rich(
                      _buildRecommendedCodeSpan(
                        baseTextColor: codeBaseText,
                        chordColor: codeChordHighlight,
                        chordBgColor: codeChordBg,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: recAccent,
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: () {
                        unawaited(
                          Clipboard.setData(
                            const ClipboardData(text: _goodExample),
                          ),
                        );
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              s.t(
                                'Example copied to clipboard',
                                'Skopiowano przykład do schowka',
                              ),
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.copy_outlined, size: 16),
                      label: Text(
                        s.t('Copy example', 'Kopiuj przykład'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            s.t('Live Preview', 'Podgląd na żywo'),
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final style in ChordsDisplayStyle.values)
                ChoiceChip(
                  label: Text(displayStyleLabel(style, s)),
                  selected: _previewStyle == style,
                  onSelected: (_) => setState(() => _previewStyle = style),
                ),
            ],
          ),
          const SizedBox(height: 8),
          ChordsDisplayStylePreview(
            displayStyle: _previewStyle,
            rawContent: _goodExample,
            fontSize: 16,
            interactive: true,
          ),
          const SizedBox(height: 16),
          Text(
            s.t('Quick Checklist', 'Szybka lista zasad'),
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          _RuleBullet(
            text: s.t(
              'Place [C] directly before the word or syllable: "Oh can\'t you [C]see, you belong to [G]me".',
              'Wstawiaj [C] bezpośrednio przed słowem lub sylabą: "Oh can\'t you [C]see, you belong to [G]me".',
            ),
          ),
          _RuleBullet(
            text: s.t(
              'Group consecutive chords into one bracket block: "[Em C G D]" instead of "[Em] [C] [G] [D]".',
              'Łącz kolejne chwyty w jeden nawias: "[Em C G D]" zamiast "[Em] [C] [G] [D]".',
            ),
          ),
          _RuleBullet(
            text: s.t(
              'Pasted a chords-above song? Use the "Detect & Inline" tool in the editor to convert it in one tap.',
              'Wklejono piosenkę z chwytami nad tekstem? Użyj narzędzia "Wykryj i wstaw" w edytorze, aby przekonwertować ją jednym stuknięciem.',
            ),
          ),
          const SizedBox(height: 16),
          Card(
            key: const ValueKey<String>('tutorial_docs_link_card'),
            margin: EdgeInsets.zero,
            child: ListTile(
              leading: Icon(
                Icons.menu_book_outlined,
                color: colorScheme.primary,
              ),
              title: Text(
                s.t(
                  'Full Chord Format Specification',
                  'Pełna specyfikacja formatu chwytów',
                ),
              ),
              subtitle: const Text(_chordFormatDocsUrl),
              trailing: const Icon(Icons.open_in_new, size: 18),
              onTap: () async {
                final opened = await ref
                    .read(platformBridgeProvider)
                    .openExternalUrl(_chordFormatDocsUrl);
                if (!opened && context.mounted) {
                  await Clipboard.setData(
                    const ClipboardData(text: _chordFormatDocsUrl),
                  );
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        s.t(
                          'Link copied to clipboard',
                          'Skopiowano link do schowka',
                        ),
                      ),
                    ),
                  );
                }
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _ExampleCodeBlock extends StatelessWidget {
  const _ExampleCodeBlock({
    super.key,
    required this.backgroundColor,
    required this.borderColor,
    required this.accentColor,
    required this.child,
  });

  final Color backgroundColor;
  final Color borderColor;
  final Color accentColor;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: borderColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: 4, color: accentColor),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: child,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RuleBullet extends StatelessWidget {
  const _RuleBullet({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.check,
            size: 18,
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}
