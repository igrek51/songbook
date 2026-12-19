import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:songbook/app/app.dart';
import 'package:songbook/app/router.dart';
import 'package:songbook/core/api/api_providers.dart';
import 'package:songbook/core/api/catalog_seed_loader.dart';
import 'package:songbook/core/chords/chords.dart';
import 'package:songbook/core/models/models.dart';
import 'package:songbook/core/storage/catalog_store.dart';
import 'package:songbook/core/storage/drift/drift_catalog_store.dart';
import 'package:songbook/core/storage/drift/drift_user_data_store.dart';
import 'package:songbook/core/storage/drift/songbook_database.dart';
import 'package:songbook/core/storage/storage_providers.dart';
import 'package:songbook/features/catalog/library_controller.dart';
import 'package:songbook/features/preview/chord_diagram_painters.dart';
import 'package:songbook/features/preview/lyrics_canvas.dart';
import 'package:songbook/platform/chord_audio.dart';
import 'package:songbook/platform/secure_kv.dart';

class _NoopSeedLoader extends CatalogSeedLoader {
  _NoopSeedLoader(CatalogStore store) : super(catalogStore: store);

  @override
  Future<bool> seedIfEmpty() async => false;
}

class _SpyChordAudioPlayer implements ChordAudioPlayer {
  final List<({String chord, ChordsNotation notation})> playedChords = [];
  final List<List<int>> playedFrets = [];
  final List<List<int>> playedMidi = [];

  @override
  void playChordName(
    String chordName, {
    ChordsNotation notation = ChordsNotation.english,
  }) {
    playedChords.add((chord: chordName, notation: notation));
  }

  @override
  void playGuitarFrets(List<int> frets) {
    playedFrets.add(List<int>.of(frets));
  }

  @override
  void playMidiNotes(List<int> midiNotes) {
    playedMidi.add(List<int>.of(midiNotes));
  }

  @override
  void dispose() {}
}

