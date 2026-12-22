import 'package:material_ui/material_ui.dart';

import '../../l10n/app_strings.dart';
import 'account_models.dart';

/// Displays a readable colored line-by-line diff between [oldText] and [newText].
class LineDiffView extends StatelessWidget {
  const LineDiffView({
    super.key,
    required this.oldText,
    required this.newText,
    this.maxHeight = 280,
    this.onlyChanges = false,
  });

  final String oldText;
  final String newText;
  final double? maxHeight;
  final bool onlyChanges;

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final allLines = computeLineDiff(oldText, newText);
    final added = allLines.where((l) => l.kind == DiffKind.added).length;
    final removed = allLines.where((l) => l.kind == DiffKind.removed).length;
    final visibleLines = onlyChanges
        ? allLines.where((l) => l.kind != DiffKind.unchanged).toList()
        : allLines;

    final listContent = visibleLines.isEmpty
        ? Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              s.t(
                'No differences in lyrics or chords.',
                'Brak różnic w tekście i chwytach.',
              ),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final line in visibleLines)
                Container(
                  color: switch (line.kind) {
                    DiffKind.added => Colors.green.withValues(alpha: 0.16),
                    DiffKind.removed => colorScheme.errorContainer.withValues(
                      alpha: 0.45,
                    ),
                    DiffKind.unchanged => Colors.transparent,
                  },
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  child: Text(
                    '${line.prefix} ${line.text}',
                    style: TextStyle(
                      fontFamily: 'RobotoMono',
                      fontSize: 12,
                      color: switch (line.kind) {
                        DiffKind.added =>
                          Theme.of(context).brightness == Brightness.dark
                              ? Colors.lightGreenAccent.shade100
                              : Colors.green.shade900,
                        DiffKind.removed => colorScheme.error,
                        DiffKind.unchanged => colorScheme.onSurfaceVariant,
                      },
                    ),
                  ),
                ),
            ],
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            children: [
              Text(
                s.t('Diff', 'Różnice'),
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.green.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '+$added',
                  style: const TextStyle(
                    fontFamily: 'RobotoMono',
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: colorScheme.errorContainer.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '-$removed',
                  style: TextStyle(
                    fontFamily: 'RobotoMono',
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: colorScheme.error,
                  ),
                ),
              ),
            ],
          ),
        ),
        Container(
          constraints: maxHeight == null
              ? const BoxConstraints()
              : BoxConstraints(maxHeight: maxHeight!),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: colorScheme.outlineVariant),
          ),
          child: SingleChildScrollView(child: listContent),
        ),
      ],
    );
  }
}
