import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../core/tuner/guitar_tuner_engine.dart';
import '../../l10n/app_strings.dart';
import '../../platform/chord_audio.dart';
import '../../platform/microphone_stream.dart';
import '../../platform/platform_bridge.dart';

const int _kTunerWindowSize = 4096;
const double _kPlotMaxCents = 50.0;
const int _kHistoryWindowMs = 3600;

class _PitchPlotSample {
  const _PitchPlotSample({
    required this.timestampMs,
    required this.cents,
    required this.stringNumber,
    required this.isInTune,
  });

  final int timestampMs;
  final double? cents;
  final int stringNumber;
  final bool isInTune;
}

/// Real-time Guitar Tuner screen inspired by GuitarTuna with a scrolling pitch
/// deviation graph, Auto/Manual string lock for standard tuning (E A D G B e),
/// acoustic reference tone playback, and in-tune string confirmation badges.
class TunerScreen extends ConsumerStatefulWidget {
  const TunerScreen({super.key});

  @override
  ConsumerState<TunerScreen> createState() => _TunerScreenState();
}

class _TunerScreenState extends ConsumerState<TunerScreen> {
  final GuitarTunerTracker _tracker = GuitarTunerTracker(
    detector: GuitarPitchDetector(windowSize: _kTunerWindowSize),
  );
  final TunerAudioRingBuffer _ringBuffer = TunerAudioRingBuffer(
    windowSize: _kTunerWindowSize,
  );
  final List<_PitchPlotSample> _history = <_PitchPlotSample>[];

  StreamSubscription<MicrophoneAudioChunk>? _chunkSub;
  late final MicrophoneStream _micStream;
  late final PlatformBridge _platformBridge;

  bool _isListening = false;
  bool _isStarting = false;
  MicrophoneStartStatus? _errorStatus;
  String? _errorDetail;

  TunerReading? _latestReading;
  double _inputLevel = 0.0;
  int _latestTickMs = 0;
  int _lastPitchTickMs = 0;

