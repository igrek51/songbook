import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/chords/diagram/strumming_pattern.dart';
import '../../l10n/app_strings.dart';
import '../../platform/strumming_audio.dart';

/// Compact collapsible pill/bar displayed under the Song Preview top bar when
/// a song defines a strumming pattern. Plays a looping visual beat indicator
/// with synthesized click/strum audio cues.
class StrummingBarWidget extends StatefulWidget {
  const StrummingBarWidget({
    super.key,
    required this.pattern,
    this.audioEngine,
  });

  final StrummingPattern pattern;
  final StrummingAudioEngine? audioEngine;

  @override
  State<StrummingBarWidget> createState() => _StrummingBarWidgetState();
}

class _StrummingBarWidgetState extends State<StrummingBarWidget> {
  late final StrummingAudioEngine _audio;
  late final bool _ownsAudio;
  Timer? _timer;
  bool _isPlaying = false;
  bool _isExpanded = true;
  bool _isMuted = false;
  bool _showTempoControls = false;
  int _bpmDelta = 0;
  int _activeStepIndex = -1;

  int get _effectiveBpm => (widget.pattern.tempoBpm + _bpmDelta).clamp(30, 240);

  Duration get _effectiveStepDuration => StrummingPattern(
    raw: widget.pattern.raw,
    steps: widget.pattern.steps,
    tempoBpm: _effectiveBpm,
    metre: widget.pattern.metre,
  ).stepDuration;

  @override
  void initState() {
    super.initState();
    _ownsAudio = widget.audioEngine == null;
    _audio = widget.audioEngine ?? createStrummingAudioEngine();
  }

