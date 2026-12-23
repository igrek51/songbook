import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme.dart';
import '../../core/models/models.dart';
import '../../l10n/app_strings.dart';
import '../catalog/library_controller.dart';
import 'autoscroll_controller.dart';
import 'chord_diagrams_screen.dart';
import 'lyrics_canvas.dart';

/// Primary "Every Breath You Take" example snippet used across Settings,
/// Quick Settings, the Chord Format Guide, and documentation.
const String kExampleSongSnippet =
    "Oh can't you [C]see, you belong to [G]me\n"
    'How my poor heart [A]aches, with every step you [D]take';

String displayStyleLabel(ChordsDisplayStyle style, [AppStrings? strings]) {
  final s = strings ?? const AppStrings(Locale('en'));
  return switch (style) {
    ChordsDisplayStyle.chordsAbove => s.t('Chords above', 'Chwyty nad tekstem'),
    ChordsDisplayStyle.chordsInline => s.t('Inline', 'W tekście'),
    ChordsDisplayStyle.chordsAlignedRight => s.t(
      'Aligned right',
      'Wyrównane do prawej',
    ),
    ChordsDisplayStyle.chordsOnly => s.t('Chords only', 'Tylko chwyty'),
    ChordsDisplayStyle.lyricsOnly => s.t('Lyrics only', 'Tylko tekst'),
  };
}

String chordsNotationLabel(ChordsNotation notation, [AppStrings? strings]) {
  final s = strings ?? const AppStrings(Locale('en'));
  return switch (notation) {
    ChordsNotation.english => s.t('English (B, F#)', 'Angielska (B, F#)'),
    ChordsNotation.german => s.t('German (H, F#)', 'Niemiecka (H, F#)'),
    ChordsNotation.germanIs => s.t('German (H, Fis)', 'Niemiecka (H, Fis)'),
    ChordsNotation.dutch => s.t('Dutch (B, Fis)', 'Holenderska (B, Fis)'),
    ChordsNotation.solfege => s.t('Solfege (Do-Re)', 'Solmizacyjna (Do-Re)'),
    ChordsNotation.japanese => s.t('Japanese', 'Japońska'),
  };
}

String previewActionLabel(PreviewTopBarAction action, [AppStrings? strings]) {
  final s = strings ?? const AppStrings(Locale('en'));
  return switch (action) {
    PreviewTopBarAction.transpose => s.t('Transpose', 'Transpozycja'),
    PreviewTopBarAction.autoscroll => s.t('Autoscroll', 'Autoprzewijanie'),
    PreviewTopBarAction.chordDiagrams => s.t(
      'Chord diagrams',
      'Diagramy chwytów',
    ),
    PreviewTopBarAction.quickSettings => s.t(
      'Quick settings',
      'Szybkie ustawienia',
    ),
    PreviewTopBarAction.managePlaylists => s.t(
      'Manage playlists',
      'Zarządzaj playlistami',
    ),
    PreviewTopBarAction.randomSong => s.tooltipRandomSong,
    PreviewTopBarAction.cast => s.drawerSongCast,
    PreviewTopBarAction.fullscreen => s.t('Fullscreen', 'Pełny ekran'),
  };
}

/// Vector rendering of Google Material Symbols `auto_transmission` (outlined),
/// inheriting ambient [IconTheme] size and color.
class TransposeIcon extends StatelessWidget {
  const TransposeIcon({super.key, this.size, this.color});

  final double? size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final iconTheme = IconTheme.of(context);
    final effectiveSize = size ?? iconTheme.size ?? 24.0;
    final effectiveColor =
        color ?? iconTheme.color ?? Theme.of(context).colorScheme.onSurface;
    return SizedBox.square(
      dimension: effectiveSize,
      child: CustomPaint(
        painter: _AutoTransmissionIconPainter(effectiveColor),
      ),
    );
  }
}