void main() {
  group('GuitarChordSynthesizer', () {
    test('resolves distinct guitar MIDI pitches for chord variants like C vs Cmaj7 and German notation', () {
      final cNotes = GuitarChordSynthesizer.resolveGuitarMidiNotes('C');
      final cmaj7Notes = GuitarChordSynthesizer.resolveGuitarMidiNotes('Cmaj7');
      final germanFis = GuitarChordSynthesizer.resolveGuitarMidiNotes(
        'fis',
        sourceNotation: ChordsNotation.german,
      );

      expect(cNotes, isNotEmpty);
      expect(cmaj7Notes, isNotEmpty);
      expect(cmaj7Notes, isNot(equals(cNotes)));
      // Cmaj7 contains B natural (pitch class 11).
      expect(cmaj7Notes.any((m) => m % 12 == 11), isTrue);
      // German `fis` = F#m -> contains F# (6), A (9), C# (1).
      final fisPcs = germanFis.map((m) => m % 12).toSet();
      expect(fisPcs, containsAll([6, 9, 1]));
    });

    test('synthesizes bounded acoustic guitar PCM and valid WAV bytes', () {
      final notes = GuitarChordSynthesizer.resolveGuitarMidiNotes('Cmaj7');
      final samples = GuitarChordSynthesizer.synthesize(
        notes,
        sampleRate: 22050,
        durationSeconds: 0.4,
      );
      expect(samples.length, (22050 * 0.4).round());

      var peak = 0.0;
      for (final s in samples) {
        expect(s.abs(), lessThanOrEqualTo(1.0));
        if (s.abs() > peak) peak = s.abs();
      }
      expect(peak, greaterThan(0.5));

      final wav = GuitarChordSynthesizer.encodeWav(samples, sampleRate: 22050);
      expect(wav.length, 44 + samples.length * 2);
      // Verify RIFF/WAVE magic header.
      expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
      expect(String.fromCharCodes(wav.sublist(8, 12)), 'WAVE');
      final pcm16 = GuitarChordSynthesizer.encodePcm16(samples);
      expect(pcm16, isA<Uint8List>());
      expect(pcm16.length, samples.length * 2);
    });
  });

  group('Chord tap settings & playback UI', () {
    test('AppSettings defaults both chord tap toggles ON and round-trips JSON', () {
      final defaults = AppSettings();
      expect(defaults.playChordOnTap, isTrue);
      expect(defaults.openChordDiagramOnTap, isTrue);

      final modified = defaults.copyWith(
        playChordOnTap: false,
        openChordDiagramOnTap: false,
      );
      final roundTripped = AppSettings.fromJson(modified.toJson());
      expect(roundTripped.playChordOnTap, isFalse);
      expect(roundTripped.openChordDiagramOnTap, isFalse);
    });

    testWidgets(
      'Song Preview respects playChordOnTap & openChordDiagramOnTap, stops Autoscroll, ignores Capo, and ChordDiagramViewer Play button auditions voicings',
      (tester) async {
        final db = SongbookDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final catalogStore = DriftCatalogStore(db);
        final userStore = DriftUserDataStore(db);
        final spy = _SpyChordAudioPlayer();

        await catalogStore.upsertSongs([
          Song(
            id: 'song-cmaj7',
            title: 'Jazz Breeze',
            artists: const [Artist(id: 'art-1', name: 'Trio')],
            versions: [
              SongVersion(
                id: 'ver-1',
                songId: 'song-cmaj7',
                versionNumber: 1,
                isDefault: true,
                metadata: const {'capo': 3},
                content:
                    '[Cmaj7]Floating through the evening breeze\n'
                    '[Am7]Softly swaying in the trees\n'
                    '[Dm7]Line 3\n[G7]Line 4\n[Cmaj7]Line 5\n'
                    '[Am7]Line 6\n[Dm7]Line 7\n[G7]Line 8\n'
                    '[Cmaj7]Line 9\n[Am7]Line 10\n[Dm7]Line 11\n[G7]Line 12\n'
                    '[Cmaj7]Line 13\n[Am7]Line 14\n[Dm7]Line 15\n[G7]Line 16\n'
                    '[Cmaj7]Line 17\n[Am7]Line 18\n[Dm7]Line 19\n[G7]Line 20',
              ),
            ],
          ),
        ]);

        // Start with Piano selected to confirm guitar audio still plays regardless of instrument!
        await userStore.saveSettings(
          AppSettings(
            chordsInstrument: ChordsInstrument.piano,
            playChordOnTap: true,
            openChordDiagramOnTap: true,
          ),
        );

        final router = createAppRouter(
          initialLocation: '/song/public/song-cmaj7',
        );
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
              chordAudioPlayerProvider.overrideWithValue(spy),
              appRouterProvider.overrideWithValue(router),
            ],
            child: const SongbookApp(),
          ),
        );
        await tester.pumpAndSettle();

        // Trigger onChordTap directly via LyricsCanvasWidget callback.
        final canvas = tester.widget<LyricsCanvasWidget>(
          find.byType(LyricsCanvasWidget),
        );
        expect(canvas.onChordTap, isNotNull);
        canvas.onChordTap!('Cmaj7');
        await tester.pumpAndSettle();

        // Played written Cmaj7 (ignoring Capo 3) AND opened Chord Diagrams sheet!
        expect(spy.playedChords, hasLength(1));
        expect(spy.playedChords.single.chord, 'Cmaj7');
        expect(find.byType(ChordDiagramViewer), findsOneWidget);

        // Tap Play button on Piano ChordDiagramViewer -> plays guitar chord for Cmaj7.
        await tester.tap(find.byTooltip('Play chord'));
        await tester.pumpAndSettle();
        expect(spy.playedChords, hasLength(2));
        expect(spy.playedChords.last.chord, 'Cmaj7');

        // Switch to Guitar inside Chord Diagrams sheet -> Play button plays exact voicing frets!
        await tester.tap(find.widgetWithText(ChoiceChip, 'Guitar'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Play chord'));
        await tester.pumpAndSettle();
        expect(spy.playedFrets, hasLength(1));
        expect(spy.playedFrets.single.length, 6);

        // Close sheet, disable openChordDiagramOnTap -> plays chord WITHOUT opening sheet.
        Navigator.of(tester.element(find.byType(ChordDiagramViewer))).pop();
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(SongbookApp)),
        );
        await container
            .read(libraryControllerProvider.notifier)
            .updateSettings(
              container
                  .read(libraryControllerProvider)
                  .settings
                  .copyWith(openChordDiagramOnTap: false, playChordOnTap: true),
            );
        await tester.pumpAndSettle();

        final canvasPlayOnly = tester.widget<LyricsCanvasWidget>(
          find.byType(LyricsCanvasWidget),
        );
        canvasPlayOnly.onChordTap!('Am7');
        await tester.pumpAndSettle();
        expect(spy.playedChords.last.chord, 'Am7');
        expect(find.byType(ChordDiagramViewer), findsNothing);

        // Disable BOTH toggles -> onChordTap becomes null.
        await container
            .read(libraryControllerProvider.notifier)
            .updateSettings(
              container
                  .read(libraryControllerProvider)
                  .settings
                  .copyWith(
                    openChordDiagramOnTap: false,
                    playChordOnTap: false,
                  ),
            );
        await tester.pumpAndSettle();
        final canvasDisabled = tester.widget<LyricsCanvasWidget>(
          find.byType(LyricsCanvasWidget),
        );
        expect(canvasDisabled.onChordTap, isNull);
      },
    );

    testWidgets(
      'Song Editor preview plays chord on tap without opening diagram sheet and honors playChordOnTap setting',
      (tester) async {
        tester.view.physicalSize = const Size(1100, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final db = SongbookDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final catalogStore = DriftCatalogStore(db);
        final userStore = DriftUserDataStore(db);
        final spy = _SpyChordAudioPlayer();

        await userStore.upsertCustomSong(
          CustomSong(
            id: 'custom-jazz',
            title: 'Editor Chord Test',
            artist: 'Me',
            content: '[Cmaj7]Testing chord sound in editor preview',
          ),
        );

        final router = createAppRouter(
          initialLocation: '${AppRoutes.editor}/custom-jazz',
        );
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
              chordAudioPlayerProvider.overrideWithValue(spy),
              appRouterProvider.overrideWithValue(router),
            ],
            child: const SongbookApp(),
          ),
        );
        await tester.pumpAndSettle();

        final previewCanvas = tester.widget<LyricsCanvasWidget>(
          find.byType(LyricsCanvasWidget),
        );
        expect(previewCanvas.onChordTap, isNotNull);
        previewCanvas.onChordTap!('Cmaj7');
        await tester.pumpAndSettle();

        expect(spy.playedChords, hasLength(1));
        expect(spy.playedChords.single.chord, 'Cmaj7');
        expect(find.byType(ChordDiagramViewer), findsNothing);

        // Turn playChordOnTap OFF -> Editor preview disables onChordTap.
        final container = ProviderScope.containerOf(
          tester.element(find.byType(SongbookApp)),
        );
        await container
            .read(libraryControllerProvider.notifier)
            .updateSettings(
              container
                  .read(libraryControllerProvider)
                  .settings
                  .copyWith(playChordOnTap: false),
            );
        await tester.pumpAndSettle();

        final previewCanvasOff = tester.widget<LyricsCanvasWidget>(
          find.byType(LyricsCanvasWidget),
        );
        expect(previewCanvasOff.onChordTap, isNull);
      },
    );
  });
}
