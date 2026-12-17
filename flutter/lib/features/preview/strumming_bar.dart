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
  int _activeStepIndex = -1;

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
    _timer = Timer.periodic(widget.pattern.stepDuration, (_) {
      if (!mounted || !_isPlaying) return;
      final next = (_activeStepIndex + 1) % widget.pattern.steps.length;
      setState(() => _activeStepIndex = next);
      _playCurrentStep(next);
    });
  }

  void _playCurrentStep(int idx) {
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

    return Material(
      color: colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Row(
          children: [
            IconButton(
              tooltip: _isPlaying
                  ? s.t('Stop strumming', 'Zatrzymaj bicie')
                  : s.t('Play strumming', 'Odtwórz bicie'),
              visualDensity: VisualDensity.compact,
              icon: Icon(
                _isPlaying ? Icons.stop_circle_outlined : Icons.play_circle_outline,
                color: _isPlaying ? colorScheme.primary : colorScheme.onSurface,
              ),
              onPressed: _togglePlay,
            ),
            if (!_isExpanded)
              Expanded(
                child: Text(
                  s.t(
                    'Strumming · ${widget.pattern.raw} (${widget.pattern.tempoBpm} BPM)',
                    'Bicie · ${widget.pattern.raw} (${widget.pattern.tempoBpm} BPM)',
                  ),
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              )
            else
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.only(right: 6),
                  child: Row(
                    children: [
                      for (var i = 0; i < widget.pattern.steps.length; i++)
                        _BeatPill(
                          step: widget.pattern.steps[i],
                          isActive: _isPlaying && i == _activeStepIndex,
                        ),
                      const SizedBox(width: 6),
                      Text(
                        '${widget.pattern.tempoBpm} BPM'
                        '${widget.pattern.metre != null && widget.pattern.metre!.isNotEmpty ? ' · ${widget.pattern.metre}' : ''}',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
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
    final bg = isActive
        ? colorScheme.primary
        : (step.stroke == StrumStroke.rest
              ? Colors.transparent
              : colorScheme.surfaceContainerHighest);
    final fg = isActive
        ? colorScheme.onPrimary
        : (step.stroke == StrumStroke.rest
              ? colorScheme.outline
              : colorScheme.onSurface);

    return AnimatedContainer(
      duration: const Duration(milliseconds: 70),
      margin: const EdgeInsets.only(right: 3),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        step.stroke.symbol,
        style: TextStyle(
          fontFamily: 'RobotoMono',
          fontSize: 12,
          fontWeight: step.accented || isActive ? FontWeight.bold : FontWeight.w500,
          color: fg,
        ),
      ),
    );
  }
}
