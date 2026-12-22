import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:songbook/app/app.dart';
import 'package:songbook/app/router.dart';
import 'package:songbook/core/api/api_providers.dart';
import 'package:songbook/core/api/catalog_seed_loader.dart';
import 'package:songbook/core/models/models.dart';
import 'package:songbook/core/storage/catalog_store.dart';
import 'package:songbook/core/storage/drift/drift_catalog_store.dart';
import 'package:songbook/core/storage/drift/drift_user_data_store.dart';
import 'package:songbook/core/storage/drift/songbook_database.dart';
import 'package:songbook/core/storage/storage_providers.dart';
import 'package:songbook/core/tuner/guitar_tuner_engine.dart';
import 'package:songbook/platform/microphone_stream.dart';
import 'package:songbook/platform/secure_kv.dart';

Float32List _synthTone(
  double freqHz, {
  int length = 4096,
  int sampleRate = 44100,
  double gain = 0.25,
  double h1 = 1.0,
  double h2 = 0.65,
  double h3 = 0.35,
  double h4 = 0.15,
  double hum50Hz = 0.0,
  double phaseOffset = 0.0,
}) {
  final out = Float32List(length);
  for (var i = 0; i < length; i++) {
    final t = i / sampleRate;
    final sample =
        h1 * math.sin(2 * math.pi * freqHz * t + phaseOffset) +
        h2 * math.sin(2 * math.pi * 2 * freqHz * t + 0.4 + 2 * phaseOffset) +
        h3 * math.sin(2 * math.pi * 3 * freqHz * t + 0.9 + 3 * phaseOffset) +
        h4 * math.sin(2 * math.pi * 4 * freqHz * t + 1.3 + 4 * phaseOffset) +
        hum50Hz * math.sin(2 * math.pi * 50.0 * t);
    out[i] = (sample * gain).clamp(-1.0, 1.0);
  }
  return out;
}

/// Generates low-pass colored room/fan noise (brown/pink-like spectrum).
Float32List _synthColoredNoise({
  int length = 4096,
  int seed = 123,
  double targetRms = 0.015,
}) {
  final rng = math.Random(seed);
  final raw = Float64List(length);
  var lp = 0.0;
  var sumSq = 0.0;
  for (var i = 0; i < length; i++) {
    final white = rng.nextDouble() * 2.0 - 1.0;
    lp = 0.88 * lp + 0.12 * white;
    raw[i] = lp;
    sumSq += lp * lp;
  }
  final rms = math.sqrt(sumSq / length);
  final scale = rms > 1e-9 ? targetRms / rms : 0.0;
  final out = Float32List(length);
  for (var i = 0; i < length; i++) {
    out[i] = (raw[i] * scale).clamp(-1.0, 1.0);
  }
  return out;
}

class _NoopSeedLoader extends CatalogSeedLoader {
  _NoopSeedLoader(CatalogStore store) : super(catalogStore: store);

  @override
  Future<bool> seedIfEmpty() async => false;
}

class _FakeMicrophoneStream implements MicrophoneStream {
  _FakeMicrophoneStream({
    this.startResult = const MicrophoneStartResult(
      status: MicrophoneStartStatus.started,
    ),
  });

  MicrophoneStartResult startResult;
  final StreamController<MicrophoneAudioChunk> _controller =
      StreamController<MicrophoneAudioChunk>.broadcast();
  bool started = false;
  bool stopped = false;

  void emitWindow(Float32List samples, {int sampleRate = 44100}) {
    _controller.add(
      MicrophoneAudioChunk(
        samples: samples,
        sampleRate: sampleRate,
        isFullWindow: true,
      ),
    );
  }

  /// Emits [count] consecutive overlapping frames of a steady note (~23 ms
  /// apart) so multi-frame onset confirmation locks on like real mic audio.
  void emitToneBurst(
    double freqHz, {
    int count = 4,
    double gain = 0.25,
    int sampleRate = 44100,
  }) {
    for (var i = 0; i < count; i++) {
      emitWindow(
        _synthTone(
          freqHz,
          gain: gain,
          sampleRate: sampleRate,
          phaseOffset: i * 0.7,
        ),
        sampleRate: sampleRate,
      );
    }
  }