  @override
  void didUpdateWidget(covariant StrummingBarWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pattern.raw != widget.pattern.raw ||
        oldWidget.pattern.tempoBpm != widget.pattern.tempoBpm ||
        oldWidget.pattern.metre != widget.pattern.metre) {
      if (oldWidget.pattern.raw != widget.pattern.raw ||
          oldWidget.pattern.tempoBpm != widget.pattern.tempoBpm) {
        _bpmDelta = 0;
      }
      if (_isPlaying && !widget.pattern.isEmpty) {
        _start();
      } else {
        _stop();
      }
    }
  }

  void _togglePlay() {
    if (_isPlaying) {
      _stop();
    } else {
      _start();
    }
  }

  void _start() {
    if (widget.pattern.isEmpty) return;
    _timer?.cancel();
    setState(() {
      _isPlaying = true;
      _activeStepIndex = 0;
    });
    _playCurrentStep(0);
    _scheduleTimer();
  }

  void _scheduleTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(_effectiveStepDuration, (_) {
      if (!mounted || !_isPlaying) return;
      final next = (_activeStepIndex + 1) % widget.pattern.steps.length;
      setState(() => _activeStepIndex = next);
      _playCurrentStep(next);
    });
  }

  void _setBpmDelta(int nextDelta) {
    final clampedBpm = (widget.pattern.tempoBpm + nextDelta).clamp(30, 240);
    final normalizedDelta = clampedBpm - widget.pattern.tempoBpm;
    setState(() => _bpmDelta = normalizedDelta);
    if (_isPlaying) {
      _scheduleTimer();
    }
  }

  void _playCurrentStep(int idx) {
    if (_isMuted) return;
    if (idx < 0 || idx >= widget.pattern.steps.length) return;
    final step = widget.pattern.steps[idx];
    _audio.playStroke(step.stroke, accented: step.accented);
  }

  void _stop() {
    _timer?.cancel();
    _timer = null;
    if (_isPlaying || _activeStepIndex != -1) {
      setState(() {
        _isPlaying = false;
        _activeStepIndex = -1;
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    if (_ownsAudio) {
      _audio.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.pattern.isEmpty) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final s = AppStrings.of(context);
    final metreSuffix =
        widget.pattern.metre != null && widget.pattern.metre!.isNotEmpty
        ? ' · ${widget.pattern.metre}'
        : '';
    final tempoLabel = '$_effectiveBpm BPM$metreSuffix';
    final arrowsSummary = widget.pattern.steps
        .map((step) => step.stroke.arrow)
        .join(' ');
    final bpm75 = (widget.pattern.tempoBpm * 0.75).round().clamp(30, 240);
    final is75Active = _effectiveBpm == bpm75 && _bpmDelta != 0;

    return Material(
      color: colorScheme.surfaceContainerLow,
      child: SafeArea(
        top: false,
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                IconButton(
                  tooltip: _isPlaying
                      ? s.t('Stop strumming', 'Zatrzymaj bicie')
                      : s.t('Play strumming', 'Odtwórz bicie'),
                  visualDensity: VisualDensity.compact,
                  icon: Icon(
                    _isPlaying
                        ? Icons.stop_circle_outlined
                        : Icons.play_circle_outline,
                    color: _isPlaying
                        ? colorScheme.primary
                        : colorScheme.onSurface,
                  ),
                  onPressed: _togglePlay,
                ),
                if (!_isExpanded)
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => setState(() => _isExpanded = true),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 8,
                        ),
                        child: Text(
                          s.t(
                            'Strumming · $arrowsSummary ($_effectiveBpm BPM)',
                            'Bicie · $arrowsSummary ($_effectiveBpm BPM)',
                          ),
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  )
                else ...[
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.only(right: 4),
                      child: Row(
                        children: [
                          for (var i = 0; i < widget.pattern.steps.length; i++)
                            _BeatPill(
                              step: widget.pattern.steps[i],
                              isActive: _isPlaying && i == _activeStepIndex,
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Tooltip(
                    message: s.t(
                      'Adjust practice tempo',
                      'Dostosuj tempo ćwiczenia',
                    ),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => setState(
                        () => _showTempoControls = !_showTempoControls,
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: (_showTempoControls || _bpmDelta != 0)
                              ? colorScheme.secondaryContainer
                              : colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          tempoLabel,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: (_showTempoControls || _bpmDelta != 0)
                                ? colorScheme.onSecondaryContainer
                                : colorScheme.onSurfaceVariant,
                            fontWeight: _bpmDelta != 0 ? FontWeight.w600 : null,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
                IconButton(
                  tooltip: _isMuted
                      ? s.t('Unmute strumming', 'Włącz dźwięk bicia')
                      : s.t(
                          'Mute strumming (visual only)',
                          'Wycisz bicie (tylko wizualnie)',
                        ),
                  visualDensity: VisualDensity.compact,
                  icon: Icon(
                    _isMuted
                        ? Icons.volume_off_outlined
                        : Icons.volume_up_outlined,
                    size: 18,
                    color: _isMuted
                        ? colorScheme.outline
                        : colorScheme.onSurfaceVariant,
                  ),
                  onPressed: () => setState(() => _isMuted = !_isMuted),
                ),
                IconButton(
                  tooltip: _isExpanded
                      ? s.t('Collapse strumming', 'Zwiń bicie')
                      : s.t('Expand strumming', 'Rozwiń bicie'),
                  visualDensity: VisualDensity.compact,
                  icon: Icon(
                    _isExpanded ? Icons.expand_less : Icons.expand_more,
                    size: 18,
                  ),
                  onPressed: () => setState(() => _isExpanded = !_isExpanded),
                ),
              ],
            ),
            if (_isExpanded && _showTempoControls)
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 2, 8, 4),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      s.t('Practice tempo:', 'Tempo ćwiczenia:'),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    ActionChip(
                      visualDensity: VisualDensity.compact,
                      label: const Text('-5'),
                      onPressed: _effectiveBpm > 30
                          ? () => _setBpmDelta(_bpmDelta - 5)
                          : null,
                    ),
                    ChoiceChip(
                      visualDensity: VisualDensity.compact,
                      label: const Text('0.75×'),
                      selected: is75Active,
                      onSelected: (_) =>
                          _setBpmDelta(bpm75 - widget.pattern.tempoBpm),
                    ),
                    ChoiceChip(
                      visualDensity: VisualDensity.compact,
                      label: const Text('1.0×'),
                      selected: _bpmDelta == 0,
                      onSelected: (_) => _setBpmDelta(0),
                    ),
                    ActionChip(
                      visualDensity: VisualDensity.compact,
                      label: const Text('+5'),
                      onPressed: _effectiveBpm < 240
                          ? () => _setBpmDelta(_bpmDelta + 5)
                          : null,
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    ),
    );
  }
}

class _BeatPill extends StatelessWidget {
  const _BeatPill({
    required this.step,
    required this.isActive,
  });

  final StrumStep step;
  final bool isActive;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isBeatOne = step.index == 0;
    final isRest = step.stroke == StrumStroke.rest;

    final bg = isActive
        ? colorScheme.primary
        : (isRest
              ? Colors.transparent
              : (isBeatOne
                    ? colorScheme.primaryContainer
                    : colorScheme.surfaceContainerHighest));
    final fg = isActive
        ? colorScheme.onPrimary
        : (isRest
              ? colorScheme.outline
              : (isBeatOne
                    ? colorScheme.onPrimaryContainer
                    : colorScheme.onSurface));

    final iconSize = isBeatOne ? 15.0 : 14.0;
    final Widget glyph = switch (step.stroke) {
      StrumStroke.down => Icon(
        Icons.arrow_downward_rounded,
        size: iconSize,
        color: fg,
      ),
      StrumStroke.up => Icon(
        Icons.arrow_upward_rounded,
        size: iconSize,
        color: fg,
      ),
      StrumStroke.mute => Icon(
        Icons.close_rounded,
        size: iconSize - 1,
        color: fg,
      ),
      StrumStroke.rest => Container(
        width: 4,
        height: 4,
        margin: const EdgeInsets.symmetric(horizontal: 2, vertical: 5),
        decoration: BoxDecoration(color: fg, shape: BoxShape.circle),
      ),
    };

    return Semantics(
      label: step.stroke.arrow,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 70),
        margin: const EdgeInsets.only(right: 2),
        padding: EdgeInsets.symmetric(
          horizontal: isRest ? 2 : 4,
          vertical: 3,
        ),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(6),
          border: isBeatOne && !isActive && !isRest
              ? Border.all(
                  color: colorScheme.primary.withValues(alpha: 0.55),
                  width: 1,
                )
              : null,
        ),
        child: glyph,
      ),
    );
  }
}