class _AutoTransmissionIconPainter extends CustomPainter {
  const _AutoTransmissionIconPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24.0, size.height / 24.0);

    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.butt
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;

    // 5 gear nodes matching Material Symbols `auto_transmission` (24x24):
    // radius 2 with strokeWidth 2 yields outer r=3, inner hole r=1.
    const nodes = <Offset>[
      Offset(4, 6),
      Offset(12, 6),
      Offset(20, 6),
      Offset(4, 18),
      Offset(12, 18),
    ];
    for (final center in nodes) {
      canvas.drawCircle(center, 2.0, stroke);
    }

    // Vertical shafts between top and bottom nodes.
    canvas.drawLine(const Offset(4, 8), const Offset(4, 16), stroke);
    canvas.drawLine(const Offset(12, 8), const Offset(12, 16), stroke);

    // Horizontal shift bar curving up into the top-right node.
    final crossbar = Path()
      ..moveTo(4, 12)
      ..lineTo(18, 12)
      ..quadraticBezierTo(20, 12, 20, 10)
      ..lineTo(20, 8);
    canvas.drawPath(crossbar, stroke);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _AutoTransmissionIconPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Docked non-blocking Transpose & Capo panel pinned at the bottom of Song
/// Preview so lyrics remain visible and scrollable above it.
class TransposeDockedPanel extends StatelessWidget {
  const TransposeDockedPanel({
    super.key,
    required this.transposition,
    required this.onTransposeDelta,
    required this.onReset,
    required this.onClose,
    this.detectedKeyLabel,
    this.isOfficialKey = false,
    this.capo,
    this.onCapoChanged,
    this.savePerSongEnabled = true,
    this.onToggleSavePerSong,
  });