  @override
  void initState() {
    super.initState();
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
  void dispose() {
    unawaited(_chunkSub?.cancel());
    _chunkSub = null;
    unawaited(_micStream.stop());
    unawaited(_platformBridge.setWakeLock(false));
    super.dispose();
  }

  Future<void> _startListening() async {
    if (_isStarting) return;
    setState(() {
      _isStarting = true;
      _errorStatus = null;
      _errorDetail = null;
    });

    final mic = _micStream;
    _ringBuffer.reset();
    _tracker.reset();

    final res = await mic.start(windowSize: _kTunerWindowSize);
    if (!mounted) return;
    if (res.isStarted) {
      await _chunkSub?.cancel();
      if (!mounted) return;
      _chunkSub = mic.chunks.listen(_onAudioChunk);
      setState(() {
        _isListening = true;
        _isStarting = false;
        _errorStatus = null;
        _errorDetail = null;
      });
    } else {
      setState(() {
        _isListening = false;
        _isStarting = false;
        _errorStatus = res.status;
        _errorDetail = res.message;
      });
    }
  }

  Future<void> _stopListening() async {
    await _chunkSub?.cancel();
    _chunkSub = null;
    await _micStream.stop();
    _ringBuffer.reset();
    _tracker.reset();
    if (!mounted) return;
    setState(() {
      _isListening = false;
      _isStarting = false;
      _latestReading = null;
      _inputLevel = 0.0;
    });
  }

  void _onAudioChunk(MicrophoneAudioChunk chunk) {
    if (!mounted || !_isListening) return;

    final window = chunk.isFullWindow
        ? chunk.samples
        : _ringBuffer.push(chunk.samples);

    // Quick RMS level estimate for the live mic meter even while buffer warms up.
    var sumSq = 0.0;
    final step = math.max(1, chunk.samples.length ~/ 256);
    var count = 0;
    for (var i = 0; i < chunk.samples.length; i += step) {
      final v = chunk.samples[i];
      sumSq += v * v;
      count++;
    }
    final rms = count > 0 ? math.sqrt(sumSq / count) : 0.0;
    final normalizedLevel = (rms * 8.0).clamp(0.0, 1.0);

    final now = DateTime.now();
    final nowMs = now.millisecondsSinceEpoch;
    _latestTickMs = nowMs;

    TunerReading? reading;
    if (window != null && window.length >= _kTunerWindowSize) {
      reading = _tracker.processWindow(window, chunk.sampleRate, now: now);
    }

    if (reading != null) {
      _lastPitchTickMs = nowMs;
      _history.add(
        _PitchPlotSample(
          timestampMs: nowMs,
          cents: reading.smoothedCents,
          stringNumber: reading.targetString.number,
          isInTune: reading.isInTune,
        ),
      );
    } else {
      // Append gap marker when silence begins so the scrolling trail breaks cleanly.
      if (_history.isNotEmpty && _history.last.cents != null) {
        _history.add(
          _PitchPlotSample(
            timestampMs: nowMs,
            cents: null,
            stringNumber: _tracker.activeString.number,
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

    // Hold last reading briefly (350 ms) during brief pluck decay dips so UI stays calm.
    final effectiveReading =
        reading ??
        ((_latestReading != null && nowMs - _lastPitchTickMs < 350)
            ? _latestReading
            : null);

    setState(() {
      _inputLevel = _inputLevel * 0.55 + normalizedLevel * 0.45;
      _latestReading = effectiveReading;
    });
  }

  void _onToggleAuto(bool enabled) {
    setState(() {
      _tracker.setAutoMode(enabled);
    });
  }

  void _onTapStringPeg(GuitarStringSpec spec) {
    setState(() {
      _tracker.selectManualString(spec);
      _latestReading = null;
      if (_history.isNotEmpty && _history.last.cents != null) {
        _history.add(
          _PitchPlotSample(
            timestampMs: _latestTickMs > 0
                ? _latestTickMs
                : DateTime.now().millisecondsSinceEpoch,
            cents: null,
            stringNumber: spec.number,
            isInTune: false,
          ),
        );
      }
    });
    // Play acoustic guitar reference tone for the selected string.
    ref.read(chordAudioPlayerProvider).playMidiNotes([spec.midiNote]);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final activeString = _tracker.activeString;
    final reading = _latestReading;
    final tunedSet = _tracker.tunedStringNumbers;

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
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                s.t('Auto', 'Auto'),
                style: theme.textTheme.labelLarge?.copyWith(
                  color: theme.appBarTheme.foregroundColor ??
                      colorScheme.onPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Switch(
                key: const ValueKey<String>('tuner_auto_switch'),
                value: _tracker.autoMode,
                onChanged: _onToggleAuto,
              ),
            ],
          ),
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
                      unawaited(_stopListening());
                    } else {
                      unawaited(_startListening());
                    }
                  },
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 740;
          final plotCard = _buildPlotSection(
            context,
            s: s,
            activeString: activeString,
            reading: reading,
          );
          final headstockCard = _buildHeadstockSection(
            context,
            s: s,
            activeString: activeString,
            tunedSet: tunedSet,
            isInTuneNow: reading?.isInTune ?? false,
          );

          if (_errorStatus != null && !_isListening) {
            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: _buildErrorCard(context, s),
                ),
              ),
            );
          }

