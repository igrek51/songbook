import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

/// 5-state eye-focus autoscroll machine ported from Android v1 `AutoscrollService`.
enum AutoscrollPhase {
  off,
  waiting,
  scrolling,
  ending,
  nextSongCountdown,
}

/// Abstract viewport metrics & scroll hook so [AutoscrollController] stays
/// testable without a mounted widget tree.
abstract interface class AutoscrollViewport {
  double get scrollPx;
  double get viewportHeightPx;
  double get lineHeightPx;
  double get totalLines;
  bool get canScrollDown;
  double get visibleLinesAtEnd;

  /// Scroll down by [lines]. Returns `true` if the viewport moved, or `false`
  /// if it has already reached the bottom.
  bool scrollByLines(double lines);
}

@immutable
class AutoscrollSnapshot {
  const AutoscrollSnapshot({
    this.phase = AutoscrollPhase.off,
    this.speed = 0.200,
    this.eyeFocusLines = 0.0,
    this.remainingWaitSeconds = 0,
    this.remainingNextSongSeconds = 0,
  });

  final AutoscrollPhase phase;
  final double speed;
  final double eyeFocusLines;
  final int remainingWaitSeconds;
  final int remainingNextSongSeconds;

  bool get isRunning => phase != AutoscrollPhase.off;
  bool get isWaiting => phase == AutoscrollPhase.waiting;

  AutoscrollSnapshot copyWith({
    AutoscrollPhase? phase,
    double? speed,
    double? eyeFocusLines,
    int? remainingWaitSeconds,
    int? remainingNextSongSeconds,
  }) {
    return AutoscrollSnapshot(
      phase: phase ?? this.phase,
      speed: speed ?? this.speed,
      eyeFocusLines: eyeFocusLines ?? this.eyeFocusLines,
      remainingWaitSeconds: remainingWaitSeconds ?? this.remainingWaitSeconds,
      remainingNextSongSeconds:
          remainingNextSongSeconds ?? this.remainingNextSongSeconds,
    );
  }
}

