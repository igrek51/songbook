import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../core/logging/app_log_buffer.dart';
import '../../core/models/enums.dart';
import '../../core/tuner/guitar_tuner_engine.dart';
import '../../l10n/app_strings.dart';
import '../../platform/microphone_stream.dart';
import '../../platform/platform_bridge.dart';
import '../catalog/library_controller.dart';
import '../settings/app_rating_sheet.dart';

const int _kTunerWindowSize = 4096;
const double _kPlotMaxCents = 50.0;
const int _kHistoryWindowMs = 3600;

class _PitchPlotSample {
  const _PitchPlotSample({
    required this.timestampMs,
    required this.midiFloat,
    required this.targetMidi,
    required this.isInTune,
  });

  final int timestampMs;

  /// Continuous logarithmic frequency coordinate in MIDI semitones
  /// (`69.0` = A4 = 440 Hz; `0.01` = 1 cent), or `null` for a silence gap.
  final double? midiFloat;
  final int targetMidi;
  final bool isInTune;
}

/// Real-time chromatic tuner supporting all 12 pitch classes and automatic
/// octave detection for any instrument, formatted with the user's current
/// [ChordsNotation], with a continuous logarithmic-frequency scrolling graph.
class TunerScreen extends ConsumerStatefulWidget {
  const TunerScreen({super.key});

  @override
  ConsumerState<TunerScreen> createState() => _TunerScreenState();
}