  @override
  Stream<MicrophoneAudioChunk> get chunks => _controller.stream;

  @override
  Future<MicrophoneStartResult> start({int windowSize = 4096}) async {
    started = startResult.isStarted;
    return startResult;
  }

  @override
  Future<void> stop() async {
    stopped = true;
    started = false;
  }

  @override
  void dispose() {
    unawaited(_controller.close());
  }
}

void main() {
  group('Chromatic Pitch Detector DSP', () {
    test(
      'detects all 12 chromatic pitch classes and octaves across instruments within +-1.5 cents',
      () {
        final detector = GuitarPitchDetector(windowSize: 4096);
        final testNotes = <(int midi, String expectedEn)>[
          (28, 'E1'), // 4-string bass E1 (41.2 Hz)
          (40, 'E2'), // Guitar low E2 (82.4 Hz)
          (45, 'A2'), // 110 Hz
          (50, 'D3'), // 146.8 Hz
          (54, 'F#3'), // 185.0 Hz
          (55, 'G3'), // 196.0 Hz
          (58, 'Bb3'), // 233.1 Hz
          (59, 'B3'), // 246.9 Hz
          (60, 'C4'), // Middle C (261.6 Hz)
          (64, 'E4'), // 329.6 Hz
          (69, 'A4'), // Concert A4 (440.0 Hz)
          (72, 'C5'), // 523.3 Hz
          (81, 'A5'), // 880.0 Hz
        ];

        for (final (midi, expectedEn) in testNotes) {
          final targetHz = midiToFrequencyHz(midi);
          final samples = _synthTone(targetHz);
          final res = detector.analyzeWindow(samples, 44100);
          expect(res.hasPitch, isTrue, reason: 'Expected pitch for $expectedEn');
          final errCents = centsBetween(res.frequencyHz!, targetHz).abs();
          expect(
            errCents,
            lessThan(1.5),
            reason:
                '$expectedEn: got ${res.frequencyHz!.toStringAsFixed(2)} Hz vs ${targetHz.toStringAsFixed(2)} Hz',
          );
          final note = nearestChromaticNote(res.frequencyHz!);
          expect(note.midiNote, midi);
          expect(note.formatScientific(ChordsNotation.english), expectedEn);
        }
      },
    );

    test(
      'detects quiet acoustic low E2 and D3 signals with responsive meter level',
      () {
        final detector = GuitarPitchDetector(windowSize: 4096);

        // Quiet low E2 (~82.4 Hz, RMS ~0.004) and quiet D3 (~146.8 Hz, RMS ~0.003).
        final quietE2 = _synthTone(82.4068892282175, gain: 0.0045);
        final e2Res = detector.analyzeWindow(quietE2, 44100);
        expect(e2Res.hasPitch, isTrue);
        expect(
          centsBetween(e2Res.frequencyHz!, 82.4068892282175).abs(),
          lessThan(2.0),
        );
        expect(rmsToMeterLevel(e2Res.rms), greaterThan(0.20));

        final quietD3 = _synthTone(146.8323839587038, gain: 0.0035);
        final d3Res = detector.analyzeWindow(quietD3, 44100);
        expect(d3Res.hasPitch, isTrue);
        expect(
          centsBetween(d3Res.frequencyHz!, 146.8323839587038).abs(),
          lessThan(2.0),
        );
        expect(rmsToMeterLevel(d3Res.rms), greaterThan(0.15));
      },
    );

    test(
      'avoids octave-up and sub-octave errors on low E2 with weak fundamental and 50 Hz hum',
      () {
        final detector = GuitarPitchDetector(windowSize: 4096);
        const lowE = 82.4068892282175;
        final samples = _synthTone(
          lowE,
          h1: 0.35,
          h2: 1.0,
          h3: 0.55,
          h4: 0.25,
          hum50Hz: 0.12,
        );
        final res = detector.analyzeWindow(samples, 44100);
        expect(res.hasPitch, isTrue);
        expect(centsBetween(res.frequencyHz!, lowE).abs(), lessThan(2.0));
      },
    );

    test('formats chromatic notes according to active ChordsNotation', () {
      final a4 = nearestChromaticNote(440.0);
      expect(a4.formatScientific(ChordsNotation.english), 'A4');
      expect(a4.formatScientific(ChordsNotation.german), 'A4');
      expect(a4.formatScientific(ChordsNotation.solfege), 'La4');

      final b3 = nearestChromaticNote(246.94165062806206);
      expect(b3.formatScientific(ChordsNotation.english), 'B3');
      expect(b3.formatScientific(ChordsNotation.german), 'H3');
      expect(b3.formatScientific(ChordsNotation.germanIs), 'H3');
      expect(b3.formatScientific(ChordsNotation.dutch), 'B3');
      expect(b3.formatScientific(ChordsNotation.solfege), 'Si3');

      final bb3 = nearestChromaticNote(233.08188075904496);
      expect(bb3.formatScientific(ChordsNotation.english), 'Bb3');
      expect(bb3.formatScientific(ChordsNotation.german), 'B3');
      expect(bb3.formatScientific(ChordsNotation.dutch), 'Bes3');

      final fSharp3 = nearestChromaticNote(184.9972113558172);
      expect(fSharp3.formatScientific(ChordsNotation.english), 'F#3');
      expect(fSharp3.formatScientific(ChordsNotation.german), 'F#3');
      expect(fSharp3.formatScientific(ChordsNotation.germanIs), 'Fis3');
    });

    test(
      'rejects silence, white noise, colored room noise, and quiet 50/60 Hz mains hum',
      () {
        final detector = GuitarPitchDetector(windowSize: 4096);
        final silence = Float32List(4096);
        expect(detector.analyzeWindow(silence, 44100).hasPitch, isFalse);

        final rng = math.Random(42);
        final noise = Float32List.fromList(
          List<double>.generate(4096, (_) => (rng.nextDouble() * 2 - 1) * 0.2),
        );
        expect(detector.analyzeWindow(noise, 44100).hasPitch, isFalse);

        // Low-frequency colored room/fan noise across multiple random seeds.
        for (var seed = 1; seed <= 12; seed++) {
          final colored = _synthColoredNoise(seed: seed, targetRms: 0.03);
          expect(
            detector.analyzeWindow(colored, 44100).hasPitch,
            isFalse,
            reason: 'Colored noise (seed $seed) should not trigger a pitch',
          );
        }

        // Moderate 50 Hz and 60 Hz AC mains hum.
        final hum50 = _synthTone(50.0, gain: 0.015, h2: 0, h3: 0, h4: 0);
        expect(detector.analyzeWindow(hum50, 44100).hasPitch, isFalse);

        final hum60 = _synthTone(60.0, gain: 0.015, h2: 0, h3: 0, h4: 0);
        expect(detector.analyzeWindow(hum60, 44100).hasPitch, isFalse);
      },
    );

    test(
      'TunerAudioRingBuffer accumulates 1024-sample hops into 4096-sample windows',
      () {
        final ring = TunerAudioRingBuffer(windowSize: 4096);
        final full = _synthTone(146.8323839587038, length: 4096);
        Float32List? ready;
        for (var i = 0; i < 4; i++) {
          ready = ring.push(full.sublist(i * 1024, (i + 1) * 1024));
          if (i < 3) {
            expect(ready, isNull);
          }
        }
        expect(ready, isNotNull);
        final res = GuitarPitchDetector(
          windowSize: 4096,
        ).analyzeWindow(ready!, 44100);
        expect(res.hasPitch, isTrue);
        expect(
          centsBetween(res.frequencyHz!, 146.8323839587038).abs(),
          lessThan(1.0),
        );
      },
    );
  });

  group('GuitarTunerTracker Stability & Noise Rejection', () {
    test(
      'requires multi-frame onset confirmation so 1-2 frame transients never hijack the display',
      () {
        final tracker = GuitarTunerTracker();
        var t = DateTime(2026, 1, 1);

        // Single stray frame of A4 followed by silence -> rejected.
        expect(tracker.processWindow(_synthTone(440.0), 44100, now: t), isNull);
        t = t.add(const Duration(milliseconds: 24));
        expect(tracker.processWindow(Float32List(4096), 44100, now: t), isNull);

        // Two stray frames of different notes -> rejected.
        t = t.add(const Duration(milliseconds: 24));
        expect(tracker.processWindow(_synthTone(330.0), 44100, now: t), isNull);
        t = t.add(const Duration(milliseconds: 24));
        expect(tracker.processWindow(_synthTone(246.94), 44100, now: t), isNull);
        expect(tracker.activeNote, isNull);

        // Three consecutive steady A4 frames -> locks cleanly!
        TunerReading? locked;
        for (var i = 0; i < 3; i++) {
          t = t.add(const Duration(milliseconds: 24));
          locked = tracker.processWindow(
            _synthTone(440.0, phaseOffset: i * 0.5),
            44100,
            now: t,
          );
        }
        expect(locked, isNotNull);
        expect(locked!.targetNote.formatScientific(ChordsNotation.english), 'A4');
        expect(locked.smoothedCents.abs(), lessThan(1.5));
      },
    );

    test(
      'suppresses transient octave-up harmonic glitches during acoustic E2 decay',
      () {
        final tracker = GuitarTunerTracker();
        var t = DateTime(2026, 1, 1);
        const lowE = 82.4068892282175;
        const octaveE = lowE * 2.0;

        // Lock onto low E2.
        TunerReading? reading;
        for (var i = 0; i < 4; i++) {
          t = t.add(const Duration(milliseconds: 24));
          reading = tracker.processWindow(
            _synthTone(lowE, gain: 0.2, phaseOffset: i * 0.4),
            44100,
            now: t,
          );
        }
        expect(reading?.targetNote.formatScientific(ChordsNotation.english), 'E2');

        // Inject 3 frames of 2nd harmonic (E3) -> must NOT jump off E2!
        for (var i = 0; i < 3; i++) {
          t = t.add(const Duration(milliseconds: 24));
          final glitchRes = tracker.processWindow(
            _synthTone(octaveE, gain: 0.12, phaseOffset: i * 0.4),
            44100,
            now: t,
          );
          expect(glitchRes, isNull);
          expect(
            tracker.activeNote?.formatScientific(ChordsNotation.english),
            'E2',
          );
        }

        // Continuing E2 sustain stays seamlessly locked on E2.
        t = t.add(const Duration(milliseconds: 24));
        final resumed = tracker.processWindow(
          _synthTone(lowE, gain: 0.15),
          44100,
          now: t,
        );
        expect(resumed, isNotNull);
        expect(resumed!.targetNote.formatScientific(ChordsNotation.english), 'E2');
      },
    );

    test(
      'adaptive noise floor suppresses continuous room noise while cleanly tracking a guitar pluck',
      () {
        final tracker = GuitarTunerTracker();
        var t = DateTime(2026, 1, 1);

        // Feed 25 frames (~600 ms) of constant colored room noise at RMS 0.018.
        for (var i = 0; i < 25; i++) {
          t = t.add(const Duration(milliseconds: 24));
          final noise = _synthColoredNoise(seed: 100 + i, targetRms: 0.018);
          final res = tracker.processWindow(noise, 44100, now: t);
          expect(res, isNull);
        }
        // Adaptive noise floor should have risen above the initial quiet baseline.
        expect(tracker.noiseFloorRms, greaterThan(0.008));

        // Now play a real guitar A2 (110 Hz) at RMS ~0.18 mixed with that same room noise.
        TunerReading? reading;
        for (var i = 0; i < 5; i++) {
          t = t.add(const Duration(milliseconds: 24));
          final tone = _synthTone(110.0, gain: 0.22, phaseOffset: i * 0.5);
          final noise = _synthColoredNoise(seed: 200 + i, targetRms: 0.018);
          final mixed = Float32List(4096);
          for (var j = 0; j < 4096; j++) {
            mixed[j] = (tone[j] + noise[j]).clamp(-1.0, 1.0);
          }
          reading = tracker.processWindow(mixed, 44100, now: t);
        }
        expect(reading, isNotNull);
        expect(reading!.targetNote.formatScientific(ChordsNotation.english), 'A2');
        expect(reading.smoothedCents.abs(), lessThan(5.0));
      },
    );

    test(
      'median + One-Euro filter damps jitter on steady pitch and tracks tuning peg changes smoothly',
      () {
        final tracker = GuitarTunerTracker();
        var t = DateTime(2026, 1, 1);

        // Lock onto A4.
        for (var i = 0; i < 4; i++) {
          t = t.add(const Duration(milliseconds: 24));
          tracker.processWindow(_synthTone(440.0), 44100, now: t);
        }

        // Feed alternating +-6 cent jitter around A4; smoothed output must stay calm.
        final outputs = <double>[];
        for (var i = 0; i < 14; i++) {
          t = t.add(const Duration(milliseconds: 24));
          final jitterCents = i.isEven ? 6.0 : -6.0;
          final hz = 440.0 * math.pow(2.0, jitterCents / 1200.0).toDouble();
          final res = tracker.processWindow(_synthTone(hz), 44100, now: t);
          if (res != null) {
            outputs.add(res.smoothedCents);
          }
        }
        expect(outputs, isNotEmpty);
        for (final c in outputs) {
          expect(c.abs(), lessThan(3.0));
        }

        // Now steadily tune sharp to +25 cents; One-Euro filter should follow closely.
        final targetHz = 440.0 * math.pow(2.0, 25.0 / 1200.0).toDouble();
        TunerReading? last;
        for (var i = 0; i < 12; i++) {
          t = t.add(const Duration(milliseconds: 24));
          last = tracker.processWindow(_synthTone(targetHz), 44100, now: t);
        }
        expect(last, isNotNull);
        expect(last!.smoothedCents, greaterThan(18.0));
        expect(last.frequencyHz, greaterThan(444.5));
      },
    );

    test('TunerSensitivity.low applies a stricter gate than high sensitivity', () {
      final lowTracker = GuitarTunerTracker(sensitivity: TunerSensitivity.low);
      final highTracker = GuitarTunerTracker(sensitivity: TunerSensitivity.high);
      var t = DateTime(2026, 1, 1);

      TunerReading? lowRes;
      TunerReading? highRes;
      for (var i = 0; i < 5; i++) {
        t = t.add(const Duration(milliseconds: 24));
        // Soft tone (~RMS 0.005): below Low gate (0.011), above High gate (0.0022).
        final softA4 = _synthTone(440.0, gain: 0.0055, phaseOffset: i * 0.4);
        lowRes = lowTracker.processWindow(softA4, 44100, now: t);
        highRes = highTracker.processWindow(softA4, 44100, now: t);
      }
      expect(lowRes, isNull);
      expect(highRes, isNotNull);
      expect(highRes!.targetNote.formatScientific(ChordsNotation.english), 'A4');
    });
  });

  group('Chromatic TunerScreen UI & Notation', () {
    testWidgets(
      'shows A4 & 440.0 Hz, adapts B->H for German notation, detects quiet low E2, and supports sensitivity menu',
      (tester) async {
        final db = SongbookDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final catalogStore = DriftCatalogStore(db);
        final userStore = DriftUserDataStore(db);
        // Set German notation so B3 renders as H3.
        await userStore.saveSettings(
          AppSettings(chordsNotation: ChordsNotation.german),
        );
        final fakeMic = _FakeMicrophoneStream();
        addTearDown(fakeMic.dispose);

        final router = createAppRouter(initialLocation: AppRoutes.top);
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              songbookDatabaseProvider.overrideWithValue(db),
              catalogStoreProvider.overrideWithValue(catalogStore),
              userDataStoreProvider.overrideWithValue(userStore),
              secureKvStoreProvider.overrideWithValue(InMemorySecureKvStore()),
              catalogSeedLoaderProvider.overrideWithValue(
                _NoopSeedLoader(catalogStore),
              ),
              microphoneStreamProvider.overrideWithValue(fakeMic),
              appRouterProvider.overrideWithValue(router),
            ],
            child: const SongbookApp(),
          ),
        );
        await tester.pumpAndSettle();

        // Open side drawer -> Tools -> Chromatic Tuner.
        await tester.tap(find.byTooltip('Open navigation menu'));
        await tester.pumpAndSettle();
        final drawerFinder = find.byType(Drawer);
        final drawerScroll = find.descendant(
          of: drawerFinder,
          matching: find.byType(Scrollable),
        );
        await tester.scrollUntilVisible(
          find.descendant(
            of: drawerFinder,
            matching: find.text('Chromatic Tuner'),
          ),
          200,
          scrollable: drawerScroll,
        );
        await tester.tap(
          find.descendant(
            of: drawerFinder,
            matching: find.text('Chromatic Tuner'),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Chromatic Tuner'), findsOneWidget);
        expect(fakeMic.started, isTrue);
        expect(
          find.byKey(const ValueKey<String>('tuner_moving_plot')),
          findsOneWidget,
        );
        expect(find.text('Play any note'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('tuner_sensitivity_menu')),
          findsOneWidget,
        );
        // No guitar headstock lock panel or Auto switch.
        expect(
          find.byKey(const ValueKey<String>('tuner_auto_switch')),
          findsNothing,
        );
        expect(find.byKey(const ValueKey<String>('tuner_peg_6')), findsNothing);

        // 1. Emit 440 Hz burst -> displays A4, 440.0 Hz, and In tune!
        fakeMic.emitToneBurst(440.0);
        await tester.pump();
        await tester.pump();
        expect(
          tester
              .widget<Text>(
                find.byKey(const ValueKey<String>('tuner_active_note')),
              )
              .data,
          'A4',
        );
        expect(
          tester
              .widget<Text>(
                find.byKey(const ValueKey<String>('tuner_freq_text')),
              )
              .data,
          '440.0 Hz',
        );
        expect(find.text('In tune!'), findsOneWidget);

        // 2. Emit B3 (246.94 Hz) burst -> German notation displays H3!
        fakeMic.emitToneBurst(246.94165062806206);
        await tester.pump();
        await tester.pump();
        expect(
          tester
              .widget<Text>(
                find.byKey(const ValueKey<String>('tuner_active_note')),
              )
              .data,
          'H3',
        );
        expect(
          tester
              .widget<Text>(
                find.byKey(const ValueKey<String>('tuner_freq_text')),
              )
              .data,
          '246.9 Hz',
        );

        // 3. Emit quiet flat low E2 (-18 cents, soft acoustic gain) -> detects E2 & moves meter!
        final flatE2 =
            82.4068892282175 * math.pow(2.0, -18.0 / 1200.0).toDouble();
        fakeMic.emitToneBurst(flatE2, gain: 0.008);
        await tester.pump();
        await tester.pump();
        expect(
          tester
              .widget<Text>(
                find.byKey(const ValueKey<String>('tuner_active_note')),
              )
              .data,
          'E2',
        );
        expect(find.text('Too low · tighten'), findsOneWidget);
        final meter = tester.widget<LinearProgressIndicator>(
          find.byKey(const ValueKey<String>('tuner_level_bar')),
        );
        expect(meter.value, greaterThan(0.20));

        // 4. Switch sensitivity to Low via AppBar popup menu.
        await tester.tap(
          find.byKey(const ValueKey<String>('tuner_sensitivity_menu')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Low · Noisy room'));
        await tester.pumpAndSettle();
        expect(find.text('Low'), findsOneWidget);
      },
    );

    testWidgets('shows permission error card when microphone access is denied', (
      tester,
    ) async {
      final db = SongbookDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final catalogStore = DriftCatalogStore(db);
      final deniedMic = _FakeMicrophoneStream(
        startResult: const MicrophoneStartResult(
          status: MicrophoneStartStatus.permissionDenied,
        ),
      );
      addTearDown(deniedMic.dispose);

      final router = createAppRouter(initialLocation: AppRoutes.tuner);
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            songbookDatabaseProvider.overrideWithValue(db),
            secureKvStoreProvider.overrideWithValue(InMemorySecureKvStore()),
            catalogSeedLoaderProvider.overrideWithValue(
              _NoopSeedLoader(catalogStore),
            ),
            microphoneStreamProvider.overrideWithValue(deniedMic),
            appRouterProvider.overrideWithValue(router),
          ],
          child: const SongbookApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Microphone permission required'), findsOneWidget);
      expect(find.text('Enable microphone'), findsOneWidget);
    });
  });
}
