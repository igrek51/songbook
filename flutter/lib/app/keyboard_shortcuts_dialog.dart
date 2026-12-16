import 'package:material_ui/material_ui.dart';

import '../l10n/app_strings.dart';

/// Displays a concise cheatsheet of Desktop, Web, and Android TV keyboard
/// shortcuts available in Songbook.
Future<void> showKeyboardShortcutsDialog(BuildContext context) async {
  await showDialog<void>(
    context: context,
    builder: (dialogContext) {
      final s = AppStrings.of(dialogContext);
      return AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.keyboard_outlined),
            const SizedBox(width: 10),
            Expanded(
              child: Text(s.t('Keyboard Shortcuts', 'Skróty klawiszowe')),
            ),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _ShortcutSection(s.t('Navigation', 'Nawigacja')),
                _ShortcutRow(
                  '/',
                  s.t('Jump to Search', 'Przejdź do wyszukiwania'),
                ),
                _ShortcutRow(
                  'R',
                  s.t('Open a random song', 'Otwórz losową piosenkę'),
                ),
                _ShortcutRow(
                  'Alt + 1..5',
                  s.t('Switch primary tabs', 'Przełącz główne zakładki'),
                ),
                _ShortcutRow(
                  '?',
                  s.t('Show this shortcuts guide', 'Pokaż tę listę skrótów'),
                ),
                const SizedBox(height: 12),
                _ShortcutSection(s.t('Song Preview', 'Podgląd piosenki')),
                _ShortcutRow(
                  s.t('Space / Select', 'Spacja / Wybierz'),
                  s.t(
                    'Start or pause autoscroll',
                    'Uruchom lub wstrzymaj autoprzewijanie',
                  ),
                ),
                _ShortcutRow(
                  s.t('Up / Down', 'Góra / Dół'),
                  s.t(
                    'Scroll lyrics or adjust speed',
                    'Przewijaj tekst lub zmień prędkość',
                  ),
                ),
                _ShortcutRow(
                  'Page Up / Down',
                  s.t('Scroll a page', 'Przewiń o stronę'),
                ),
                _ShortcutRow(
                  '+ / - / 0',
                  s.t(
                    'Transpose +1 / -1 / reset',
                    'Transpozycja +1 / -1 / reset',
                  ),
                ),
                _ShortcutRow(
                  'F',
                  s.t('Toggle fullscreen', 'Przełącz pełny ekran'),
                ),
                _ShortcutRow(
                  'Esc',
                  s.t(
                    'Close panel or exit fullscreen',
                    'Zamknij panel lub wyjdź z pełnego ekranu',
                  ),
                ),
                const SizedBox(height: 12),
                _ShortcutSection(s.t('Song Editor', 'Edytor piosenki')),
                _ShortcutRow(
                  'Ctrl / Cmd + S',
                  s.t(
                    'Save song without closing',
                    'Zapisz piosenkę bez zamykania',
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(s.t('Got it', 'Rozumiem')),
          ),
        ],
      );
    },
  );
}

class _ShortcutSection extends StatelessWidget {
  const _ShortcutSection(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        title,
        style: Theme.of(context).textTheme.labelLarge?.copyWith(
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }
}

class _ShortcutRow extends StatelessWidget {
  const _ShortcutRow(this.keys, this.description);

  final String keys;
  final String description;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: colorScheme.outlineVariant),
            ),
            child: Text(
              keys,
              style: const TextStyle(
                fontFamily: 'RobotoMono',
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              description,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
        ],
      ),
    );
  }
}