class _TunerScreenState extends ConsumerState<TunerScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final GuitarTunerTracker _tracker = GuitarTunerTracker(
    detector: GuitarPitchDetector(windowSize: _kTunerWindowSize),
  );
  final TunerAudioRingBuffer _ringBuffer = TunerAudioRingBuffer(
    windowSize: _kTunerWindowSize,
  );
  final List<_PitchPlotSample> _history = <_PitchPlotSample>[];

  late final AnimationController _scrollController;
  double _viewCenterMidi = 69.0; // Default resting center at A4 (440 Hz)
  double _scrollFromMidi = 69.0;
  double _scrollToMidi = 69.0;
  bool _hasInitialLock = false;
  int? _lastLockedMidi;

  StreamSubscription<MicrophoneAudioChunk>? _chunkSub;
  late final MicrophoneStream _micStream;
  late final PlatformBridge _platformBridge;

  bool _isListening = false;
  bool _isStarting = false;
  bool _lifecyclePaused = false;
  bool _resumeMicOnForeground = false;
  bool _recordedTunerMilestone = false;
  bool _loggedFirstChunk = false;
  int _startAttemptId = 0;
  MicrophoneStartStatus? _errorStatus;
  String? _errorDetail;

  TunerReading? _latestReading;
  double _inputLevel = 0.0;
  int _latestTickMs = 0;
  int _lastPitchTickMs = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scrollController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    )..addListener(_onScrollTick);
    _micStream = ref.read(microphoneStreamProvider);
    _platformBridge = ref.read(platformBridgeProvider);
    unawaited(_platformBridge.setWakeLock(true));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(_startListening());
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Release Android AudioRecord when backgrounded so Android 14+ does not
    // silence the recording session or invalidate the AudioFlinger port, then
    // cleanly restart when returning to the foreground.
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _lifecyclePaused = true;
      if (_isListening || _isStarting) {
        _resumeMicOnForeground = true;
        unawaited(_stopListening());
      }
    } else if (state == AppLifecycleState.resumed) {
      _lifecyclePaused = false;
      if (_resumeMicOnForeground && !_isListening && !_isStarting) {
        _resumeMicOnForeground = false;
        unawaited(_startListening());
      }
    }
  }

  @override
  void dispose() {
    _startAttemptId++;
    WidgetsBinding.instance.removeObserver(this);
    _scrollController.removeListener(_onScrollTick);
    _scrollController.dispose();
    unawaited(_chunkSub?.cancel());
    _chunkSub = null;
    unawaited(_micStream.stop());
    unawaited(_platformBridge.setWakeLock(false));
    super.dispose();
  }

  void _onScrollTick() {
    final t = Curves.easeInOutCubic.transform(_scrollController.value);
    setState(() {
      _viewCenterMidi = _scrollFromMidi + (_scrollToMidi - _scrollFromMidi) * t;
    });
  }

  void _animateCameraToMidi(int targetMidi) {
    if (!_hasInitialLock) {
      _hasInitialLock = true;
      _lastLockedMidi = targetMidi;
      _viewCenterMidi = targetMidi.toDouble();
      _scrollFromMidi = _viewCenterMidi;
      _scrollToMidi = _viewCenterMidi;
      return;
    }
    if (_lastLockedMidi == targetMidi) return;

    _lastLockedMidi = targetMidi;
    _scrollFromMidi = _viewCenterMidi;
    _scrollToMidi = targetMidi.toDouble();
    final semitones = (_scrollToMidi - _scrollFromMidi).abs();
    final durationMs = (380 + (semitones * 42).round()).clamp(420, 820);
    _scrollController.duration = Duration(milliseconds: durationMs);
    unawaited(_scrollController.forward(from: 0.0));
  }

  /// Smooth `[0, 1]` visibility factor for chromatic note names drawn along
  /// the Y-axis while scrolling between notes (eases in quickly, holds through
  /// the glide, and softly fades back to the cent scale on arrival).
  double _scrollNoteLabelOpacity() {
    if (!_scrollController.isAnimating) return 0.0;
    final v = _scrollController.value;
    if (v < 0.12) return (v / 0.12).clamp(0.0, 1.0);
    if (v > 0.82) return ((1.0 - v) / 0.18).clamp(0.0, 1.0);
    return 1.0;
  }

  Future<void> _startListening() async {
    if (_isStarting) return;
    final attempt = ++_startAttemptId;
    _loggedFirstChunk = false;
    setState(() {
      _isStarting = true;
      _errorStatus = null;
      _errorDetail = null;
    });

    final mic = _micStream;
    _ringBuffer.reset();
    _tracker.reset();

    try {
      final res = await mic.start(windowSize: _kTunerWindowSize);
      if (!mounted || attempt != _startAttemptId) {
        if (res.isStarted && _lifecyclePaused) {
          unawaited(mic.stop());
        }
        return;
      }
      if (_lifecyclePaused) {
        if (res.isStarted) {
          unawaited(mic.stop());
        }
        setState(() {
          _isListening = false;
          _isStarting = false;
          _resumeMicOnForeground = true;
        });
        return;
      }
      if (res.isStarted) {
        final prevSub = _chunkSub;
        _chunkSub = mic.chunks.listen(_onAudioChunk);
        if (prevSub != null) {
          unawaited(prevSub.cancel());
        }
        setState(() {
          _isListening = true;
          _isStarting = false;
          _errorStatus = null;
          _errorDetail = null;
        });
      } else {
        AppLogBuffer.instance.log(
          'Tuner: microphone start failed (${res.status.name}) ${res.message ?? ''}',
          level: 'WARN',
        );
        setState(() {
          _isListening = false;
          _isStarting = false;
          _errorStatus = res.status;
          _errorDetail = res.message;
        });
      }
    } catch (e) {
      if (!mounted || attempt != _startAttemptId) return;
      AppLogBuffer.instance.error('Tuner: microphone start threw: $e');
      setState(() {
        _isListening = false;
        _isStarting = false;
        _errorStatus = MicrophoneStartStatus.error;
        _errorDetail = e.toString();
      });
    }
  }

  Future<void> _stopListening() async {
    final stopAttempt = ++_startAttemptId;
    _isListening = false;
    _isStarting = false;
    final sub = _chunkSub;
    _chunkSub = null;
    if (sub != null) {
      unawaited(sub.cancel());
    }
    await _micStream.stop();
    if (!mounted || stopAttempt != _startAttemptId) return;
    _ringBuffer.reset();
    _tracker.reset();
    _scrollController.stop();
    setState(() {
      _isListening = false;
      _isStarting = false;
      _latestReading = null;
      _inputLevel = 0.0;
    });
    if (_resumeMicOnForeground && !_lifecyclePaused) {
      _resumeMicOnForeground = false;
      unawaited(_startListening());
    }
  }

  void _onAudioChunk(MicrophoneAudioChunk chunk) {
    if (!mounted || !_isListening) return;

    // Empty heartbeat chunk emitted while Web AudioContext is suspended so the
    // UI promptly reflects the tap-to-activate state.
    if (chunk.samples.isEmpty) {
      setState(() {
        _inputLevel = 0.0;
      });
      return;
    }

    final window = chunk.isFullWindow
        ? chunk.samples
        : _ringBuffer.push(chunk.samples);

    // Responsive dBFS RMS meter even while ring buffer warms up.
    var sum = 0.0;
    final step = math.max(1, chunk.samples.length ~/ 256);
    var count = 0;
    for (var i = 0; i < chunk.samples.length; i += step) {
      sum += chunk.samples[i];
      count++;
    }
    final mean = count > 0 ? sum / count : 0.0;
    var sumSq = 0.0;
    for (var i = 0; i < chunk.samples.length; i += step) {
      final v = chunk.samples[i] - mean;
      sumSq += v * v;
    }
    final rms = count > 0 ? math.sqrt(sumSq / count) : 0.0;
    if (!_loggedFirstChunk) {
      _loggedFirstChunk = true;
      AppLogBuffer.instance.log(
        'Tuner: first PCM chunk len=${chunk.samples.length}, sr=${chunk.sampleRate}, rms=${rms.toStringAsFixed(5)}',
      );
    }
    final targetLevel = rmsToMeterLevel(rms);

    final now = DateTime.now();
    final nowMs = now.millisecondsSinceEpoch;
    _latestTickMs = nowMs;

    TunerReading? reading;
    if (window != null && window.length >= _kTunerWindowSize) {
      try {
        reading = _tracker.processWindow(window, chunk.sampleRate, now: now);
      } catch (_) {
        // Keep the VU input meter responsive even if a malformed audio frame arrives.
        reading = null;
      }
    }

    if (reading != null) {
      if (!_recordedTunerMilestone) {
        _recordedTunerMilestone = true;
        unawaited(
          ref
              .read(libraryControllerProvider.notifier)
              .recordRatingMilestone(RatingMilestones.tuner),
        );
      }
      _lastPitchTickMs = nowMs;
      _animateCameraToMidi(reading.targetNote.midiNote);
      final midiFloat =
          reading.targetNote.midiNote + (reading.smoothedCents / 100.0);
      _history.add(
        _PitchPlotSample(
          timestampMs: nowMs,
          midiFloat: midiFloat,
          targetMidi: reading.targetNote.midiNote,
          isInTune: reading.isInTune,
        ),
      );
    } else {
      // Append a gap marker only after a genuine pause (>= 120 ms) so isolated
      // missed frames or brief transient rejections keep the trail continuous.
      if (_history.isNotEmpty &&
          _history.last.midiFloat != null &&
          nowMs - _lastPitchTickMs >= 120) {
        _history.add(
          _PitchPlotSample(
            timestampMs: nowMs,
            midiFloat: null,
            targetMidi: _tracker.activeNote?.midiNote ?? -1,
            isInTune: false,
          ),
        );
      }
    }

    // Prune history older than the visible plot window.
    final cutoffMs = nowMs - _kHistoryWindowMs - 300;
    while (_history.isNotEmpty && _history.first.timestampMs < cutoffMs) {
      _history.removeAt(0);
    }

    // Hold last reading across brief decay dips and the 0.5 s note-switch
    // confirmation window so the display transitions cleanly without blinking.
    final effectiveReading =
        reading ??
        ((_latestReading != null && nowMs - _lastPitchTickMs < 750)
            ? _latestReading
            : null);

    // Fast attack, smooth release on VU loudness bar.
    final alpha = targetLevel > _inputLevel ? 0.65 : 0.30;
    setState(() {
      _inputLevel = _inputLevel + alpha * (targetLevel - _inputLevel);
      _latestReading = effectiveReading;
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final settings = ref.watch(
      libraryControllerProvider.select((st) => st.settings),
    );
    final reading = _latestReading;

    return Scaffold(
      appBar: AppBar(
        leading: Navigator.of(context).canPop()
            ? null
            : IconButton(
                tooltip: s.t('Back to Songbook', 'Wróć do Songbook'),
                icon: const Icon(Icons.home_outlined),
                onPressed: () => context.go(AppRoutes.top),
              ),
        title: Text(s.drawerTuner),
        actions: [
          IconButton(
            key: const ValueKey<String>('tuner_mic_toggle'),
            tooltip: _isListening
                ? s.t('Pause microphone', 'Wstrzymaj mikrofon')
                : s.t('Start microphone', 'Włącz mikrofon'),
            icon: Icon(_isListening ? Icons.mic : Icons.mic_off_outlined),
            onPressed: _isStarting
                ? null
                : () {
                    if (_isListening) {
                      _resumeMicOnForeground = false;
                      unawaited(_stopListening());
                    } else {
                      unawaited(_startListening());
                    }
                  },
          ),
        ],
      ),
      body: (_errorStatus != null && !_isListening)
          ? Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: _buildErrorCard(context, s),
                ),
              ),
            )
          : SafeArea(
              top: false,
              child: Listener(
                behavior: HitTestBehavior.translucent,
                onPointerDown: (_) {
                  if (_micStream.isAudioSuspended) {
                    unawaited(_micStream.resumeAudio());
                  }
                },
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: _buildPlotSection(
                    context,
                    s: s,
                    notation: settings.chordsNotation,
                    forceSharps: settings.forceSharpNotes,
                    reading: reading,
                  ),
                ),
              ),
            ),
    );
  }

  Widget _buildErrorCard(BuildContext context, AppStrings s) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDenied = _errorStatus == MicrophoneStartStatus.permissionDenied;
    final isUnsupported = _errorStatus == MicrophoneStartStatus.unsupported;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              isDenied ? Icons.mic_off_outlined : Icons.warning_amber_rounded,
              size: 48,
              color: colorScheme.error,
            ),
            const SizedBox(height: 12),
            Text(
              isDenied
                  ? s.t(
                      'Microphone permission required',
                      'Wymagany dostęp do mikrofonu',
                    )
                  : isUnsupported
                  ? s.t('Microphone unavailable', 'Mikrofon niedostępny')
                  : s.t(
                      'Could not start microphone',
                      'Nie udało się uruchomić mikrofonu',
                    ),
              style: theme.textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              isDenied
                  ? s.t(
                      'Allow microphone access to listen to your instrument in real time.',
                      'Zezwól na dostęp do mikrofonu, aby stroić instrument w czasie rzeczywistym.',
                    )
                  : (_errorDetail ??
                        s.t(
                          'Connect a microphone or check browser permissions, then try again.',
                          'Podłącz mikrofon lub sprawdź uprawnienia przeglądarki i spróbuj ponownie.',
                        )),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => unawaited(_startListening()),
              icon: const Icon(Icons.mic),
              label: Text(
                s.t('Enable microphone', 'Włącz mikrofon'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPlotSection(
    BuildContext context, {
    required AppStrings s,
    required ChordsNotation notation,
    required bool forceSharps,
    required TunerReading? reading,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final cents = reading?.smoothedCents;
    final isInTune = reading?.isInTune ?? false;
    final targetNote = reading?.targetNote;

    final isSuspended = _isListening && _micStream.isAudioSuspended;
    final Color statusColor;
    final String guidanceText;
    if (!_isListening) {
      statusColor = colorScheme.outline;
      guidanceText = _isStarting
          ? s.t('Starting microphone...', 'Uruchamianie mikrofonu...')
          : s.t('Microphone paused', 'Mikrofon wstrzymany');
    } else if (isSuspended) {
      statusColor = colorScheme.primary;
      guidanceText = s.t(
        'Tap anywhere to activate audio',
        'Dotknij ekranu, aby aktywować audio',
      );
    } else if (cents == null) {
      statusColor = colorScheme.onSurfaceVariant;
      guidanceText = s.t('Play any note', 'Zagraj dowolny dźwięk');
    } else if (isInTune) {
      statusColor = const Color(0xFF22C55E);
      guidanceText = s.t('In tune!', 'Nastrojony!');
    } else if (cents < 0) {
      statusColor = cents.abs() <= 15
          ? const Color(0xFFF59E0B)
          : const Color(0xFFEF4444);
      guidanceText = s.t('Too low · tighten', 'Za nisko · podciągnij');
    } else {
      statusColor = cents.abs() <= 15
          ? const Color(0xFFF59E0B)
          : const Color(0xFFEF4444);
      guidanceText = s.t('Too high · loosen', 'Za wysoko · poluzuj');
    }

    final noteLabel = targetNote != null
        ? targetNote.formatScientific(notation, forceSharps: forceSharps)
        : '--';
    final int? roundedCents = cents?.round();
    final centsLabel = roundedCents == null
        ? '--'
        : (roundedCents > 0 ? '+$roundedCents¢' : '$roundedCents¢');
    final liveFreqLabel = reading != null
        ? '${reading.frequencyHz.toStringAsFixed(1)} Hz'
        : '-- Hz';
    final targetFreqLabel = targetNote != null
        ? s.t(
            'Target ${targetNote.frequencyHz.toStringAsFixed(1)} Hz',
            'Cel ${targetNote.frequencyHz.toStringAsFixed(1)} Hz',
          )
        : s.t('Chromatic · A4 = 440 Hz', 'Chromatyczny · A4 = 440 Hz');

    final currentMidiFloat = targetNote != null && cents != null
        ? targetNote.midiNote + (cents / 100.0)
        : null;

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      color: isDark ? const Color(0xFF141820) : colorScheme.surfaceContainerLow,
      child: Column(
        children: [
          // Hero chromatic note + Hz frequency readout header
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Row(
              children: [
                // Detected chromatic note + octave badge (e.g. A4, H3, F#2)
                Container(
                  width: 72,
                  height: 72,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isInTune
                        ? const Color(0xFF22C55E).withValues(alpha: 0.2)
                        : (reading != null
                              ? statusColor.withValues(alpha: 0.14)
                              : colorScheme.primaryContainer.withValues(
                                  alpha: 0.35,
                                )),
                    border: Border.all(
                      color: reading != null
                          ? statusColor
                          : colorScheme.outlineVariant,
                      width: 2.2,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      noteLabel,
                      key: const ValueKey<String>('tuner_active_note'),
                      style: theme.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        height: 1.0,
                        color: reading != null
                            ? (isInTune
                                  ? const Color(0xFF22C55E)
                                  : colorScheme.onSurface)
                            : colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        guidanceText,
                        key: const ValueKey<String>('tuner_guidance_text'),
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: statusColor,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Wrap(
                        spacing: 10,
                        runSpacing: 2,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            liveFreqLabel,
                            key: const ValueKey<String>('tuner_freq_text'),
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontFamily: 'RobotoMono',
                              fontWeight: FontWeight.w600,
                              color: colorScheme.onSurface,
                            ),
                          ),
                          Text(
                            targetFreqLabel,
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontFamily: 'RobotoMono',
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: statusColor.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Text(
                    centsLabel,
                    key: const ValueKey<String>('tuner_cents_badge'),
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontFamily: 'RobotoMono',
                      fontWeight: FontWeight.bold,
                      color: statusColor,
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Responsive logarithmic dBFS microphone loudness meter
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                key: const ValueKey<String>('tuner_level_bar'),
                value: _isListening ? _inputLevel : 0.0,
                minHeight: 5,
                backgroundColor: colorScheme.outlineVariant.withValues(
                  alpha: 0.25,
                ),
                valueColor: AlwaysStoppedAnimation<Color>(
                  isInTune ? const Color(0xFF22C55E) : colorScheme.primary,
                ),
              ),
            ),
          ),
          if (isSuspended)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
              child: FilledButton.tonalIcon(
                key: const ValueKey<String>('tuner_resume_audio_btn'),
                onPressed: () {
                  unawaited(
                    _micStream.resumeAudio().then((_) {
                      if (mounted) setState(() {});
                    }),
                  );
                },
                icon: const Icon(Icons.mic),
                label: Text(
                  s.t(
                    'Tap to activate microphone',
                    'Dotknij, aby aktywować mikrofon',
                  ),
                ),
              ),
            ),
          const SizedBox(height: 6),
          // Full-area continuous logarithmic-frequency scrolling pitch graph
          Expanded(
            child: CustomPaint(
              key: const ValueKey<String>('tuner_moving_plot'),
              painter: _TunerPitchPlotPainter(
                history: List<_PitchPlotSample>.of(_history),
                nowMs: _latestTickMs > 0
                    ? _latestTickMs
                    : DateTime.now().millisecondsSinceEpoch,
                viewCenterMidi: _viewCenterMidi,
                targetMidi: targetNote?.midiNote ?? _viewCenterMidi.round(),
                currentMidiFloat: currentMidiFloat,
                currentCents: cents,
                isInTune: isInTune,
                inTuneProgress: reading?.inTuneHoldProgress ?? 0.0,
                scrollLabelOpacity: _scrollNoteLabelOpacity(),
                notation: notation,
                forceSharps: forceSharps,
                isDark: isDark,
                gridColor: colorScheme.outlineVariant,
                labelColor: colorScheme.onSurfaceVariant,
                primaryColor: colorScheme.primary,
                surfaceColor: isDark
                    ? const Color(0xFF1E2430)
                    : colorScheme.surfaceContainerHighest,
              ),
              child: const SizedBox.expand(),
            ),
          ),
        ],
      ),
    );
  }
}

/// Continuous logarithmic-frequency scrolling pitch graph.
///
/// The Y-axis is linear in MIDI semitones (logarithmic in Hz) with a fixed
/// 1-semitone viewport span (`-50¢ .. +50¢` around [viewCenterMidi]).
/// When the active base note changes, [viewCenterMidi] smoothly animates up or
/// down through intermediate chromatic notes, drawing their formatted names
/// along the Y-axis while keeping the `-50¢..+50¢` scale and the green
/// perfect-pitch line always visible.
class _TunerPitchPlotPainter extends CustomPainter {
  const _TunerPitchPlotPainter({
    required this.history,
    required this.nowMs,
    required this.viewCenterMidi,
    required this.targetMidi,
    required this.currentMidiFloat,
    required this.currentCents,
    required this.isInTune,
    required this.inTuneProgress,
    required this.scrollLabelOpacity,
    required this.notation,
    required this.forceSharps,
    required this.isDark,
    required this.gridColor,
    required this.labelColor,
    required this.primaryColor,
    required this.surfaceColor,
  });

  final List<_PitchPlotSample> history;
  final int nowMs;
  final double viewCenterMidi;
  final int targetMidi;
  final double? currentMidiFloat;
  final double? currentCents;
  final bool isInTune;
  final double inTuneProgress;
  final double scrollLabelOpacity;
  final ChordsNotation notation;
  final bool forceSharps;
  final bool isDark;
  final Color gridColor;
  final Color labelColor;
  final Color primaryColor;
  final Color surfaceColor;

  static const Color _green = Color(0xFF22C55E);
  static const Color _amber = Color(0xFFF59E0B);
  static const Color _red = Color(0xFFEF4444);

  Color _colorForCents(double cents) {
    final abs = cents.abs();
    if (abs <= 5.0) return _green;
    if (abs <= 15.0) return _amber;
    return _red;
  }

  String _formatMidiNote(int midiNote) {
    final clamped = midiNote.clamp(12, 120);
    final pitchClass = ((clamped % 12) + 12) % 12;
    final octave = (clamped ~/ 12) - 1;
    final note = ChromaticNote(
      midiNote: clamped,
      pitchClass: pitchClass,
      octave: octave,
      frequencyHz: midiToFrequencyHz(clamped),
    );
    return note.formatScientific(notation, forceSharps: forceSharps);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 70 || size.height <= 40) return;

    const axisLeftWidth = 54.0;
    const padY = 24.0;
    const rightMargin = 8.0;
    const bubbleRightInset = 28.0;

    const plotLeft = axisLeftWidth;
    final plotRight = size.width - rightMargin;
    const plotTop = padY;
    final plotBottom = size.height - padY;
    final plotHeight = math.max(20.0, plotBottom - plotTop);
    final centerY = plotTop + plotHeight * 0.5;
    final bubbleX = math.max(plotLeft + 24.0, plotRight - bubbleRightInset);
    final trailWidth = math.max(20.0, bubbleX - plotLeft);

    // Linear in MIDI semitones == logarithmic in frequency.
    // Viewport height spans exactly 1.0 semitone (-50¢ .. +50¢).
    double yForMidi(double midi) {
      return centerY - (midi - viewCenterMidi) * plotHeight;
    }

    double yForCents(double cents) {
      final clamped = cents.clamp(-_kPlotMaxCents, _kPlotMaxCents);
      return centerY - (clamped / _kPlotMaxCents) * (plotHeight * 0.5);
    }

    // Clip scrolling frequency elements cleanly to the plot area.
    final scrollClipRect = Rect.fromLTRB(
      0,
      plotTop - 14,
      size.width,
      plotBottom + 14,
    );
    canvas.save();
    canvas.clipRect(scrollClipRect);

    // 1. Continuous logarithmic sub-semitone gridlines (every 25 cents in MIDI
    //    space) so the entire frequency ruler visibly glides during transitions.
    final minQuarter = ((viewCenterMidi - 0.65) * 4.0).floor();
    final maxQuarter = ((viewCenterMidi + 0.65) * 4.0).ceil();
    final minorGridPaint = Paint()
      ..color = gridColor.withValues(alpha: isDark ? 0.20 : 0.32)
      ..strokeWidth = 1.0;
    final halfStepGridPaint = Paint()
      ..color = gridColor.withValues(alpha: isDark ? 0.30 : 0.42)
      ..strokeWidth = 1.0;

    for (var q = minQuarter; q <= maxQuarter; q++) {
      final mod = ((q % 4) + 4) % 4;
      if (mod == 0) continue; // Integer semitones rendered in step 2.
      final midi = q * 0.25;
      final y = yForMidi(midi);
      if (y < plotTop - 2 || y > plotBottom + 2) continue;
      canvas.drawLine(
        Offset(plotLeft, y),
        Offset(plotRight, y),
        mod == 2 ? halfStepGridPaint : minorGridPaint,
      );
    }

    // 2. Integer chromatic notes inside the visible logarithmic window:
    //    draw perfect-pitch green corridor & line on the active target note,
    //    subtle divider lines on passing chromatic notes, and note name pills
    //    on the Y-axis while scrolling through notes.
    final minNoteMidi = math.max(12, (viewCenterMidi - 0.70).floor());
    final maxNoteMidi = math.min(120, (viewCenterMidi + 0.70).ceil());
    final tolHalfH = (5.0 / _kPlotMaxCents) * (plotHeight * 0.5);
    var targetLineVisible = false;

    for (var m = minNoteMidi; m <= maxNoteMidi; m++) {
      final y = yForMidi(m.toDouble());
      final isTarget = m == targetMidi;
      if (isTarget) {
        targetLineVisible = y >= plotTop - tolHalfH && y <= plotBottom + tolHalfH;
        // Green ±5¢ perfect-pitch tolerance corridor anchored to target note.
        canvas.drawRect(
          Rect.fromLTRB(plotLeft, y - tolHalfH, plotRight, y + tolHalfH),
          Paint()..color = _green.withValues(alpha: isInTune ? 0.20 : 0.10),
        );
        if (isInTune) {
          canvas.drawLine(
            Offset(plotLeft, y),
            Offset(plotRight, y),
            Paint()
              ..color = _green.withValues(alpha: 0.34)
              ..strokeWidth = 8.0,
          );
        }
        canvas.drawLine(
          Offset(plotLeft, y),
          Offset(plotRight, y),
          Paint()
            ..color = _green.withValues(alpha: isInTune ? 1.0 : 0.80)
            ..strokeWidth = isInTune ? 2.4 : 1.7,
        );
      } else {
        // Passing chromatic semitone line while scrolling across notes.
        canvas.drawLine(
          Offset(plotLeft, y),
          Offset(plotRight, y),
          Paint()
            ..color = primaryColor.withValues(
              alpha: (isDark ? 0.30 : 0.35) * math.max(0.35, scrollLabelOpacity),
            )
            ..strokeWidth = 1.2,
        );
      }

      // Draw scrolling chromatic note names along the Y-axis while transitioning,
      // fading smoothly near the +50/-50 edge markers so labels never overlap.
      if (scrollLabelOpacity > 0.02 &&
          y > plotTop + 10 &&
          y < plotBottom - 10) {
        final distFromEdge = math.min(y - (plotTop + 10), (plotBottom - 10) - y);
        final edgeFade = (distFromEdge / 18.0).clamp(0.0, 1.0);
        final pillAlpha = scrollLabelOpacity * edgeFade;
        final label = _formatMidiNote(m);
        final pillColor = isTarget
            ? _green.withValues(alpha: 0.22 * pillAlpha)
            : surfaceColor.withValues(alpha: 0.92 * pillAlpha);
        final borderColor = isTarget
            ? _green.withValues(alpha: 0.85 * pillAlpha)
            : gridColor.withValues(alpha: 0.65 * pillAlpha);
        final textColor = isTarget
            ? _green.withValues(alpha: pillAlpha)
            : labelColor.withValues(alpha: 0.95 * pillAlpha);

        final tp = TextPainter(
          text: TextSpan(
            text: label,
            style: TextStyle(
              fontSize: 11,
              fontFamily: 'RobotoMono',
              fontWeight: isTarget ? FontWeight.bold : FontWeight.w600,
              color: textColor,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();

        final pillW = math.min(plotLeft - 6, tp.width + 10);
        const pillH = 19.0;
        final pillRect = RRect.fromRectAndRadius(
          Rect.fromLTWH(
            plotLeft - 4 - pillW,
            y - pillH / 2,
            pillW,
            pillH,
          ),
          const Radius.circular(6),
        );
        canvas.drawRRect(pillRect, Paint()..color = pillColor);
        canvas.drawRRect(
          pillRect,
          Paint()
            ..color = borderColor
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.0,
        );
        tp.paint(
          canvas,
          Offset(
            pillRect.left + (pillW - tp.width) / 2,
            y - tp.height / 2,
          ),
        );
      }
    }

    // Keep a subtle center green reference line even during the middle of a
    // wide multi-semitone scroll before the arriving target note enters view.
    if (!targetLineVisible) {
      canvas.drawRect(
        Rect.fromLTRB(
          plotLeft,
          centerY - tolHalfH,
          plotRight,
          centerY + tolHalfH,
        ),
        Paint()..color = _green.withValues(alpha: 0.06),
      );
      canvas.drawLine(
        Offset(plotLeft, centerY),
        Offset(plotRight, centerY),
        Paint()
          ..color = _green.withValues(alpha: 0.40)
          ..strokeWidth = 1.3,
      );
    }

    // 3. Scrolling vertical time gridlines (every 600 ms, moving right -> left).
    const gridIntervalMs = 600;
    final phaseMs = nowMs % gridIntervalMs;
    final vGridPaint = Paint()
      ..color = gridColor.withValues(alpha: isDark ? 0.14 : 0.22)
      ..strokeWidth = 1.0;
    for (var ageMs = phaseMs;
        ageMs <= _kHistoryWindowMs;
        ageMs += gridIntervalMs) {
      final t = ageMs / _kHistoryWindowMs;
      final x = bubbleX - t * trailWidth;
      if (x >= plotLeft && x <= plotRight) {
        canvas.drawLine(Offset(x, plotTop), Offset(x, plotBottom), vGridPaint);
      }
    }

    // 4. Scrolling continuous pitch history trail in logarithmic MIDI space.
    _PitchPlotSample? prev;
    for (final sample in history) {
      final ageMs = nowMs - sample.timestampMs;
      if (ageMs < 0 || ageMs > _kHistoryWindowMs) {
        prev = null;
        continue;
      }
      final sampleMidi = sample.midiFloat;
      if (sampleMidi == null) {
        prev = null;
        continue;
      }
      final t = ageMs / _kHistoryWindowMs;
      final x = bubbleX - t * trailWidth;
      final y = yForMidi(sampleMidi);
      final opacity = (1.0 - t).clamp(0.0, 1.0);
      final sampleCents = (sampleMidi - sample.targetMidi) * 100.0;
      final color = _colorForCents(sampleCents);
      final noteBaseY = yForMidi(sample.targetMidi.toDouble());

      if (prev != null &&
          prev.midiFloat != null &&
          (sample.timestampMs - prev.timestampMs).abs() < 260 &&
          (sampleMidi - prev.midiFloat!).abs() < 1.5) {
        final prevAge = nowMs - prev.timestampMs;
        if (prevAge >= 0 && prevAge <= _kHistoryWindowMs) {
          final prevT = prevAge / _kHistoryWindowMs;
          final prevX = bubbleX - prevT * trailWidth;
          final prevY = yForMidi(prev.midiFloat!);

          final fillPath = Path()
            ..moveTo(prevX, prevY)
            ..lineTo(x, y)
            ..lineTo(x, noteBaseY)
            ..lineTo(prevX, noteBaseY)
            ..close();
          canvas.drawPath(
            fillPath,
            Paint()..color = color.withValues(alpha: opacity * 0.16),
          );

          canvas.drawLine(
            Offset(prevX, prevY),
            Offset(x, y),
            Paint()
              ..color = color.withValues(alpha: opacity * 0.92)
              ..strokeWidth = 3.2
              ..strokeCap = StrokeCap.round,
          );
        }
      } else {
        canvas.drawCircle(
          Offset(x, y),
          2.6,
          Paint()..color = color.withValues(alpha: opacity * 0.9),
        );
      }

      prev = sample;
    }

    canvas.restore();

    // 5. Fixed -50¢ .. +50¢ viewport scale labels on the Y-axis.
    //    +50 and -50 stay visible at all times; interior ticks (+25, 0, -25)
    //    gently step aside while chromatic note names scroll past on the axis.
    final interiorAlpha = (1.0 - scrollLabelOpacity * 0.88).clamp(0.12, 1.0);
    for (final tick in const [50.0, 25.0, 0.0, -25.0, -50.0]) {
      final y = yForCents(tick);
      final isEdge = tick.abs() >= 50.0;
      final alpha = isEdge ? 0.85 : interiorAlpha;
      final label = tick == 0.0
          ? '0'
          : (tick > 0 ? '+${tick.toInt()}' : '${tick.toInt()}');
      _drawRightAlignedText(
        canvas,
        label,
        Offset(plotLeft - 6, y),
        TextStyle(
          fontSize: 11,
          fontFamily: 'RobotoMono',
          fontWeight: tick == 0.0 ? FontWeight.bold : FontWeight.normal,
          color: tick == 0.0
              ? (isInTune ? _green : labelColor).withValues(alpha: alpha)
              : labelColor.withValues(alpha: alpha * 0.82),
        ),
      );
    }

    // Sharp (top) / Flat (bottom) axis indicators.
    _drawCenteredText(
      canvas,
      '#',
      Offset(11, yForCents(50.0)),
      TextStyle(
        fontSize: 12,
        fontFamily: 'RobotoMono',
        fontWeight: FontWeight.w600,
        color: labelColor.withValues(alpha: 0.72),
      ),
    );
    _drawCenteredText(
      canvas,
      'b',
      Offset(11, yForCents(-50.0)),
      TextStyle(
        fontSize: 12,
        fontFamily: 'RobotoMono',
        fontWeight: FontWeight.w600,
        color: labelColor.withValues(alpha: 0.72),
      ),
    );

    // 6. Live moving indicator bubble on the right edge (now).
    if (currentMidiFloat != null && currentCents != null) {
      final rawBy = yForMidi(currentMidiFloat!);
      final by = rawBy.clamp(plotTop, plotBottom);
      final targetY = yForMidi(targetMidi.toDouble()).clamp(plotTop, plotBottom);
      final bCenter = Offset(bubbleX, by);
      final color = _colorForCents(currentCents!);

      // Vertical guide tether from target perfect-pitch line to live bubble.
      canvas.drawLine(
        Offset(bubbleX, targetY),
        bCenter,
        Paint()
          ..color = color.withValues(alpha: 0.45)
          ..strokeWidth = 2.0,
      );

      // Soft halo glow.
      canvas.drawCircle(
        bCenter,
        24,
        Paint()..color = color.withValues(alpha: 0.22),
      );

      // Progress ring while holding in tune.
      if (isInTune && inTuneProgress > 0.0) {
        canvas.drawArc(
          Rect.fromCircle(center: bCenter, radius: 22),
          -math.pi / 2,
          2.0 * math.pi * inTuneProgress.clamp(0.0, 1.0),
          false,
          Paint()
            ..color = _green
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3.2
            ..strokeCap = StrokeCap.round,
        );
      }

      // Main bubble circle.
      canvas.drawCircle(bCenter, 18, Paint()..color = color);
      canvas.drawCircle(
        bCenter,
        18,
        Paint()
          ..color = Colors.white.withValues(alpha: 0.85)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6,
      );

      final String bubbleText;
      if (isInTune) {
        bubbleText = '✓';
      } else if (rawBy < plotTop || currentCents! > _kPlotMaxCents) {
        bubbleText = '▲';
      } else if (rawBy > plotBottom || currentCents! < -_kPlotMaxCents) {
        bubbleText = '▼';
      } else {
        final rounded = currentCents!.round();
        bubbleText = rounded > 0 ? '+$rounded' : '$rounded';
      }

      _drawCenteredText(
        canvas,
        bubbleText,
        bCenter,
        TextStyle(
          fontSize: isInTune ? 16 : 11,
          fontFamily: 'RobotoMono',
          fontWeight: FontWeight.bold,
          color: Colors.white,
        ),
      );
    } else {
      // Idle resting target marker on right end of center line.
      final restCenter = Offset(bubbleX, centerY);
      canvas.drawCircle(
        restCenter,
        13,
        Paint()
          ..color = gridColor.withValues(alpha: 0.35)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8,
      );
      canvas.drawCircle(
        restCenter,
        4,
        Paint()..color = gridColor.withValues(alpha: 0.65),
      );
    }
  }

  void _drawCenteredText(
    Canvas canvas,
    String text,
    Offset center,
    TextStyle style,
  ) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(
      canvas,
      Offset(center.dx - tp.width / 2, center.dy - tp.height / 2),
    );
  }

  void _drawRightAlignedText(
    Canvas canvas,
    String text,
    Offset rightCenter,
    TextStyle style,
  ) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(
      canvas,
      Offset(rightCenter.dx - tp.width, rightCenter.dy - tp.height / 2),
    );
  }

  @override
  bool shouldRepaint(covariant _TunerPitchPlotPainter oldDelegate) => true;
}
