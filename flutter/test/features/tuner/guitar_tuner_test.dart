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
import 'package:songbook/platform/chord_audio.dart';
import 'package:songbook/platform/microphone_stream.dart';
import 'package:songbook/platform/secure_kv.dart';

Float32List _synthGuitarTone(
  double freqHz, {
  int length = 4096,
  int sampleRate = 44100,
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
    out[i] = (sample * 0.25).clamp(-1.0, 1.0);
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

class _SpyAudioPlayer implements ChordAudioPlayer {
  final List<List<int>> playedMidi = [];

  @override
  void playChordName(
    String chordName, {
    ChordsNotation notation = ChordsNotation.english,
  }) {}

  @override
  void playGuitarFrets(List<int> frets) {}

  @override
  void playMidiNotes(List<int> midiNotes) {
    playedMidi.add(List<int>.of(midiNotes));
  }

  @override
  void dispose() {}
}

void main() {
  group('GuitarPitchDetector DSP', () {
    test(
      'detects all 6 standard guitar strings (E A D G B e) within +-1 cent',
      () {
        final detector = GuitarPitchDetector(windowSize: 4096);
        for (final spec in kStandardGuitarStrings) {
          final samples = _synthGuitarTone(spec.frequencyHz);
          final res = detector.analyzeWindow(samples, 44100);
          expect(
            res.hasPitch,
            isTrue,
            reason: 'Expected pitch for ${spec.scientificName}',
          );
          final errCents = centsBetween(res.frequencyHz!, spec.frequencyHz).abs();
          expect(
            errCents,
            lessThan(1.0),
            reason:
                '${spec.scientificName}: got ${res.frequencyHz!.toStringAsFixed(2)} Hz '
                'vs ${spec.frequencyHz.toStringAsFixed(2)} Hz (${errCents.toStringAsFixed(2)} cents)',
          );
          expect(res.clarity, greaterThan(0.9));
        }
      },
    );

    test(
      'avoids octave-up and sub-octave errors on low E2 with weak fundamental and 50 Hz hum',
      () {
        final detector = GuitarPitchDetector(windowSize: 4096);
        const lowE = 82.4068892282175;
        // Simulate phone mic with rolled-off 82 Hz fundamental, dominant 2nd harmonic (164.8 Hz), and 50 Hz mains hum.
        final samples = _synthGuitarTone(
          lowE,
          h1: 0.35,
          h2: 1.0,
          h3: 0.55,
          h4: 0.25,
          hum50Hz: 0.12,
        );
        final res = detector.analyzeWindow(samples, 44100);
        expect(res.hasPitch, isTrue);
        final errCents = centsBetween(res.frequencyHz!, lowE).abs();
        expect(
          errCents,
          lessThan(2.0),
          reason: 'Expected ~82.41 Hz, got ${res.frequencyHz}',
        );
      },
    );

    test('measures detuned flat and sharp offsets with sub-cent accuracy', () {
      final detector = GuitarPitchDetector(windowSize: 4096);
      // A2 (110 Hz) tuned -20 cents flat.
      final flatA2 = 110.0 * math.pow(2.0, -20.0 / 1200.0).toDouble();
      final flatRes = detector.analyzeWindow(_synthGuitarTone(flatA2), 44100);
      expect(flatRes.hasPitch, isTrue);
      expect(centsBetween(flatRes.frequencyHz!, 110.0), closeTo(-20.0, 1.0));

      // G3 (196 Hz) tuned +17 cents sharp.
      final sharpG3 = 195.99771799087463 * math.pow(2.0, 17.0 / 1200.0).toDouble();
      final sharpRes = detector.analyzeWindow(_synthGuitarTone(sharpG3), 44100);
      expect(sharpRes.hasPitch, isTrue);
      expect(
        centsBetween(sharpRes.frequencyHz!, 195.99771799087463),
        closeTo(17.0, 1.0),
      );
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
      final full = _synthGuitarTone(146.8323839587038, length: 4096);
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

    test('GuitarTunerTracker confirms in-tune hold and tracks tuned strings', () {
      final tracker = GuitarTunerTracker(
        inTuneHoldDuration: const Duration(milliseconds: 300),
      );
      final e2Samples = _synthGuitarTone(kStandardGuitarStrings[0].frequencyHz);
      final t0 = DateTime(2026, 12, 19, 12, 0, 0);

      final r1 = tracker.processWindow(e2Samples, 44100, now: t0);
      expect(r1, isNotNull);
      expect(r1!.targetString.number, 6);
      expect(r1.isInTune, isTrue);
      expect(tracker.tunedStringNumbers, isEmpty);

      final r2 = tracker.processWindow(
        e2Samples,
        44100,
        now: t0.add(const Duration(milliseconds: 350)),
      );
      expect(r2, isNotNull);
      expect(r2!.inTuneHoldProgress, 1.0);
      expect(tracker.tunedStringNumbers, contains(6));
    });
  });

  group('TunerScreen UI & Drawer integration', () {
    testWidgets(
      'Drawer Tools includes Tuner, live pitch updates moving plot & guidance, and peg tap locks string + plays tone',
      (tester) async {
        final db = SongbookDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final catalogStore = DriftCatalogStore(db);
        final userStore = DriftUserDataStore(db);
        final fakeMic = _FakeMicrophoneStream();
        final spyAudio = _SpyAudioPlayer();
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
              chordAudioPlayerProvider.overrideWithValue(spyAudio),
              appRouterProvider.overrideWithValue(router),
            ],
            child: const SongbookApp(),
          ),
        );
        await tester.pumpAndSettle();

        // Open side drawer -> scroll to Tuner under Tools -> tap it.
        await tester.tap(find.byTooltip('Open navigation menu'));
        await tester.pumpAndSettle();
        final drawerFinder = find.byType(Drawer);
        final drawerScroll = find.descendant(
          of: drawerFinder,
          matching: find.byType(Scrollable),
        );
        await tester.scrollUntilVisible(
          find.descendant(of: drawerFinder, matching: find.text('Tuner')),
          200,
          scrollable: drawerScroll,
        );
        await tester.tap(
          find.descendant(of: drawerFinder, matching: find.text('Tuner')),
        );
        await tester.pumpAndSettle();

        // Tuner screen opened and microphone started listening.
        expect(fakeMic.started, isTrue);
        expect(find.byKey(const ValueKey<String>('tuner_moving_plot')), findsOneWidget);
        expect(find.text('Pluck a string'), findsOneWidget);

        // Emit flat E2 (-18 cents) -> displays "Too low · tighten" on string E.
        final flatE2 =
            kStandardGuitarStrings[0].frequencyHz *
            math.pow(2.0, -18.0 / 1200.0).toDouble();
        fakeMic.emitWindow(_synthGuitarTone(flatE2));
        await tester.pump(const Duration(milliseconds: 20));
        expect(find.text('Too low · tighten'), findsOneWidget);

        // Emit accurate E2 -> settles to "In tune!".
        final exactE2 = _synthGuitarTone(kStandardGuitarStrings[0].frequencyHz);
        for (var i = 0; i < 6; i++) {
          fakeMic.emitWindow(exactE2);
          await tester.pump(const Duration(milliseconds: 30));
        }
        expect(find.text('In tune!'), findsOneWidget);

        // Tap G string peg (#3) -> disables Auto, locks to G3, and plays reference MIDI 55.
        await tester.tap(find.byKey(const ValueKey<String>('tuner_peg_3')));
        await tester.pumpAndSettle();
        final autoSwitch = tester.widget<Switch>(
          find.byKey(const ValueKey<String>('tuner_auto_switch')),
        );
        expect(autoSwitch.value, isFalse);
        expect(spyAudio.playedMidi, isNotEmpty);
        expect(spyAudio.playedMidi.last, [55]);
        expect(find.textContaining('Locked to G3'), findsOneWidget);
      },
    );

    testWidgets(
      'TunerScreen shows permission-required prompt and retries when microphone is denied',
      (tester) async {
        final db = SongbookDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final catalogStore = DriftCatalogStore(db);
        final userStore = DriftUserDataStore(db);
        final fakeMic = _FakeMicrophoneStream(
          startResult: const MicrophoneStartResult(
            status: MicrophoneStartStatus.permissionDenied,
          ),
        );
        addTearDown(fakeMic.dispose);

        final router = createAppRouter(initialLocation: AppRoutes.tuner);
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
              chordAudioPlayerProvider.overrideWithValue(_SpyAudioPlayer()),
              appRouterProvider.overrideWithValue(router),
            ],
            child: const SongbookApp(),
          ),
        );
        await tester.pumpAndSettle();
        await tester.pump();

        expect(find.text('Microphone permission required'), findsOneWidget);
        expect(find.text('Enable microphone'), findsOneWidget);

        // Grant permission and tap Enable microphone -> switches to live plot.
        fakeMic.startResult = const MicrophoneStartResult(
          status: MicrophoneStartStatus.started,
        );
        await tester.tap(find.text('Enable microphone'));
        await tester.pumpAndSettle();
        expect(fakeMic.started, isTrue);
        expect(find.byKey(const ValueKey<String>('tuner_moving_plot')), findsOneWidget);
      },
    );
  });
}
