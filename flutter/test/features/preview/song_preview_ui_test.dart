import 'package:drift/native.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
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
import 'package:songbook/features/cast/cast_controller.dart';
import 'package:songbook/features/cast/cast_models.dart';
import 'package:songbook/features/cast/cast_service.dart';
import 'package:songbook/features/preview/autoscroll_controller.dart';
import 'package:songbook/features/preview/chord_diagram_painters.dart';
import 'package:songbook/features/preview/lyrics_canvas.dart';
import 'package:songbook/features/preview/preview_panels.dart';
import 'package:songbook/features/preview/song_preview_screen.dart';
import 'package:songbook/features/preview/strumming_bar.dart';
import 'package:songbook/platform/platform_bridge.dart';
import 'package:songbook/platform/secure_kv.dart';
import 'package:songbook/platform/strumming_audio.dart';

class _NoopSeedLoader extends CatalogSeedLoader {
  _NoopSeedLoader(CatalogStore store) : super(catalogStore: store);

  @override
  Future<bool> seedIfEmpty() async => false;
}

class _RecordingBridge extends NoopPlatformBridge {
  final List<bool> wakeLockCalls = [];
  final List<bool> volumeInterceptCalls = [];
  final List<bool> mediaInterceptCalls = [];

  @override
  Future<void> setWakeLock(bool enabled) async {
    wakeLockCalls.add(enabled);
  }

  @override
  Future<void> setVolumeKeyIntercept(bool enabled) async {
    volumeInterceptCalls.add(enabled);
  }

  @override
  Future<void> setMediaButtonIntercept(bool enabled) async {
    mediaInterceptCalls.add(enabled);
  }
}

class _RecordingStrummingAudio implements StrummingAudioEngine {
  int playCount = 0;

  @override
  void playStroke(StrumStroke stroke, {bool accented = false}) {
    playCount++;
  }

  @override
  void dispose() {}
}

class _SlowViewport implements AutoscrollViewport {
  _SlowViewport({
    this.scrollPx = 0,
    this.viewportHeightPx = 400,
    this.lineHeightPx = 20,
    this.totalLines = 40,
  });

  @override
  double scrollPx;
  @override
  double viewportHeightPx;
  @override
  double lineHeightPx;
  @override
  double totalLines;

  double get maxScrollPx =>
      (totalLines * lineHeightPx - viewportHeightPx).clamp(0.0, double.infinity);

  @override
  bool get canScrollDown => scrollPx < maxScrollPx - 0.1;

  @override
  double get visibleLinesAtEnd => viewportHeightPx / lineHeightPx;

  @override
  bool scrollByLines(double lines) {
    if (!canScrollDown) return false;
    scrollPx = (scrollPx + lines * lineHeightPx).clamp(0.0, maxScrollPx);
    // Intentionally return false on tiny sub-pixel deltas to verify
    // AutoscrollController checks `!viewport.canScrollDown`.
    return false;
  }
}

Future<SongbookDatabase> _pumpPreviewApp(
  WidgetTester tester, {
  required String initialLocation,
  Size size = const Size(420, 844),
  PlatformBridge? platformBridge,
  Future<void> Function(DriftUserDataStore userStore)? seedUserData,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final db = SongbookDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  final catalogStore = DriftCatalogStore(db);
  final userStore = DriftUserDataStore(db);
  if (seedUserData != null) {
    await seedUserData(userStore);
  }

  await catalogStore.replaceFullCatalog(
    songs: [
      Song(
        id: 'uuid-wish',
        legacyId: 42,
        title: 'Wish You Were Here',
        rank: 5.0,
        artists: const [Artist(id: 'art-pf', name: 'Pink Floyd')],
        defaultVersionId: 'ver-1',
        versions: [
          SongVersion(
            id: 'ver-1',
            songId: 'uuid-wish',
            versionNumber: 1,
            isDefault: true,
            language: 'en',
            content:
                '[Em]So, so you think you can [G]tell\n'
                '[Am]Heaven from [G]hell\n'
                '{section:tab}\n'
                'e|---3---3---|\n'
                'B|---3---3---|\n'
                '{/section}',
            metadata: const {
              'chords_notation': 3,
              'strumming_pattern': 'D - DU - UDU',
              'tempo_bpm': 110,
              'metre': '4/4',
              'capo': 2,
            },
          ),
          SongVersion(
            id: 'ver-2',
            songId: 'uuid-wish',
            versionNumber: 2,
            isDefault: false,
            language: 'en',
            content: '[F#m]Alternative arrangement in [A]major',
            metadata: const {'chords_notation': 3},
          ),
        ],
      ),
      Song(
        id: 'uuid-long',
        legacyId: 43,
        title:
            'A Very Long Song Title That Wraps Cleanly Across Multiple Lines Without Ellipsis',
        rank: 4.0,
        artists: const [
          Artist(
            id: 'art-long',
            name: 'An Equally Long Band Name Featuring Guest Musicians',
          ),
        ],
        defaultVersionId: 'ver-long-1',
        versions: [
          SongVersion(
            id: 'ver-long-1',
            songId: 'uuid-long',
            versionNumber: 1,
            isDefault: true,
            language: 'en',
            content:
                '[C]This is a very long lyric line with [G]many words and [Am]chords that should wrap cleanly [F]without enabling horizontal scrolling',
            metadata: const {'chords_notation': 3},
          ),
        ],
      ),
      Song(
        id: 'uuid-tall',
        legacyId: 44,
        title: 'Long Ballad',
        rank: 3.0,
        artists: const [Artist(id: 'art-pf', name: 'Pink Floyd')],
        defaultVersionId: 'ver-tall-1',
        versions: [
          SongVersion(
            id: 'ver-tall-1',
            songId: 'uuid-tall',
            versionNumber: 1,
            isDefault: true,
            language: 'en',
            content: [
              for (var i = 1; i <= 60; i++) '[C]Verse line number $i [G]with chords',
            ].join('\n'),
            metadata: const {'chords_notation': 3},
          ),
        ],
      ),
      Song(
        id: 'uuid-official-meta',
        legacyId: 45,
        title: 'Official Key & Capo',
        rank: 4.5,
        artists: const [Artist(id: 'art-pf', name: 'Pink Floyd')],
        defaultVersionId: 'ver-meta-1',
        versions: [
          SongVersion(
            id: 'ver-meta-1',
            songId: 'uuid-official-meta',
            versionNumber: 1,
            isDefault: true,
            language: 'en',
            // Chords alone would auto-detect G / Em, but official key 0 overrides to C / Am.
            content: '[G]Hello [Em]world [G]again',
            metadata: const {
              'chords_notation': 3,
              'key': 0,
              'capo': 4,
            },
          ),
        ],
      ),
    ],
    artists: const [
      Artist(id: 'art-pf', name: 'Pink Floyd'),
      Artist(
        id: 'art-long',
        name: 'An Equally Long Band Name Featuring Guest Musicians',
      ),
    ],
    syncState: const CatalogSyncState(catalogVersion: 92, lastRevision: 1144),
  );

  final router = createAppRouter(initialLocation: initialLocation);
  addTearDown(router.dispose);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        songbookDatabaseProvider.overrideWithValue(db),
        secureKvStoreProvider.overrideWithValue(InMemorySecureKvStore()),
        catalogSeedLoaderProvider.overrideWithValue(
          _NoopSeedLoader(catalogStore),
        ),
        if (platformBridge != null)
          platformBridgeProvider.overrideWithValue(platformBridge),
        appRouterProvider.overrideWithValue(router),
      ],
      child: const SongbookApp(),
    ),
  );
  await tester.pumpAndSettle();
  return db;
}