class AutoscrollController extends ChangeNotifier {
  AutoscrollController({
    required this.viewport,
    double initialSpeed = 0.200,
    this.autoSpeedAdjustment = true,
    this.volumeKeysSpeedControl = true,
    this.forwardNextSong = false,
    this.hasNextSong,
    this.onAdvanceNextSong,
    this.onSpeedChanged,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now,
       _snapshot = AutoscrollSnapshot(
         speed: initialSpeed.clamp(minSpeed, maxSpeed),
       );

  static const double minSpeed = 0.001; // lines / s
  static const double maxSpeed = 1.000; // lines / s
  static const double startNoWaitingMinScroll = 0.9; // lines
  static const double adjustmentSpeedScale = 0.001; // (lines/s) / scrolled line
  static const double adjustmentMaxSpeedChange = 0.03;
  static const Duration tickInterval = Duration(milliseconds: 60);
  static const double volumeBtnsSpeedStep = 0.020;
  static const int minNextSongMs = 3000;
  static const double waitingTimeAdjustModifier = 0.4;

  final AutoscrollViewport viewport;
  bool autoSpeedAdjustment;
  bool volumeKeysSpeedControl;
  bool forwardNextSong;

  final bool Function()? hasNextSong;
  final VoidCallback? onAdvanceNextSong;
  final ValueChanged<double>? onSpeedChanged;
  final DateTime Function() _clock;

  AutoscrollSnapshot _snapshot;
  Timer? _timer;
  DateTime _lastTickAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _nextSongAt = DateTime.fromMillisecondsSinceEpoch(0);

  AutoscrollSnapshot get snapshot => _snapshot;
  AutoscrollPhase get phase => _snapshot.phase;
  double get speed => _snapshot.speed;
  double get eyeFocusLines => _snapshot.eyeFocusLines;
  bool get isRunning => _snapshot.isRunning;

  void setSpeed(double nextSpeed, {bool notifyPersistence = true}) {
    final clamped = nextSpeed.clamp(minSpeed, maxSpeed);
    if ((clamped - _snapshot.speed).abs() < 1e-6) return;
    _snapshot = _snapshot.copyWith(speed: clamped);
    if (notifyPersistence) {
      onSpeedChanged?.call(clamped);
    }
    notifyListeners();
  }

  void addSpeed(double delta) => setSpeed(_snapshot.speed + delta);

  void toggle() {
    if (isRunning) {
      stop();
    } else {
      start();
    }
  }

  /// Maximum initial waiting time (in seconds) at `eyeFocusLines == 0.0`.
  int get maxWaitSeconds => _remainingWaitSeconds(0.0);

  void start({bool? forceWaiting}) {
    if (isRunning) {
      stop();
    }
    final lineHeight = viewport.lineHeightPx;
    if (lineHeight <= 0) return;

    if (!viewport.canScrollDown) {
      if (_canCountdownToNextSong()) {
        _startNextSongCountdown();
      }
      return;
    }

    final scrolledLines = viewport.scrollPx / lineHeight;
    final withWaiting =
        forceWaiting ?? (scrolledLines <= startNoWaitingMinScroll);

    _lastTickAt = _clock();
    if (withWaiting) {
      final waitS = _remainingWaitSeconds(0.0);
      _snapshot = _snapshot.copyWith(
        phase: AutoscrollPhase.waiting,
        eyeFocusLines: 0.0,
        remainingWaitSeconds: waitS,
      );
    } else {
      final eyePx = viewport.scrollPx + viewport.viewportHeightPx / 2.0;
      _snapshot = _snapshot.copyWith(
        phase: AutoscrollPhase.scrolling,
        eyeFocusLines: eyePx / lineHeight,
        remainingWaitSeconds: 0,
      );
    }

    _scheduleTick(tickInterval);
    notifyListeners();
  }

  void skipInitialPause() {
    if (_snapshot.phase != AutoscrollPhase.waiting) return;
    final lineHeight = viewport.lineHeightPx;
    final eyeLines = lineHeight > 0
        ? (viewport.scrollPx + viewport.viewportHeightPx / 2.0) / lineHeight
        : 0.0;
    _snapshot = _snapshot.copyWith(
      phase: AutoscrollPhase.scrolling,
      eyeFocusLines: eyeLines,
      remainingWaitSeconds: 0,
    );
    _lastTickAt = _clock();
    _scheduleTick(tickInterval);
    notifyListeners();
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    if (_snapshot.phase == AutoscrollPhase.off &&
        _snapshot.eyeFocusLines == 0.0) {
      return;
    }
    _snapshot = _snapshot.copyWith(
      phase: AutoscrollPhase.off,
      eyeFocusLines: 0.0,
      remainingWaitSeconds: 0,
      remainingNextSongSeconds: 0,
    );
    notifyListeners();
  }

  /// Called when the user manually scrolls the canvas by [deltaLines]
  /// (`> 0` scrolling down / forward, `< 0` scrolling up / backward).
  void onManualScroll(double deltaLines) {
    if (deltaLines == 0 || !isRunning) return;

    switch (_snapshot.phase) {
      case AutoscrollPhase.waiting:
        if (deltaLines > 0) {
          skipInitialPause();
        } else {
          final halfLines = _halfScreenLines();
          final rawNextEye =
              _snapshot.eyeFocusLines + deltaLines * waitingTimeAdjustModifier;
          final nextEye = halfLines > 0
              ? rawNextEye.clamp(0.0, halfLines)
              : math.max(0.0, rawNextEye);
          _snapshot = _snapshot.copyWith(
            eyeFocusLines: nextEye,
            remainingWaitSeconds: _remainingWaitSeconds(nextEye),
          );
          notifyListeners();
        }

      case AutoscrollPhase.scrolling:
        if (deltaLines > 0) {
          if (autoSpeedAdjustment) {
            final delta = math.min(
              deltaLines * adjustmentSpeedScale,
              adjustmentMaxSpeedChange,
            );
            addSpeed(delta);
          }
        } else {
          if (viewport.scrollPx <= 0.5) {
            final halfLines = _halfScreenLines();
            final baseEye = halfLines > 0
                ? _snapshot.eyeFocusLines.clamp(0.0, halfLines)
                : _snapshot.eyeFocusLines;
            final rawNextEye = baseEye + deltaLines * waitingTimeAdjustModifier;
            final nextEye = halfLines > 0
                ? rawNextEye.clamp(0.0, halfLines)
                : math.max(0.0, rawNextEye);
            _lastTickAt = _clock();
            _snapshot = _snapshot.copyWith(
              phase: AutoscrollPhase.waiting,
              eyeFocusLines: nextEye,
              remainingWaitSeconds: _remainingWaitSeconds(nextEye),
            );
            notifyListeners();
          } else if (autoSpeedAdjustment) {
            final delta = -math.min(
              -deltaLines * adjustmentSpeedScale,
              adjustmentMaxSpeedChange,
            );
            addSpeed(delta);
          }
        }

      case AutoscrollPhase.ending:
        stop();

      case AutoscrollPhase.nextSongCountdown:
        if (deltaLines < 0) {
          stop();
        }

      case AutoscrollPhase.off:
        break;
    }
  }

  bool onVolumeUp() {
    if (!volumeKeysSpeedControl) return false;
    switch (_snapshot.phase) {
      case AutoscrollPhase.off:
        start();
      case AutoscrollPhase.waiting:
        skipInitialPause();
      case AutoscrollPhase.scrolling:
      case AutoscrollPhase.ending:
        addSpeed(volumeBtnsSpeedStep);
      case AutoscrollPhase.nextSongCountdown:
        break;
    }
    return true;
  }

  bool onVolumeDown() {
    if (!volumeKeysSpeedControl) return false;
    switch (_snapshot.phase) {
      case AutoscrollPhase.off:
        break;
      case AutoscrollPhase.waiting:
      case AutoscrollPhase.nextSongCountdown:
        stop();
      case AutoscrollPhase.scrolling:
      case AutoscrollPhase.ending:
        addSpeed(-volumeBtnsSpeedStep);
    }
    return true;
  }

  void _scheduleTick(Duration delay) {
    _timer?.cancel();
    _timer = Timer(delay, _onTick);
  }

  void _onTick() {
    if (!isRunning) return;

    final now = _clock();
    final elapsedMs = now.difference(_lastTickAt).inMilliseconds;
    final elapsedS = (elapsedMs > 0 ? elapsedMs : tickInterval.inMilliseconds) /
        1000.0;
    final clampedElapsedS = elapsedS.clamp(0.0, 0.25);
    _lastTickAt = now;

    switch (_snapshot.phase) {
      case AutoscrollPhase.waiting:
        final nextEye = _snapshot.eyeFocusLines + elapsedS * _snapshot.speed;
        final remS = _remainingWaitSecondsRaw(nextEye);
        if (remS <= 0) {
          final lineHeight = viewport.lineHeightPx;
          final eyeLines = lineHeight > 0
              ? (math.max(0.0, viewport.scrollPx) +
                        viewport.viewportHeightPx / 2.0) /
                    lineHeight
              : nextEye;
          _snapshot = _snapshot.copyWith(
            phase: AutoscrollPhase.scrolling,
            eyeFocusLines: eyeLines,
            remainingWaitSeconds: 0,
          );
          _scheduleTick(tickInterval);
        } else {
          _snapshot = _snapshot.copyWith(
            eyeFocusLines: nextEye,
            remainingWaitSeconds: ((remS * 1000 + 500) ~/ 1000),
          );
          _scheduleTick(tickInterval);
        }
        notifyListeners();

      case AutoscrollPhase.scrolling:
        final linesDelta = _snapshot.speed * clampedElapsedS;
        viewport.scrollByLines(linesDelta);
        final lineHeight = viewport.lineHeightPx;
        final eyeLines = lineHeight > 0
            ? (viewport.scrollPx + viewport.viewportHeightPx / 2.0) / lineHeight
            : _snapshot.eyeFocusLines;
        if (!viewport.canScrollDown) {
          _snapshot = _snapshot.copyWith(
            phase: AutoscrollPhase.ending,
            eyeFocusLines: eyeLines,
          );
        } else {
          _snapshot = _snapshot.copyWith(eyeFocusLines: eyeLines);
        }
        _scheduleTick(tickInterval);
        notifyListeners();

      case AutoscrollPhase.ending:
        final delta = _snapshot.speed * clampedElapsedS;
        final nextEye = _snapshot.eyeFocusLines + delta;
        if (nextEye <= viewport.totalLines) {
          _snapshot = _snapshot.copyWith(eyeFocusLines: nextEye);
          _scheduleTick(tickInterval);
          notifyListeners();
        } else {
          if (_canCountdownToNextSong()) {
            _startNextSongCountdown();
          } else {
            stop();
          }
        }

      case AutoscrollPhase.nextSongCountdown:
        final remainingMs = _nextSongAt.difference(now).inMilliseconds;
        if (remainingMs <= 0) {
          final shouldAdvance = _canCountdownToNextSong();
          stop();
          if (shouldAdvance) {
            onAdvanceNextSong?.call();
          }
        } else {
          _snapshot = _snapshot.copyWith(
            remainingNextSongSeconds: ((remainingMs + 500) ~/ 1000),
          );
          _scheduleTick(
            Duration(milliseconds: math.min(remainingMs, 1000)),
          );
          notifyListeners();
        }

      case AutoscrollPhase.off:
        break;
    }
  }

  bool _canCountdownToNextSong() {
    return forwardNextSong && (hasNextSong?.call() ?? false);
  }

  void _startNextSongCountdown() {
    final visibleEnd = viewport.visibleLinesAtEnd;
    final visibleMs = (visibleEnd / _snapshot.speed) * 1000.0;
    var waitMs = (viewport.scrollPx <= 0 ? visibleMs : visibleMs * 0.5).round();
    if (waitMs < minNextSongMs) waitMs = minNextSongMs;

    final now = _clock();
    _lastTickAt = now;
    _nextSongAt = now.add(Duration(milliseconds: waitMs));
    _snapshot = _snapshot.copyWith(
      phase: AutoscrollPhase.nextSongCountdown,
      remainingNextSongSeconds: ((waitMs + 500) ~/ 1000),
    );
    _scheduleTick(Duration(milliseconds: math.min(waitMs, 1000)));
    notifyListeners();
  }

  double _halfScreenLines() {
    final lineHeight = viewport.lineHeightPx;
    if (lineHeight <= 0) return 0;
    return (viewport.viewportHeightPx / 2.0) / lineHeight;
  }

  double _remainingWaitSecondsRaw(double eyeLines) {
    final halfScreenLines = _halfScreenLines();
    if (halfScreenLines <= 0) return 0;
    return (halfScreenLines - eyeLines) / _snapshot.speed;
  }

  int _remainingWaitSeconds(double eyeLines) {
    final raw = _remainingWaitSecondsRaw(eyeLines);
    if (raw <= 0) return 0;
    return ((raw * 1000) + 500) ~/ 1000;
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
