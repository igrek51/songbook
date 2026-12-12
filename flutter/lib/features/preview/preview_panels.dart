import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/models/models.dart';
import '../catalog/library_controller.dart';
import 'autoscroll_controller.dart';
import 'chord_diagrams_screen.dart';

String displayStyleLabel(ChordsDisplayStyle style) {
  return switch (style) {
    ChordsDisplayStyle.chordsAbove => 'Chords above',
    ChordsDisplayStyle.chordsInline => 'Inline',
    ChordsDisplayStyle.chordsAlignedRight => 'Aligned right',
    ChordsDisplayStyle.chordsOnly => 'Chords only',
    ChordsDisplayStyle.lyricsOnly => 'Lyrics only',
  };
}

String chordsNotationLabel(ChordsNotation notation) {
  return switch (notation) {
    ChordsNotation.english => 'English (B)',
    ChordsNotation.german => 'German (H)',
    ChordsNotation.germanIs => 'German (-is)',
    ChordsNotation.dutch => 'Dutch',
    ChordsNotation.solfege => 'Solfege (Do-Re)',
    ChordsNotation.japanese => 'Japanese',
  };
}

String previewActionLabel(PreviewTopBarAction action) {
  return switch (action) {
    PreviewTopBarAction.transpose => 'Transpose',
    PreviewTopBarAction.autoscroll => 'Autoscroll',
    PreviewTopBarAction.chordDiagrams => 'Chord diagrams',
    PreviewTopBarAction.quickSettings => 'Quick settings',
    PreviewTopBarAction.favourite => 'Favourite',
    PreviewTopBarAction.randomSong => 'Random song',
    PreviewTopBarAction.cast => 'SongCast',
  };
}

/// Docked non-blocking Transpose panel pinned at the bottom of Song Preview
/// so lyrics remain visible and scrollable above it.
class TransposeDockedPanel extends StatelessWidget {
  const TransposeDockedPanel({
    super.key,
    required this.transposition,
    required this.onTransposeDelta,
    required this.onReset,
    required this.onClose,
    this.detectedKeyLabel,
  });

  final int transposition;
  final ValueChanged<int> onTransposeDelta;
  final VoidCallback onReset;
  final VoidCallback onClose;
  final String? detectedKeyLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final offsetLabel = transposition == 0
        ? '0'
        : (transposition > 0 ? '+$transposition' : '$transposition');