void main() {
  testWidgets(
    'Song Preview renders CustomPainter canvas, strumming bar, version switcher, docked Transpose/Autoscroll panels, and Quick Settings',
    (tester) async {
      final db = await _pumpPreviewApp(
        tester,
        initialLocation: '/song/public/uuid-wish',
      );

      expect(find.byType(LyricsCanvasWidget), findsOneWidget);
      // Multi-version switcher chips
      expect(find.textContaining('v1'), findsOneWidget);
      expect(find.textContaining('v2'), findsOneWidget);
      // Strumming bar with tempo & Play button
      expect(find.text('110 BPM · 4/4'), findsOneWidget);
      expect(find.byTooltip('Play strumming'), findsOneWidget);

      // Open docked Transpose panel and transpose +1
      await tester.tap(find.byTooltip('Transpose'));
      await tester.pumpAndSettle();
      expect(find.text('Transpose'), findsOneWidget);
      expect(find.text('Transpose & Capo'), findsNothing);
      expect(find.textContaining('Detected Key:'), findsOneWidget);
      expect(find.text('(chords unchanged)'), findsOneWidget);

      await tester.tap(find.text('+1'));
      await tester.pumpAndSettle();
      // Current offset (+1) displayed above the buttons, center button stays "0".
      expect(find.text('+1'), findsWidgets);
      expect(find.widgetWithText(FilledButton, '0'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, '-5'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, '-1'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, '+1'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, '+5'), findsOneWidget);

      // Persisted tweak in Drift
      final userStore = DriftUserDataStore(db);
      final tweak = await userStore.getTweak(
        const SongRef(songId: 'uuid-wish', isCustom: false),
      );
      expect(tweak?.transposition, 1);

      // Tapping center "0" button resets transposition back to 0.
      await tester.tap(find.widgetWithText(FilledButton, '0'));
      await tester.pumpAndSettle();
      expect(find.text('+1'), findsOneWidget);
      expect(
        await userStore.getTweak(
          const SongRef(songId: 'uuid-wish', isCustom: false),
        ),
        isNull,
      );

      // Open docked Autoscroll panel
      await tester.tap(find.byTooltip('Autoscroll'));
      await tester.pumpAndSettle();
      expect(find.text('Autoscroll'), findsOneWidget);
      expect(find.text('Paused'), findsOneWidget);

      // Open Chord Diagrams modal sheet from song and test manual chord lookup (e.g. C#maj7).
      await tester.tap(find.byTooltip('Chord diagrams'));
      await tester.pumpAndSettle();
      expect(find.text('Chord Diagrams'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Guitar'), findsOneWidget);

      final manualInput = find.byKey(
        const ValueKey<String>('song-chords-manual-input'),
      );
      expect(manualInput, findsOneWidget);
      await tester.enterText(manualInput, 'C#maj7');
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ChoiceChip, 'C#maj7'), findsOneWidget);
      expect(find.byType(FretboardDiagramWidget), findsOneWidget);
      expect(find.textContaining('No diagram found'), findsNothing);

      await tester.tap(find.byTooltip('Clear chord'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ChoiceChip, 'Em'), findsOneWidget);

      Navigator.of(tester.element(find.byType(BottomSheet))).pop();
      await tester.pumpAndSettle();

      // Open Quick Settings modal sheet: defaults to Inline, and changing to Chords above persists
      await tester.tap(find.byTooltip('Quick settings'));
      await tester.pumpAndSettle();
      expect(find.text('Quick Settings'), findsOneWidget);
      expect(find.byType(ChordsDisplayStylePreview), findsOneWidget);
      expect(
        tester
            .widget<ChordsDisplayStylePreview>(
              find.byType(ChordsDisplayStylePreview),
            )
            .rawContent,
        kExampleSongSnippet,
      );
      expect(
        tester
            .widget<ChordsDisplayStylePreview>(
              find.byType(ChordsDisplayStylePreview),
            )
            .displayStyle,
        ChordsDisplayStyle.chordsInline,
      );

      await tester.tap(find.widgetWithText(ChoiceChip, 'Chords above'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ChordsDisplayStylePreview>(
              find.byType(ChordsDisplayStylePreview),
            )
            .displayStyle,
        ChordsDisplayStyle.chordsAbove,
      );
      expect(
        (await userStore.getSettings()).chordsDisplayStyle,
        ChordsDisplayStyle.chordsAbove,
      );

      // Scroll to bottom link and verify it opens all Settings.
      final allSettingsTile = find.byKey(
        const ValueKey<String>('quick_settings_open_all_settings'),
      );
      await tester.scrollUntilVisible(
        allSettingsTile,
        300,
        scrollable: find.descendant(
          of: find.byType(DraggableScrollableSheet),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.tap(allSettingsTile);
      await tester.pumpAndSettle();
      expect(find.text('Quick Settings'), findsNothing);
      expect(
        find.descendant(of: find.byType(AppBar), matching: find.text('Settings')),
        findsOneWidget,
      );
    },
  );

  testWidgets('Chord Diagrams screen browses chords and detects tapped fretboard shapes', (
    tester,
  ) async {
    await _pumpPreviewApp(tester, initialLocation: AppRoutes.chordDiagrams);

    expect(find.text('Browse'), findsOneWidget);
    expect(find.text('Detector'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Cmaj7'), findsOneWidget);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Cmaj7'));
    await tester.pumpAndSettle();
    expect(find.text('Cmaj7'), findsWidgets);

    // Switch to Detector tab -> starts with all open strings and visible tap guidance.
    await tester.tap(find.text('Detector'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('detector_tap_hint')),
      findsOneWidget,
    );
    expect(find.widgetWithText(ActionChip, 'C'), findsNothing);
    expect(find.text('Open all'), findsOneWidget);

    // Mute all strings -> empty state prompt appears.
    await tester.tap(find.text('Mute all'));
    await tester.pumpAndSettle();
    expect(find.text('No notes selected yet'), findsOneWidget);
    expect(
      find.text('Mark at least 2 strings on the fretboard.'),
      findsOneWidget,
    );
    expect(find.text('Open all'), findsOneWidget);

    // Open all restores open strings; tap C major frets (x-3-2-0-1-0).
    await tester.tap(find.text('Open all'));
    await tester.pumpAndSettle();
    for (final key in const [
      'detector_string_open_0',
      'detector_cell_1_3',
      'detector_cell_2_2',
      'detector_cell_4_1',
    ]) {
      await tester.tap(find.byKey(ValueKey<String>(key)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(find.text('Detected chords'), findsOneWidget);
    expect(find.widgetWithText(ActionChip, 'C'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('detector_tap_hint')),
      findsOneWidget,
    );
  });

  testWidgets(
    'Song Preview wraps title/artist with toolbar below, disables horizontal scroll for lyrics, uses grid icon, and opens side drawer via hamburger button without edge-drag collision',
    (tester) async {
      await _pumpPreviewApp(
        tester,
        initialLocation: '/song/public/uuid-long',
        size: const Size(390, 844),
      );

      final titleFinder = find.text(
        'A Very Long Song Title That Wraps Cleanly Across Multiple Lines Without Ellipsis',
      );
      final artistFinder = find.text(
        'An Equally Long Band Name Featuring Guest Musicians',
      );
      expect(titleFinder, findsOneWidget);
      expect(artistFinder, findsOneWidget);

      final titleText = tester.widget<Text>(titleFinder);
      expect(titleText.overflow, isNull);
      expect(titleText.maxLines, isNull);

      final artistText = tester.widget<Text>(artistFinder);
      expect(artistText.overflow, isNull);
      expect(artistText.maxLines, isNull);

      // Toolbar sits strictly below title and artist; icons match expected Material icons.
      final transposeBtn = find.byTooltip('Transpose');
      expect(transposeBtn, findsOneWidget);
      expect(find.byIcon(Icons.menu), findsOneWidget);
      expect(find.byIcon(Icons.arrow_back), findsOneWidget);
      expect(find.byType(TransposeIcon), findsOneWidget);
      expect(find.byIcon(Icons.tune), findsOneWidget);
      expect(find.byIcon(Icons.grid_on), findsOneWidget);
      expect(find.byIcon(Icons.speed_outlined), findsOneWidget);
      expect(
        tester.getTopLeft(transposeBtn).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(artistFinder).dy),
      );
      expect(find.byTooltip('Collapse toolbar'), findsNothing);
      expect(find.byTooltip('Expand toolbar'), findsNothing);

      // Transpose -5 stays signed (-5, not +7), then -5 -> -10, then -5 -> -3 (v1 compatible).
      await tester.tap(find.byTooltip('Transpose'));
      await tester.pumpAndSettle();
      final minus5Btn = find.widgetWithText(FilledButton, '-5');
      await tester.tap(minus5Btn);
      await tester.pumpAndSettle();
      expect(find.text('-5'), findsWidgets);
      expect(find.text('+7'), findsNothing);
      expect(find.widgetWithText(FilledButton, '0'), findsOneWidget);

      await tester.tap(minus5Btn);
      await tester.pumpAndSettle();
      expect(find.text('-10'), findsWidgets);

      await tester.tap(minus5Btn);
      await tester.pumpAndSettle();
      expect(find.text('-3'), findsWidgets);

      await tester.tap(find.widgetWithText(FilledButton, '0'));
      await tester.pumpAndSettle();
      expect(find.text('0'), findsNWidgets(2));

      await tester.tap(find.widgetWithText(FilledButton, '+5'));
      await tester.pumpAndSettle();
      expect(find.text('+5'), findsWidgets);

      await tester.tap(find.byTooltip('Close transpose panel'));
      await tester.pumpAndSettle();

      // Pure lyrics + chords must not scroll horizontally.
      final canvasWidget = tester.widget<LyricsCanvasWidget>(
        find.byType(LyricsCanvasWidget),
      );
      expect(canvasWidget.controller.maxScrollX, 0.0);

      // Left-edge drag must not accidentally open the side drawer (avoids Android Back gesture collision).
      await tester.dragFrom(const Offset(4, 420), const Offset(260, 0));
      await tester.pumpAndSettle();
      expect(find.byType(Drawer), findsNothing);

      // Tapping the hamburger menu button cleanly opens the side drawer while staying on preview.
      await tester.tap(find.byIcon(Icons.menu));
      await tester.pumpAndSettle();
      expect(find.byType(Drawer), findsOneWidget);
      expect(
        find.descendant(of: find.byType(Drawer), matching: find.text('Browse')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Lyrics canvas supports inertial fling deceleration and rubber-band overscroll bounce-back at top and bottom',
    (tester) async {
      await _pumpPreviewApp(
        tester,
        initialLocation: '/song/public/uuid-tall',
        size: const Size(390, 844),
      );

      final canvasFinder = find.byType(LyricsCanvasWidget);
      final controller =
          tester.widget<LyricsCanvasWidget>(canvasFinder).controller;
      expect(controller.maxScrollY, greaterThan(500));
      expect(controller.scrollY, 0.0);

      // 1. Top overscroll: hold & drag down past 0 -> scrollY goes negative, then bounces back to 0 on release.
      final topGesture = await tester.startGesture(const Offset(200, 300));
      for (var i = 0; i < 5; i++) {
        await topGesture.moveBy(const Offset(0, 30));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(controller.scrollY, lessThan(-20.0));
      await topGesture.up();
      await tester.pumpAndSettle();
      expect(controller.scrollY, closeTo(0.0, 0.5));

      // 2. Inertial fling: quick swipe up continues gliding after pointer release.
      await tester.fling(canvasFinder, const Offset(0, -180), 1800);
      await tester.pump();
      final immediatelyAfterRelease = controller.scrollY;
      await tester.pump(const Duration(milliseconds: 120));
      expect(controller.scrollY, greaterThan(immediatelyAfterRelease + 40));
      await tester.pumpAndSettle();
      final settledAfterFling = controller.scrollY;
      expect(settledAfterFling, greaterThan(immediatelyAfterRelease + 120));

      // 3. Bottom overscroll: jump to bottom, drag up past maxScrollY -> overscrolls, then bounces back.
      controller.scrollByPixels(dy: controller.maxScrollY);
      await tester.pump();
      expect(controller.scrollY, closeTo(controller.maxScrollY, 0.5));

      final bottomGesture = await tester.startGesture(const Offset(200, 500));
      for (var i = 0; i < 5; i++) {
        await bottomGesture.moveBy(const Offset(0, -30));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(controller.scrollY, greaterThan(controller.maxScrollY + 20.0));
      await bottomGesture.up();
      await tester.pumpAndSettle();
      expect(controller.scrollY, closeTo(controller.maxScrollY, 0.5));
    },
  );

  testWidgets('ChordDiagramViewer honors forceSharp for English chord titles', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ChordDiagramViewer(
            chordName: 'Bb',
            instrument: ChordsInstrument.guitar,
            sourceNotation: ChordsNotation.english,
            diagramStyle: ChordDiagramStyle.vertical,
            forceSharp: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('A#'), findsOneWidget);
    expect(find.text('Bb'), findsNothing);
  });

  test('LyricsCanvasWidget chord token sanitizer preserves interior suffix parens and controller scrollByLines handles low speeds', () {
    expect(LyricsCanvasWidget.sanitizeTappedChordToken('Cm7(b5)'), 'Cm7(b5)');
    expect(
      LyricsCanvasWidget.sanitizeTappedChordToken('C7(b5,b9)'),
      'C7(b5,b9)',
    );
    expect(LyricsCanvasWidget.sanitizeTappedChordToken('(Cm7(b5))'), 'Cm7(b5)');
    expect(LyricsCanvasWidget.sanitizeTappedChordToken('(Am)'), 'Am');
    expect(LyricsCanvasWidget.sanitizeTappedChordToken('(Am'), 'Am');
    expect(LyricsCanvasWidget.sanitizeTappedChordToken('G)'), 'G');

    expect(
      LyricsCanvasWidget.extractChordTokenSpans(
        'Em Am-Em-Am',
        notation: ChordsNotation.english,
      ).map((s) => s.token).toList(),
      ['Em', 'Am', 'Em', 'Am'],
    );
    expect(
      LyricsCanvasWidget.extractChordTokenSpans(
        'Em(-Am)',
        notation: ChordsNotation.english,
      ).map((s) => s.token).toList(),
      ['Em', 'Am'],
    );
    expect(
      LyricsCanvasWidget.extractChordTokenSpans(
        'Cm7(b5)-Am C-5 Em/G',
        notation: ChordsNotation.english,
      ).map((s) => s.token).toList(),
      ['Cm7(b5)', 'Am', 'C-5', 'Em/G'],
    );
    expect(
      LyricsCanvasWidget.extractChordTokenSpans(
        'Em(-Am)',
        notation: ChordsNotation.german,
      ).map((s) => s.token).toList(),
      ['Em', 'Am'],
    );

    final ctrl = LyricsCanvasController();
    ctrl.updateLayoutMetrics(
      viewportSize: const Size(390, 400),
      fontSize: 20,
      lineHeightPx: 28,
      totalLines: 40,
      contentMaxWidthPx: 0,
    );
    var notifications = 0;
    ctrl.addListener(() => notifications++);
    // At minSpeed 0.001 lines/s over 60ms tick: 0.00006 lines (~0.00168 px).
    expect(ctrl.scrollByLines(0.00006), isTrue);
    expect(notifications, 1);
    expect(ctrl.scrollY, greaterThan(0));
    ctrl.dispose();
  });

  test('AutoscrollController stays in scrolling while canScrollDown, clamps elapsedS, and re-checks forwardNextSong', () {
    fakeAsync((async) {
      var now = DateTime.utc(2026, 1, 1);
      final viewport = _SlowViewport(
        scrollPx: 40,
        viewportHeightPx: 200,
        lineHeightPx: 20,
        totalLines: 20, // maxScrollPx = 200
      );
      var advanced = false;
      final ctrl = AutoscrollController(
        viewport: viewport,
        initialSpeed: 1.0,
        forwardNextSong: true,
        hasNextSong: () => true,
        onAdvanceNextSong: () => advanced = true,
        clock: () => now,
      );

      ctrl.start();
      expect(ctrl.phase, AutoscrollPhase.scrolling);

      // Even with a large clock jump (2s), delta is clamped to 0.25s = 5px,
      // and controller stays in scrolling while viewport.canScrollDown is true.
      now = now.add(const Duration(seconds: 2));
      async.elapse(AutoscrollController.tickInterval);
      expect(ctrl.phase, AutoscrollPhase.scrolling);
      expect(viewport.scrollPx, closeTo(45.0, 0.5));

      // Jump to bottom -> enters ending -> enters nextSongCountdown.
      viewport.scrollPx = viewport.maxScrollPx;
      now = now.add(AutoscrollController.tickInterval);
      async.elapse(AutoscrollController.tickInterval);
      expect(ctrl.phase, AutoscrollPhase.ending);

      // Advance clock through ending into nextSongCountdown.
      for (var i = 0; i < 40 && ctrl.phase == AutoscrollPhase.ending; i++) {
        now = now.add(const Duration(milliseconds: 250));
        async.elapse(AutoscrollController.tickInterval);
      }
      expect(ctrl.phase, AutoscrollPhase.nextSongCountdown);

      // Disable forwardNextSong during countdown -> must NOT call onAdvanceNextSong.
      ctrl.forwardNextSong = false;
      now = now.add(const Duration(seconds: 15));
      async.elapse(const Duration(seconds: 2));
      expect(ctrl.phase, AutoscrollPhase.off);
      expect(advanced, isFalse);

      ctrl.dispose();
    });
  });

  testWidgets('StrummingBarWidget restarts playback timer when metre changes', (
    tester,
  ) async {
    final audio = _RecordingStrummingAudio();
    final pattern44 = StrummingPattern.parse(
      'D U D U',
      tempoBpm: 120,
      metre: '4/4',
    );
    // 4 steps in 4/4 at 120 BPM => 500ms per step.
    // 4 steps in 2/4 at 120 BPM => 250ms per step.
    final pattern24 = StrummingPattern.parse(
      'D U D U',
      tempoBpm: 120,
      metre: '2/4',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StrummingBarWidget(pattern: pattern44, audioEngine: audio),
        ),
      ),
    );

    await tester.tap(find.byTooltip('Play strumming'));
    await tester.pump();
    expect(audio.playCount, 1);

    // Update metre while playing -> restarts timer at 250ms step duration.
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StrummingBarWidget(pattern: pattern24, audioEngine: audio),
        ),
      ),
    );
    await tester.pump();
    final countAfterUpdate = audio.playCount;

    await tester.pump(const Duration(milliseconds: 260));
    expect(audio.playCount, greaterThan(countAfterUpdate));

    await tester.tap(find.byTooltip('Stop strumming'));
    await tester.pump();
  });

  testWidgets(
    'SongPreviewScreen preserves wake lock across pushReplacement and supports keyboard repeat & desktop arrow keys',
    (tester) async {
      final bridge = _RecordingBridge();
      await _pumpPreviewApp(
        tester,
        initialLocation: '/song/public/uuid-tall?playlist=pl-1&index=0',
        platformBridge: bridge,
        seedUserData: (userStore) async {
          await userStore.saveSettings(
            AppSettings(
              keepScreenOn: true,
              autoscrollSpeedVolumeKeys: false,
            ),
          );
          await userStore.upsertPlaylist(
            Playlist(
              id: 'pl-1',
              name: 'Setlist',
              songs: const [
                SongRef(songId: 'uuid-tall', isCustom: false),
                SongRef(songId: 'uuid-wish', isCustom: false),
              ],
            ),
          );
        },
      );

      expect(bridge.wakeLockCalls, [true]);

      final canvasController = tester
          .widget<LyricsCanvasWidget>(find.byType(LyricsCanvasWidget))
          .controller;
      expect(canvasController.scrollY, 0.0);

      // Initial KeyDown + KeyRepeat on ArrowDown both scroll down.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      final afterDown = canvasController.scrollY;
      expect(afterDown, greaterThan(0));

      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(canvasController.scrollY, greaterThan(afterDown));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowDown);

      // Start autoscroll via Space (already scrolled -> scrolling phase).
      // Even though autoscrollSpeedVolumeKeys is OFF, desktop ArrowDown still
      // adjusts speed and shows the updated speed HUD.
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(find.text('Autoscroll started'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(find.text('Speed: 0.22'), findsOneWidget);

      // Stop, reset to top, start again (enters waiting phase), then ArrowUp
      // stops autoscroll and derives "Autoscroll paused" HUD from phase.
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      canvasController.resetScroll();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(find.text('Autoscroll paused'), findsOneWidget);

      // Navigate to next playlist song via pushReplacement -> wakeLock must NOT be torn down!
      await tester.tap(find.byTooltip('Next song in playlist'));
      await tester.pumpAndSettle();
      expect(find.text('Wish You Were Here'), findsOneWidget);
      expect(bridge.wakeLockCalls, [true]);

      // Exit preview -> now last active preview disposes and releases wakeLock.
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();
      expect(bridge.wakeLockCalls, [true, false]);
    },
  );

  test('detectDisplayKeyLabel distinguishes major vs relative minor keys', () {
    const pipeline = LyricsPipeline();
    final measurer = FlutterTextWidthMeasurer(fontFamily: 'Roboto', fontSize: 18);

    final minorResult = pipeline.process(
      content: '[Am]House of the [C]Rising [D]Sun [F]\n[Am]In New [E7]Orleans [Am]',
      sourceNotation: ChordsNotation.english,
      targetNotation: ChordsNotation.english,
      displayStyle: ChordsDisplayStyle.chordsAbove,
      screenWRelative: 40,
      measurer: measurer,
    );
    expect(
      detectDisplayKeyLabel(
        minorResult,
        notation: ChordsNotation.english,
        forceSharps: false,
      ),
      'Am',
    );
    expect(
      detectDisplayKeyLabel(
        minorResult,
        notation: ChordsNotation.german,
        forceSharps: false,
      ),
      'a',
    );

    final majorResult = pipeline.process(
      content: '[C]Let it [G]be [Am]let it [F]be\n[C]Whisper [G]words of [C]wisdom',
      sourceNotation: ChordsNotation.english,
      targetNotation: ChordsNotation.english,
      displayStyle: ChordsDisplayStyle.chordsAbove,
      screenWRelative: 40,
      measurer: measurer,
    );
    expect(
      detectDisplayKeyLabel(
        majorResult,
        notation: ChordsNotation.english,
        forceSharps: false,
      ),
      'C',
    );
  });

  testWidgets(
    'Song Preview auto-applies saved per-song preferences with 1-tap Reset, edits Capo & Save transposition toggle in Transpose panel, keeps More options when collapsed, and supports fullscreen & autoscroll fine controls',
    (tester) async {
      final db = await _pumpPreviewApp(
        tester,
        initialLocation: '/song/public/uuid-wish',
        seedUserData: (userStore) async {
          await userStore.saveSettings(
            AppSettings(
              restoreTransposition: true,
              autoscrollIndividualSpeed: true,
            ),
          );
          await userStore.upsertTweak(
            const SongTweak(
              songRef: SongRef(songId: 'uuid-wish', isCustom: false),
              transposition: 2,
              capo: 2,
              autoscrollSpeed: 0.35,
            ),
          );
        },
      );

      // Saved per-song Capo 2 badge visible in header; loaded preferences chip is hidden!
      expect(find.text('Capo 2'), findsOneWidget);
      expect(find.textContaining('Preferences:'), findsNothing);
      expect(find.text('Reset'), findsNothing);

      // More options stays reachable in Row 1 and Song preferences is removed.
      expect(find.byTooltip('More options'), findsOneWidget);

      await tester.tap(find.byTooltip('More options'));
      await tester.pumpAndSettle();
      expect(find.text('Song preferences'), findsNothing);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      // Enter fullscreen from More options (disabled in toolbar by default) -> only Exit fullscreen at bottom-right.
      await tester.tap(find.byTooltip('More options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Fullscreen'));
      await tester.pumpAndSettle();
      final exitFullscreenFinder = find.byTooltip('Exit fullscreen');
      expect(exitFullscreenFinder, findsOneWidget);
      expect(find.widgetWithText(ActionChip, 'Autoscroll'), findsNothing);
      final exitRect = tester.getRect(exitFullscreenFinder);
      final viewportSize = tester.view.physicalSize / tester.view.devicePixelRatio;
      expect(exitRect.center.dy, greaterThan(viewportSize.height / 2));
      expect(exitRect.center.dx, greaterThan(viewportSize.width / 2));

      // Exit fullscreen -> toolbar is visible again.
      await tester.tap(find.byTooltip('Exit fullscreen'));
      await tester.pumpAndSettle();

      // Open Transpose panel: Fret 2 & Save preferred key toggle shown; bump capo to Fret 3.
      await tester.tap(find.byTooltip('Transpose'));
      await tester.pumpAndSettle();
      expect(find.text('Save preferred key for this song'), findsOneWidget);
      expect(find.text('Fret 2'), findsOneWidget);
      await tester.tap(find.byTooltip('Increase capo fret'));
      await tester.pumpAndSettle();
      expect(find.text('Fret 3'), findsOneWidget);
      expect(find.text('Capo 3'), findsOneWidget);

      final userStore = DriftUserDataStore(db);
      final updatedTweak = await userStore.getTweak(
        const SongRef(songId: 'uuid-wish', isCustom: false),
      );
      expect(updatedTweak?.transposition, 2);
      expect(updatedTweak?.capo, 3);
      expect(updatedTweak?.autoscrollSpeed, closeTo(0.35, 1e-6));

      // Capo 3 badge sits to the right of the song title (not stacked below artist).
      final capoBadgeRect = tester.getRect(find.text('Capo 3'));
      final titleRect = tester.getRect(find.text('Wish You Were Here'));
      final artistRect = tester.getRect(find.text('Pink Floyd'));
      expect(capoBadgeRect.left, greaterThan(titleRect.left));
      expect(capoBadgeRect.top, lessThan(artistRect.bottom));

      // Transposing inside Transpose panel suppresses redundant HUD toast.
      await tester.tap(find.text('-1'));
      await tester.pumpAndSettle();
      expect(find.text('Transpose: +1'), findsNothing);

      // Open Autoscroll panel: fine-step buttons & updated wording present.
      await tester.tap(find.byTooltip('Autoscroll'));
      await tester.pumpAndSettle();
      expect(find.text('Save speed for this song'), findsOneWidget);
      expect(find.byTooltip('Slower (-0.01)'), findsOneWidget);
      expect(find.byTooltip('Faster (+0.01)'), findsOneWidget);

      // Speed fine-step +0.01 / -0.01 increments and decrements by 0.01.
      await tester.tap(find.byTooltip('Faster (+0.01)'));
      await tester.pump();
      expect(find.text('0.36 /s'), findsOneWidget);
      await tester.tap(find.byTooltip('Faster (+0.01)'));
      await tester.pump();
      expect(find.text('0.37 /s'), findsOneWidget);
      await tester.tap(find.byTooltip('Slower (-0.01)'));
      await tester.pump();
      expect(find.text('0.36 /s'), findsOneWidget);
      await tester.tap(find.byTooltip('Faster (+0.01)'));
      await tester.pump();
      expect(find.text('0.37 /s'), findsOneWidget);

      // Re-open the same song -> saved transposition (+1) & Capo 3 restore silently without banner.
      await _pumpPreviewApp(
        tester,
        initialLocation: '/song/public/uuid-wish',
        seedUserData: (s) async {
          await s.saveSettings(
            AppSettings(
              restoreTransposition: true,
              autoscrollIndividualSpeed: true,
            ),
          );
          await s.upsertTweak(
            const SongTweak(
              songRef: SongRef(songId: 'uuid-wish', isCustom: false),
              transposition: 1,
              capo: 3,
              autoscrollSpeed: 0.37,
            ),
          );
        },
      );
      expect(find.text('Capo 3'), findsOneWidget);
      expect(find.textContaining('Preferences:'), findsNothing);
      expect(find.text('Reset'), findsNothing);
    },
  );

  testWidgets(
    'Transpose panel "Save transposition for this song" toggle controls saving and restoring both transposition and capo',
    (tester) async {
      final db = await _pumpPreviewApp(
        tester,
        initialLocation: '/song/public/uuid-wish',
        seedUserData: (userStore) async {
          await userStore.saveSettings(
            AppSettings(restoreTransposition: false),
          );
        },
      );
      final userStore = DriftUserDataStore(db);

      // Open Transpose panel: toggle starts OFF.
      await tester.tap(find.byTooltip('Transpose'));
      await tester.pumpAndSettle();
      final saveSwitchFinder = find.descendant(
        of: find.byType(TransposeDockedPanel),
        matching: find.byType(Switch),
      );
      expect(saveSwitchFinder, findsOneWidget);
      expect(tester.widget<Switch>(saveSwitchFinder).value, isFalse);

      // Change transposition (+1) and capo (2 -> 3) while OFF -> NOT persisted.
      await tester.tap(find.widgetWithText(FilledButton, '+1'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Increase capo fret'));
      await tester.pumpAndSettle();
      expect(find.text('Capo 3'), findsOneWidget);
      expect(
        await userStore.getTweak(
          const SongRef(songId: 'uuid-wish', isCustom: false),
        ),
        isNull,
      );

      // Toggle ON -> updates setting AND immediately saves both transposition (+1) and capo (3).
      await tester.tap(saveSwitchFinder);
      await tester.pumpAndSettle();
      expect(tester.widget<Switch>(saveSwitchFinder).value, isTrue);
      expect((await userStore.getSettings()).restoreTransposition, isTrue);

      final saved = await userStore.getTweak(
        const SongRef(songId: 'uuid-wish', isCustom: false),
      );
      expect(saved?.transposition, 1);
      expect(saved?.capo, 3);

      // Toggle OFF again -> updates setting and further edits are not persisted.
      await tester.tap(saveSwitchFinder);
      await tester.pumpAndSettle();
      expect((await userStore.getSettings()).restoreTransposition, isFalse);
      await tester.tap(find.widgetWithText(FilledButton, '+1'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Increase capo fret'));
      await tester.pumpAndSettle();
      final stillSaved = await userStore.getTweak(
        const SongRef(songId: 'uuid-wish', isCustom: false),
      );
      expect(stillSaved?.transposition, 1);
      expect(stillSaved?.capo, 3);
    },
  );

  testWidgets(
    'Playlist Nav Bar shows Next song subtitle, opens interactive Setlist sheet, and supports ArrowRight navigation',
    (tester) async {
      await _pumpPreviewApp(
        tester,
        initialLocation: '/song/public/uuid-tall?playlist=pl-1&index=0',
        seedUserData: (userStore) async {
          await userStore.upsertPlaylist(
            Playlist(
              id: 'pl-1',
              name: 'Campfire Set',
              songs: const [
                SongRef(songId: 'uuid-tall', isCustom: false),
                SongRef(songId: 'uuid-wish', isCustom: false),
                SongRef(songId: 'uuid-long', isCustom: false),
              ],
            ),
          );
        },
      );

      // Start autoscroll on a scrollable song -> top bar keeps speed_outlined icon (never pause icon).
      await tester.tap(find.byTooltip('Autoscroll'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start'));
      await tester.pump();
      expect(find.byIcon(Icons.pause_circle_filled), findsNothing);
      expect(find.byIcon(Icons.speed_outlined), findsWidgets);
      await tester.tap(find.text('Pause'));
      await tester.pump();
      await tester.tap(find.byTooltip('Close autoscroll panel'));
      await tester.pumpAndSettle();

      expect(find.text('Campfire Set · 1 / 3'), findsOneWidget);
      expect(find.text('Next: Wish You Were Here'), findsOneWidget);

      // Tap center label to open Setlist bottom sheet and jump directly to track 3.
      await tester.tap(find.text('Campfire Set · 1 / 3'));
      await tester.pumpAndSettle();
      expect(find.text('Wish You Were Here'), findsOneWidget);
      await tester.tap(
        find.text(
          'A Very Long Song Title That Wraps Cleanly Across Multiple Lines Without Ellipsis',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Campfire Set · 3 / 3'), findsOneWidget);

      // ArrowLeft jumps back to track 2.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(find.text('Wish You Were Here'), findsOneWidget);
      expect(find.text('Campfire Set · 2 / 3'), findsOneWidget);
    },
  );

  testWidgets(
    'StrummingBarWidget renders directional arrows, supports mute toggle, inline practice tempo, and tappable collapsed row',
    (tester) async {
      final audio = _RecordingStrummingAudio();
      final pattern = StrummingPattern.parse(
        'D - DU - UDU',
        tempoBpm: 120,
        metre: '4/4',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StrummingBarWidget(pattern: pattern, audioEngine: audio),
          ),
        ),
      );

      // Directional vector arrow icons instead of D/U letters.
      expect(find.byIcon(Icons.arrow_downward_rounded), findsWidgets);
      expect(find.byIcon(Icons.arrow_upward_rounded), findsWidgets);
      expect(find.text('D'), findsNothing);

      // Mute toggle prevents audio playback while playing visually.
      await tester.tap(find.byTooltip('Mute strumming (visual only)'));
      await tester.pump();
      await tester.tap(find.byTooltip('Play strumming'));
      await tester.pump();
      expect(audio.playCount, 0);
      await tester.tap(find.byTooltip('Stop strumming'));
      await tester.pump();

      // Tap tempo pill -> inline controls appear; tapping 0.75x adjusts BPM to 90.
      await tester.tap(find.text('120 BPM · 4/4'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('0.75×'));
      await tester.pumpAndSettle();
      expect(find.text('90 BPM · 4/4'), findsOneWidget);

      // Collapse then expand by tapping collapsed summary text.
      await tester.tap(find.byTooltip('Collapse strumming'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Strumming ·'), findsOneWidget);
      await tester.tap(find.textContaining('Strumming ·'));
      await tester.pumpAndSettle();
      expect(find.text('90 BPM · 4/4'), findsOneWidget);
    },
  );

  testWidgets(
    'Chord Diagrams supports global search across all 12 roots, constituent notes, Home button, and wide-screen 2-column layout',
    (tester) async {
      await _pumpPreviewApp(
        tester,
        initialLocation: AppRoutes.chordDiagrams,
        size: const Size(960, 720),
      );

      // Home button visible when cannot pop.
      expect(find.byTooltip('Back to Songbook'), findsOneWidget);

      // Default diagram orientation is horizontal -> shows horizontal icon.
      expect(find.byIcon(Icons.stay_current_landscape_outlined), findsOneWidget);
      expect(find.byTooltip('Switch to vertical fretboard'), findsOneWidget);

      // Tapping orientation button switches to vertical -> shows vertical icon.
      await tester.tap(find.byTooltip('Switch to vertical fretboard'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.stay_current_portrait_outlined), findsOneWidget);
      expect(find.byTooltip('Switch to horizontal fretboard'), findsOneWidget);

      // Constituent notes shown below default C chord diagram (C · E · G).
      expect(find.text('C · E · G'), findsOneWidget);

      // Global search across all roots: typing "Am7" while on root C finds & auto-selects Am7.
      await tester.enterText(find.byType(TextField), 'Am7');
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ChoiceChip, 'Am7'), findsOneWidget);
      expect(find.byTooltip('Clear search'), findsOneWidget);

      // Clear search restores C root variants.
      await tester.tap(find.byTooltip('Clear search'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ChoiceChip, 'Cmaj7'), findsOneWidget);

      // Switch to Detector tab on wide layout -> no overflow, both Open all & Mute all visible.
      // Orientation is currently vertical (toggled above) -> Detector renders vertical fretboard.
      await tester.tap(find.text('Detector'));
      await tester.pumpAndSettle();
      expect(find.text('Open all'), findsOneWidget);
      expect(find.text('Mute all'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('detector_fretboard_vertical')),
        findsOneWidget,
      );

      // Toggle back to horizontal -> Detector switches to horizontal fretboard sharing the same setting.
      await tester.tap(find.byTooltip('Switch to horizontal fretboard'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.stay_current_landscape_outlined), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('detector_fretboard_horizontal')),
        findsOneWidget,
      );

      // Interactive fret tapping works in horizontal detector (start all open -> C major -> lift fret 1 on B string -> Cmaj7).
      for (final key in const [
        'detector_string_open_0',
        'detector_cell_1_3',
        'detector_cell_2_2',
        'detector_cell_4_1',
      ]) {
        await tester.tap(find.byKey(ValueKey<String>(key)));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ActionChip, 'C'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('detector_cell_4_1')));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ActionChip, 'Cmaj7'), findsWidgets);

      // Detected Chords card sits below the interactive fretboard.
      final fretboardBottom = tester
          .getBottomLeft(
            find.byKey(const ValueKey<String>('detector_fretboard_horizontal')),
          )
          .dy;
      final resultsTop = tester
          .getTopLeft(
            find.byKey(const ValueKey<String>('detector_results_card')),
          )
          .dy;
      expect(resultsTop, greaterThanOrEqualTo(fretboardBottom));

      // Switch Detector to Piano -> shows 2-octave interactive keyboard (24 keys, 0..23),
      // hides fretboard orientation toggle, and places Detected Chords below keyboard.
      await tester.tap(find.widgetWithText(ChoiceChip, 'Piano'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('detector_piano_board')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('detector_piano_key_0')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('detector_piano_key_23')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('detector_piano_key_24')),
        findsNothing,
      );
      expect(find.byTooltip('Switch to vertical fretboard'), findsNothing);
      expect(find.byTooltip('Switch to horizontal fretboard'), findsNothing);
      // Piano detector also starts empty with tap guidance.
      expect(
        find.byKey(const ValueKey<String>('detector_tap_hint')),
        findsOneWidget,
      );
      expect(find.text('No notes selected yet'), findsOneWidget);
      expect(
        find.text('Select at least 2 keys on the piano.'),
        findsOneWidget,
      );
      expect(find.widgetWithText(ActionChip, 'C'), findsNothing);

      final pianoBottom = tester
          .getBottomLeft(
            find.byKey(const ValueKey<String>('detector_piano_board')),
          )
          .dy;
      final pianoResultsTop = tester
          .getTopLeft(
            find.byKey(const ValueKey<String>('detector_results_card')),
          )
          .dy;
      expect(pianoResultsTop, greaterThanOrEqualTo(pianoBottom));

      // Tap C1 (0), E1 (4), G1 (7) -> C, then Clear -> empty prompt.
      for (final key in const [0, 4, 7]) {
        await tester.tap(
          find.byKey(ValueKey<String>('detector_piano_key_$key')),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ActionChip, 'C'), findsOneWidget);

      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();
      expect(
        find.text('Select at least 2 keys on the piano.'),
        findsOneWidget,
      );
      for (final key in const [9, 12, 16, 19]) {
        await tester.tap(
          find.byKey(ValueKey<String>('detector_piano_key_$key')),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ActionChip, 'Am7'), findsOneWidget);

      // Tapping a black key (C#1 = 1) after Clear with F1 (5) and G#1 (8) detects C#.
      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();
      for (final key in const [1, 5, 8]) {
        await tester.tap(
          find.byKey(ValueKey<String>('detector_piano_key_$key')),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ActionChip, 'C#'), findsOneWidget);
    },
  );

  testWidgets(
    'Song Preview top bar shortcuts support 0 (hides toolbar) up to all actions including Manage playlists and Fullscreen',
    (tester) async {
      await _pumpPreviewApp(
        tester,
        initialLocation: '/song/public/uuid-wish',
        size: const Size(390, 844),
      );

      // Toolbar is always visible when actions are assigned, with no collapse/expand toggle.
      // 6 top bar shortcuts are enabled by default; Fullscreen and Random song are off by default.
      expect(find.byTooltip('Collapse toolbar'), findsNothing);
      expect(find.byTooltip('Expand toolbar'), findsNothing);
      expect(find.byTooltip('Transpose'), findsOneWidget);
      expect(find.byTooltip('Autoscroll'), findsOneWidget);
      expect(find.byTooltip('Chord diagrams'), findsOneWidget);
      expect(find.byTooltip('Manage playlists'), findsOneWidget);
      expect(find.byTooltip('SongCast'), findsOneWidget);
      expect(find.byTooltip('Quick settings'), findsOneWidget);
      expect(find.byTooltip('Random song'), findsNothing);
      expect(find.byTooltip('Fullscreen'), findsNothing);

      // Open Quick Settings and verify 6/8 top bar shortcuts are selected by default.
      await tester.tap(find.byTooltip('Quick settings'));
      await tester.pumpAndSettle();
      expect(find.text('Song preferences'), findsNothing);
      expect(find.widgetWithText(FilledButton, 'Fullscreen'), findsNothing);

      final sheetScroll = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(
        find.text('Top bar shortcuts'),
        200,
        scrollable: sheetScroll,
      );
      await tester.pumpAndSettle();

      expect(
        find.text('6/${PreviewTopBarAction.values.length}'),
        findsOneWidget,
      );

      // Enable Fullscreen in Quick Settings -> now renders directly on toolbar.
      final fullscreenChip = find.widgetWithText(FilterChip, 'Fullscreen');
      await tester.scrollUntilVisible(
        fullscreenChip,
        120,
        scrollable: sheetScroll,
      );
      await tester.ensureVisible(fullscreenChip);
      await tester.pumpAndSettle();
      await tester.tap(fullscreenChip);
      await tester.pumpAndSettle();

      Navigator.of(tester.element(find.byType(BottomSheet))).pop();
      await tester.pumpAndSettle();
      expect(find.byTooltip('Manage playlists'), findsOneWidget);
      expect(find.byTooltip('SongCast'), findsOneWidget);
      expect(find.byTooltip('Fullscreen'), findsOneWidget);
      expect(find.byTooltip('Collapse toolbar'), findsNothing);

      // Pinned Fullscreen works directly from the toolbar.
      await tester.ensureVisible(find.byTooltip('Fullscreen'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Fullscreen'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Exit fullscreen'), findsOneWidget);
      await tester.tap(find.byTooltip('Exit fullscreen'));
      await tester.pumpAndSettle();

      // Tapping Manage playlists shortcut opens the Spotify-style sheet with pinned Favourites.
      await tester.ensureVisible(find.byTooltip('Manage playlists'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Manage playlists'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('manage-playlists-favourites')),
        findsOneWidget,
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Done'));
      await tester.pumpAndSettle();

      // Deselect ALL remaining shortcuts (0 selected) -> toolbar and collapse toggle disappear.
      await tester.ensureVisible(find.byTooltip('Quick settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Quick settings'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Top bar shortcuts'),
        200,
        scrollable: sheetScroll,
      );
      for (final label in [
        'Chord diagrams',
        'Manage playlists',
        'Transpose',
        'Autoscroll',
        'SongCast',
        'Quick settings',
        'Fullscreen',
      ]) {
        final chip = find.widgetWithText(FilterChip, label);
        await tester.scrollUntilVisible(chip, 120, scrollable: sheetScroll);
        await tester.ensureVisible(chip);
        await tester.pumpAndSettle();
        await tester.tap(chip);
        await tester.pumpAndSettle();
      }
      expect(find.textContaining('Toolbar hidden'), findsOneWidget);

      Navigator.of(tester.element(find.byType(BottomSheet))).pop();
      await tester.pumpAndSettle();
      expect(find.byTooltip('Collapse toolbar'), findsNothing);
      expect(find.byTooltip('Expand toolbar'), findsNothing);
      expect(find.byTooltip('Transpose'), findsNothing);

      // All actions remain accessible via More options when toolbar is hidden.
      await tester.tap(find.byTooltip('More options'));
      await tester.pumpAndSettle();
      expect(find.text('Transpose'), findsOneWidget);
      expect(find.text('Manage playlists'), findsOneWidget);
      expect(find.text('Song preferences'), findsNothing);
      expect(find.text('Fullscreen'), findsOneWidget);
      expect(find.text('Quick settings'), findsOneWidget);
    },
  );

  testWidgets(
    'Official song metadata key (0..11) overrides auto-detection and official capo is overridden by user preference (including Off)',
    (tester) async {
      final db = await _pumpPreviewApp(
        tester,
        initialLocation: '/song/public/uuid-official-meta',
      );
      final userStore = DriftUserDataStore(db);

      // Official Capo 4 badge appears automatically without user preferences (and no Preferences banner).
      expect(find.text('Capo 4'), findsOneWidget);
      expect(find.textContaining('Preferences:'), findsNothing);

      // Open Transpose panel: official key 0 overrides auto-detection -> shows "Key: C / Am".
      await tester.tap(find.byTooltip('Transpose'));
      await tester.pumpAndSettle();
      expect(find.text('Key: C / Am'), findsOneWidget);
      expect(find.textContaining('Detected Key:'), findsNothing);
      expect(find.text('Fret 4'), findsOneWidget);

      // Transposing +1 twice shifts official key 0 -> 2 ("Key: D / Bm").
      await tester.tap(find.widgetWithText(FilledButton, '+1'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '+1'));
      await tester.pumpAndSettle();
      expect(find.text('Key: D / Bm'), findsOneWidget);

      // Tapping "Fret 4" pill clears capo to Off (0), overriding official Capo 4!
      await tester.tap(find.text('Fret 4'));
      await tester.pumpAndSettle();
      expect(find.text('Capo 4'), findsNothing);
      expect(find.text('Off'), findsOneWidget);

      final savedTweak = await userStore.getTweak(
        const SongRef(songId: 'uuid-official-meta', isCustom: false),
      );
      expect(savedTweak?.transposition, 2);
      expect(savedTweak?.capo, 0);

      // Open Song Info: shows official Key and song Capo alongside user preference.
      await tester.tap(find.byTooltip('More options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Song info'));
      await tester.pumpAndSettle();
      expect(find.text('Key'), findsOneWidget);
      expect(find.text('D / Bm'), findsOneWidget);
      expect(find.text('Capo (song)'), findsOneWidget);
      expect(find.text('Fret 4'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Close'));
      await tester.pumpAndSettle();

      // Reset transposition to 0 and Capo back to song default (Fret 4) via Transpose panel
      // -> restores official Capo 4 badge, Key: C / Am, and removes Drift row.
      await tester.tap(find.widgetWithText(FilledButton, '0'));
      await tester.pumpAndSettle();
      for (var i = 0; i < 4; i++) {
        await tester.tap(find.byTooltip('Increase capo fret'));
        await tester.pumpAndSettle();
      }

      expect(find.text('Capo 4'), findsOneWidget);
      expect(find.text('Key: C / Am'), findsOneWidget);
      expect(
        await userStore.getTweak(
          const SongRef(songId: 'uuid-official-meta', isCustom: false),
        ),
        isNull,
      );
    },
  );

  testWidgets(
    'Tapping song content dismisses Transpose and Autoscroll panels without stopping active autoscroll',
    (tester) async {
      await _pumpPreviewApp(
        tester,
        initialLocation: '/song/public/uuid-tall',
      );

      final canvasFinder = find.byType(LyricsCanvasWidget);
      final canvasRect = tester.getRect(canvasFinder);

      // 1. Open Transpose panel -> tapping anywhere on the song content (including top-left chord line)
      // dismisses the panel immediately without opening Chord Diagrams.
      await tester.tap(find.byTooltip('Transpose'));
      await tester.pumpAndSettle();
      expect(find.byType(TransposeDockedPanel), findsOneWidget);

      await tester.tapAt(canvasRect.topLeft + const Offset(16, 12));
      await tester.pump();
      expect(find.byType(TransposeDockedPanel), findsNothing);
      expect(find.text('Chord Diagrams'), findsNothing);

      // 2. Open Autoscroll panel -> start autoscroll -> tap song content ->
      // panel hides while autoscroll keeps running.
      await tester.tap(find.byTooltip('Autoscroll'));
      await tester.pumpAndSettle();
      expect(find.byType(AutoscrollDockedPanel), findsOneWidget);

      await tester.tap(find.text('Start'));
      await tester.pump();
      expect(find.text('Pause'), findsOneWidget);

      final autoscrollController = tester
          .widget<AutoscrollDockedPanel>(find.byType(AutoscrollDockedPanel))
          .controller;
      expect(autoscrollController.isRunning, isTrue);

      await tester.tapAt(canvasRect.center);
      await tester.pump();
      expect(find.byType(AutoscrollDockedPanel), findsNothing);
      expect(autoscrollController.isRunning, isTrue);

      // 3. Tapping song content again (now that panel is dismissed) stops autoscroll.
      await tester.tapAt(canvasRect.center);
      await tester.pump(const Duration(milliseconds: 350));
      expect(autoscrollController.isRunning, isFalse);
    },
  );

  testWidgets(
    'Tapping song title or artist subtitle on Song Preview opens Song info dialog',
    (tester) async {
      await _pumpPreviewApp(
        tester,
        initialLocation: '/song/public/uuid-long',
      );

      final titleFinder = find.text(
        'A Very Long Song Title That Wraps Cleanly Across Multiple Lines Without Ellipsis',
      );
      final artistFinder = find.text(
        'An Equally Long Band Name Featuring Guest Musicians',
      );

      // Tap song title -> opens Song details dialog.
      await tester.tap(titleFinder);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('Close'), findsOneWidget);

      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);

      // Tap artist subtitle -> opens Song details dialog as well.
      await tester.tap(artistFinder);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('Close'), findsOneWidget);
    },
  );

  testWidgets(
    'Fullscreen Song Preview adds top margin for notch/cutout when top padding > 0 and omits it when 0',
    (tester) async {
      // 1. Device with a 44px top notch inset.
      tester.view.padding = const FakeViewPadding(top: 44);
      addTearDown(tester.view.resetPadding);

      await _pumpPreviewApp(
        tester,
        initialLocation: '/song/public/uuid-wish',
        seedUserData: (s) async {
          await s.saveSettings(
            AppSettings(
              previewTopBarActions: const [PreviewTopBarAction.fullscreen],
            ),
          );
        },
      );

      await tester.tap(find.byTooltip('Fullscreen'));
      await tester.pumpAndSettle();

      final notchMargin = find.byKey(
        const ValueKey<String>('fullscreen_notch_top_margin'),
      );
      expect(notchMargin, findsOneWidget);
      expect(tester.getSize(notchMargin).height, closeTo(44.0, 0.5));
      expect(
        tester.getTopLeft(find.byType(LyricsCanvasWidget)).dy,
        greaterThanOrEqualTo(44.0),
      );

      // 2. Non-notched viewport (top padding 0) -> no extra top margin.
      tester.view.padding = FakeViewPadding.zero;
      await tester.pumpAndSettle();
      expect(notchMargin, findsNothing);
      expect(tester.getTopLeft(find.byType(LyricsCanvasWidget)).dy, closeTo(0, 0.5));
    },
  );

  testWidgets(
    'Song Preview respects horizontal notch safe-area insets in landscape (left and right)',
    (tester) async {
      tester.view.physicalSize = const Size(852, 393);
      tester.view.devicePixelRatio = 1.0;
      tester.view.padding = const FakeViewPadding(left: 59, bottom: 21);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPadding);

      await _pumpPreviewApp(
        tester,
        initialLocation: '/song/public/uuid-wish',
        size: const Size(852, 393),
      );

      final canvasLeftRect = tester.getRect(find.byType(LyricsCanvasWidget));
      final strummingRect = tester.getRect(find.byType(StrummingBarWidget));
      expect(canvasLeftRect.left, closeTo(59.0, 0.5));
      expect(canvasLeftRect.right, closeTo(852.0, 0.5));
      expect(strummingRect.left, closeTo(0.0, 0.5));
      expect(
        tester.getTopLeft(find.byTooltip('Play strumming')).dx,
        greaterThanOrEqualTo(59.0),
      );

      // Flip notch to right side.
      tester.view.padding = const FakeViewPadding(right: 59, bottom: 21);
      await tester.pumpAndSettle();
      final canvasRightRect = tester.getRect(find.byType(LyricsCanvasWidget));
      expect(canvasRightRect.left, closeTo(0.0, 0.5));
      expect(canvasRightRect.right, closeTo(852.0 - 59.0, 0.5));

      // Non-notched landscape uses full width.
      tester.view.padding = FakeViewPadding.zero;
      await tester.pumpAndSettle();
      final canvasFullRect = tester.getRect(find.byType(LyricsCanvasWidget));
      expect(canvasFullRect.left, closeTo(0.0, 0.5));
      expect(canvasFullRect.right, closeTo(852.0, 0.5));
    },
  );

  testWidgets(
    'Random Song picks another song from the opened playlist (when >1 songs) from both toolbar and drawer, and respects toggle',
    (tester) async {
      await _pumpPreviewApp(
        tester,
        initialLocation: '/song/public/uuid-wish?playlist=pl-rand&index=0',
        seedUserData: (s) async {
          await s.upsertPlaylist(
            Playlist(
              id: 'pl-rand',
              name: 'Acoustic Duo',
              songs: const [
                SongRef(songId: 'uuid-wish', isCustom: false),
                SongRef(songId: 'uuid-tall', isCustom: false),
              ],
            ),
          );
          await s.saveSettings(
            AppSettings(
              randomFromOpenedPlaylist: true,
              previewTopBarActions: const [PreviewTopBarAction.randomSong],
            ),
          );
        },
      );

      expect(find.text('Wish You Were Here'), findsOneWidget);
      expect(find.textContaining('Acoustic Duo'), findsOneWidget);

      // 1. Trigger Random song from Song Preview toolbar -> must pick the OTHER song in this playlist
      //    and keep the playlist context open.
      await tester.tap(find.byTooltip('Random song'));
      await tester.pumpAndSettle();
      expect(find.text('Long Ballad'), findsOneWidget);
      expect(find.textContaining('Acoustic Duo'), findsOneWidget);

      // 2. Trigger Random from the side drawer while in Song Preview with playlist context ->
      //    must pick the other song in THIS playlist again!
      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Random'));
      await tester.pumpAndSettle();
      expect(find.text('Wish You Were Here'), findsOneWidget);
      expect(find.textContaining('Acoustic Duo'), findsOneWidget);
    },
  );

  testWidgets(
    'SongCast button on Song Preview highlights with active yellow glow for both Presenter and Spectator sessions',
    (tester) async {
      for (final isPresenter in const [true, false]) {
        final db = SongbookDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final catalogStore = DriftCatalogStore(db);
        final userStore = DriftUserDataStore(db);
        await userStore.saveSettings(
          AppSettings(
            previewTopBarActions: const [PreviewTopBarAction.cast],
          ),
        );
        await catalogStore.upsertSongs([
          Song(
            id: 'uuid-wish',
            title: 'Wish You Were Here',
            artists: const [Artist(id: 'art-pf', name: 'Pink Floyd')],
            defaultVersionId: 'ver-1',
            versions: [
              SongVersion(
                id: 'ver-1',
                songId: 'uuid-wish',
                versionNumber: 1,
                isDefault: true,
                content: '[Em]So, so you think you can [G]tell',
              ),
            ],
          ),
        ]);

        final router = createAppRouter(initialLocation: '/song/public/uuid-wish');
        addTearDown(router.dispose);
        final castState = CastUiState(
          status: CastConnectionStatus.connected,
          shortId: '123456',
          publicMemberId: 'me-1',
          memberName: 'Tester',
          session: CastSession(
            shortId: '123456',
            createTimestampSec: 1700000000,
            updateTimestampSec: 1700000000,
            ttlSec: 3600,
            members: [
              CastMember(
                publicMemberId: 'me-1',
                name: 'Tester',
                type: isPresenter ? 'owner' : 'guest',
              ),
              if (!isPresenter)
                const CastMember(
                  publicMemberId: 'host-1',
                  name: 'Host',
                  type: 'owner',
                ),
            ],
          ),
        );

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
              castControllerProvider.overrideWith(
                () => _StubCastController(castState),
              ),
              appRouterProvider.overrideWithValue(router),
            ],
            child: const SongbookApp(),
          ),
        );
        await tester.pumpAndSettle();

        // When SongCast is active but its docked panel is hidden: yellow active icon, NO round highlight background.
        final castBtnHidden = tester.widget<IconButton>(
          find.byKey(const ValueKey<String>('preview_cast_action_btn')),
        );
        expect(castBtnHidden.isSelected, isFalse);
        expect(
          castBtnHidden.style?.backgroundColor?.resolve(const <WidgetState>{}),
          isNull,
        );
        expect(
          castBtnHidden.style?.foregroundColor?.resolve(const <WidgetState>{}),
          const Color(0xFFFFD54F),
        );
        expect(find.byIcon(Icons.cast_connected), findsOneWidget);

        // Opening the SongCast docked panel highlights the toolbar button with the round background.
        await tester.tap(
          find.byKey(const ValueKey<String>('preview_cast_action_btn')),
        );
        await tester.pumpAndSettle();
        final castBtnOpen = tester.widget<IconButton>(
          find.byKey(const ValueKey<String>('preview_cast_action_btn')),
        );
        expect(castBtnOpen.isSelected, isTrue);
        expect(
          castBtnOpen.style?.backgroundColor?.resolve(const <WidgetState>{}),
          isNotNull,
        );

        // Hiding the SongCast docked panel removes the round highlight background again.
        await tester.tap(
          find.byKey(const ValueKey<String>('preview_cast_action_btn')),
        );
        await tester.pumpAndSettle();
        final castBtnClosed = tester.widget<IconButton>(
          find.byKey(const ValueKey<String>('preview_cast_action_btn')),
        );
        expect(castBtnClosed.isSelected, isFalse);
        expect(
          castBtnClosed.style?.backgroundColor?.resolve(const <WidgetState>{}),
          isNull,
        );
      }
    },
  );

  testWidgets(
    'Song Preview 3-dot vertical menu for a custom song offers Propose to catalog and Delete song',
    (tester) async {
      tester.view.physicalSize = const Size(420, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final db = SongbookDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final catalogStore = DriftCatalogStore(db);
      final userStore = DriftUserDataStore(db);
      await userStore.upsertCustomSong(
        CustomSong(
          id: 'my-preview-song',
          title: 'My Own Ballad',
          artist: 'Solo Artist',
          content: '[G]Strumming my [C]own song',
          chordsNotation: ChordsNotation.english,
        ),
      );

      final router = createAppRouter(
        initialLocation: '/song/custom/my-preview-song',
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
            appRouterProvider.overrideWithValue(router),
          ],
          child: const SongbookApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Unified vertical 3-dot menu icon on Song Preview.
      expect(find.byIcon(Icons.more_vert), findsOneWidget);
      expect(find.byIcon(Icons.more_horiz), findsNothing);

      await tester.tap(find.byTooltip('More options'));
      await tester.pumpAndSettle();

      expect(find.text('Propose to catalog'), findsOneWidget);
      expect(find.text('Delete song'), findsOneWidget);

      await tester.tap(find.text('Delete song'));
      await tester.pumpAndSettle();
      expect(find.text('Delete song?'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();

      expect(await userStore.getCustomSongs(), isEmpty);
    },
  );

  testWidgets(
    'Chord Diagrams panel opened from Song Preview links directly to Chord Diagrams Detector tab',
    (tester) async {
      await _pumpPreviewApp(
        tester,
        initialLocation: '${AppRoutes.song}/public/uuid-wish',
      );

      await tester.tap(find.byTooltip('Chord diagrams'));
      await tester.pumpAndSettle();

      final detectorBtn = find.byKey(
        const ValueKey<String>('song_chords_open_detector_btn'),
      );
      expect(detectorBtn, findsOneWidget);
      await tester.tap(detectorBtn);
      await tester.pumpAndSettle();

      expect(find.byType(TabBar), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('detector_tap_hint')),
        findsOneWidget,
      );
      expect(find.widgetWithText(ActionChip, 'C'), findsNothing);
    },
  );

  testWidgets(
    'Song Preview Manage playlists button stays white and shows toned badge with total playlist + Favorites count when > 0',
    (tester) async {
      // 1. Not in Favorites or any playlist -> badge hidden, white icon.
      await _pumpPreviewApp(
        tester,
        initialLocation: '${AppRoutes.song}/public/uuid-wish',
      );
      final btnZero = tester.widget<IconButton>(
        find.byKey(const ValueKey<String>('preview_playlists_action_btn')),
      );
      expect(btnZero.style?.foregroundColor?.resolve({}), Colors.white);
      final badgeZero = tester.widget<Badge>(
        find.byKey(const ValueKey<String>('preview_playlists_badge')),
      );
      expect(badgeZero.isLabelVisible, isFalse);

      // Tear down first ProviderScope cleanly before pumping seeded app.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();

      // 2. In Favorites + 2 playlists -> icon stays white (not yellow) and toned badge shows "3".
      await _pumpPreviewApp(
        tester,
        initialLocation: '${AppRoutes.song}/public/uuid-wish',
        seedUserData: (userStore) async {
          const ref = SongRef(songId: 'uuid-wish', isCustom: false);
          await userStore.setFavourite(ref, isFavourite: true);
          await userStore.upsertPlaylist(
            Playlist(id: 'pl-1', name: 'Campfire', songs: const [ref]),
          );
          await userStore.upsertPlaylist(
            Playlist(id: 'pl-2', name: 'Acoustic', songs: const [ref]),
          );
          await userStore.upsertPlaylist(
            Playlist(id: 'pl-3', name: 'Other', songs: const []),
          );
        },
      );

      final btnThree = tester.widget<IconButton>(
        find.byKey(const ValueKey<String>('preview_playlists_action_btn')),
      );
      expect(btnThree.style?.foregroundColor?.resolve({}), Colors.white);
      expect(
        btnThree.style?.foregroundColor?.resolve({}),
        isNot(const Color(0xFFFFD54F)),
      );
      final badgeThree = tester.widget<Badge>(
        find.byKey(const ValueKey<String>('preview_playlists_badge')),
      );
      expect(badgeThree.isLabelVisible, isTrue);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('preview_playlists_badge')),
          matching: find.text('3'),
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Song Preview 3-dot menu toggles Hide toolbar / Show toolbar and keeps actions reachable',
    (tester) async {
      await _pumpPreviewApp(
        tester,
        initialLocation: '${AppRoutes.song}/public/uuid-wish',
      );

      final playlistsBtn = find.byKey(
        const ValueKey<String>('preview_playlists_action_btn'),
      );
      expect(playlistsBtn, findsOneWidget);

      await tester.tap(find.byTooltip('More options'));
      await tester.pumpAndSettle();
      expect(find.text('Hide toolbar'), findsOneWidget);
      await tester.tap(find.text('Hide toolbar'));
      await tester.pumpAndSettle();

      expect(playlistsBtn, findsNothing);

      await tester.tap(find.byTooltip('More options'));
      await tester.pumpAndSettle();
      expect(find.text('Show toolbar'), findsOneWidget);
      expect(find.text('Transpose'), findsOneWidget);
      expect(find.text('Autoscroll'), findsOneWidget);

      await tester.tap(find.text('Show toolbar'));
      await tester.pumpAndSettle();
      expect(playlistsBtn, findsOneWidget);
    },
  );

  testWidgets(
    'LyricsCanvasWidget clamps line-wrapper x safely on very narrow viewport with large font',
    (tester) async {
      final controller = LyricsCanvasController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 24,
              height: 300,
              child: LyricsCanvasWidget(
                controller: controller,
                rawContent:
                    '[G]This is a very long line of lyrics that must wrap aggressively on a tiny viewport',
                sourceNotation: ChordsNotation.english,
                targetNotation: ChordsNotation.english,
                displayStyle: ChordsDisplayStyle.chordsAbove,
                fontFamily: FontFamilyPreference.sans,
                fontSize: 32,
                transposition: 0,
                forceSharps: false,
                horizontalScroll: false,
                showEyeFocus: false,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Autoscroll icon shows countdown seconds badge during initial wait and upward overscroll emits deltas',
    (tester) async {
      await _pumpPreviewApp(
        tester,
        initialLocation: '/song/custom/long-autoscroll-song',
        seedUserData: (userStore) async {
          await userStore.saveSettings(
            AppSettings(
              autoscrollSpeed: 0.5,
              autoscrollShowEyeFocus: true,
            ),
          );
          await userStore.upsertCustomSong(
            CustomSong(
              id: 'long-autoscroll-song',
              title: 'Long Song',
              content: List.generate(
                50,
                (i) => '[G]Line $i lyrics for testing autoscroll countdown',
              ).join('\n'),
              chordsNotation: ChordsNotation.english,
            ),
          );
        },
      );

      // Start autoscroll via Autoscroll panel -> enters initial waiting state.
      await tester.tap(find.byTooltip('Autoscroll'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start'));
      await tester.pump();

      final badgeFinder = find.byKey(
        const ValueKey<String>('preview_autoscroll_badge'),
      );
      expect(badgeFinder, findsOneWidget);
      final badgeWidget = tester.widget<Badge>(badgeFinder);
      expect(badgeWidget.isLabelVisible, isTrue);
      final initialText = (badgeWidget.label! as Text).data!;
      final initialSeconds = int.parse(initialText);
      expect(initialSeconds, greaterThan(0));

      // Verify badge text renders the exact countdown seconds.
      expect(
        find.descendant(of: badgeFinder, matching: find.text(initialText)),
        findsOneWidget,
      );

      // Test LyricsCanvasWidget emits onOverscrollUpLines for both touch drag
      // and mouse wheel at top edge (scrollY <= 0).
      final overscrollDeltas = <double>[];
      final manualDeltas = <double>[];
      final canvasCtrl = LyricsCanvasController();
      addTearDown(canvasCtrl.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 360,
              height: 400,
              child: LyricsCanvasWidget(
                controller: canvasCtrl,
                rawContent: List.generate(
                  40,
                  (i) => '[G]Line $i lyrics for testing overscroll',
                ).join('\n'),
                sourceNotation: ChordsNotation.english,
                targetNotation: ChordsNotation.english,
                displayStyle: ChordsDisplayStyle.chordsAbove,
                fontFamily: FontFamilyPreference.sans,
                fontSize: 20,
                transposition: 0,
                forceSharps: false,
                horizontalScroll: false,
                showEyeFocus: true,
                onManualScrollLines: manualDeltas.add,
                onOverscrollUpLines: overscrollDeltas.add,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Drag finger downward at top edge -> negative upward overscroll delta.
      final center = tester.getCenter(find.byType(LyricsCanvasWidget));
      await tester.dragFrom(center, const Offset(0, 120));
      await tester.pump();
      expect(overscrollDeltas, isNotEmpty);
      expect(overscrollDeltas.every((d) => d < 0), isTrue);
      // Wait for spring bounce back -> must NOT emit positive manual scroll delta.
      overscrollDeltas.clear();
      manualDeltas.clear();
      await tester.pumpAndSettle();
      expect(manualDeltas, isEmpty);

      // Mouse wheel up at top edge -> emits negative overscroll delta.
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(pointer.hover(center));
      await tester.sendEventToBinding(
        pointer.scroll(const Offset(0, -60)),
      );
      await tester.pump();
      expect(overscrollDeltas, isNotEmpty);
      expect(overscrollDeltas.first, lessThan(0));
    },
  );
}

class _StubCastController extends CastController {
  _StubCastController(this._initial);

  final CastUiState _initial;

  @override
  CastUiState build() => _initial;
}