          if (isWide) {
            return Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(flex: 6, child: plotCard),
                  const SizedBox(width: 16),
                  Expanded(flex: 4, child: headstockCard),
                ],
              ),
            );
          }

          return SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              child: Column(
                children: [
                  Expanded(flex: 56, child: plotCard),
                  const SizedBox(height: 10),
                  Expanded(flex: 44, child: headstockCard),
                ],
              ),
            ),
          );
        },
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
                      'Allow microphone access to listen to your guitar strings in real time.',
                      'Zezwól na dostęp do mikrofonu, aby stroić gitarę w czasie rzeczywistym.',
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
    required GuitarStringSpec activeString,
    required TunerReading? reading,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final cents = reading?.smoothedCents;
    final isInTune = reading?.isInTune ?? false;

    final Color statusColor;
    final String guidanceText;
    if (!_isListening) {
      statusColor = colorScheme.outline;
      guidanceText = s.t('Microphone paused', 'Mikrofon wstrzymany');
    } else if (cents == null) {
      statusColor = colorScheme.onSurfaceVariant;
      guidanceText = s.t('Pluck a string', 'Szarpnij strunę');
    } else if (isInTune) {
      statusColor = const Color(0xFF22C55E);
      guidanceText = s.t('In tune!', 'Nastrojona!');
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

    final centsLabel = cents == null
        ? '--'
        : '${cents >= 0 ? '+' : ''}${cents.round()}¢';

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      color: isDark ? const Color(0xFF141820) : colorScheme.surfaceContainerLow,
      child: Column(
        children: [
          // Hero pitch readout header
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
            child: Row(
              children: [
                // Active target string badge
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isInTune
                        ? const Color(0xFF22C55E).withValues(alpha: 0.2)
                        : colorScheme.primaryContainer.withValues(alpha: 0.55),
                    border: Border.all(
                      color: isInTune
                          ? const Color(0xFF22C55E)
                          : colorScheme.primary,
                      width: 2,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        activeString.label,
                        key: const ValueKey<String>('tuner_active_note'),
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                          height: 1.0,
                          color: isInTune
                              ? const Color(0xFF22C55E)
                              : colorScheme.onSurface,
                        ),
                      ),
                      Text(
                        '${activeString.octave}',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                          height: 1.0,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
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
                      const SizedBox(height: 2),
                      Text(
                        reading != null
                            ? '${reading.frequencyHz.toStringAsFixed(1)} Hz  /  ${activeString.frequencyHz.toStringAsFixed(1)} Hz'
                            : s.t(
                                'Target: ${activeString.scientificName} (${activeString.frequencyHz.toStringAsFixed(1)} Hz)',
                                'Cel: ${activeString.scientificName} (${activeString.frequencyHz.toStringAsFixed(1)} Hz)',
                              ),
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontFamily: 'RobotoMono',
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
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
          // Subtle real-time microphone input level bar
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: _isListening ? _inputLevel : 0.0,
                minHeight: 3,
                backgroundColor: colorScheme.outlineVariant.withValues(
                  alpha: 0.25,
                ),
                valueColor: AlwaysStoppedAnimation<Color>(
                  isInTune ? const Color(0xFF22C55E) : colorScheme.primary,
                ),
              ),
            ),
          ),
          const SizedBox(height: 4),
          // Signature GuitarTuna moving pitch graph
          Expanded(
            child: CustomPaint(
              key: const ValueKey<String>('tuner_moving_plot'),
              painter: _TunerPitchPlotPainter(
                history: List<_PitchPlotSample>.of(_history),
                nowMs: _latestTickMs > 0
                    ? _latestTickMs
                    : DateTime.now().millisecondsSinceEpoch,
                currentCents: cents,
                isInTune: isInTune,
                inTuneProgress: reading?.inTuneHoldProgress ?? 0.0,
                activeStringNumber: activeString.number,
                isDark: isDark,
                gridColor: colorScheme.outlineVariant,
                labelColor: colorScheme.onSurfaceVariant,
              ),
              child: const SizedBox.expand(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeadstockSection(
    BuildContext context, {
    required AppStrings s,
    required GuitarStringSpec activeString,
    required Set<int> tunedSet,
    required bool isInTuneNow,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    // Classic 3+3 guitar headstock layout:
    // Left pegs (top -> bottom): D (4), A (5), E (6)
    // Right pegs (top -> bottom): G (3), B (2), e (1)
    final leftPegs = [
      kStandardGuitarStrings[2], // D3
      kStandardGuitarStrings[1], // A2
      kStandardGuitarStrings[0], // E2
    ];
    final rightPegs = [
      kStandardGuitarStrings[3], // G3
      kStandardGuitarStrings[4], // B3
      kStandardGuitarStrings[5], // e4
    ];

    return Card(
      margin: EdgeInsets.zero,
      color: isDark ? const Color(0xFF171B24) : colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    s.t(
                      'Standard Tuning (E A D G B e)',
                      'Strój standardowy (E A D G B e)',
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                if (tunedSet.isNotEmpty)
                  TextButton(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    onPressed: () {
                      setState(_tracker.clearTunedStrings);
                    },
                    child: Text(s.resetLabel),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Expanded(
              child: Row(
                children: [
                  // Left 3 tuning pegs (D, A, E)
                  Column(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      for (final spec in leftPegs)
                        _TuningPegButton(
                          spec: spec,
                          isSelected: activeString.number == spec.number,
                          isManualLocked:
                              !_tracker.autoMode &&
                              activeString.number == spec.number,
                          isTuned: tunedSet.contains(spec.number),
                          isInTuneNow:
                              isInTuneNow && activeString.number == spec.number,
                          onTap: () => _onTapStringPeg(spec),
                        ),
                    ],
                  ),
                  // Center stylized headstock silhouette & strings
                  Expanded(
                    child: CustomPaint(
                      painter: _GuitarHeadstockPainter(
                        activeStringNumber: activeString.number,
                        tunedStrings: tunedSet,
                        isDark: isDark,
                        primaryColor: colorScheme.primary,
                      ),
                      child: const SizedBox.expand(),
                    ),
                  ),
                  // Right 3 tuning pegs (G, B, e)
                  Column(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      for (final spec in rightPegs)
                        _TuningPegButton(
                          spec: spec,
                          isSelected: activeString.number == spec.number,
                          isManualLocked:
                              !_tracker.autoMode &&
                              activeString.number == spec.number,
                          isTuned: tunedSet.contains(spec.number),
                          isInTuneNow:
                              isInTuneNow && activeString.number == spec.number,
                          onTap: () => _onTapStringPeg(spec),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            Text(
              _tracker.autoMode
                  ? s.t(
                      'Auto-detecting string · Tap a peg to lock & hear note',
                      'Automatyczne wykrywanie struny · Dotknij klucza, aby zablokować i odsłuchać',
                    )
                  : s.t(
                      'Locked to ${activeString.scientificName} · Tap Auto to detect any string',
                      'Zablokowano na ${activeString.scientificName} · Włącz Auto dla wszystkich strun',
                    ),
              style: theme.textTheme.labelSmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}

class _TuningPegButton extends StatelessWidget {
  const _TuningPegButton({
    required this.spec,
    required this.isSelected,
    required this.isManualLocked,
    required this.isTuned,
    required this.isInTuneNow,
    required this.onTap,
  });

  final GuitarStringSpec spec;
  final bool isSelected;
  final bool isManualLocked;
  final bool isTuned;
  final bool isInTuneNow;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    const tunedGreen = Color(0xFF22C55E);

    final Color borderColor;
    final Color fillColor;
    final Color textColor;
    if (isInTuneNow || isTuned) {
      borderColor = tunedGreen;
      fillColor = tunedGreen.withValues(alpha: isSelected ? 0.28 : 0.16);
      textColor = isSelected ? Colors.white : tunedGreen;
    } else if (isSelected) {
      borderColor = colorScheme.primary;
      fillColor = colorScheme.primary.withValues(alpha: 0.24);
      textColor = colorScheme.onSurface;
    } else {
      borderColor = colorScheme.outlineVariant;
      fillColor = colorScheme.surfaceContainerHighest.withValues(alpha: 0.55);
      textColor = colorScheme.onSurfaceVariant;
    }

    return Tooltip(
      message: '${spec.scientificName} (${spec.frequencyHz.toStringAsFixed(1)} Hz)',
      child: InkWell(
        key: ValueKey<String>('tuner_peg_${spec.number}'),
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: fillColor,
                border: Border.all(
                  color: borderColor,
                  width: isSelected ? 2.5 : 1.5,
                ),
                boxShadow: isSelected
                    ? [
                        BoxShadow(
                          color: borderColor.withValues(alpha: 0.35),
                          blurRadius: 10,
                          spreadRadius: 1,
                        ),
                      ]
                    : null,
              ),
              alignment: Alignment.center,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    spec.label,
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.bold,
                      height: 1.0,
                      color: textColor,
                    ),
                  ),
                  Text(
                    '${spec.number}',
                    style: TextStyle(
                      fontSize: 10,
                      height: 1.1,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (isTuned)
              Positioned(
                right: -2,
                top: -2,
                child: Container(
                  width: 18,
                  height: 18,
                  decoration: const BoxDecoration(
                    color: tunedGreen,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.check,
                    size: 12,
                    color: Colors.white,
                  ),
                ),
              )
            else if (isManualLocked)
              Positioned(
                right: -2,
                top: -2,
                child: Container(
                  width: 18,
                  height: 18,
                  decoration: BoxDecoration(
                    color: colorScheme.primary,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.lock,
                    size: 11,
                    color: Colors.white,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Horizontal scrolling pitch deviation graph (oscilloscope / strip-chart style).
///
/// Y-axis maps `-50 .. +50 cents` vertically (`+50` sharp at top, `0` at center,
/// `-50` flat at bottom). X-axis maps time, with the live pitch indicator bubble
/// on the right edge and historical pitch readings scrolling smoothly leftward
/// over [_kHistoryWindowMs] milliseconds.
class _TunerPitchPlotPainter extends CustomPainter {
  const _TunerPitchPlotPainter({
    required this.history,
    required this.nowMs,
    required this.currentCents,
    required this.isInTune,
    required this.inTuneProgress,
    required this.activeStringNumber,
    required this.isDark,
    required this.gridColor,
    required this.labelColor,
  });

  final List<_PitchPlotSample> history;
  final int nowMs;
  final double? currentCents;
  final bool isInTune;
  final double inTuneProgress;
  final int activeStringNumber;
  final bool isDark;
  final Color gridColor;
  final Color labelColor;

  static const Color _green = Color(0xFF22C55E);
  static const Color _amber = Color(0xFFF59E0B);
  static const Color _red = Color(0xFFEF4444);

  Color _colorForCents(double cents) {
    final abs = cents.abs();
    if (abs <= 5.0) return _green;
    if (abs <= 15.0) return _amber;
    return _red;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 60 || size.height <= 40) return;

    const axisLeftWidth = 44.0;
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

    double yForCents(double cents) {
      final clamped = cents.clamp(-_kPlotMaxCents, _kPlotMaxCents);
      return centerY - (clamped / _kPlotMaxCents) * (plotHeight * 0.5);
    }

    // 1. Center green tolerance corridor (±5 cents around 0).
    final tolHalfH = (5.0 / _kPlotMaxCents) * (plotHeight * 0.5);
    final tolRect = Rect.fromLTRB(
      plotLeft,
      centerY - tolHalfH,
      plotRight,
      centerY + tolHalfH,
    );
    canvas.drawRect(
      tolRect,
      Paint()
        ..color = _green.withValues(alpha: isInTune ? 0.18 : 0.08),
    );

    // 2. Horizontal cent gridlines & Y-axis scale labels (+50, +25, 0, -25, -50).
    final hGridPaint = Paint()
      ..color = gridColor.withValues(alpha: isDark ? 0.22 : 0.35)
      ..strokeWidth = 1.0;

    for (final tick in const [50.0, 25.0, 0.0, -25.0, -50.0]) {
      final y = yForCents(tick);
      if (tick != 0.0) {
        canvas.drawLine(
          Offset(plotLeft, y),
          Offset(plotRight, y),
          hGridPaint,
        );
      }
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
              ? (isInTune ? _green : labelColor)
              : labelColor.withValues(alpha: 0.78),
        ),
      );
    }

    // Sharp (top) / Flat (bottom) axis indicators.
    _drawCenteredText(
      canvas,
      '♯',
      Offset(10, yForCents(50.0)),
      TextStyle(fontSize: 13, color: labelColor.withValues(alpha: 0.7)),
    );
    _drawCenteredText(
      canvas,
      '♭',
      Offset(10, yForCents(-50.0)),
      TextStyle(fontSize: 13, color: labelColor.withValues(alpha: 0.7)),
    );

    // 3. Scrolling vertical time gridlines (every 600 ms, moving right -> left).
    const gridIntervalMs = 600;
    final phaseMs = nowMs % gridIntervalMs;
    final vGridPaint = Paint()
      ..color = gridColor.withValues(alpha: isDark ? 0.14 : 0.22)
      ..strokeWidth = 1.0;
    for (var ageMs = phaseMs; ageMs <= _kHistoryWindowMs; ageMs += gridIntervalMs) {
      final t = ageMs / _kHistoryWindowMs;
      final x = bubbleX - t * trailWidth;
      if (x >= plotLeft && x <= plotRight) {
        canvas.drawLine(Offset(x, plotTop), Offset(x, plotBottom), vGridPaint);
      }
    }

    // 4. Horizontal center target line (0 cents; glows green when in tune).
    if (isInTune) {
      canvas.drawLine(
        Offset(plotLeft, centerY),
        Offset(plotRight, centerY),
        Paint()
          ..color = _green.withValues(alpha: 0.32)
          ..strokeWidth = 8.0,
      );
    }
    canvas.drawLine(
      Offset(plotLeft, centerY),
      Offset(plotRight, centerY),
      Paint()
        ..color = isInTune ? _green : gridColor.withValues(alpha: 0.65)
        ..strokeWidth = isInTune ? 2.4 : 1.5,
    );

    // 5. Scrolling pitch history trail (time on X scrolling left, cents on Y).
    _PitchPlotSample? prev;
    for (final sample in history) {
      final ageMs = nowMs - sample.timestampMs;
      if (ageMs < 0 || ageMs > _kHistoryWindowMs) {
        prev = null;
        continue;
      }
      if (sample.cents == null) {
        prev = null;
        continue;
      }
      final t = ageMs / _kHistoryWindowMs;
      final x = bubbleX - t * trailWidth;
      final y = yForCents(sample.cents!);
      final opacity = (1.0 - t).clamp(0.0, 1.0);
      final color = _colorForCents(sample.cents!);

      if (prev != null &&
          prev.cents != null &&
          prev.stringNumber == sample.stringNumber &&
          (sample.timestampMs - prev.timestampMs).abs() < 260) {
        final prevAge = nowMs - prev.timestampMs;
        if (prevAge >= 0 && prevAge <= _kHistoryWindowMs) {
          final prevT = prevAge / _kHistoryWindowMs;
          final prevX = bubbleX - prevT * trailWidth;
          final prevY = yForCents(prev.cents!);

          // Subtle shaded area toward center 0-cent target line.
          final fillPath = Path()
            ..moveTo(prevX, prevY)
            ..lineTo(x, y)
            ..lineTo(x, centerY)
            ..lineTo(prevX, centerY)
            ..close();
          canvas.drawPath(
            fillPath,
            Paint()..color = color.withValues(alpha: opacity * 0.16),
          );

          // Crisp moving ribbon stroke.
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
        // Standalone point dot.
        canvas.drawCircle(
          Offset(x, y),
          2.6,
          Paint()..color = color.withValues(alpha: opacity * 0.9),
        );
      }

      prev = sample;
    }

    // 6. Live moving indicator bubble on the right edge (now).
    if (currentCents != null) {
      final by = yForCents(currentCents!);
      final bCenter = Offset(bubbleX, by);
      final color = _colorForCents(currentCents!);

      // Vertical guide tether from center 0-cent line to live bubble.
      canvas.drawLine(
        Offset(bubbleX, centerY),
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
      } else if (currentCents! > _kPlotMaxCents) {
        bubbleText = '▲';
      } else if (currentCents! < -_kPlotMaxCents) {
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

/// Subtle stylized guitar headstock silhouette with 6 strings routing to pegs.
class _GuitarHeadstockPainter extends CustomPainter {
  const _GuitarHeadstockPainter({
    required this.activeStringNumber,
    required this.tunedStrings,
    required this.isDark,
    required this.primaryColor,
  });

  final int activeStringNumber;
  final Set<int> tunedStrings;
  final bool isDark;
  final Color primaryColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 20 || size.height <= 20) return;

    final cx = size.width * 0.5;
    final topW = math.min(size.width * 0.68, 128.0);
    final nutW = math.min(size.width * 0.44, 82.0);
    final topY = size.height * 0.06;
    final nutY = size.height * 0.88;

    // Stylized headstock body.
    final path = Path()
      ..moveTo(cx - nutW / 2, size.height)
      ..lineTo(cx - nutW / 2, nutY)
      ..lineTo(cx - topW / 2, topY + 12)
      ..quadraticBezierTo(cx, topY - 4, cx + topW / 2, topY + 12)
      ..lineTo(cx + nutW / 2, nutY)
      ..lineTo(cx + nutW / 2, size.height)
      ..close();

    canvas.drawPath(
      path,
      Paint()
        ..color = isDark
            ? const Color(0xFF262D3B)
            : const Color(0xFFE2E8F0),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = isDark
            ? const Color(0xFF3E485C)
            : const Color(0xFFCBD5E1)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );

    // Nut bar near bottom of headstock.
    canvas.drawLine(
      Offset(cx - nutW / 2 + 2, nutY),
      Offset(cx + nutW / 2 - 2, nutY),
      Paint()
        ..color = isDark ? const Color(0xFFE5E7EB) : const Color(0xFF334155)
        ..strokeWidth = 4.0
        ..strokeCap = StrokeCap.round,
    );

    // Peg vertical anchor centers matching spaceEvenly for 3 pegs on each side.
    final pegYs = [
      size.height * 0.20,
      size.height * 0.50,
      size.height * 0.80,
    ];

    // String routing: string 6 (E) -> bottom-left, 5 (A) -> mid-left, 4 (D) -> top-left
    //                 string 3 (G) -> top-right, 2 (B) -> mid-right, 1 (e) -> bottom-right.
    final nutSpacing = (nutW - 16.0) / 5.0;
    final nutStartX = cx - (nutW - 16.0) / 2.0;

    for (var i = 0; i < 6; i++) {
      final stringNum = 6 - i; // 6, 5, 4, 3, 2, 1
      final isLeft = i < 3;
      final pegRow = isLeft ? (2 - i) : (i - 3);
      final pegY = pegYs[pegRow];
      final postX = isLeft ? cx - topW * 0.30 : cx + topW * 0.30;
      final edgeX = isLeft ? 0.0 : size.width;
      final nutX = nutStartX + i * nutSpacing;

      final isActive = stringNum == activeStringNumber;
      final isTuned = tunedStrings.contains(stringNum);
      final stringColor = isActive
          ? (isTuned ? const Color(0xFF22C55E) : primaryColor)
          : (isTuned
                ? const Color(0xFF22C55E).withValues(alpha: 0.7)
                : (isDark
                      ? Colors.white.withValues(alpha: 0.32)
                      : Colors.black.withValues(alpha: 0.25)));
      final strokeW = isActive ? 2.6 : (1.1 + (5 - i) * 0.16);

      // Tuning post to outer peg button connector.
      canvas.drawLine(
        Offset(edgeX, pegY),
        Offset(postX, pegY),
        Paint()
          ..color = stringColor.withValues(alpha: isActive ? 0.85 : 0.45)
          ..strokeWidth = isActive ? 2.2 : 1.4,
      );

      // String from bottom neck -> nut -> tuning post.
      final stringPath = Path()
        ..moveTo(nutX, size.height)
        ..lineTo(nutX, nutY)
        ..lineTo(postX, pegY);
      canvas.drawPath(
        stringPath,
        Paint()
          ..color = stringColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeW,
      );

      // Tuning post cap.
      canvas.drawCircle(
        Offset(postX, pegY),
        isActive ? 5.0 : 3.8,
        Paint()..color = stringColor,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _GuitarHeadstockPainter oldDelegate) {
    return oldDelegate.activeStringNumber != activeStringNumber ||
        oldDelegate.tunedStrings.length != tunedStrings.length ||
        oldDelegate.isDark != isDark;
  }
}