  final int transposition;
  final ValueChanged<int> onTransposeDelta;
  final VoidCallback onReset;
  final VoidCallback onClose;
  final String? detectedKeyLabel;
  final bool isOfficialKey;
  final int? capo;
  final ValueChanged<int>? onCapoChanged;
  final bool savePerSongEnabled;
  final ValueChanged<bool>? onToggleSavePerSong;

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final offsetLabel = transposition == 0
        ? '0'
        : (transposition > 0 ? '+$transposition' : '$transposition');
    final activeCapo = (capo ?? 0).clamp(0, 12);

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
                  TransposeIcon(size: 18, color: colorScheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      s.t('Transpose', 'Transpozycja'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: transposition != 0
                          ? colorScheme.primaryContainer
                          : colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      offsetLabel,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: transposition != 0
                            ? colorScheme.onPrimaryContainer
                            : colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  if (detectedKeyLabel != null &&
                      detectedKeyLabel!.isNotEmpty) ...[
                    const SizedBox(width: 6),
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
                        isOfficialKey
                            ? s.t(
                                'Key: $detectedKeyLabel',
                                'Tonacja: $detectedKeyLabel',
                              )
                            : s.t(
                                'Detected Key: $detectedKeyLabel',
                                'Wykryta tonacja: $detectedKeyLabel',
                              ),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colorScheme.onSecondaryContainer,
                        ),
                      ),
                    ),
                  ],
                  if (onCapoChanged == null && activeCapo > 0) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: colorScheme.tertiaryContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        s.t('Capo $activeCapo', 'Kapo $activeCapo'),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colorScheme.onTertiaryContainer,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(width: 2),
                  IconButton(
                    tooltip: s.t(
                      'Close transpose panel',
                      'Zamknij panel transpozycji',
                    ),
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
                    child: Tooltip(
                      message: s.t(
                        'Transpose down 5 semitones',
                        'Transponuj w dół o 5 półtonów',
                      ),
                      child: FilledButton.tonal(
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                        ),
                        onPressed: () => onTransposeDelta(-5),
                        child: const Text('-5'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Tooltip(
                      message: s.t(
                        'Transpose down 1 semitone',
                        'Transponuj w dół o 1 półton',
                      ),
                      child: FilledButton.tonal(
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                        ),
                        onPressed: () => onTransposeDelta(-1),
                        child: const Text('-1'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Tooltip(
                      message: s.t(
                        'Reset transposition to 0',
                        'Resetuj transpozycję do 0',
                      ),
                      child: FilledButton.tonal(
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                        ),
                        onPressed: () {
                          if (transposition != 0) onReset();
                        },
                        child: const Text('0'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Tooltip(
                      message: s.t(
                        'Transpose up 1 semitone',
                        'Transponuj w górę o 1 półton',
                      ),
                      child: FilledButton.tonal(
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                        ),
                        onPressed: () => onTransposeDelta(1),
                        child: const Text('+1'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Tooltip(
                      message: s.t(
                        'Transpose up 5 semitones',
                        'Transponuj w górę o 5 półtonów',
                      ),
                      child: FilledButton.tonal(
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                        ),
                        onPressed: () => onTransposeDelta(5),
                        child: const Text('+5'),
                      ),
                    ),
                  ),
                ],
              ),
              if (onCapoChanged != null) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Icon(
                      Icons.straighten_outlined,
                      size: 16,
                      color: colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      s.t('Capo', 'Kapodaster'),
                      style: theme.textTheme.labelLarge,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        s.t(
                          '(chords unchanged)',
                          '(akordy bez zmian)',
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: s.t(
                        'Decrease capo fret',
                        'Zmniejsz próg kapodastra',
                      ),
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.remove_circle_outline, size: 20),
                      onPressed: activeCapo > 0
                          ? () => onCapoChanged!(activeCapo - 1)
                          : null,
                    ),
                    Tooltip(
                      message: activeCapo > 0
                          ? s.t('Clear capo', 'Wyłącz kapodaster')
                          : s.t('No capo', 'Bez kapodastra'),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: activeCapo > 0 ? () => onCapoChanged!(0) : null,
                        child: Container(
                          constraints: const BoxConstraints(minWidth: 58),
                          alignment: Alignment.center,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: activeCapo > 0
                                ? colorScheme.tertiaryContainer
                                : colorScheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            activeCapo > 0
                                ? s.t('Fret $activeCapo', 'Próg $activeCapo')
                                : s.t('Off', 'Brak'),
                            style: theme.textTheme.labelMedium?.copyWith(
                              fontWeight: activeCapo > 0
                                  ? FontWeight.w600
                                  : FontWeight.normal,
                              color: activeCapo > 0
                                  ? colorScheme.onTertiaryContainer
                                  : colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: s.t(
                        'Increase capo fret',
                        'Zwiększ próg kapodastra',
                      ),
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.add_circle_outline, size: 20),
                      onPressed: activeCapo < 12
                          ? () => onCapoChanged!(activeCapo + 1)
                          : null,
                    ),
                  ],
                ),
              ],
              if (onToggleSavePerSong != null) ...[
                const SizedBox(height: 2),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        s.t(
                          'Save preferred key for this song',
                          'Zapisuj preferowaną tonację dla tej piosenki',
                        ),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    Switch(
                      value: savePerSongEnabled,
                      onChanged: onToggleSavePerSong,
                    ),
                  ],
                ),
              ],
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
    final s = AppStrings.of(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final snap = controller.snapshot;
        final statusText = switch (snap.phase) {
          AutoscrollPhase.off => s.t('Paused', 'Wstrzymano'),
          AutoscrollPhase.waiting => s.t(
            'Starts in ${snap.remainingWaitSeconds}s',
            'Start za ${snap.remainingWaitSeconds} s',
          ),
          AutoscrollPhase.scrolling => s.t('Scrolling', 'Przewijanie'),
          AutoscrollPhase.ending => s.t('Finishing', 'Kończenie'),
          AutoscrollPhase.nextSongCountdown => s.t(
            'Next song in ${snap.remainingNextSongSeconds}s',
            'Następna za ${snap.remainingNextSongSeconds} s',
          ),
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
                      Expanded(
                        child: Row(
                          children: [
                            Icon(
                              Icons.speed_outlined,
                              size: 18,
                              color: colorScheme.primary,
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                s.t('Autoscroll', 'Autoprzewijanie'),
                                style: theme.textTheme.titleSmall,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Container(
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
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: snap.isRunning
                                        ? colorScheme.onPrimaryContainer
                                        : colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (snap.isWaiting)
                        TextButton(
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          onPressed: controller.skipInitialPause,
                          child: Text(s.t('Start now', 'Start teraz')),
                        ),
                      IconButton(
                        tooltip: s.t(
                          'Close autoscroll panel',
                          'Zamknij panel autoprzewijania',
                        ),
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
                        label: Text(
                          snap.isRunning
                              ? s.t('Pause', 'Pauza')
                              : s.t('Start', 'Start'),
                        ),
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        tooltip: s.t('Slower (-0.01)', 'Wolniej (-0.01)'),
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints(
                          minWidth: 32,
                          minHeight: 32,
                        ),
                        padding: EdgeInsets.zero,
                        icon: const Icon(Icons.remove, size: 18),
                        onPressed: snap.speed > 0.0101
                            ? () => controller.setSpeed(
                                (snap.speed - 0.01).clamp(0.01, 1.0),
                              )
                            : null,
                      ),
                      Expanded(
                        child: Slider(
                          value: snap.speed.clamp(0.01, 1.0),
                          min: 0.01,
                          max: 1.0,
                          onChanged: (val) => controller.setSpeed(val),
                        ),
                      ),
                      IconButton(
                        tooltip: s.t('Faster (+0.01)', 'Szybciej (+0.01)'),
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints(
                          minWidth: 32,
                          minHeight: 32,
                        ),
                        padding: EdgeInsets.zero,
                        icon: const Icon(Icons.add, size: 18),
                        onPressed: snap.speed < 0.9999
                            ? () => controller.setSpeed(
                                (snap.speed + 0.01).clamp(0.01, 1.0),
                              )
                            : null,
                      ),
                      SizedBox(
                        width: 54,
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
                          s.t(
                            'Save speed for this song',
                            'Zapisz prędkość dla tej piosenki',
                          ),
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

/// Shared Material 3 segmented theme selector used in both Settings > Display
/// and Quick Settings on Song Preview.
class ThemeSegmentedSelector extends ConsumerWidget {
  const ThemeSegmentedSelector({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = AppStrings.of(context);
    final themeMode = ref.watch(themeModeProvider);
    final settings = ref.watch(
      libraryControllerProvider.select((st) => st.settings),
    );
    final labelStyle = Theme.of(context).textTheme.labelSmall?.copyWith(
      fontWeight: FontWeight.w500,
    );

    return SizedBox(
      width: double.infinity,
      child: SegmentedButton<ThemeMode>(
        key: const ValueKey<String>('theme_segmented_button'),
        showSelectedIcon: false,
        style: SegmentedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
          visualDensity: VisualDensity.compact,
        ),
        segments: [
          ButtonSegment<ThemeMode>(
            value: ThemeMode.dark,
            label: Text(
              s.darkThemeName,
              textAlign: TextAlign.center,
              softWrap: true,
              maxLines: 3,
              style: labelStyle,
            ),
          ),
          ButtonSegment<ThemeMode>(
            value: ThemeMode.light,
            label: Text(
              s.lightThemeName,
              textAlign: TextAlign.center,
              softWrap: true,
              maxLines: 3,
              style: labelStyle,
            ),
          ),
          ButtonSegment<ThemeMode>(
            value: ThemeMode.system,
            label: Text(
              s.systemLabel,
              textAlign: TextAlign.center,
              softWrap: true,
              maxLines: 2,
              style: labelStyle,
            ),
          ),
        ],
        selected: {themeMode},
        onSelectionChanged: (sel) {
          final nextMode = sel.first;
          final pref = switch (nextMode) {
            ThemeMode.dark => ColorSchemePreference.dark,
            ThemeMode.light => ColorSchemePreference.bright,
            ThemeMode.system => ColorSchemePreference.system,
          };
          ref.read(themeModeProvider.notifier).setThemeMode(nextMode);
          unawaited(
            ref
                .read(libraryControllerProvider.notifier)
                .updateSettings(settings.copyWith(colorScheme: pref)),
          );
        },
      ),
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
          return _QuickSettingsSheetContent(
            scrollController: scrollController,
          );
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
    final s = AppStrings.of(context);
    final settings = ref.watch(
      libraryControllerProvider.select((st) => st.settings),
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
        Text(
          s.t('Quick Settings', 'Szybkie ustawienia'),
          style: theme.textTheme.titleLarge,
        ),
        const SizedBox(height: 16),
        Text(
          s.t('Chords display', 'Wyświetlanie chwytów'),
          style: theme.textTheme.labelLarge,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final style in ChordsDisplayStyle.values)
              ChoiceChip(
                label: Text(displayStyleLabel(style, s)),
                selected: settings.chordsDisplayStyle == style,
                onSelected: (_) =>
                    update(settings.copyWith(chordsDisplayStyle: style)),
              ),
          ],
        ),
        const SizedBox(height: 10),
        ChordsDisplayStylePreview(
          displayStyle: settings.chordsDisplayStyle,
          targetNotation: settings.chordsNotation,
          fontFamily: settings.fontFamily,
          fontSize: settings.fontSize,
          forceSharps: settings.forceSharpNotes,
        ),
        const SizedBox(height: 16),
        Text(
          s.t('Instrument', 'Instrument'),
          style: theme.textTheme.labelLarge,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final inst in ChordsInstrument.values)
              ChoiceChip(
                label: Text(instrumentLabel(inst, s)),
                selected: settings.chordsInstrument == inst,
                onSelected: (_) =>
                    update(settings.copyWith(chordsInstrument: inst)),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          s.t('Chord notation', 'Notacja chwytów'),
          style: theme.textTheme.labelLarge,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final notation in ChordsNotation.values)
              ChoiceChip(
                label: Text(chordsNotationLabel(notation, s)),
                selected: settings.chordsNotation == notation,
                onSelected: (_) =>
                    update(settings.copyWith(chordsNotation: notation)),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Text(
              s.t('Font size', 'Rozmiar czcionki'),
              style: theme.textTheme.labelLarge,
            ),
            const Spacer(),
            Text(
              '${settings.fontSize.round()} pt',
              style: theme.textTheme.labelMedium,
            ),
          ],
        ),
        Slider(
          value: settings.fontSize.clamp(12.0, 40.0),
          min: 12,
          max: 40,
          divisions: 28,
          onChanged: (v) => update(settings.copyWith(fontSize: v)),
        ),
        Text(
          s.t('Font family', 'Krój czcionki'),
          style: theme.textTheme.labelLarge,
        ),
        const SizedBox(height: 8),
        SegmentedButton<FontFamilyPreference>(
          segments: [
            ButtonSegment(
              value: FontFamilyPreference.sans,
              label: Text(s.t('Sans', 'Sans')),
            ),
            ButtonSegment(
              value: FontFamilyPreference.serif,
              label: Text(s.t('Serif', 'Szeryf')),
            ),
            ButtonSegment(
              value: FontFamilyPreference.monospace,
              label: Text(s.t('Mono', 'Mono')),
            ),
          ],
          selected: {settings.fontFamily},
          onSelectionChanged: (sel) =>
              update(settings.copyWith(fontFamily: sel.first)),
        ),
        const SizedBox(height: 16),
        Text(s.themeLabel, style: theme.textTheme.labelLarge),
        const SizedBox(height: 8),
        const ThemeSegmentedSelector(),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(s.pureBlackLabel),
          value: settings.pureBlackDarkTheme,
          onChanged: themeMode == ThemeMode.light
              ? null
              : (v) => update(settings.copyWith(pureBlackDarkTheme: v)),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(
            s.t(
              'Horizontal scroll (disable line wrap)',
              'Przewijanie poziome (bez zawijania wersów)',
            ),
          ),
          value: settings.horizontalScroll,
          onChanged: (v) => update(settings.copyWith(horizontalScroll: v)),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(
            s.t(
              'Show autoscroll eye-focus guide',
              'Pokaż linię wzroku autoprzewijania',
            ),
          ),
          value: settings.autoscrollShowEyeFocus,
          onChanged: (v) =>
              update(settings.copyWith(autoscrollShowEyeFocus: v)),
        ),
        const Divider(height: 24),
        Row(
          children: [
            Expanded(
              child: Text(
                s.t('Top bar shortcuts', 'Skróty na pasku górnym'),
                style: theme.textTheme.labelLarge,
              ),
            ),
            Text(
              '${settings.previewTopBarActions.length}/${PreviewTopBarAction.values.length}',
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final action in PreviewTopBarAction.values)
              FilterChip(
                label: Text(previewActionLabel(action, s)),
                selected: settings.previewTopBarActions.contains(action),
                onSelected: (selected) {
                  final next = List<PreviewTopBarAction>.of(
                    settings.previewTopBarActions,
                  );
                  if (selected) {
                    if (!next.contains(action)) {
                      next.add(action);
                    }
                  } else {
                    next.remove(action);
                  }
                  update(settings.copyWith(previewTopBarActions: next));
                },
              ),
          ],
        ),
        if (settings.previewTopBarActions.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              s.t(
                'Toolbar hidden. All actions remain available in More options.',
                'Pasek narzędzi ukryty. Wszystkie akcje pozostają w menu Więcej opcji.',
              ),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        const Divider(height: 24),
        ListTile(
          key: const ValueKey<String>('quick_settings_open_all_settings'),
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.settings_outlined),
          title: Text(s.t('All settings', 'Wszystkie ustawienia')),
          subtitle: Text(
            s.t(
              'Open full Songbook settings',
              'Otwórz pełne ustawienia Songbooka',
            ),
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () {
            final router = GoRouter.of(context);
            Navigator.of(context).pop();
            unawaited(router.push(AppRoutes.settings));
          },
        ),
      ],
    );
  }
}

/// Live preview box rendering [kExampleSongSnippet] (or custom [rawContent])
/// with the selected [displayStyle], [targetNotation], and [fontFamily].
class ChordsDisplayStylePreview extends StatefulWidget {
  const ChordsDisplayStylePreview({
    super.key,
    required this.displayStyle,
    this.targetNotation = ChordsNotation.english,
    this.fontFamily = FontFamilyPreference.sans,
    this.fontSize = 14.5,
    this.forceSharps = false,
    this.rawContent = kExampleSongSnippet,
    this.height,
    this.interactive = false,
  });

  final ChordsDisplayStyle displayStyle;
  final ChordsNotation targetNotation;
  final FontFamilyPreference fontFamily;
  final double fontSize;
  final bool forceSharps;
  final String rawContent;
  final double? height;
  final bool interactive;

  @override
  State<ChordsDisplayStylePreview> createState() =>
      _ChordsDisplayStylePreviewState();
}

class _ChordsDisplayStylePreviewState extends State<ChordsDisplayStylePreview> {
  final LyricsCanvasController _controller = LyricsCanvasController();
  int? _arrangedLineCount;

  @override
  void didUpdateWidget(covariant ChordsDisplayStylePreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.displayStyle != widget.displayStyle ||
        oldWidget.rawContent != widget.rawContent ||
        oldWidget.fontFamily != widget.fontFamily ||
        oldWidget.fontSize != widget.fontSize ||
        oldWidget.targetNotation != widget.targetNotation ||
        oldWidget.forceSharps != widget.forceSharps) {
      _arrangedLineCount = null;
      _controller.resetScroll();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final canvasBg = isDark
        ? (theme.scaffoldBackgroundColor == Colors.black
              ? Colors.black
              : const Color(0xFF141518))
        : theme.scaffoldBackgroundColor;

    final canvas = LyricsCanvasWidget(
      controller: _controller,
      rawContent: widget.rawContent,
      sourceNotation: ChordsNotation.english,
      targetNotation: widget.targetNotation,
      displayStyle: widget.displayStyle,
      fontFamily: widget.fontFamily,
      fontSize: widget.fontSize,
      transposition: 0,
      forceSharps: widget.forceSharps,
      horizontalScroll: false,
      showEyeFocus: false,
      onPipelineUpdated: (result) {
        final count = result.arranged.lines.length;
        if (count > 0 && count != _arrangedLineCount && mounted) {
          setState(() => _arrangedLineCount = count);
        }
      },
    );

    final rawLineCount = widget.rawContent
        .trimRight()
        .split('\n')
        .length
        .clamp(1, 20);
    final estimatedLines =
        widget.displayStyle == ChordsDisplayStyle.chordsAbove
        ? rawLineCount * 2
        : rawLineCount;
    final lineCount = _arrangedLineCount ?? estimatedLines;
    final lineHeight = widget.fontSize * 1.38;
    // Tight content-hugging height: 12px container padding + 2px canvas top + 2px border.
    final effectiveHeight =
        widget.height ?? (lineCount * lineHeight + 16.0).clamp(48.0, 240.0);

    return Container(
      height: effectiveHeight,
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: canvasBg,
        border: Border.all(color: theme.colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(12),
      ),
      clipBehavior: Clip.antiAlias,
      child: widget.interactive ? canvas : IgnorePointer(child: canvas),
    );
  }
}
