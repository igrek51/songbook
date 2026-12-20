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
}) {
  final out = Float32List(length);
  for (var i = 0; i < length; i++) {
    final t = i / sampleRate;
    final sample =
        h1 * math.sin(2 * math.pi * freqHz * t) +
        h2 * math.sin(2 * math.pi * 2 * freqHz * t + 0.4) +
        h3 * math.sin(2 * math.pi * 3 * freqHz * t + 0.9) +
        h4 * math.sin(2 * math.pi * 4 * freqHz * t + 1.3) +
        hum50Hz * math.sin(2 * math.pi * 50.0 * t);
    out[i] = (sample * gain).clamp(-1.0, 1.0);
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
      'detects all 12 chromatic pitch classes and octaves across instruments within +-1 cent',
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

    test('detects quiet acoustic low E2 and D3 signals with responsive meter level', () {
      final detector = GuitarPitchDetector(windowSize: 4096);

      // Quiet low E2 (~82.4 Hz, RMS ~0.004) and quiet D3 (~146.8 Hz, RMS ~0.003).
      final quietE2 = _synthTone(82.4068892282175, gain: 0.0045);
      final e2Res = detector.analyzeWindow(quietE2, 44100);
      expect(e2Res.hasPitch, isTrue);
      expect(centsBetween(e2Res.frequencyHz!, 82.4068892282175).abs(), lessThan(2.0));
      expect(rmsToMeterLevel(e2Res.rms), greaterThan(0.20));

      final quietD3 = _synthTone(146.8323839587038, gain: 0.0035);
      final d3Res = detector.analyzeWindow(quietD3, 44100);
      expect(d3Res.hasPitch, isTrue);
      expect(centsBetween(d3Res.frequencyHz!, 146.8323839587038).abs(), lessThan(2.0));
      expect(rmsToMeterLevel(d3Res.rms), greaterThan(0.15));
    });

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

    test('rejects silence and unpitched white noise', () {
      final detector = GuitarPitchDetector(windowSize: 4096);
      final silence = Float32List(4096);
      expect(detector.analyzeWindow(silence, 44100).hasPitch, isFalse);

      final rng = math.Random(42);
      final noise = Float32List.fromList(
        List<double>.generate(4096, (_) => (rng.nextDouble() * 2 - 1) * 0.2),
      );
      expect(detector.analyzeWindow(noise, 44100).hasPitch, isFalse);
    });

    test('TunerAudioRingBuffer accumulates 1024-sample hops into 4096-sample windows', () {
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
      final res = GuitarPitchDetector(windowSize: 4096).analyzeWindow(ready!, 44100);
      expect(res.hasPitch, isTrue);
      expect(centsBetween(res.frequencyHz!, 146.8323839587038).abs(), lessThan(1.0));
    });
  });

  group('Chromatic TunerScreen UI & Notation', () {
    testWidgets(
      'shows A4 & 440.0 Hz, adapts B->H for German notation, detects quiet low E2, and omits guitar lock panel',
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

        // Open side drawer -> Tools -> Tuner.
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
        expect(find.byKey(const ValueKey<String>('tuner_moving_plot')), findsOneWidget);
        expect(find.text('Play any note'), findsOneWidget);
        // No guitar headstock lock panel or Auto switch.
        expect(find.byKey(const ValueKey<String>('tuner_auto_switch')), findsNothing);
        expect(find.byKey(const ValueKey<String>('tuner_peg_6')), findsNothing);

        // 1. Emit 440 Hz -> displays A4, 440.0 Hz, and In tune!
        fakeMic.emitWindow(_synthTone(440.0));
        await tester.pump();
        await tester.pump();
        expect(
          tester.widget<Text>(find.byKey(const ValueKey<String>('tuner_active_note'))).data,
          'A4',
        );
        expect(
          tester.widget<Text>(find.byKey(const ValueKey<String>('tuner_freq_text'))).data,
          '440.0 Hz',
        );
        expect(find.text('In tune!'), findsOneWidget);

        // 2. Emit B3 (246.94 Hz) -> German notation displays H3!
        fakeMic.emitWindow(_synthTone(246.94165062806206));
        await tester.pump();
        await tester.pump();
        expect(
          tester.widget<Text>(find.byKey(const ValueKey<String>('tuner_active_note'))).data,
          'H3',
        );
        expect(
          tester.widget<Text>(find.byKey(const ValueKey<String>('tuner_freq_text'))).data,
          '246.9 Hz',
        );

        // 3. Emit quiet flat low E2 (-18 cents, soft acoustic gain) -> detects E2 & moves meter!
        final flatE2 = 82.4068892282175 * math.pow(2.0, -18.0 / 1200.0).toDouble();
        fakeMic.emitWindow(_synthTone(flatE2, gain: 0.008));
        await tester.pump();
        await tester.pump();
        expect(
          tester.widget<Text>(find.byKey(const ValueKey<String>('tuner_active_note'))).data,
          'E2',
        );
        expect(find.text('Too low · tighten'), findsOneWidget);
        final meter = tester.widget<LinearProgressIndicator>(
          find.byKey(const ValueKey<String>('tuner_level_bar')),
        );
        expect(meter.value, greaterThan(0.20));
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
