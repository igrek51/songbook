import 'package:material_ui/material_ui.dart';

/// Displays a concise cheatsheet of Desktop, Web, and Android TV keyboard
/// shortcuts available in Songbook.
Future<void> showKeyboardShortcutsDialog(BuildContext context) async {
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.keyboard_outlined),
          SizedBox(width: 10),
          Expanded(child: Text('Keyboard Shortcuts')),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: const SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _ShortcutSection('Navigation'),
              _ShortcutRow('/', 'Jump to Search'),
              _ShortcutRow('R', 'Open a random song'),
              _ShortcutRow('Alt + 1..5', 'Switch primary tabs'),
              _ShortcutRow('?', 'Show this shortcuts guide'),
              SizedBox(height: 12),
              _ShortcutSection('Song Preview'),
              _ShortcutRow('Space / Select', 'Start or pause autoscroll'),
              _ShortcutRow('Up / Down', 'Scroll lyrics or adjust speed'),
              _ShortcutRow('Page Up / Down', 'Scroll a page'),
              _ShortcutRow('+ / - / 0', 'Transpose +1 / -1 / reset'),
              _ShortcutRow('F', 'Toggle fullscreen'),
              _ShortcutRow('Esc', 'Close panel or exit fullscreen'),
              SizedBox(height: 12),
              _ShortcutSection('Song Editor'),
              _ShortcutRow('Ctrl / Cmd + S', 'Save song without closing'),
            ],
          ),
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Got it'),
        ),
      ],
    ),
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
