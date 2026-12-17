import 'dart:async';

import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../core/models/enums.dart';
import '../../l10n/app_strings.dart';
import '../preview/preview_panels.dart';

/// Interactive chord formatting guide using "Every Breath You Take" to explain
/// why inline `[chord]` placement works across all screen sizes and display styles.
class EditorTutorialScreen extends StatefulWidget {
  const EditorTutorialScreen({super.key});

  @override
  State<EditorTutorialScreen> createState() => _EditorTutorialScreenState();
}

class _EditorTutorialScreenState extends State<EditorTutorialScreen> {
  ChordsDisplayStyle _previewStyle = ChordsDisplayStyle.chordsAbove;

  static const String _goodExample =
      '$kExampleSongSnippet\n'
      '\n'
      '{section:tab}\n'
      'e|---0---0---3---3---|\n'
      'B|---1---1---0---0---|\n'
      '{/section}';

  static const String _badExample =
      '             C                  G\n'
      "Oh can't you see, you belong to me\n"
      '                  A                         D\n'
      'How my poor heart aches, with every step you take';

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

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
            color: colorScheme.errorContainer.withValues(alpha: 0.35),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.cancel_outlined, color: colorScheme.error),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          s.t(
                            'Avoid: Separate chord lines (breaks on phones)',
                            'Unikaj: osobnych linii z chwytami (rozjeżdżają się na telefonach)',
                          ),
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: colorScheme.error,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: colorScheme.surface,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Text(
                        _badExample,
                        softWrap: false,
                        style: TextStyle(
                          fontFamily: 'RobotoMono',
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    s.t(
                      'Space-aligned chords above lyrics drift off the words when text wraps, zooms, or uses a different font. Proposals submitted in this format are rejected.',
                      'Chwyty wyrównywane spacjami nad tekstem przesuwają się względem słów przy zawijaniu wierszy, powiększaniu lub zmianie czcionki. Propozycje w tym formacie są odrzucane.',
                    ),
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            color: colorScheme.primaryContainer.withValues(alpha: 0.35),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.check_circle_outline,
                        color: colorScheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          s.t(
                            'Recommended: Inline [chord] syntax ("Every Breath You Take")',
                            'Zalecane: składnia [chwyt] w tekście ("Every Breath You Take")',
                          ),
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: colorScheme.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: colorScheme.surface,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: SelectableText(
                        _goodExample,
                        style: TextStyle(
                          fontFamily: 'RobotoMono',
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      style: TextButton.styleFrom(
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
            height: 220,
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
              'Wrap guitar tabs inside {section:tab} ... {/section} so string alignment stays monospace.',
              'Otaczaj tabulatury znacznikami {section:tab} ... {/section}, aby zachować równe odstępy czcionką o stałej szerokości.',
            ),
          ),
          _RuleBullet(
            text: s.t(
              'Pasted a chords-above song? Use the "Detect & Inline" tool in the editor to convert it in one tap.',
              'Wklejono piosenkę z chwytami nad tekstem? Użyj narzędzia "Wykryj i wstaw" w edytorze, aby przekonwertować ją jednym stuknięciem.',
            ),
          ),
        ],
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