    return Material(
      color: colorScheme.surfaceContainerHigh,
      elevation: 4,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Icon(Icons.tune, size: 18, color: colorScheme.primary),
                  const SizedBox(width: 8),
                  Text('Transpose', style: theme.textTheme.titleSmall),
                  const SizedBox(width: 8),
                  if (detectedKeyLabel != null && detectedKeyLabel!.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: colorScheme.secondaryContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        'Key: $detectedKeyLabel',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colorScheme.onSecondaryContainer,
                        ),
                      ),
                    ),
                  const Spacer(),
                  IconButton(
                    tooltip: 'Close transpose panel',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.close, size: 20),
                    onPressed: onClose,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => onTransposeDelta(-5),
                      child: const Text('-5'),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: FilledButton.tonal(
                      onPressed: () => onTransposeDelta(-1),
                      child: const Text('-1'),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: TextButton(
                      onPressed: transposition == 0 ? null : onReset,
                      child: Text(
                        offsetLabel,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: FilledButton.tonal(
                      onPressed: () => onTransposeDelta(1),
                      child: const Text('+1'),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => onTransposeDelta(5),
                      child: const Text('+5'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Docked non-blocking Autoscroll panel pinned at the bottom of Song Preview
/// with titled header, Play/Pause, speed slider, and per-song speed toggle.
class AutoscrollDockedPanel extends StatelessWidget {
  const AutoscrollDockedPanel({
    super.key,
    required this.controller,
    required this.individualSpeedEnabled,
    required this.onToggleIndividualSpeed,
    required this.onClose,
  });

  final AutoscrollController controller;
  final bool individualSpeedEnabled;
  final ValueChanged<bool> onToggleIndividualSpeed;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final snap = controller.snapshot;
        final statusText = switch (snap.phase) {
          AutoscrollPhase.off => 'Paused',
          AutoscrollPhase.waiting =>
            'Starts in ${snap.remainingWaitSeconds}s',
          AutoscrollPhase.scrolling => 'Scrolling',
          AutoscrollPhase.ending => 'Finishing',
          AutoscrollPhase.nextSongCountdown =>
            'Next song in ${snap.remainingNextSongSeconds}s',
        };

        return Material(
          color: colorScheme.surfaceContainerHigh,
          elevation: 4,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.swap_vert,
                        size: 18,
                        color: colorScheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Text('Autoscroll', style: theme.textTheme.titleSmall),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: snap.isRunning
                              ? colorScheme.primaryContainer
                              : colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          statusText,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: snap.isRunning
                                ? colorScheme.onPrimaryContainer
                                : colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      const Spacer(),
                      if (snap.isWaiting)
                        TextButton(
                          onPressed: controller.skipInitialPause,
                          child: const Text('Start now'),
                        ),
                      IconButton(
                        tooltip: 'Close autoscroll panel',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.close, size: 20),
                        onPressed: onClose,
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      FilledButton.icon(
                        onPressed: controller.toggle,
                        icon: Icon(
                          snap.isRunning ? Icons.pause : Icons.play_arrow,
                        ),
                        label: Text(snap.isRunning ? 'Pause' : 'Start'),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Slider(
                          value: snap.speed.clamp(0.02, 1.0),
                          min: 0.02,
                          max: 1.0,
                          onChanged: (val) => controller.setSpeed(val),
                        ),
                      ),
                      SizedBox(
                        width: 58,
                        child: Text(
                          '${snap.speed.toStringAsFixed(2)} /s',
                          textAlign: TextAlign.end,
                          style: theme.textTheme.labelMedium?.copyWith(
                            fontFamily: 'RobotoMono',
                          ),
                        ),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Remember speed for this song',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      Switch(
                        value: individualSpeedEnabled,
                        onChanged: onToggleIndividualSpeed,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Modal Quick Settings sheet allowing live preview adjustments without leaving
/// the song.
Future<void> showPreviewQuickSettingsSheet(
  BuildContext context,
  WidgetRef ref,
) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) {
      return DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.72,
        minChildSize: 0.4,
        maxChildSize: 0.92,
        builder: (context, scrollController) {
          return _QuickSettingsSheetContent(scrollController: scrollController);
        },
      );
    },
  );
}

class _QuickSettingsSheetContent extends ConsumerWidget {
  const _QuickSettingsSheetContent({required this.scrollController});

  final ScrollController scrollController;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(
      libraryControllerProvider.select((s) => s.settings),
    );
    final themeMode = ref.watch(themeModeProvider);
    final theme = Theme.of(context);

    void update(AppSettings next) {
      unawaited(
        ref.read(libraryControllerProvider.notifier).updateSettings(next),
      );
    }

    return ListView(
      controller: scrollController,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      children: [
        Text('Quick Settings', style: theme.textTheme.titleLarge),
        const SizedBox(height: 16),
        Text('Chords display', style: theme.textTheme.labelLarge),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final style in ChordsDisplayStyle.values)
              ChoiceChip(
                label: Text(displayStyleLabel(style)),
                selected: settings.chordsDisplayStyle == style,
                onSelected: (_) =>
                    update(settings.copyWith(chordsDisplayStyle: style)),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Text('Instrument', style: theme.textTheme.labelLarge),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final inst in ChordsInstrument.values)
              ChoiceChip(
                label: Text(instrumentLabel(inst)),
                selected: settings.chordsInstrument == inst,
                onSelected: (_) =>
                    update(settings.copyWith(chordsInstrument: inst)),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Text('Chord notation', style: theme.textTheme.labelLarge),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final notation in ChordsNotation.values)
              ChoiceChip(
                label: Text(chordsNotationLabel(notation)),
                selected: settings.chordsNotation == notation,
                onSelected: (_) =>
                    update(settings.copyWith(chordsNotation: notation)),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Text('Font size', style: theme.textTheme.labelLarge),
            const Spacer(),
            Text(
              '${settings.fontSize.round()} pt',
              style: theme.textTheme.labelMedium,
            ),
          ],
        ),
        Slider(
          value: settings.fontSize.clamp(12.0, 36.0),
          min: 12,
          max: 36,
          divisions: 24,
          onChanged: (v) => update(settings.copyWith(fontSize: v)),
        ),
        Text('Font family', style: theme.textTheme.labelLarge),
        const SizedBox(height: 8),
        SegmentedButton<FontFamilyPreference>(
          segments: const [
            ButtonSegment(
              value: FontFamilyPreference.sans,
              label: Text('Sans'),
            ),
            ButtonSegment(
              value: FontFamilyPreference.serif,
              label: Text('Serif'),
            ),
            ButtonSegment(
              value: FontFamilyPreference.monospace,
              label: Text('Mono'),
            ),
          ],
          selected: {settings.fontFamily},
          onSelectionChanged: (sel) =>
              update(settings.copyWith(fontFamily: sel.first)),
        ),
        const SizedBox(height: 16),
        Text('Appearance', style: theme.textTheme.labelLarge),
        const SizedBox(height: 8),
        SegmentedButton<ThemeMode>(
          segments: const [
            ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
            ButtonSegment(value: ThemeMode.light, label: Text('Light')),
            ButtonSegment(value: ThemeMode.system, label: Text('System')),
          ],
          selected: {themeMode},
          onSelectionChanged: (sel) {
            final nextMode = sel.first;
            final pref = switch (nextMode) {
              ThemeMode.dark => ColorSchemePreference.dark,
              ThemeMode.light => ColorSchemePreference.bright,
              ThemeMode.system => ColorSchemePreference.system,
            };
            update(settings.copyWith(colorScheme: pref));
          },
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Pure black (AMOLED)'),
          value: settings.pureBlackDarkTheme,
          onChanged: themeMode == ThemeMode.light
              ? null
              : (v) => update(settings.copyWith(pureBlackDarkTheme: v)),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Horizontal scroll (disable line wrap)'),
          value: settings.horizontalScroll,
          onChanged: (v) => update(settings.copyWith(horizontalScroll: v)),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Show autoscroll eye-focus guide'),
          value: settings.autoscrollShowEyeFocus,
          onChanged: (v) =>
              update(settings.copyWith(autoscrollShowEyeFocus: v)),
        ),
        const Divider(height: 24),
        Text('Top bar shortcuts (up to 4)', style: theme.textTheme.labelLarge),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final action in PreviewTopBarAction.values)
              FilterChip(
                label: Text(previewActionLabel(action)),
                selected: settings.previewTopBarActions.contains(action),
                onSelected: (selected) {
                  final next = List<PreviewTopBarAction>.of(
                    settings.previewTopBarActions,
                  );
                  if (selected) {
                    if (!next.contains(action) && next.length < 4) {
                      next.add(action);
                    }
                  } else if (next.length > 1) {
                    next.remove(action);
                  }
                  update(settings.copyWith(previewTopBarActions: next));
                },
              ),
          ],
        ),
      ],
    );
  }
}
